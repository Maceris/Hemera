package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section FONTS, TEXTURES.
 * Most of the relevant font logic is in imgui_draw.cpp (draw_font*.hsc). Those are high-level support functions.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_FONTS_TEXTURES_PORTED :: true

// [SECTION] FONTS, TEXTURES

/**
 * IMGUI_DEBUG_LOG_FONT: a font event to a context's debug log, when it logs them.
 *
 * @param ctx The context whose log it goes to; null, as an atlas with no owner, logs nothing.
 * @param format_string As strings.format's, with args.
 */
imgui_debug_log_font :: fn(ctx : ptr[mut ImGuiContext]?, format_string : string, args : any...) {
    g :: ctx or_return void
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventFont) == 0 {
        return void
    }
    // Until DEBUG LOG is ported
    if IMGUI_DEBUG_LOG_PORTED {
        debug_log(g, format_string, args)
    }
}

update_textures_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * Cannot update every atlases based on atlas's FrameCount < g.FrameCount, because an atlas may be shared by
     * multiple contexts with different frame count.
     */
    has_textures :: (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0
    for atlas in g.font_atlases {
        if atlas.owner_context == g {
            im_font_atlas_update_new_frame(atlas, g.frame_count, has_textures)
        }
        else {
            /*
             * (1) If you manage font atlases yourself, e.g. create a ImFontAtlas yourself you need to call
             *     im_font_atlas_update_new_frame() on it. Otherwise, calling ImGui::CreateContext() without parameter will
             *     create an atlas owned by the context.
             * (2) If you have multiple font atlases, make sure the 'atlas.renderer_has_textures' as specified in the
             *     im_font_atlas_update_new_frame() call matches for that.
             * (3) If you have multiple imgui contexts, they also need to have a matching value for
             *     ImGuiBackendFlags_RendererHasTextures.
             */
            match atlas.builder {
                case Some(
                    builder
                ) => assert(builder.frame_count != -1, "UpdateTexturesNewFrame: a shared atlas nobody updates")
                case None => assert(false, "UpdateTexturesNewFrame: a shared atlas nobody updates")
            }
            assert(
                atlas.renderer_has_textures == has_textures,
                "UpdateTexturesNewFrame: a shared atlas updated for another backend"
            )
        }
    }
    for tex in g.user_textures {
        im_texture_data_update_new_frame(tex)
    }
}

// Build a single texture list
update_textures_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    runtime.array_reset(&g.platform_io.textures)
    for atlas in g.font_atlases {
        for tex in atlas.tex_list {
            /*
             * We provide this information so backends can decide whether to destroy textures.
             * This means in practice that if N imgui contexts are created with a shared atlas, we assume all of them
             * have a backend initialized.
             */
            tex.ref_count = cast[u16](atlas.ref_count)
            runtime.array_add(&g.platform_io.textures, tex)
        }
    }
    for tex in g.user_textures {
        runtime.array_add(&g.platform_io.textures, tex)
    }
}

update_fonts_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    if (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) == 0 {
        for atlas in g.font_atlases {
            atlas.locked = true
        }
    }

    if g.style.next_frame_font_size_base != 0.0 {
        g.style.font_size_base = g.style.next_frame_font_size_base
        g.style.next_frame_font_size_base = 0.0
    }

    // Apply default font size the first time
    font :: get_default_font(g)
    if g.style.font_size_base <= 0.0 {
        g.style.font_size_base = if font.legacy_size > 0.0 { font.legacy_size } else { FONT_DEFAULT_SIZE_BASE }
    }

    // Set initial font
    g.font = font
    g.font_size_base = g.style.font_size_base
    g.font_size = 0.0
    font_stack_data :: ImFontStackData.{
        font = font,
        font_size_before_scaling = g.style.font_size_base,
        font_size_after_scaling = g.style.font_size_base,
    } // <--- Will restore FontSize
    set_current_font(g, font_stack_data.font, font_stack_data.font_size_before_scaling, 0.0) // <--- but use 0.0f to enable scale
    runtime.array_add(&g.font_stack, font_stack_data)
    assert(font_is_loaded(font), "UpdateFontsNewFrame: the default font isn't loaded")
}

update_fonts_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    pop_font(g)
}

/**
 * GetDefaultFont: io.FontDefault, else the context's atlas's first font, the atlas built first if it has none.
 *
 * @return The font, the atlas's.
 */
get_default_font :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImFont] {
    atlas :: g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "GetDefaultFont: the context has no font atlas")
            intrinsics.trap()
        }
    if atlas.builder is_none || atlas.fonts.count == 0 {
        im_font_atlas_build_main(atlas)
    }
    match g.io.font_default {
        case Some(font) => return font
        case None => {}
    }
    assert(atlas.fonts.count > 0, "GetDefaultFont: the atlas has no fonts")
    return atlas.fonts[0]
}

/*
 * EXPERIMENTAL. Use ImTextureDataQueueUpload() to queue updates. Textures logic will be automatically be updated in
 * NewFrame().
 */
/** @param tex Kept in the context's list until it's unregistered, so it has to outlive that. */
register_user_texture :: fn(g : ptr[mut ImGuiContext], tex #escaping : ptr[mut ImTextureData]) {
    tex.ref_count += 1
    runtime.array_add(&g.user_textures, tex)
}

unregister_user_texture :: fn(g : ptr[mut ImGuiContext], tex : ptr[mut ImTextureData]) {
    assert(tex.ref_count > 0, "UnregisterUserTexture: the texture isn't registered")
    tex.ref_count -= 1
    match runtime.array_find(g.user_textures, tex) {
        case Some(at) => runtime.array_remove(&g.user_textures, at)
        case None => {}
    }
}

/** @param atlas Kept in the context's list until it's unregistered, so it has to outlive that. */
register_font_atlas :: fn(g : ptr[mut ImGuiContext], atlas #escaping : ptr[mut ImFontAtlas]) {
    if g.font_atlases.count == 0 {
        assert(atlas == g.io.fonts, "RegisterFontAtlas: the first atlas has to be io.Fonts")
    }
    atlas.ref_count += 1
    runtime.array_add(&g.font_atlases, atlas)
    im_font_atlas_add_draw_list_shared_data(atlas, g.draw_list_shared_data)
    for tex in atlas.tex_list {
        tex.ref_count = cast[u16](atlas.ref_count)
    }
}

unregister_font_atlas :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    assert(atlas.ref_count > 0, "UnregisterFontAtlas: the atlas isn't registered")
    im_font_atlas_remove_draw_list_shared_data(atlas, g.draw_list_shared_data)
    match runtime.array_find(g.font_atlases, atlas) {
        case Some(at) => runtime.array_remove(&g.font_atlases, at)
        case None => {}
    }
    atlas.ref_count -= 1
    for tex in atlas.tex_list {
        tex.ref_count = cast[u16](atlas.ref_count)
    }
}

/*
 * Use draw_list_set_texture(), making our shared g.font_stack[] authoritative against window-local ImDrawList.
 * - Whereas draw_list_push_texture()/draw_list_pop_texture() is not to be used across Begin() calls.
 * - Note that we don't propagate current texture id when e.g. Begin()-ing into a new window, we never really did...
 * - Some code paths never really fully worked with multiple atlas textures.
 * - The right-ish solution may be to remove _SetTexture() and make AddText/RenderText lazily call
 *   PushTexture()/PopTexture()
 * the same way AddImage() does, but then all other primitives would also need to? I don't think we should tackle this
 * problem because we have a concrete need and a test bed for multiple atlas textures.
 * FIXME-NEWATLAS-V2: perhaps we can now leverage im_font_atlas_update_draw_lists_textures() ?
 */
/**
 * SetCurrentFont: the font text is drawn with, and its size.
 *
 * @param font An atlas's font, kept as the context's until another's set; null for none.
 * @param font_size_before_scaling The size asked for, in pixels, before the style's and the window's scales.
 * @param font_size_after_scaling The size to use as it is, in pixels; 0 to scale font_size_before_scaling.
 */
set_current_font :: fn(
    g : ptr[mut ImGuiContext],
    font #escaping : ptr[mut ImFont]?,
    font_size_before_scaling : f32,
    font_size_after_scaling : f32
) {
    g.font = font
    g.font_size_base = font_size_before_scaling
    update_current_font_size(g, font_size_after_scaling)

    match font {
        case Some(current) => {
            assert(
                font_is_loaded(current),
                "Font Atlas not created. Did you call io.Fonts->GetTexDataAsRGBA32 / GetTexDataAsAlpha8 ?"
            )
            atlas :: current.owner_atlas or_return void
            g.draw_list_shared_data.font_atlas = atlas
            g.draw_list_shared_data.font = current
            im_font_atlas_update_draw_lists_shared_data(atlas)
            match g.current_window {
                case Some(window) => draw_list_set_texture(window.draw_list, atlas.tex_ref)
                case None => {}
            }
        }
        case None => {}
    }
}

update_current_font_size :: fn(g : ptr[mut ImGuiContext], restore_font_size_after_scaling : f32) {
    window :: g.current_window

    g.style.font_size_base = g.font_size_base

    // Restoring is pretty much only used by pop_font()
    final_size := if restore_font_size_after_scaling > 0.0 { restore_font_size_after_scaling } else { cast[f32](0.0) }
    if final_size == 0.0 {
        final_size = g.font_size_base

        // Global scale factors
        final_size *= g.style.font_scale_main // Main global scale factor
        final_size *= g.style.font_scale_dpi // Per-monitor/viewport DPI scale factor (in docking branch: automatically updated when io.ConfigDpiScaleFonts is enabled).

        // Window scale (mostly obsolete now)
        match window {
            case Some(current) => final_size *= current.font_window_scale
            case None => {}
        }
    }

    /*
     * Round font size
     * - We started rounding in 1.90 WIP (18991) as our layout system currently doesn't support non-rounded font size
     *   well yet.
     * - We may support it better later and remove this rounding.
     */
    final_size = get_rounded_font_size(final_size)
    final_size = clamp(final_size, 1.0, IMGUI_FONT_SIZE_MAX)
    if (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0 {
        match g.font {
            case Some(font) => font.current_rasterizer_density = g.current_pixel_density
            case None => {}
        }
    }

    g.font_size = final_size
    g.draw_list_shared_data.font_size = g.font_size

    /*
     * Early out to avoid hidden window keeping bakes referenced and out of GC reach.
     * - However this leave a pretty subtle and damning error surface area if g.FontBaked was mismatching.
     *   Probably needs to be reevaluated into e.g. setting g.FontBaked = nullptr to mark it as dirty.
     * - Note that 'PushFont(); Begin(); End(); PopFont()' from within any collapsed window is not compromised, because
     *   Begin() calls SetCurrentWindow()->...->UpdateCurrentSize()
     */
    match window {
        case Some(current) => {
            if current.skip_items {
                /*
                 * See 8465#issuecomment-2951509561 and #8865. Ideally the SkipItems=true in tables would be amended
                 * with extra data.
                 */
                allow_early_out := true
                match g.current_table {
                    case Some(table) => {
                        allow_early_out = false
                        if table.current_column != -1 {
                            column :: cast[usize](table.current_column)
                            // Bounds: a table's current column is one of its columns
                            if column < table.columns.count {
                                allow_early_out = !table.columns[column].is_skip_items
                            }
                        }
                    }
                    case None => {}
                }
                if allow_early_out {
                    return void
                }
            }
        }
        case None => {}
    }

    g.font_baked = null
    match g.font {
        case Some(font) => {
            if window is_some {
                g.font_baked = font_get_font_baked(font, final_size)
            }
        }
        case None => {}
    }
    g.font_baked_scale = 0.0
    match g.font_baked {
        case Some(baked) => g.font_baked_scale = g.font_size / baked.size
        case None => {}
    }
    g.draw_list_shared_data.font_scale = g.font_baked_scale
}

/*
 * Exposed in case user may want to override setting density.
 * IMPORTANT: Begin()/End() is overriding density. Be considerate of this you change it.
 */
set_pixel_density :: fn(g : ptr[mut ImGuiContext], pixel_density : f32) {
    assert(
        (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0,
        "SetPixelDensity: the backend has no ImGuiBackendFlags_RendererHasTextures"
    )
    if g.current_pixel_density == pixel_density {
        return void
    }
    g.current_pixel_density = pixel_density
    update_current_font_size(g, 0.0)
}

// If you want to scale an existing font size! Read comments in imgui.h!
/**
 * PushFont: a font and size to draw text with, until PopFont().
 *
 * @param font_in An atlas's font; null keeps the current font.
 * @param font_size_base_in The size, in pixels, before the style's scales; 0 keeps the current size.
 */
push_font :: fn(g : ptr[mut ImGuiContext], font_in #escaping : ptr[mut ImFont]?, font_size_base_in : f32) {
    // Before 1.92 (June 2025), PushFont(NULL) == PushFont(GetDefaultFont())
    font :: font_in or_else g.font or_else compute[ptr[mut ImFont]] {
                assert(false, "PushFont: no font")
                intrinsics.trap()
            }
    assert(font_size_base_in >= 0.0, "PushFont: a size below 0")

    runtime.array_add(
        &g.font_stack,
        ImFontStackData.{
            font = g.font,
            font_size_before_scaling = g.font_size_base,
            font_size_after_scaling = g.font_size,
        }
    )
    font_size_base :: if font_size_base_in == 0.0 { g.font_size_base } else { font_size_base_in } // Keep current font size
    set_current_font(g, font, font_size_base, 0.0)
}

pop_font :: fn(g : ptr[mut ImGuiContext]) {
    if !im_assert_user_error(g, g.font_stack.count > 0, "Calling PopFont() too many times!") {
        return void
    }
    font_stack_data :: runtime.peek(g.font_stack)
    set_current_font(
        g,
        font_stack_data.font,
        font_stack_data.font_size_before_scaling,
        font_stack_data.font_size_after_scaling
    )
    runtime.pop(&g.font_stack)
}
