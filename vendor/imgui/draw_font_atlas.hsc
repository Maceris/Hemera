package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"
import os from "std:os"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontAtlas, ImFontAtlasBuilder.
 *
 * The atlas's functions take no context: an atlas may be shared by several, or used without one. What upstream logs
 * through GImGui goes to the atlas's owner context instead (imgui_debug_log_font). The compressed TTF functions aren't
 * ported: the default fonts are embedded uncompressed (draw_default_font_data.hsc), so there's no stb_decompress.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_FONT_ATLAS_PORTED :: true

// [SECTION] ImFontAtlas, ImFontAtlasBuilder

/*
 * A work of art lies ahead! (. = white layer, X = black layer, others are blank)
 * The 2x2 white texels on the top left are the ones we'll use everywhere in Dear ImGui to render filled shapes.
 * (This is used when io.MouseDrawCursor = true)
 */
/** Actual texture will be 2 times that + 1 spacing. */
FONT_ATLAS_DEFAULT_TEX_DATA_W : i32 : 122

FONT_ATLAS_DEFAULT_TEX_DATA_H : i32 : 27

/** FONT_ATLAS_DEFAULT_TEX_DATA_PIXELS's rows, one string each, which it joins. */
FONT_ATLAS_DEFAULT_TEX_DATA_ROWS :: string.[
    "..-         -XXXXXXX-    X    -           X           -XXXXXXX          -          XXXXXXX-     XX          - XX       XX ",
    "..-         -X.....X-   X.X   -          X.X          -X.....X          -          X.....X-    X..X         -X..X     X..X",
    "---         -XXX.XXX-  X...X  -         X...X         -X....X           -           X....X-    X..X         -X...X   X...X",
    "X           -  X.X  - X.....X -        X.....X        -X...X            -            X...X-    X..X         - X...X X...X ",
    "XX          -  X.X  -X.......X-       X.......X       -X..X.X           -           X.X..X-    X..X         -  X...X...X  ",
    "X.X         -  X.X  -XXXX.XXXX-       XXXX.XXXX       -X.X X.X          -          X.X X.X-    X..XXX       -   X.....X   ",
    "X..X        -  X.X  -   X.X   -          X.X          -XX   X.X         -         X.X   XX-    X..X..XXX    -    X...X    ",
    "X...X       -  X.X  -   X.X   -    XX    X.X    XX    -      X.X        -        X.X      -    X..X..X..XX  -     X.X     ",
    "X....X      -  X.X  -   X.X   -   X.X    X.X    X.X   -       X.X       -       X.X       -    X..X..X..X.X -    X...X    ",
    "X.....X     -  X.X  -   X.X   -  X..X    X.X    X..X  -        X.X      -      X.X        -XXX X..X..X..X..X-   X.....X   ",
    "X......X    -  X.X  -   X.X   - X...XXXXXX.XXXXXX...X -         X.X   XX-XX   X.X         -X..XX........X..X-  X...X...X  ",
    "X.......X   -  X.X  -   X.X   -X.....................X-          X.X X.X-X.X X.X          -X...X...........X- X...X X...X ",
    "X........X  -  X.X  -   X.X   - X...XXXXXX.XXXXXX...X -           X.X..X-X..X.X           - X..............X-X...X   X...X",
    "X.........X -XXX.XXX-   X.X   -  X..X    X.X    X..X  -            X...X-X...X            -  X.............X-X..X     X..X",
    "X..........X-X.....X-   X.X   -   X.X    X.X    X.X   -           X....X-X....X           -  X.............X- XX       XX ",
    "X......XXXXX-XXXXXXX-   X.X   -    XX    X.X    XX    -          X.....X-X.....X          -   X............X--------------",
    "X...X..X    ---------   X.X   -          X.X          -          XXXXXXX-XXXXXXX          -   X...........X -             ",
    "X..X X..X   -       -XXXX.XXXX-       XXXX.XXXX       -------------------------------------    X..........X -             ",
    "X.X  X..X   -       -X.......X-       X.......X       -    XX           XX    -           -    X..........X -             ",
    "XX    X..X  -       - X.....X -        X.....X        -   X.X           X.X   -           -     X........X  -             ",
    "      X..X  -       -  X...X  -         X...X         -  X..X           X..X  -           -     X........X  -             ",
    "       XX   -       -   X.X   -          X.X          - X...XXXXXXXXXXXXX...X -           -     XXXXXXXXXX  -             ",
    "-------------       -    X    -           X           -X.....................X-           -------------------             ",
    "                    ----------------------------------- X...XXXXXXXXXXXXX...X -                                           ",
    "                                                      -  X..X           X..X  -                                           ",
    "                                                      -   X.X           X.X   -                                           ",
    "                                                      -    XX           XX    -                                           "
]

/** FONT_ATLAS_DEFAULT_TEX_DATA_ROWS joined, which #run does once. */
font_atlas_default_tex_data_join :: fn() -> u8[FONT_ATLAS_DEFAULT_TEX_DATA_W * FONT_ATLAS_DEFAULT_TEX_DATA_H] {
    out : u8[FONT_ATLAS_DEFAULT_TEX_DATA_W * FONT_ATLAS_DEFAULT_TEX_DATA_H]
    n := cast[usize](0)
    for row in FONT_ATLAS_DEFAULT_TEX_DATA_ROWS {
        assert(
            row.count == cast[usize](FONT_ATLAS_DEFAULT_TEX_DATA_W),
            "a row of the default texture data is mis-sized"
        )
        for c in string_bytes(row) {
            if n < out.count {
                out[n] = c
                n += 1
            }
        }
    }
    assert(n == out.count, "the default texture data has too few rows")
    return out
}

/** Upstream's static: FONT_ATLAS_DEFAULT_TEX_DATA_W * FONT_ATLAS_DEFAULT_TEX_DATA_H bytes, rows top first. */
FONT_ATLAS_DEFAULT_TEX_DATA_PIXELS :: #run font_atlas_default_tex_data_join()

/**
 * Upstream's static ImVec2 [ImGuiMouseCursor_COUNT][3]: for each mouse cursor, its pos, size and offset in the
 * texture data, in pixels, as 6 floats (font_atlas_default_tex_cursor_data reads them back as vectors).
 */
FONT_ATLAS_DEFAULT_TEX_CURSOR_DATA :: f32.[
    // Pos ........ Size ......... Offset ......
    0, 3, 12, 19, 0, 0, // ImGuiMouseCursor_Arrow
    13, 0, 7, 16, 1, 8, // ImGuiMouseCursor_TextInput
    31, 0, 23, 23, 11, 11, // ImGuiMouseCursor_ResizeAll
    21, 0, 9, 23, 4, 11, // ImGuiMouseCursor_ResizeNS
    55, 18, 23, 9, 11, 4, // ImGuiMouseCursor_ResizeEW
    73, 0, 17, 17, 8, 8, // ImGuiMouseCursor_ResizeNESW
    55, 0, 17, 17, 8, 8, // ImGuiMouseCursor_ResizeNWSE
    91, 0, 17, 22, 5, 0, // ImGuiMouseCursor_Hand
    0, 3, 12, 19, 0, 0, // ImGuiMouseCursor_Wait       // Arrow + custom code in render_mouse_cursor()
    0, 3, 12, 19, 0, 0, // ImGuiMouseCursor_Progress   // Arrow + custom code in render_mouse_cursor()
    109, 0, 13, 15, 6, 7 // ImGuiMouseCursor_NotAllowed
]

/** One of FONT_ATLAS_DEFAULT_TEX_CURSOR_DATA's vectors: part 0 is the pos, 1 the size, 2 the offset. */
font_atlas_default_tex_cursor_data :: fn(cursor : usize, part : usize) -> ImVec2 {
    at :: (cursor * 3 + part) * 2
    assert(at <= FONT_ATLAS_DEFAULT_TEX_CURSOR_DATA.count - 2, "no such mouse cursor")
    return f32.[FONT_ATLAS_DEFAULT_TEX_CURSOR_DATA[at], FONT_ATLAS_DEFAULT_TEX_CURSOR_DATA[at + 1]]
}

/** An ImFontBaked::IndexLookup[] entry for a code point not loaded yet. Upstream: ((ImU16)-1). */
IM_FONTGLYPH_INDEX_UNUSED : u16 : 0xFFFF

/** An ImFontBaked::IndexLookup[] entry for a code point no source has. Upstream: ((ImU16)-2). */
IM_FONTGLYPH_INDEX_NOT_FOUND : u16 : 0xFFFE

/**
 * Copy elements from one view to another at once: as many as both have room for.
 * Hemera: std:memory's copy, which importing std:memory here would do, but the import makes the bounds checks forget
 * array_resize's count through draw_draw_list.hsc's generic grow_to.
 *
 * @return How many were copied: the smaller count.
 */
im_mem_copy :: fn[T](into : mut T[], from : T[]) -> usize {
    count :: min(into.count, from.count)
    if count == 0 {
        return 0
    }
    intrinsics.mem_copy(cast[mut rawptr](into.data), cast[rawptr](from.data), count * size_of(T))
    return count
}

/** The atlas's builder, which has to exist: AddFont() and BuildInit() make it. Upstream reads atlas->Builder. */
im_font_atlas_get_builder :: fn(atlas : ptr[ImFontAtlas]) -> ptr[mut ImFontAtlasBuilder] {
    return atlas.builder or_else compute[ptr[mut ImFontAtlasBuilder]] {
            assert(false, "ImFontAtlas: no builder; add a font or build the atlas first")
            intrinsics.trap()
        }
}

/** The atlas's current texture, which has to exist: BuildInit() makes it. Upstream reads atlas->TexData. */
im_font_atlas_get_tex_data :: fn(atlas : ptr[ImFontAtlas]) -> ptr[mut ImTextureData] {
    return atlas.tex_data or_else compute[ptr[mut ImTextureData]] {
            assert(false, "ImFontAtlas: no texture; build the atlas first")
            intrinsics.trap()
        }
}

/** The loader a source uses: its own, else the atlas's, which BuildInit() sets. */
im_font_atlas_get_source_loader :: fn(atlas : ptr[ImFontAtlas], src : ptr[ImFontConfig]) -> ptr[ImFontLoader] {
    return src.font_loader or_else atlas.font_loader or_else compute[ptr[ImFontLoader]] {
                assert(false, "ImFontAtlas: no font loader")
                intrinsics.trap()
            }
}

/**
 * The atlas's own pointer to a font: the same font, but one the atlas keeps, so it can be stored (a baked font's
 * owner) without its caller's parameter escaping.
 *
 * @param font One of atlas.fonts.
 */
im_font_atlas_find_font :: fn(atlas : ptr[ImFontAtlas], font : ptr[ImFont]) -> ptr[mut ImFont] {
    for owned in atlas.fonts {
        if owned == font {
            return owned
        }
    }
    assert(false, "ImFontAtlas: the font isn't the atlas's")
    intrinsics.trap()
}

/**
 * Write one IM_COL32 colour as an RGBA32 pixel: its bytes in memory order, R first, as upstream's ImU32 store is on
 * the little-endian targets it runs on.
 *
 * @param at The pixel's first byte; the 4 from it have to be in pixels.
 */
im_texture_write_col32 :: fn(pixels : mut u8[], at : usize, col : u32) {
    assert(pixels.count >= 4 && at <= pixels.count - 4, "a pixel past the texture's end")
    pixels[at] = cast[u8](col & 0xFF)
    pixels[at + 1] = cast[u8]((col >> 8) & 0xFF)
    pixels[at + 2] = cast[u8]((col >> 16) & 0xFF)
    pixels[at + 3] = cast[u8]((col >> 24) & 0xFF)
}

/** Read an RGBA32 pixel as an IM_COL32 colour, as im_texture_write_col32 wrote it. */
im_texture_read_col32 :: fn(pixels : u8[], at : usize) -> u32 {
    assert(pixels.count >= 4 && at <= pixels.count - 4, "a pixel past the texture's end")
    return cast[u32](pixels[at])
        | (cast[u32](pixels[at + 1]) << 8)
        | (cast[u32](pixels[at + 2]) << 16)
        | (cast[u32](pixels[at + 3]) << 24)
}

/**
 * Write a value to a byte, checked against the view's count.
 *
 * @param at Has to be below pixels.count.
 */
im_texture_write_u8 :: fn(pixels : mut u8[], at : usize, value : u8) {
    assert(at < pixels.count, "a pixel past the texture's end")
    pixels[at] = value
}

/**
 * ~ImFontAtlas: its fonts, their sources and its textures given back. The atlas itself isn't: whoever made it with
 * new frees it.
 */
free_font_atlas :: fn(atlas : ptr[mut ImFontAtlas]) {
    assert(!atlas.locked, "Cannot modify a locked ImFontAtlas!")
    atlas.renderer_has_textures = false // Full Clear() is supported, but ClearTexData() only isn't.
    font_atlas_clear_fonts(atlas)
    font_atlas_clear_tex_data(atlas)
    for tex in atlas.tex_list {
        free_texture_data(tex)
        free(tex)
    }
    runtime.array_free(&atlas.tex_list)
    atlas.tex_data = null
    runtime.array_free(&atlas.fonts)
    runtime.array_free(&atlas.sources)
    runtime.array_free(&atlas.draw_list_shared_datas)
}

/*
 * You probably should not call this directly. It is not well specified.
 * If you want to replace all your fonts mid-frame, most likely you should instead call ClearFonts() then load the new
 * fonts. Calling this mid-frame will discard the CPU-side copy of the texture data which is generally unreliable as you
 * may have textures queued for creation or updates.
 */
/** Clear everything (fonts + textures). Don't call mid-frame! */
font_atlas_clear :: fn(font_atlas : ptr[mut ImFontAtlas]) {
    imgui_debug_log_font(font_atlas.owner_context, "[font] ImFontAtlas::Clear()\n")
    backup_renderer_has_textures :: font_atlas.renderer_has_textures
    font_atlas.renderer_has_textures = false // Full Clear() is supported, but ClearTexData() only isn't.
    font_atlas_clear_fonts(font_atlas)
    font_atlas_clear_tex_data(font_atlas)
    font_atlas.renderer_has_textures = backup_renderer_has_textures
}

/** [OBSOLETE] Clear input+output font data (same as ClearInputData() + glyphs storage, UV coordinates). */
font_atlas_clear_fonts :: fn(font_atlas : ptr[mut ImFontAtlas]) {
    // FIXME-NEWATLAS: Illegal to remove currently bound font.
    imgui_debug_log_font(font_atlas.owner_context, "[font] ImFontAtlas::ClearFonts()\n")
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")
    for font in font_atlas.fonts {
        im_font_atlas_build_notify_set_font(font_atlas, font, null)
    }
    im_font_atlas_build_destroy(font_atlas)
    font_atlas_clear_input_data(font_atlas)
    // Upstream's Fonts.clear_delete()
    for font in font_atlas.fonts {
        free_font(font)
        free(font)
    }
    runtime.array_reset(&font_atlas.fonts)
    font_atlas.tex_is_built = false
    for shared_data in font_atlas.draw_list_shared_datas {
        if shared_data.font_atlas == font_atlas {
            shared_data.font = null
            shared_data.font_scale = 0.0
            shared_data.font_size = 0.0
        }
    }
}

/**
 * [OBSOLETE] Clear input data (all ImFontConfig structures including sizes, TTF data, glyph ranges, etc.) = all the
 * data used to build the texture and fonts.
 */
font_atlas_clear_input_data :: fn(font_atlas : ptr[mut ImFontAtlas]) {
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")
    for font in font_atlas.fonts {
        im_font_atlas_font_destroy_output(font_atlas, font)
    }
    for &font_cfg in font_atlas.sources {
        im_font_atlas_font_destroy_source_data(font_atlas, font_cfg)
    }
    for font in font_atlas.fonts {
        // When clearing this we lose access to the font name and other information used to build the font.
        runtime.array_reset(&font.sources)
        font.flags |= ImFontFlags_NoLoadGlyphs
    }
    runtime.array_reset(&font_atlas.sources)
}

// Clear CPU-side copy of the texture data.
/**
 * [OBSOLETE] Clear CPU-side copy of the texture data. Saves RAM once the texture has been copied to graphics memory.
 */
font_atlas_clear_tex_data :: fn(font_atlas : ptr[mut ImFontAtlas]) {
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")
    assert(!font_atlas.renderer_has_textures, "Not supported for dynamic atlases, but you may call Clear().")
    for tex in font_atlas.tex_list {
        texture_data_destroy_pixels(tex)
    }
    // Locked = true; // Hoped to be able to lock this down but some reload patterns may not be happy with it.
}

/** Compact cached glyphs and texture. */
font_atlas_compact_cache :: fn(font_atlas : ptr[mut ImFontAtlas]) {
    im_font_atlas_texture_compact(font_atlas)
}

/** Change font loader at runtime. */
font_atlas_set_font_loader :: fn(font_atlas : ptr[mut ImFontAtlas], font_loader #escaping : ptr[ImFontLoader]) {
    im_font_atlas_build_setup_font_loader(font_atlas, font_loader)
}

im_font_atlas_build_update_renderer_has_textures_from_context :: fn(atlas : ptr[mut ImFontAtlas]) {
    /*
     * [LEGACY] Copy back the ImGuiBackendFlags_RendererHasTextures flag from ImGui context.
     * - This is the 1% exceptional case where that dependency is useful, to bypass an issue where otherwise at the
     *   time of an early call to Build(), it would be impossible for us to tell if the backend supports texture update.
     * - Without this hack, we would have quite a pitfall as many legacy codebases have an early call to Build().
     *   Whereas conversely, the portion of people using ImDrawList without ImGui is expected to be pathologically rare.
     */
    for shared_data in atlas.draw_list_shared_datas {
        match shared_data.context_ {
            case Some(imgui_ctx) => {
                atlas.renderer_has_textures = (imgui_ctx.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0
                break
            }
            case None => {}
        }
    }
}

/**
 * IM_ASSERT_USER_ERROR for the atlas and its loader, which take no `g`: reported through the context that owns the
 * atlas, as upstream's GImGui would be, or asserted when no context owns it.
 *
 * @param expr What's expected to hold.
 * @param msg What the user did wrong.
 * @return expr.
 */
im_font_atlas_assert_user_error :: fn(
    atlas : ptr[ImFontAtlas],
    expr : bool,
    msg : string,
    location := #caller_location
) -> bool {
    match atlas.owner_context {
        case Some(ctx) => return im_assert_user_error(ctx, expr, msg, location)
        case None => {
            runtime.assert(expr, msg, location)
            return expr
        }
    }
}

/*
 * Called by NewFrame() for atlases owned by a context.
 * If you manually manage font atlases, you'll need to call this yourself.
 * - 'frame_count' needs to be provided because we can gc/prioritize baked fonts based on their age.
 * - 'frame_count' may not match those of all imgui contexts using this atlas, as contexts may be updated at different
 *   frequencies. But generally you can use ImGui::GetFrameCount() on one of your contexts.
 */
im_font_atlas_update_new_frame :: fn(
    atlas #escaping : ptr[mut ImFontAtlas],
    frame_count : i32,
    renderer_has_textures : bool
) {
    match atlas.builder {
        case Some(
            builder
        ) => assert(builder.frame_count < frame_count, "ImFontAtlasUpdateNewFrame: called twice in a frame") // Protection against being called twice.
        case None => {}
    }
    atlas.renderer_has_textures = renderer_has_textures

    /*
     * Update texture status and discard old textures.
     * (we do this first thing to handle an edge case: if user mistakenly calls ClearFonts()+SetStatus(OK) during
     *  rendering, it would cause im_font_atlas_build_main() to rebuild before tex->Updates[] gets a chance to be
     *  cleared)
     * (if somehow we need to move this back lower in the function, we could manually call the code to clear Updates[]).
     */
    tex_n := cast[usize](0)
    loop {
        if tex_n >= atlas.tex_list.count {
            break
        }
        // Update and remove if requested
        tex :: atlas.tex_list[tex_n]
        if tex.status == .WantCreate && atlas.renderer_has_textures {
            assert(
                tex.tex_id == ImTextureID_Invalid && tex.backend_user_data == null,
                "Backend set texture's TexID/BackendUserData but did not update Status to OK."
            )
        }

        remove_from_list :: im_texture_data_update_new_frame(tex)
        if remove_from_list {
            assert(atlas.tex_data != tex, "ImFontAtlasUpdateNewFrame: removing the current texture")
            free_texture_data(tex)
            free(tex)
            runtime.array_remove(&atlas.tex_list, tex_n)
        }
        else {
            tex_n += 1
        }
    }

    // Check that font atlas was built or backend support texture reload in which case we can build now
    if atlas.renderer_has_textures {
        atlas.tex_is_built = true
        if atlas.builder is_none {
            // This will only happen if fonts were not already loaded.
            im_font_atlas_build_main(atlas)
        }
    }
    // Legacy backend
    if !atlas.renderer_has_textures {
        _ = im_font_atlas_assert_user_error(
            atlas,
            atlas.tex_is_built,
            "Backend does not support ImGuiBackendFlags_RendererHasTextures, and font atlas is not built! Update backend OR make sure you called ImGui_ImplXXXX_NewFrame() function for renderer backend, which should call io.Fonts->GetTexDataAsRGBA32() / GetTexDataAsAlpha8()."
        )
    }
    builder :: im_font_atlas_get_builder(atlas)
    if atlas.tex_is_built && builder.preloaded_all_glyphs_ranges {
        _ = im_font_atlas_assert_user_error(
            atlas,
            !atlas.renderer_has_textures,
            "Called ImFontAtlas::Build() before ImGuiBackendFlags_RendererHasTextures got set! With new backends: you don't need to call Build()."
        )
    }

    /*
     * Clear BakedCurrent cache, this is important because it ensure the uncached path gets taken once.
     * We also rely on ImFontBaked* pointers never crossing frames.
     */
    builder.frame_count = frame_count
    for font in atlas.fonts {
        font.last_baked = null
    }

    // Garbage collect BakedPool
    if builder.baked_discarded_count > 0 {
        dst_n := cast[i32](0)
        src_n := cast[i32](0)
        loop {
            p_src :: stable_vector_at(&builder.baked_pool, src_n)
            src_n += 1
            if p_src.want_destroy != 0 {
                continue
            }
            p_dst :: stable_vector_at(&builder.baked_pool, dst_n)
            dst_n += 1
            if p_dst == p_src {
                continue
            }
            p_dst^ = p_src^
            storage_set_void_ptr(&builder.baked_map, p_dst.baked_id, p_dst)
        }
        while src_n < builder.baked_pool.size
        assert(dst_n + builder.baked_discarded_count == src_n, "ImFontAtlasUpdateNewFrame: the pool's count is off")
        builder.baked_pool.size -= builder.baked_discarded_count
        builder.baked_discarded_count = 0
    }
}

/**
 * ImTextureDataUpdateNewFrame: a texture's status moved on a frame: its updates cleared once the backend has them, a
 * destroy it asked for carried out.
 *
 * @return Whether the texture is done with and should be removed from its list and freed.
 */
im_texture_data_update_new_frame :: fn(tex : ptr[mut ImTextureData]) -> bool {
    remove_from_list := false
    if tex.status == .OK {
        runtime.array_reset(&tex.updates)
        tex.update_rect.x = 0xFFFF
        tex.update_rect.y = 0xFFFF
        tex.update_rect.w = 0
        tex.update_rect.h = 0
    }

    /*
     * Request destroy
     * - Keep bool to true in order to differentiate a planned destroy vs a destroy decided by the backend.
     * - We don't destroy pixels right away, as backend may have an in-flight copy from RAM.
     */
    if tex.want_destroy_next_frame && tex.status != .Destroyed && tex.status != .WantDestroy {
        assert(
            tex.status == .OK || tex.status == .WantCreate || tex.status == .WantUpdates,
            "ImTextureDataUpdateNewFrame: an unknown status"
        )
        tex.status = .WantDestroy
    }

    /*
     * If a texture has never reached the backend, they don't need to know about it.
     * (note: backends between 1.92.0 and 1.92.4 could set an already destroyed texture to ImTextureStatus_WantDestroy
     *  when invalidating graphics objects twice, which would previously remove it from the list and crash.)
     */
    if tex.status == .WantDestroy
        && tex.tex_id == ImTextureID_Invalid
        && tex.backend_user_data == null
        && tex.queue_user_data == null {
        tex.status = .Destroyed
    }

    // Process texture being destroyed
    if tex.status == .Destroyed {
        assert(
            tex.tex_id == ImTextureID_Invalid && tex.backend_user_data == null,
            "Backend set texture Status to Destroyed but did not clear TexID/BackendUserData!"
        )
        assert(tex.queue_user_data == null, "Texture queue set Status to Destroyed but did not clear QueueUserData!")
        if tex.want_destroy_next_frame {
            remove_from_list = true // Destroy was scheduled by us
        }
        else {
            tex.status = .WantCreate // Destroy was done was backend: recreate it (e.g. freed resources mid-run)
        }
    }

    /*
     * The backend may need defer destroying by a few frames, to handle texture used by previous in-flight rendering.
     * We allow the texture staying in _WantDestroy state and increment a counter which the backend can use to take its
     * decision.
     */
    if tex.status == .WantDestroy {
        tex.unused_frames += 1
    }

    return remove_from_list
}

/**
 * ImFontAtlasTextureBlockConvert: copy a w by h block of pixels, converting its format.
 *
 * @param src_pixels From the block's top left; each row src_pitch bytes after the last.
 * @param dst_pixels From the block's top left; each row dst_pitch bytes after the last.
 */
im_font_atlas_texture_block_convert :: fn(
    src_pixels : u8[],
    src_fmt : ImTextureFormat,
    src_pitch : i32,
    dst_pixels : mut u8[],
    dst_fmt : ImTextureFormat,
    dst_pitch : i32,
    w : i32,
    h : i32
) {
    src_row := cast[usize](0)
    dst_row := cast[usize](0)
    if src_fmt == dst_fmt {
        line_sz :: cast[usize](w * im_texture_data_get_format_bytes_per_pixel(src_fmt))
        for ny in cast[i32](0)..<h {
            src_end :: src_row + line_sz
            dst_end :: dst_row + line_sz
            assert(
                src_row <= src_end && src_end <= src_pixels.count && dst_row <= dst_end && dst_end <= dst_pixels.count,
                "ImFontAtlasTextureBlockConvert: a row past the pixels"
            )
            im_mem_copy(dst_pixels[dst_row..<dst_end], src_pixels[src_row..<src_end])
            src_row += cast[usize](src_pitch)
            dst_row += cast[usize](dst_pitch)
        }
    }
    else if src_fmt == .Alpha8 && dst_fmt == .RGBA32 {
        for ny in cast[i32](0)..<h {
            for nx in 0..<cast[usize](w) {
                at :: src_row + nx
                assert(at < src_pixels.count, "ImFontAtlasTextureBlockConvert: a row past the pixels")
                im_texture_write_col32(dst_pixels, dst_row + nx * 4, im_col32(255, 255, 255, cast[u32](src_pixels[at])))
            }
            src_row += cast[usize](src_pitch)
            dst_row += cast[usize](dst_pitch)
        }
    }
    else if src_fmt == .RGBA32 && dst_fmt == .Alpha8 {
        for ny in cast[i32](0)..<h {
            for nx in 0..<cast[usize](w) {
                col :: im_texture_read_col32(src_pixels, src_row + nx * 4)
                im_texture_write_u8(dst_pixels, dst_row + nx, cast[u8]((col >> IM_COL32_A_SHIFT) & 0xFF))
            }
            src_row += cast[usize](src_pitch)
            dst_row += cast[usize](dst_pitch)
        }
    }
    else {
        assert(false, "ImFontAtlasTextureBlockConvert: an unknown pair of formats")
    }
}

/*
 * Source buffer may be written to (used for in-place mods).
 * Post-process hooks may eventually be added here.
 */
im_font_atlas_texture_block_post_process :: fn(data : ptr[mut ImFontAtlasPostProcessData]) {
    // Multiply operator (legacy)
    match data.font_src {
        case Some(font_src) => {
            if font_src.rasterizer_multiply != 1.0 {
                im_font_atlas_texture_block_post_process_multiply(data, font_src.rasterizer_multiply)
            }
        }
        case None => {}
    }
}

im_font_atlas_texture_block_post_process_multiply :: fn(
    data : ptr[mut ImFontAtlasPostProcessData],
    multiply_factor : f32
) {
    pixels :: data.pixels
    pitch :: cast[usize](data.pitch)
    row := cast[usize](0)
    if data.format == .Alpha8 {
        for ny in 0..<data.height {
            for nx in 0..<cast[usize](data.width) {
                at :: row + nx
                assert(at < pixels.count, "ImFontAtlasTextureBlockPostProcessMultiply: a pixel past the block")
                v :: min(cast[u32](cast[f32](pixels[at]) * multiply_factor), cast[u32](255))
                pixels[at] = cast[u8](v)
            }
            row += pitch
        }
    }
    else if data.format == .RGBA32 {
        for ny in 0..<data.height {
            for nx in 0..<cast[usize](data.width) {
                at :: row + nx * 4
                p :: im_texture_read_col32(pixels, at)
                a :: min(cast[u32](cast[f32]((p >> IM_COL32_A_SHIFT) & 0xFF) * multiply_factor), cast[u32](255))
                im_texture_write_col32(
                    pixels,
                    at,
                    im_col32(
                        (p >> IM_COL32_R_SHIFT) & 0xFF,
                        (p >> IM_COL32_G_SHIFT) & 0xFF,
                        (p >> IM_COL32_B_SHIFT) & 0xFF,
                        a
                    )
                )
            }
            row += pitch
        }
    }
    else {
        assert(false, "ImFontAtlasTextureBlockPostProcessMultiply: an unknown format")
    }
}

// Fill with single color. We don't use this directly but it is convenient for anyone working on uploading custom rects.
im_font_atlas_texture_block_fill :: fn(
    dst_tex : ptr[mut ImTextureData],
    dst_x : i32,
    dst_y : i32,
    w : i32,
    h : i32,
    col : u32
) {
    if dst_tex.format == .Alpha8 {
        col_a :: cast[u8]((col >> IM_COL32_A_SHIFT) & 0xFF)
        for y in cast[i32](0)..<h {
            row :: texture_data_get_pixels_at(dst_tex, dst_x, dst_y + y)
            for x in cast[usize](0)..<cast[usize](w) {
                im_texture_write_u8(row, x, col_a)
            }
        }
    }
    else {
        for y in cast[i32](0)..<h {
            row :: texture_data_get_pixels_at(dst_tex, dst_x, dst_y + y)
            for x in cast[usize](0)..<cast[usize](w) {
                im_texture_write_col32(row, x * 4, col)
            }
        }
    }
}

// Copy block from one texture to another
im_font_atlas_texture_block_copy :: fn(
    src_tex : ptr[mut ImTextureData],
    src_x : i32,
    src_y : i32,
    dst_tex : ptr[mut ImTextureData],
    dst_x : i32,
    dst_y : i32,
    w : i32,
    h : i32
) {
    assert(src_tex.pixels.count != 0 && dst_tex.pixels.count != 0, "ImFontAtlasTextureBlockCopy: no pixels")
    assert(src_tex.format == dst_tex.format, "ImFontAtlasTextureBlockCopy: the formats differ")
    assert(src_x >= 0 && src_x + w <= src_tex.width, "ImFontAtlasTextureBlockCopy: past the source's width")
    assert(src_y >= 0 && src_y + h <= src_tex.height, "ImFontAtlasTextureBlockCopy: past the source's height")
    assert(dst_x >= 0 && dst_x + w <= dst_tex.width, "ImFontAtlasTextureBlockCopy: past the destination's width")
    assert(dst_y >= 0 && dst_y + h <= dst_tex.height, "ImFontAtlasTextureBlockCopy: past the destination's height")
    line_sz :: cast[usize](w * dst_tex.bytes_per_pixel)
    for y in cast[i32](0)..<h {
        dst_row :: texture_data_get_pixels_at(dst_tex, dst_x, dst_y + y)
        src_row :: texture_data_get_pixels_at(src_tex, src_x, src_y + y)
        assert(
            line_sz <= dst_row.count && line_sz <= src_row.count,
            "ImFontAtlasTextureBlockCopy: a row past the pixels"
        )
        for i in cast[usize](0)..<line_sz {
            dst_row[i] = src_row[i]
        }
    }
}

im_font_atlas_texture_block_queue_upload :: fn(
    atlas : ptr[mut ImFontAtlas],
    tex : ptr[mut ImTextureData],
    x : i32,
    y : i32,
    w : i32,
    h : i32
) {
    im_texture_data_queue_upload(tex, x, y, w, h)
    atlas.tex_is_built = false
}

// Queue texture block update for renderer backend
im_texture_data_queue_upload :: fn(tex : ptr[mut ImTextureData], x : i32, y : i32, w : i32, h : i32) {
    assert(tex.status != .WantDestroy && tex.status != .Destroyed, "ImTextureDataQueueUpload: the texture is destroyed")
    assert(
        x >= 0 && x <= 0xFFFF && y >= 0 && y <= 0xFFFF && w >= 0 && x + w <= 0x10000 && h >= 0 && y + h <= 0x10000,
        "ImTextureDataQueueUpload: a rectangle out of range"
    )

    req :: ImTextureRect.{x = cast[u16](x), y = cast[u16](y), w = cast[u16](w), h = cast[u16](h)}
    rx :: cast[i32](req.x)
    ry :: cast[i32](req.y)
    rw :: cast[i32](req.w)
    rh :: cast[i32](req.h)
    update :: tex.update_rect
    new_x1 :: max(if update.w == 0 { cast[i32](0) } else { cast[i32](update.x) + cast[i32](update.w) }, rx + rw)
    new_y1 :: max(if update.h == 0 { cast[i32](0) } else { cast[i32](update.y) + cast[i32](update.h) }, ry + rh)
    tex.update_rect.x = min(tex.update_rect.x, req.x)
    tex.update_rect.y = min(tex.update_rect.y, req.y)
    tex.update_rect.w = cast[u16](new_x1 - cast[i32](tex.update_rect.x))
    tex.update_rect.h = cast[u16](new_y1 - cast[i32](tex.update_rect.y))
    used :: tex.used_rect
    tex.used_rect.x = min(used.x, req.x)
    tex.used_rect.y = min(used.y, req.y)
    tex.used_rect.w = cast[u16](max(cast[i32](used.x) + cast[i32](used.w), rx + rw) - cast[i32](tex.used_rect.x))
    tex.used_rect.h = cast[u16](max(cast[i32](used.y) + cast[i32](used.h), ry + rh) - cast[i32](tex.used_rect.y))

    // No need to queue if status is == ImTextureStatus_WantCreate
    if tex.status == .OK || tex.status == .WantUpdates {
        tex.status = .WantUpdates
        runtime.array_add(&tex.updates, req)
    }
}

/**
 * AddFont: a font source added, to a new font, or with merge_mode to an existing one.
 *
 * @param font_atlas Kept where its fonts can point back at it (see make_font_atlas).
 * @param font_cfg_in Copied. Its font_data, glyph_ranges and glyph_exclude_ranges are kept, not copied: font_data is
 *     the atlas's when font_data_owned_by_atlas (given back with free_array), and has to outlive it otherwise.
 * @return The font, the atlas's until it's removed or the atlas freed; null when the data can't be read.
 */
font_atlas_add_font :: fn(
    font_atlas #escaping : ptr[mut ImFontAtlas],
    font_cfg_in : ptr[ImFontConfig]
) -> ptr[mut ImFont]? {
    // Sanity Checks
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")
    assert(
        font_cfg_in.font_data.count > 0 || font_cfg_in.font_loader is_some,
        "ImFontAtlas::AddFont: no font data and no font loader"
    )
    // IM_ASSERT(font_cfg_in->SizePixels > 0.0f && "Is ImFontConfig struct correctly initialized?");
    assert(font_cfg_in.rasterizer_density > 0.0, "Is ImFontConfig struct correctly initialized?")
    if font_cfg_in.glyph_offset.x != 0.0
        || font_cfg_in.glyph_offset.y != 0.0
        || font_cfg_in.glyph_min_advance_x != 0.0
        || font_cfg_in.glyph_max_advance_x != FLT_MAX {
        assert(
            font_cfg_in.size_pixels != 0.0,
            "Specifying glyph offset/advances requires a reference size to base it on."
        )
    }

    // Lazily create builder on the first call to AddFont
    if font_atlas.builder is_none {
        im_font_atlas_build_init(font_atlas)
    }

    // Create new font
    is_first_font :: font_atlas.fonts.count == 0
    font : ptr[mut ImFont] = compute[ptr[mut ImFont]] {
        if !font_cfg_in.merge_mode {
            made :: new(ImFont)
            // Upstream sets OwnerAtlas in ImFontAtlasFontSourceAddToFont(); here, so only AddFont() keeps the atlas
            made.owner_atlas = font_atlas
            made.font_id = cast[ImGuiID](font_atlas.font_next_unique_id)
            font_atlas.font_next_unique_id += 1
            made.flags = font_cfg_in.flags
            made.legacy_size = font_cfg_in.size_pixels
            made.current_rasterizer_density = font_cfg_in.rasterizer_density
            runtime.array_add(&font_atlas.fonts, made)
            give made
        }
        // When using MergeMode make sure that a font has already been added before.
        assert(font_atlas.fonts.count > 0, "Cannot use MergeMode for the first font!")
        merged :: font_cfg_in.dst_font or_else runtime.peek(font_atlas.fonts)
        /*
         * Need to discard bakes if the font was already used, because baked->FontLoaderDatas[] will change size.
         * (#9162)
         */
        im_font_atlas_font_discard_bakes(font_atlas, merged, 0)
        give merged
    }

    // Add to list
    runtime.array_add(&font_atlas.sources, font_cfg_in^)
    font_cfg :: &font_atlas.sources[font_atlas.sources.count - 1]
    if font_cfg.dst_font is_none {
        font_cfg.dst_font = font
    }
    runtime.array_add(&font.sources, font_cfg)
    im_font_atlas_build_update_pointers(font_atlas) // Pointers to Sources are otherwise dangling after we called Sources.push_back().

    /*
     * Sanity check
     * We don't round cfg.SizePixels yet as relative size of merged fonts are used afterwards.
     */
    if font_cfg.glyph_exclude_ranges.count != 0 {
        size := cast[usize](0)
        for r in font_cfg.glyph_exclude_ranges {
            if r == 0 {
                break
            }
            size += 1
        }
        assert((size & 1) == 0, "GlyphExcludeRanges[] size must be multiple of two!")
        assert(size <= 64, "GlyphExcludeRanges[] size must be small!")
        // Upstream's ImMemdup: the atlas keeps its own copy, zero-terminated, which DestroySourceData gives back
        copy, error :: runtime.new_array(u32, size + 1)
        assert(error == null && copy.count == size + 1, "ImFontAtlas::AddFont: out of memory")
        im_mem_copy(copy, font_cfg.glyph_exclude_ranges)
        copy[size] = 0
        font_cfg.glyph_exclude_ranges = copy
    }
    match font_cfg.font_loader {
        case Some(loader) => {
            assert(
                loader.font_src_get_glyph_index_from_codepoint is_some && loader.font_baked_load_glyph is_some,
                "ImFontAtlas::AddFont: a font loader without glyph functions"
            )
            // FIXME-NEWATLAS: Unsupported yet.
            assert(
                loader.loader_init is_none && loader.loader_shutdown is_none,
                "ImFontAtlas::AddFont: a per-source loader with init or shutdown"
            )
        }
        case None => {}
    }
    /*
     *                             | Target w/ Implicit RefSize | Target w/ Explicit RefSize |
     * Adding w/ Implicit RefSize: | OK (same scale)            | OK (same scale)            |
     * Adding w/ Explicit RefSize: | KO                         | OK (custom scale)          |
     */
    if font_cfg_in.merge_mode && font_cfg_in.size_pixels > 0 {
        assert(
            (font.flags & ImFontFlags_ImplicitRefSize) == 0,
            "Cannot use MergeMode with an explicit reference size when the destination font used an implicit reference size!"
        )
    }
    assert(font_cfg.font_loader_data == null, "ImFontAtlas::AddFont: the source already has loader data")

    if !im_font_atlas_font_source_init(font_atlas, font_cfg) {
        /*
         * Rollback (this is a fragile/rarely exercised code-path. TestSuite's "misc_atlas_add_invalid_font" aim to test
         * this)
         */
        im_font_atlas_font_destroy_source_data(font_atlas, font_cfg)
        merge_mode :: font_cfg.merge_mode
        runtime.pop(&font_atlas.sources)
        runtime.pop(&font.sources)
        if !merge_mode {
            free_font(font)
            free(font)
            runtime.pop(&font_atlas.fonts)
        }
        return null
    }
    im_font_atlas_font_source_add_to_font(font_atlas, font, font_cfg)

    if is_first_font {
        im_font_atlas_build_notify_set_font(font_atlas, null, font)
        im_font_atlas_get_builder(font_atlas).loaded_font_default_as_vector = -1
    }
    return font
}

/*
 * Default font TTF is compressed with stb_compress then base85 encoded (see misc/fonts/binary_to_compressed_c.cpp for
 * encoder)
 */
decode85_byte :: fn(c : u8) -> u32 {
    return if c >= '\\' { cast[u32](c) - 36 } else { cast[u32](c) - 35 }
}

/*
 * This duplicates some of the logic in UpdateFontsNewFrame() which is a bit chicken-and-eggy/tricky to extract due to
 * variety of codepaths and possible initialization ordering. Note how multi-viewports w/ io.ConfigDpiScaleFonts=true
 * will alter style.FontScaleDpi
 */
im_font_atlas_heuristic_should_use_default_vector_font :: fn(atlas : ptr[mut ImFontAtlas]) -> bool {
    ctx :: atlas.owner_context or_return true
    fb_scale := if ctx.io.display_framebuffer_scale.x != 0.0 {
        ctx.io.display_framebuffer_scale.x
    }
    else {
        cast[f32](1.0)
    }
    if ctx.io.display_framebuffer_scale.x == 1.0 && ctx.io.display_size.x <= 0.0 && ctx.io.config_mac_osx_behaviors {
        fb_scale = 2.0 // If called before backend had a chance to init DisplayFramebufferScale: default to expecting Retina on macOS/iOS.
    }
    scale :: ctx.style.font_scale_main * ctx.style.font_scale_dpi * fb_scale
    expected_font_size :: (if ctx.style.font_size_base > 0.0 { ctx.style.font_size_base } else { cast[f32](13.0) })
        * scale
    return expected_font_size >= 15.0
}

/*
 * Legacy function with heuristic to select Pixel or Vector font.
 * The selection is based on (style.FontSizeBase * style.FontScaleMain * style.FontScaleDpi *
 * io.DisplayFramebufferScale) reaching a small threshold at the time of adding the default font. Prefer calling
 * AddFontDefaultVector() or AddFontDefaultBitmap() based on your own logic.
 */
/** Selects between AddFontDefaultVector() and AddFontDefaultBitmap(). */
font_atlas_add_font_default :: fn(
    font_atlas #escaping : ptr[mut ImFontAtlas],
    font_cfg : ptr[ImFontConfig]? = null
) -> ptr[mut ImFont]? {
    use_vector_font :: im_font_atlas_heuristic_should_use_default_vector_font(font_atlas)
    font :: if use_vector_font {
        font_atlas_add_font_default_vector(font_atlas, font_cfg)
    }
    else {
        font_atlas_add_font_default_bitmap(font_atlas, font_cfg)
    }
    if font_atlas.fonts.count == 1 {
        im_font_atlas_get_builder(
            font_atlas
        ).loaded_font_default_as_vector = if use_vector_font { cast[i8](1) } else { cast[i8](0) }
    }
    return font
}

/** Upstream's 'font_cfg_template ? *font_cfg_template : ImFontConfig()'. */
im_font_config_copy_or_default :: fn(font_cfg_template : ptr[ImFontConfig]?) -> ImFontConfig {
    match font_cfg_template {
        case Some(template) => return template^
        case None => return ImFontConfig.{}
    }
}

/** Copy a name into ImFontConfig::Name, cut to fit with its terminating zero, as ImFormatString does. */
im_font_config_set_name :: fn(font_cfg : ptr[mut ImFontConfig], name : string) {
    bytes :: string_bytes(name)
    n := cast[usize](0)
    for c in bytes {
        if n + 1 >= font_cfg.name.count {
            break
        }
        font_cfg.name[n] = c
        n += 1
    }
    font_cfg.name[n] = 0
}

/*
 * Load embedded ProggyClean.ttf. Default size 13, disable oversampling.
 * If you want a similar font which may be better scaled, consider using AddFontDefaultVector().
 */
/** Embedded classic pixel-clean font. Recommended at Size 13px with no scaling. */
font_atlas_add_font_default_bitmap :: fn(
    font_atlas #escaping : ptr[mut ImFontAtlas],
    font_cfg_template : ptr[ImFontConfig]? = null
) -> ptr[mut ImFont]? {
    font_cfg := im_font_config_copy_or_default(font_cfg_template)
    if font_cfg_template is_none {
        font_cfg.pixel_snap_h = true // Prevents sub-integer scaling factors at lower-level layers.
    }
    if font_cfg.size_pixels <= 0.0 {
        font_cfg.size_pixels = 13.0 // This only serves (1) as a reference for GlyphOffset.y setting and (2) as a default for pre-1.92 backend.
        font_cfg.flags |= ImFontFlags_ImplicitRefSize
    }
    if font_cfg.name[0] == 0 {
        im_font_config_set_name(&font_cfg, "ProggyClean.ttf")
    }
    font_cfg.ellipsis_char = 0x0085
    font_cfg.glyph_offset.y += 1.0 * (font_cfg.size_pixels / 13.0) // Add +1 offset per 13 units

    // Upstream decompresses its embedded copy; this one is embedded uncompressed, and stays where it is
    font_cfg.font_data_owned_by_atlas = false
    return font_atlas_add_font_from_memory_ttf(
        font_atlas,
        PROGGY_CLEAN_TTF[0..<PROGGY_CLEAN_TTF.count],
        font_cfg.size_pixels,
        &font_cfg
    )
}

/*
 * Load a minimal version of ProggyForever, designed to match our good old ProggyClean, but nicely scalable.
 * (See build script in https://github.com/ocornut/proggyforever for details)
 */
/** Embedded scalable font. Recommended at any higher size. */
font_atlas_add_font_default_vector :: fn(
    font_atlas #escaping : ptr[mut ImFontAtlas],
    font_cfg_template : ptr[ImFontConfig]? = null
) -> ptr[mut ImFont]? {
    font_cfg := im_font_config_copy_or_default(font_cfg_template)
    if font_cfg_template is_none {
        font_cfg.pixel_snap_h = true // Precisely match ProggyClean, but prevents sub-integer scaling factors at lower-level layers.
    }
    if font_cfg.size_pixels <= 0.0 {
        font_cfg.size_pixels = 13.0
        font_cfg.flags |= ImFontFlags_ImplicitRefSize
    }
    if font_cfg.name[0] == 0 {
        im_font_config_set_name(&font_cfg, "ProggyForever.ttf")
    }
    font_cfg.extra_size_scale *= 1.015 // Match ProggyClean
    font_cfg.glyph_offset.y += 0.5 * (font_cfg.size_pixels / 16.0) // Closer match ProggyClean + avoid descenders going too high (with current code).

    // Upstream decompresses its embedded copy; this one is embedded uncompressed, and stays where it is
    font_cfg.font_data_owned_by_atlas = false
    return font_atlas_add_font_from_memory_ttf(
        font_atlas,
        PROGGY_FOREVER_MINIMAL_TTF[0..<PROGGY_FOREVER_MINIMAL_TTF.count],
        font_cfg.size_pixels,
        &font_cfg
    )
}

/**
 * AddFontFromFileTTF: a font read from a file, which the atlas then owns.
 *
 * @param filename The file's path, as std:os takes it.
 * @return The font, or null when the file can't be read or isn't a font.
 */
font_atlas_add_font_from_file_ttf :: fn(
    font_atlas #escaping : ptr[mut ImFontAtlas],
    filename : string,
    size_pixels : f32 = 0.0,
    font_cfg_template : ptr[ImFontConfig]? = null,
    glyph_ranges #escaping : u32[] = u32.[]
) -> ptr[mut ImFont]? {
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")
    // Upstream's ImFileLoadToMemory; std:os reads it whole
    data :: os.read_entire_file(filename) or_else compute[string] {
            no_load_error := false
            match font_cfg_template {
                case Some(cfg) => no_load_error = (cfg.flags & ImFontFlags_NoLoadError) != 0
                case None => {}
            }
            if !no_load_error {
                match font_atlas.owner_context {
                    case Some(ctx) => imgui_debug_log(ctx, "While loading '%'\n", filename)
                    case None => {}
                }
                _ = im_font_atlas_assert_user_error(font_atlas, false, "Could not load font file!")
            }
            return null
        }
    font_cfg := im_font_config_copy_or_default(font_cfg_template)
    if font_cfg.name[0] == 0 {
        // Store a short copy of filename into the font name for convenience
        bytes :: string_bytes(filename)
        start := bytes.count
        loop {
            start -= 1
        }
        while start > 0 && bytes[start - 1] != '/' && bytes[start - 1] != '\\'
        im_font_config_set_name(&font_cfg, filename[min(start, filename.count)..<filename.count])
    }
    return font_atlas_add_font_from_memory_ttf(font_atlas, string_bytes(data), size_pixels, &font_cfg, glyph_ranges)
}

/*
 * NB: Transfer ownership of 'font_data' to ImFontAtlas, unless font_cfg_template->FontDataOwnedByAtlas == false. Owned
 * TTF buffer will be deleted after Build().
 */
/**
 * Note: Transfer ownership of 'ttf_data' to ImFontAtlas! Will be deleted after destruction of the atlas. Set
 * font_cfg->FontDataOwnedByAtlas=false to keep ownership of your data and it won't be freed.
 *
 * @param font_data A TrueType or OpenType font. Owned, it's given back with free_array, so it has to come from the
 *     context's allocator (new_array, or a file std:os read); otherwise it has to outlive the atlas.
 * @param size_pixels The size it's referred to, in pixels; 0 keeps the template's.
 * @param glyph_ranges Pairs of first and last code points, zero-terminated, which have to outlive the atlas; empty
 *     for the template's.
 * @return The font, or null when the data isn't a font.
 */
font_atlas_add_font_from_memory_ttf :: fn(
    font_atlas #escaping : ptr[mut ImFontAtlas],
    font_data #escaping : u8[],
    size_pixels : f32 = 0.0,
    font_cfg_template : ptr[ImFontConfig]? = null,
    glyph_ranges #escaping : u32[] = u32.[]
) -> ptr[mut ImFont]? {
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")
    font_cfg := im_font_config_copy_or_default(font_cfg_template)
    assert(font_cfg.font_data.count == 0, "ImFontAtlas::AddFontFromMemoryTTF: the template already has font data")
    // Heuristic to prevent accidentally passing a wrong value to font_data_size.
    assert(font_data.count > 100, "Incorrect value for font_data_size!")
    font_cfg.font_data = font_data
    font_cfg.size_pixels = if size_pixels > 0.0 { size_pixels } else { font_cfg.size_pixels }
    if glyph_ranges.count != 0 {
        font_cfg.glyph_ranges = glyph_ranges
    }
    return font_atlas_add_font(font_atlas, &font_cfg)
}

/** 'compressed_font_data' still owned by caller. Compress with binary_to_compressed_c.cpp. */
font_atlas_add_font_from_memory_compressed_ttf :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    compressed_font_data : u8[],
    size_pixels : f32 = 0.0,
    font_cfg : ptr[ImFontConfig]? = null,
    glyph_ranges : u32[] = u32.[]
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontFromMemoryCompressedTTF isn't ported: there's no stb_decompress")
}

/**
 * 'compressed_font_data_base85' still owned by caller. Compress with binary_to_compressed_c.cpp with -base85 parameter.
 */
font_atlas_add_font_from_memory_compressed_base85_ttf :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    compressed_font_data_base85 : string,
    size_pixels : f32 = 0.0,
    font_cfg : ptr[ImFontConfig]? = null,
    glyph_ranges : u32[] = u32.[]
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontFromMemoryCompressedBase85TTF isn't ported: there's no stb_decompress")
}

/*
 * On font removal we need to remove references (otherwise we could queue removal?)
 * We allow old_font == new_font which forces updating all values (e.g. sizes)
 */
im_font_atlas_build_notify_set_font :: fn(
    atlas : ptr[mut ImFontAtlas],
    old_font : ptr[mut ImFont]?,
    new_font #escaping : ptr[mut ImFont]?
) {
    for shared_data in atlas.draw_list_shared_datas {
        if shared_data.font == old_font {
            shared_data.font = new_font
        }
        ctx :: shared_data.context_ or_continue
        /*
         * While this should work either way, we save ourselves the bother / debugging confusion of running ImGui code
         * so early when it is not needed. Also fixes erroneously rewriting style.FontSizeBase during init if adding
         * default fonts.
         */
        if old_font is_none && ctx.font is_none && ctx.font_size_base == 0.0 {
            continue
        }

        if ctx.io.font_default == old_font {
            ctx.io.font_default = new_font
        }
        if ctx.font == old_font {
            // Upstream binds ctx as the current context around it; here the context is passed
            set_current_font(ctx, new_font, ctx.font_size_base, ctx.font_size)
        }
        for &font_stack_data in ctx.font_stack {
            if font_stack_data.font == old_font {
                font_stack_data.font = new_font
            }
        }
    }
}

/** Remove a font, which is freed: nothing may use it after. */
font_atlas_remove_font :: fn(font_atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) {
    assert(!font_atlas.locked, "Cannot modify a locked ImFontAtlas!")

    im_font_atlas_font_destroy_output(font_atlas, font)
    for src in font.sources {
        im_font_atlas_font_destroy_source_data(font_atlas, src)
    }
    src_n := cast[usize](0)
    loop {
        if font_atlas.sources[src_n].dst_font == font {
            runtime.array_remove(&font_atlas.sources, src_n)
        }
        else {
            src_n += 1
        }
    }
    while src_n < font_atlas.sources.count

    removed :: runtime.array_find(font_atlas.fonts, font)
    assert(removed is_some, "ImFontAtlas::RemoveFont: the font isn't the atlas's")
    match removed {
        case Some(at) => runtime.array_remove(&font_atlas.fonts, at)
        case None => {}
    }

    im_font_atlas_build_update_pointers(font_atlas)

    font.owner_atlas = null
    runtime.array_free(&font.sources)

    // Notify external systems
    new_current_font : ptr[mut ImFont]? = if font_atlas.fonts.count == 0 { null } else { font_atlas.fonts[0] }
    im_font_atlas_build_notify_set_font(font_atlas, font, new_current_font)
    // Upstream deletes it before notifying, which compares the pointer only
    free_font(font)
    free(font)
}

/*
 * At it is common to do an AddCustomRect() followed by a GetCustomRect(), we provide an optional 'ImFontAtlasRect*
 * out_r = NULL' argument to retrieve the info straight away.
 */
/** Register a rectangle. Return -1 (ImFontAtlasRectId_Invalid) on error. */
font_atlas_add_custom_rect :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    width : i32,
    height : i32,
    out_r : ptr[mut ImFontAtlasRect]? = null
) -> ImFontAtlasRectId {
    assert(width > 0 && width <= 0xFFFF, "ImFontAtlas::AddCustomRect: a width out of range")
    assert(height > 0 && height <= 0xFFFF, "ImFontAtlas::AddCustomRect: a height out of range")

    if font_atlas.builder is_none {
        im_font_atlas_build_init(font_atlas)
    }

    r_id :: im_font_atlas_pack_add_rect(font_atlas, width, height)
    if r_id == ImFontAtlasRectId_Invalid {
        return ImFontAtlasRectId_Invalid
    }
    match out_r {
        case Some(r) => font_atlas_get_custom_rect(font_atlas, r_id, r)
        case None => {}
    }

    if font_atlas.renderer_has_textures {
        r :: im_font_atlas_pack_get_rect(font_atlas, r_id)
        im_font_atlas_texture_block_queue_upload(
            font_atlas,
            im_font_atlas_get_tex_data(font_atlas),
            cast[i32](r.x),
            cast[i32](r.y),
            cast[i32](r.w),
            cast[i32](r.h)
        )
    }
    return r_id
}

/** Unregister a rectangle. Existing pixels will stay in texture until resized / garbage collected. */
font_atlas_remove_custom_rect :: fn(font_atlas : ptr[mut ImFontAtlas], id : ImFontAtlasRectId) {
    if im_font_atlas_pack_get_rect_safe(font_atlas, id) is_none {
        return void
    }
    im_font_atlas_pack_discard_rect(font_atlas, id)
}

/**
 * Get rectangle coordinates for current texture. Valid immediately, never store this (read above)!
 *
 * @param out_r Where they go; null only asks whether the rectangle exists.
 * @return Whether id is a rectangle of the atlas's.
 */
font_atlas_get_custom_rect :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    id : ImFontAtlasRectId,
    out_r : ptr[mut ImFontAtlasRect]?
) -> bool {
    r :: im_font_atlas_pack_get_rect_safe(font_atlas, id) or_return false
    tex :: im_font_atlas_get_tex_data(font_atlas)
    // Font atlas needs to be built before we can calculate UV coordinates
    assert(tex.width > 0 && tex.height > 0, "ImFontAtlas::GetCustomRect: the atlas isn't built")
    out :: out_r or_return true
    out.x = r.x
    out.y = r.y
    out.w = r.w
    out.h = r.h
    out.uv0 = f32.[cast[f32](r.x), cast[f32](r.y)] * font_atlas.tex_uv_scale
    out.uv1 = f32.[cast[f32](r.x + r.w), cast[f32](r.y + r.h)] * font_atlas.tex_uv_scale
    return true
}

/**
 * ImFontAtlasGetMouseCursorTexData: where a mouse cursor's two layers are in the texture.
 *
 * @param out_offset The cursor's hot spot, from its top left, in pixels.
 * @param out_size Its size, in pixels.
 * @param out_uv_border Its black layer's top left and bottom right UVs.
 * @param out_uv_fill Its white layer's.
 * @return False, setting nothing, for no cursor or with ImFontAtlasFlags_NoMouseCursors.
 */
im_font_atlas_get_mouse_cursor_tex_data :: fn(
    atlas : ptr[mut ImFontAtlas],
    cursor_type : ImGuiMouseCursor,
    out_offset : ptr[mut ImVec2],
    out_size : ptr[mut ImVec2],
    out_uv_border : ptr[mut ImVec2[2]],
    out_uv_fill : ptr[mut ImVec2[2]]
) -> bool {
    // Upstream: ImGuiMouseCursor_None is -1; it's after the rest here
    if cursor_type == .None || cast[i32](cursor_type) >= ImGuiMouseCursor_COUNT {
        return false
    }
    if (atlas.flags & ImFontAtlasFlags_NoMouseCursors) != 0 {
        return false
    }

    r :: im_font_atlas_pack_get_rect(atlas, im_font_atlas_get_builder(atlas).pack_id_mouse_cursors)
    cursor :: cast[usize](cursor_type)
    pos := font_atlas_default_tex_cursor_data(cursor, 0) + f32.[cast[f32](r.x), cast[f32](r.y)]
    size :: font_atlas_default_tex_cursor_data(cursor, 1)
    out_size^ = size
    out_offset^ = font_atlas_default_tex_cursor_data(cursor, 2)
    out_uv_border[0] = pos * atlas.tex_uv_scale
    out_uv_border[1] = (pos + size) * atlas.tex_uv_scale
    pos.x += cast[f32](FONT_ATLAS_DEFAULT_TEX_DATA_W + 1)
    out_uv_fill[0] = pos * atlas.tex_uv_scale
    out_uv_fill[1] = (pos + size) * atlas.tex_uv_scale
    return true
}

// When atlas->RendererHasTextures = true, this is only called if no font were loaded.
im_font_atlas_build_main :: fn(atlas #escaping : ptr[mut ImFontAtlas]) {
    assert(!atlas.locked, "Cannot modify a locked ImFontAtlas!")
    match atlas.tex_data {
        case Some(tex) => {
            if tex.format != atlas.tex_desired_format {
                im_font_atlas_build_clear(atlas)
            }
        }
        case None => {}
    }

    if atlas.builder is_none {
        im_font_atlas_build_init(atlas)
    }

    // Default font is none are specified
    if atlas.sources.count == 0 {
        font_atlas_add_font_default(atlas)
    }

    // [LEGACY] For backends not supporting RendererHasTextures: preload all glyphs
    im_font_atlas_build_update_renderer_has_textures_from_context(atlas)
    if !atlas.renderer_has_textures {
        // ~ImGuiBackendFlags_RendererHasTextures
        im_font_atlas_build_legacy_preload_all_glyph_ranges(atlas)
    }
    atlas.tex_is_built = true
}

/**
 * ImFontAtlasBuildGetOversampleFactors: how many times finer than a pixel a glyph is rasterized, across and down.
 *
 * @param out_oversample_h Set to the factor across, at least 1.
 * @param out_oversample_v Set to the factor down, at least 1.
 */
im_font_atlas_build_get_oversample_factors :: fn(
    src : ptr[ImFontConfig],
    baked : ptr[ImFontBaked],
    out_oversample_h : ptr[mut i32],
    out_oversample_v : ptr[mut i32]
) {
    /*
     * (Only used by stb_truetype builder)
     * Automatically disable horizontal oversampling over size 36
     */
    raster_size :: baked.size * baked.rasterizer_density * src.rasterizer_density
    out_oversample_h^ = if src.oversample_h != 0 {
        cast[i32](src.oversample_h)
    }
    else if raster_size > 36.0 || src.pixel_snap_h {
        cast[i32](1)
    }
    else {
        cast[i32](2)
    }
    out_oversample_v^ = if src.oversample_v != 0 { cast[i32](src.oversample_v) } else { cast[i32](1) }
}

/*
 * Setup main font loader for the atlas
 * Every font source (ImFontConfig) will use this unless ImFontConfig::FontLoader specify a custom loader.
 */
im_font_atlas_build_setup_font_loader :: fn(atlas : ptr[mut ImFontAtlas], font_loader #escaping : ptr[ImFontLoader]?) {
    if atlas.font_loader == font_loader {
        return void
    }
    assert(!atlas.locked, "Cannot modify a locked ImFontAtlas!")

    for font in atlas.fonts {
        im_font_atlas_font_destroy_output(atlas, font)
    }
    if atlas.builder is_some {
        match atlas.font_loader {
            case Some(loader) => {
                match loader.loader_shutdown {
                    case Some(shutdown) => shutdown(atlas)
                    case None => {}
                }
            }
            case None => {}
        }
    }

    atlas.font_loader = font_loader
    match font_loader {
        case Some(loader) => atlas.font_loader_name = loader.name
        case None => atlas.font_loader_name = "NULL"
    }
    assert(atlas.font_loader_data == null, "ImFontAtlasBuildSetupFontLoader: the old loader left its data")

    if atlas.builder is_some {
        match atlas.font_loader {
            case Some(loader) => {
                match loader.loader_init {
                    case Some(init) => init(atlas)
                    case None => {}
                }
            }
            case None => {}
        }
    }
    for font in atlas.fonts {
        im_font_atlas_font_init_output(atlas, font)
    }
    for font in atlas.fonts {
        for src in font.sources {
            im_font_atlas_font_source_add_to_font(atlas, font, src)
        }
    }
}

/*
 * Preload all glyph ranges for legacy backends.
 * This may lead to multiple texture creation which might be a little slower than before.
 */
/** Legacy */
im_font_atlas_build_legacy_preload_all_glyph_ranges :: fn(atlas : ptr[mut ImFontAtlas]) {
    im_font_atlas_get_builder(atlas).preloaded_all_glyphs_ranges = true
    for font in atlas.fonts {
        baked :: font_get_font_baked(font, font.legacy_size) or_continue
        if font.fallback_char != 0 {
            font_baked_find_glyph(baked, font.fallback_char)
        }
        if font.ellipsis_char != 0 {
            font_baked_find_glyph(baked, font.ellipsis_char)
        }
        for src in font.sources {
            ranges :: if src.glyph_ranges.count != 0 {
                src.glyph_ranges
            }
            else {
                font_atlas_get_glyph_ranges_default(atlas)
            }
            n := cast[usize](0)
            loop {
                first, last, ok :: im_glyph_ranges_pair_at(ranges, n)
                if !ok {
                    break
                }
                c := first
                loop {
                    font_baked_find_glyph(baked, c)
                    c += 1
                }
                while c <= last && c <= IM_UNICODE_CODEPOINT_MAX
                n += 2
            }
        }
    }
}

// FIXME: May make ImFont::Sources a ImSpan<> and move ownership to ImFontAtlas
im_font_atlas_build_update_pointers :: fn(atlas : ptr[mut ImFontAtlas]) {
    for font in atlas.fonts {
        runtime.array_reset(&font.sources)
    }
    for &src in atlas.sources {
        dst_font :: src.dst_font or_continue
        runtime.array_add(&dst_font.sources, src)
    }
}

/**
 * Render a white-colored bitmap encoded in a string
 *
 * @param in_str w * h characters, rows top first; in_marker_char is white, the rest clear.
 */
im_font_atlas_build_render_bitmap_from_string :: fn(
    atlas : ptr[mut ImFontAtlas],
    x : i32,
    y : i32,
    w : i32,
    h : i32,
    in_str : u8[],
    in_marker_char : u8
) {
    tex :: im_font_atlas_get_tex_data(atlas)
    assert(x >= 0 && x + w <= tex.width, "ImFontAtlasBuildRenderBitmapFromString: past the texture's width")
    assert(y >= 0 && y + h <= tex.height, "ImFontAtlasBuildRenderBitmapFromString: past the texture's height")
    assert(in_str.count >= cast[usize](w * h), "ImFontAtlasBuildRenderBitmapFromString: too few characters")

    for off_y in cast[i32](0)..<h {
        out_p :: texture_data_get_pixels_at(tex, x, y + off_y)
        for off_x in cast[i32](0)..<w {
            at :: cast[usize](off_y * w + off_x)
            marked :: at < in_str.count && in_str[at] == in_marker_char
            switch tex.format {
                case .Alpha8:
                    im_texture_write_u8(out_p, cast[usize](off_x), if marked { cast[u8](0xFF) } else { cast[u8](0x00) })
                case .RGBA32:
                    im_texture_write_col32(
                        out_p,
                        cast[usize](off_x) * 4,
                        if marked { IM_COL32_WHITE } else { IM_COL32_BLACK_TRANS }
                    )
            }
        }
    }
}

im_font_atlas_build_update_tex_data_basic :: fn(atlas : ptr[mut ImFontAtlas]) {
    /*
     * Pack and store identifier so we can refresh UV coordinates on texture resize.
     * FIXME-NEWATLAS: User/custom rects where user code wants to store UV coordinates will need to do the same thing.
     */
    builder :: im_font_atlas_get_builder(atlas)
    pack_size :: if (atlas.flags & ImFontAtlasFlags_NoMouseCursors) != 0 {
        ImVec2i.{x = 2, y = 2}
    }
    else {
        ImVec2i.{x = FONT_ATLAS_DEFAULT_TEX_DATA_W * 2 + 1, y = FONT_ATLAS_DEFAULT_TEX_DATA_H}
    }

    r := ImFontAtlasRect.{}
    add_and_draw :: !font_atlas_get_custom_rect(atlas, builder.pack_id_mouse_cursors, &r)
    if add_and_draw {
        builder.pack_id_mouse_cursors = font_atlas_add_custom_rect(atlas, pack_size.x, pack_size.y, &r)
        assert(
            builder.pack_id_mouse_cursors != ImFontAtlasRectId_Invalid,
            "ImFontAtlasBuildUpdateTexDataBasic: no room"
        )

        // Draw to texture
        if (atlas.flags & ImFontAtlasFlags_NoMouseCursors) != 0 {
            // 2x2 white pixels
            im_font_atlas_build_render_bitmap_from_string(
                atlas,
                cast[i32](r.x),
                cast[i32](r.y),
                2,
                2,
                string_bytes("XXXX"),
                'X'
            )
        }
        else {
            // 2x2 white pixels + mouse cursors
            x_for_white :: cast[i32](r.x)
            x_for_black :: cast[i32](r.x) + FONT_ATLAS_DEFAULT_TEX_DATA_W + 1
            pixels :: FONT_ATLAS_DEFAULT_TEX_DATA_PIXELS[0..<FONT_ATLAS_DEFAULT_TEX_DATA_PIXELS.count]
            im_font_atlas_build_render_bitmap_from_string(
                atlas,
                x_for_white,
                cast[i32](r.y),
                FONT_ATLAS_DEFAULT_TEX_DATA_W,
                FONT_ATLAS_DEFAULT_TEX_DATA_H,
                pixels,
                '.'
            )
            im_font_atlas_build_render_bitmap_from_string(
                atlas,
                x_for_black,
                cast[i32](r.y),
                FONT_ATLAS_DEFAULT_TEX_DATA_W,
                FONT_ATLAS_DEFAULT_TEX_DATA_H,
                pixels,
                'X'
            )
        }
    }

    // Refresh UV coordinates
    atlas.tex_uv_white_pixel = f32.[
        (cast[f32](r.x) + 0.5) * atlas.tex_uv_scale.x,
        (cast[f32](r.y) + 0.5) * atlas.tex_uv_scale.y
    ]
}

/** Max number of points in corner profiles */
IM_DRAWLIST_CORNER_POINTS_MAX :: IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4 + 3

/**
 * InitCornerGeometry: a rounded corner's outline, as the tessellated one is drawn, as half spaces.
 *
 * @param line_normals Each line's outward normal.
 * @param line_distances Each line's distance term, so a point's signed distance is dot(normal, p) + distance.
 * @return How many lines were written, at most IM_DRAWLIST_CORNER_POINTS_MAX - 1.
 */
init_corner_geometry :: fn(
    cx : f32,
    cy : f32,
    rounding : f32,
    circle_segment_max_error : f32,
    line_normals : ptr[mut ImVec2[IM_DRAWLIST_CORNER_POINTS_MAX]],
    line_distances : ptr[mut f32[IM_DRAWLIST_CORNER_POINTS_MAX]]
) -> i32 {
    /*
     * This tries to quite faithfully replicate how we render the corners using tessellation.
     * Older code sampled a circle SDF directly, but it had clearly visible discrepancy between the baked corners
     * and tessellated corners due to circle_segment_max_error.
     */

    auto_seg_count :: im_drawlist_circle_auto_segment_calc(rounding, circle_segment_max_error)
    arc_step := cast[i32](0)
    arc_step_count := cast[i32](0)
    calc_corner_arc_step_and_count(auto_seg_count, &arc_step, &arc_step_count)
    arc_point_count :: arc_step_count + 1

    /*
     * Build arc of points, with straight segments at each end.
     *      . [n-2]..[n-1]
     *    .`
     *   .
     *  [1]     x (cx,cy)
     *   :
     *  [0]
     */
    points : ImVec2[IM_DRAWLIST_CORNER_POINTS_MAX]
    num_points := cast[usize](0)

    points[num_points] = f32.[cx - rounding, cy + 1.0]
    num_points += 1

    da :: (cast[f32](arc_step) / cast[f32](IM_DRAWLIST_ARCFAST_TABLE_SIZE)) * IM_PI * 2.0
    a := IM_PI
    for i in 0..<arc_point_count {
        dx :: math.cos(a)
        dy :: math.sin(a)
        assert(num_points < points.count, "InitCornerGeometry: too many points")
        points[num_points] = f32.[cx + dx * rounding, cy + dy * rounding]
        num_points += 1
        a += da
    }

    assert(num_points < points.count, "InitCornerGeometry: too many points")
    points[num_points] = f32.[cx + 1.0, cy - rounding]
    num_points += 1

    // Turn segments to half spaces.
    for i in cast[usize](0)..<(num_points - 1) {
        diff :: points[i + 1] - points[i]
        d2 :: diff.x * diff.x + diff.y * diff.y
        inv_d :: im_rsqrt_precise(d2)
        line_normals[i].x = diff.y * inv_d // Normal points outwards
        line_normals[i].y = -diff.x * inv_d
        line_distances[i] = -im_dot(points[i], line_normals[i])
    }

    return cast[i32](num_points - 1)
}

// Returns distance to convex shape limited by lines.
sample_convex :: fn(
    x : f32,
    y : f32,
    line_normals : ptr[ImVec2[IM_DRAWLIST_CORNER_POINTS_MAX]],
    line_distances : ptr[f32[IM_DRAWLIST_CORNER_POINTS_MAX]],
    num_lines : i32
) -> f32 {
    result := -FLT_MAX
    for i in cast[usize](0)..<min(cast[usize](num_lines), IM_DRAWLIST_CORNER_POINTS_MAX) {
        d :: line_normals[i].x * x + line_normals[i].y * y + line_distances[i]
        if d > result {
            result = d
        }
    }
    return result
}

sample_corner_fill_or_stroke :: fn(
    x : f32,
    y : f32,
    thickness : f32,
    line_normals : ptr[ImVec2[IM_DRAWLIST_CORNER_POINTS_MAX]],
    line_distances : ptr[f32[IM_DRAWLIST_CORNER_POINTS_MAX]],
    num_lines : i32
) -> u8 {
    d :: sample_convex(x, y, line_normals, line_distances, num_lines)
    aa_width :: cast[f32](1.0)
    if thickness == 0.0 {
        // Fill
        return cast[u8](clamp(1.0 - (d + aa_width * 0.5) / aa_width, 0.0, 1.0) * 255.0)
    }
    // Stroke
    outer :: 1.0 - (d + aa_width * 0.5) / aa_width
    inner :: (d + thickness + aa_width * 0.5) / aa_width
    return cast[u8](clamp(min(inner, outer), 0.0, 1.0) * 255.0)
}

im_font_atlas_build_update_tex_data_corners :: fn(atlas : ptr[mut ImFontAtlas]) {
    if (atlas.flags & ImFontAtlasFlags_NoBakedRoundCorners) != 0 {
        return void
    }

    // Pack and store identifier so we can refresh UV coordinates on texture resize.
    builder :: im_font_atlas_get_builder(atlas)

    /*
     * FIXME-TEXCORNERS: Ideally we should pick up the max error from the styles, but it does not seem be to set by the
     * time we build the data the first time.
     */
    circle_segment_max_error :: cast[f32](0.30) // Default matching ImGuiStyle::CircleTessellationMaxError.

    // Calculate size and pack
    r := ImFontAtlasRect.{}
    add_and_draw :: !font_atlas_get_custom_rect(atlas, builder.pack_id_corners_tex_data, &r)
    if add_and_draw {
        // (thickness 0 for filled, thickness >0 for strokes)
        pack_size := ImVec2i.{x = 0, y = 0}
        for thickness in cast[i32](0)..<IM_DRAWLIST_TEX_CORNERS_THICKNESS_MAX {
            is_filled :: thickness == 0
            row_width := cast[i32](0)
            row_height := cast[i32](0)
            for n in cast[i32](0)..<IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX {
                rounding :: n + 1
                size :: if is_filled { rounding + 1 } else { max(rounding, thickness) }
                row_width += size + 2
                row_height = max(row_height, size + 2)
            }
            pack_size.x = max(pack_size.x, row_width)
            pack_size.y += row_height
        }
        builder.pack_id_corners_tex_data = font_atlas_add_custom_rect(atlas, pack_size.x, pack_size.y, &r)
        assert(
            builder.pack_id_corners_tex_data != ImFontAtlasRectId_Invalid,
            "ImFontAtlasBuildUpdateTexDataCorners: no room"
        )
    }

    /*
     * Upstream reads atlas->TexData before AddCustomRect(), which can grow the texture: it would then draw into the old
     * one, which is about to go. This reads it after, and draws into the texture the rectangle is in.
     */
    // Render
    tex :: im_font_atlas_get_tex_data(atlas)
    y := cast[i32](r.y)
    line_normals : ImVec2[IM_DRAWLIST_CORNER_POINTS_MAX]
    line_distances : f32[IM_DRAWLIST_CORNER_POINTS_MAX]
    for thickness in cast[i32](0)..<IM_DRAWLIST_TEX_CORNERS_THICKNESS_MAX {
        is_filled :: thickness == 0
        x := cast[i32](r.x)
        row_height := cast[i32](0)
        for n in cast[i32](0)..<IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX {
            /*
             * Filled: Always add 1px to the fill side of the rounded corner to prevent the corner AA to bleed into the
             * rectangle edges.
             */
            rounding :: n + 1
            size :: if is_filled { rounding + 1 } else { max(rounding, thickness) }
            w :: size + 2
            h :: size + 2

            // Corner circle
            cx :: 1.0 + cast[f32](n + 1)
            cy :: 1.0 + cast[f32](n + 1)
            // Make sure we're inside the texture bounds
            assert(
                (x + w) <= cast[i32](r.x) + cast[i32](r.w) && (y + h) <= cast[i32](r.y) + cast[i32](r.h),
                "ImFontAtlasBuildUpdateTexDataCorners: past its rectangle"
            )
            num_lines :: init_corner_geometry(
                cx,
                cy,
                cast[f32](rounding),
                circle_segment_max_error,
                &line_normals,
                &line_distances
            )

            // Write each slice
            if add_and_draw {
                for ly in cast[i32](0)..<h {
                    write_ptr :: texture_data_get_pixels_at(tex, x, y + ly)
                    for lx in cast[i32](0)..<w {
                        coverage :: sample_corner_fill_or_stroke(
                            cast[f32](lx) + 0.5,
                            cast[f32](ly) + 0.5,
                            cast[f32](thickness),
                            &line_normals,
                            &line_distances,
                            num_lines
                        )
                        switch tex.format {
                            case .Alpha8: im_texture_write_u8(write_ptr, cast[usize](lx), coverage)
                            case .RGBA32:
                                im_texture_write_col32(
                                    write_ptr,
                                    cast[usize](lx) * 4,
                                    im_col32(255, 255, 255, cast[u32](coverage))
                                )
                        }
                    }
                }
            }

            // Refresh UV coordinates
            uv0 :: f32.[cast[f32](x + 1), cast[f32](y + 1)] * atlas.tex_uv_scale
            uv1 :: f32.[cast[f32](x + 1 + size), cast[f32](y + 1 + size)] * atlas.tex_uv_scale
            builder.tex_uv_corners[cast[usize](n
                + thickness * IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX)] = f32.[uv0.x, uv0.y, uv1.x, uv1.y]

            x += w
            row_height = max(row_height, h)
        }
        y += row_height
    }
}

im_font_atlas_build_update_tex_data_lines :: fn(atlas : ptr[mut ImFontAtlas]) {
    if (atlas.flags & ImFontAtlasFlags_NoBakedLines) != 0 {
        return void
    }

    // Pack and store identifier so we can refresh UV coordinates on texture resize.
    builder :: im_font_atlas_get_builder(atlas)

    r := ImFontAtlasRect.{}
    add_and_draw :: !font_atlas_get_custom_rect(atlas, builder.pack_id_lines_tex_data, &r)
    if add_and_draw {
        /*
         * Register texture region for thick lines
         * The +2 here is to give space for the end caps, whilst height +1 is to accommodate the fact we have a
         * zero-width row
         */
        pack_size :: ImVec2i.{
            x = IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 2,
            y = IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT,
        }
        builder.pack_id_lines_tex_data = font_atlas_add_custom_rect(atlas, pack_size.x, pack_size.y, &r)
        assert(
            builder.pack_id_lines_tex_data != ImFontAtlasRectId_Invalid,
            "ImFontAtlasBuildUpdateTexDataLines: no room"
        )
    }
    // Upstream reads atlas->TexData before AddCustomRect(), as the corners' does: the same change
    tex :: im_font_atlas_get_tex_data(atlas)
    rx :: cast[i32](r.x)
    ry :: cast[i32](r.y)
    rw :: cast[i32](r.w)

    /*
     * FIXME: Lines 0 to IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH(4) are currently never used and could be ditched, saving
     * DETAILED_WIDTH*WIDTH_MAX
     */
    for n in cast[i32](0)..<(IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1) {
        /*
         * +1 because of the zero-width row
         * Each line consists of at least two empty pixels at the ends, with a line of solid pixels in the middle
         */
        y :: n
        line_width :: n
        pad_left :: (rw - line_width) / 2
        pad_right :: rw - (pad_left + line_width)
        // Make sure we're inside the texture bounds before we start writing pixels
        assert(
            pad_left + line_width + pad_right == rw && y < cast[i32](r.h),
            "ImFontAtlasBuildUpdateTexDataLines: past its rectangle"
        )

        // Write each slice
        if add_and_draw {
            write_ptr :: texture_data_get_pixels_at(tex, rx, ry + y)
            for i in cast[i32](0)..<rw {
                solid :: i >= pad_left && i < pad_left + line_width
                switch tex.format {
                    case .Alpha8:
                        im_texture_write_u8(
                            write_ptr,
                            cast[usize](i),
                            if solid { cast[u8](0xFF) } else { cast[u8](0x00) }
                        )
                    case .RGBA32:
                        im_texture_write_col32(
                            write_ptr,
                            cast[usize](i) * 4,
                            if solid { IM_COL32_WHITE } else { im_col32(255, 255, 255, 0) }
                        )
                }
            }
        }

        // Refresh UV coordinates
        uv0 :: f32.[cast[f32](rx + pad_left) - 0.5, cast[f32](ry + y)] * atlas.tex_uv_scale
        uv1 :: f32.[cast[f32](rx + pad_left + line_width) + 0.5, cast[f32](ry + y + 1)] * atlas.tex_uv_scale
        half_v :: (uv0.y + uv1.y) * 0.5 // Calculate a constant V in the middle of the row to avoid sampling artifacts
        /*
         * Store inverse of the line-width (thickness) to the w component so that we can avoid division when selecting
         * texture.
         */
        inv_line_width :: if line_width > 0 { 1.0 / cast[f32](line_width) } else { cast[f32](0.0) }
        builder.tex_uv_lines[cast[usize](n)] = f32.[uv0.x, uv1.x, half_v, inv_line_width]
    }

    // Calculate super sampled line textures for smaller line widths to make transition between sizes smoother.

    // Calculate ramp used for all the textures.
    ramp : u8[IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT]
    for n in cast[usize](0)..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT {
        ramp[n] = cast[u8]((cast[f32](n) / IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT) * 255.0)
    }

    for n in cast[i32](0)..<IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT {
        y :: IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + n
        /*
         * For integer thickness lines the one pixel line texture looks like this:
         * [  0  |  1  |  0  ]
         *    :...........:
         * Since the texture samples are at the center of the texel, we only use the range above.
         * The result after bilinear filtering is a triangle across the used uv range.
         *
         * To super 2x sample that signal, we end up with the following texture:
         * [  0  |  .5 |  1  |  .5 |  0  ]
         *    :.......................:
         * One might think that there should be 2 opaque pixels in the middle section, but no since we're super
         * sampling the triangle signal.
         */
        line_width :: 1 + n
        // Make sure we're inside the texture bounds before we start writing pixels
        assert(
            IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT + line_width + IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT <= rw
                && y < cast[i32](r.h),
            "ImFontAtlasBuildUpdateTexDataLines: past its rectangle"
        )

        // Write each slice
        if add_and_draw {
            write_ptr :: texture_data_get_pixels_at(tex, rx, ry + y)
            for idx in cast[i32](0)..<rw {
                alpha :: compute[u8] {
                    if idx < IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT {
                        give ramp[cast[usize](idx)]
                    }
                    if idx < IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT + line_width {
                        give 0xFF
                    }
                    if idx < IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT * 2 + line_width {
                        give ramp[min(
                            cast[usize](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT * 2 + line_width - 1 - idx),
                            ramp.count - 1
                        )]
                    }
                    give 0x00
                }
                switch tex.format {
                    case .Alpha8: im_texture_write_u8(write_ptr, cast[usize](idx), alpha)
                    case .RGBA32:
                        im_texture_write_col32(
                            write_ptr,
                            cast[usize](idx) * 4,
                            im_col32(255, 255, 255, cast[u32](alpha))
                        )
                }
            }
        }

        // Refresh UV coordinates
        uv0 :: f32.[cast[f32](rx) + 0.5, cast[f32](ry + y)] * atlas.tex_uv_scale
        uv1 :: f32.[cast[f32](rx + IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT * 2 + line_width) - 0.5, cast[f32](ry + y + 1)]
            * atlas.tex_uv_scale
        half_v :: (uv0.y + uv1.y) * 0.5 // Calculate a constant V in the middle of the row to avoid sampling artifacts
        /*
         * Store inverse of the line-width (thickness) to the w component so that we can avoid division when selecting
         * texture.
         */
        inv_line_width :: 1.0 / (1.0 + cast[f32](n) / cast[f32](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT))
        builder.tex_uv_lines[cast[usize](IM_DRAWLIST_TEX_LINES_WIDTH_MAX
            + 1
            + n)] = f32.[uv0.x, uv1.x, half_v, inv_line_width]
    }
}

/*
 * Was tempted to lazily init FontSrc but wouldn't save much + makes it more complicated to detect invalid data at
 * AddFont()
 */
/** Using FontDestroyOutput/FontInitOutput sequence useful notably if font loader params have changed */
im_font_atlas_font_init_output :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) -> bool {
    ret := true
    for src in font.sources {
        if !im_font_atlas_font_source_init(atlas, src) {
            ret = false
        }
    }
    assert(ret, "ImFontAtlasFontInitOutput: a source failed") // Unclear how to react to this meaningfully. Assume that result will be same as initial AddFont() call.
    return ret
}

// Keep source/input FontData
im_font_atlas_font_destroy_output :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) {
    font_clear_output_data(font)
    for src in font.sources {
        loader :: src.font_loader or_else atlas.font_loader or_continue
        match loader.font_src_destroy {
            case Some(destroy) => destroy(atlas, src)
            case None => {}
        }
    }
}

im_font_atlas_font_rebuild_output :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) {
    im_font_atlas_font_destroy_output(atlas, font)
    im_font_atlas_font_init_output(atlas, font)
}

im_font_atlas_font_source_init :: fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) -> bool {
    loader :: im_font_atlas_get_source_loader(atlas, src)
    match loader.font_src_init {
        case Some(init) => {
            if !init(atlas, src) {
                return false
            }
        }
        case None => {}
    }
    return true
}

im_font_atlas_font_source_add_to_font :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    src : ptr[mut ImFontConfig]
) {
    if !src.merge_mode {
        font_clear_output_data(font)
        /*
         * font->FontSize = src->SizePixels;
         * Upstream: font->OwnerAtlas = atlas; AddFont() set it, to this atlas, so it needn't be kept here
         */
        assert(font.owner_atlas == atlas, "ImFontAtlasFontSourceAddToFont: the font is another atlas's")
        assert(
            font.sources.count > 0 && font.sources[0] == src,
            "ImFontAtlasFontSourceAddToFont: the font's first source isn't src"
        )
    }
    atlas.tex_is_built = false // For legacy backends
    im_font_atlas_build_setup_font_special_glyphs(atlas, font, src)
}

im_font_atlas_font_destroy_source_data :: fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) {
    /*
     * IF YOU GET A CRASH IN THE IM_FREE() CALL HERE AND USED AddFontFromMemoryTTF():
     * - DUE TO LEGACY REASONS AddFontFromMemoryTTF() TRANSFERS MEMORY OWNERSHIP BY DEFAULT.
     * - IT WILL THEREFORE CRASH WHEN PASSED DATA WHICH MAY NOT BE FREED BY IMGUI.
     * - USE `ImFontConfig font_cfg; font_cfg.FontDataOwnedByAtlas = false; io.Fonts->AddFontFromMemoryTTF(.....,
     *   &cfg);` to disable passing ownership. WE WILL ADDRESS THIS IN A FUTURE REWORK OF THE API.
     */
    if src.font_data_owned_by_atlas && src.font_data.count != 0 {
        runtime.free_array(src.font_data)
    }
    src.font_data = src.font_data[0..<0]
    if src.glyph_exclude_ranges.count != 0 {
        runtime.free_array(src.glyph_exclude_ranges)
    }
    src.glyph_exclude_ranges = src.glyph_exclude_ranges[0..<0]
}

/*
 * Create a compact, baked "..." if it doesn't exist, by using the ".".
 * This may seem overly complicated right now but the point is to exercise and improve a technique which should be
 * increasingly used. FIXME-NEWATLAS: This borrows too much from FontLoader's FontLoadGlyph() handlers and suggest that
 * we should add further helpers.
 */
im_font_atlas_build_setup_font_baked_ellipsis :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked]
) -> ptr[mut ImFontGlyph]? {
    font :: font_baked_owner_font(baked)
    assert(font.ellipsis_char != 0, "ImFontAtlasBuildSetupFontBakedEllipsis: no ellipsis character")

    dot_glyph_p := font_baked_find_glyph_no_fallback(baked, cast[u32]('.'))
    if dot_glyph_p is_none {
        dot_glyph_p = font_baked_find_glyph_no_fallback(baked, 0xFF0E)
    }
    // Upstream keeps the pointer; a copy outlives the glyph array growing below
    dot_glyph :: (dot_glyph_p or_return null)^
    dot_r_id :: dot_glyph.pack_id // Deep copy to avoid invalidation of glyphs and rect pointers
    dot_r := im_font_atlas_pack_get_rect(atlas, dot_r_id)
    dot_spacing :: cast[i32](1)
    dot_step :: (dot_glyph.x1 - dot_glyph.x0) + cast[f32](dot_spacing)

    pack_id :: im_font_atlas_pack_add_rect(atlas, cast[i32](dot_r.w) * 3 + dot_spacing * 2, cast[i32](dot_r.h))
    r :: im_font_atlas_pack_get_rect(atlas, pack_id)

    glyph_in := ImFontGlyph.{}
    glyph_in.codepoint = font.ellipsis_char
    // FIXME: Slightly odd for normally mono-space fonts but since this is used for trailing contents.
    glyph_in.advance_x = max(dot_glyph.advance_x, dot_glyph.x0 + dot_step * 3.0 - cast[f32](dot_spacing))
    glyph_in.x0 = dot_glyph.x0
    glyph_in.y0 = dot_glyph.y0
    glyph_in.x1 = dot_glyph.x0 + dot_step * 3 - cast[f32](dot_spacing)
    glyph_in.y1 = dot_glyph.y1
    glyph_in.visible = 1
    glyph_in.pack_id = pack_id
    glyph :: im_font_atlas_baked_add_font_glyph(atlas, baked, null, &glyph_in)

    /*
     * Copy to texture, post-process and queue update for backend
     * FIXME-NEWATLAS-V2: Dot glyph is already post-processed as this point, so this would damage it.
     */
    dot_r = im_font_atlas_pack_get_rect(atlas, dot_r_id)
    tex :: im_font_atlas_get_tex_data(atlas)
    for n in cast[i32](0)..<3 {
        im_font_atlas_texture_block_copy(
            tex,
            cast[i32](dot_r.x),
            cast[i32](dot_r.y),
            tex,
            cast[i32](r.x) + (cast[i32](dot_r.w) + dot_spacing) * n,
            cast[i32](r.y),
            cast[i32](dot_r.w),
            cast[i32](dot_r.h)
        )
    }
    im_font_atlas_texture_block_queue_upload(atlas, tex, cast[i32](r.x), cast[i32](r.y), cast[i32](r.w), cast[i32](r.h))

    return glyph
}

/*
 * Load fallback in order to obtain its index
 * (this is called from in hot-path so we avoid extraneous parameters to minimize impact on code size)
 */
im_font_atlas_build_setup_font_baked_fallback :: fn(baked : ptr[mut ImFontBaked]) {
    assert(baked.fallback_glyph_index == -1, "ImFontAtlasBuildSetupFontBakedFallback: already set up")
    assert(baked.fallback_advance_x == 0.0, "ImFontAtlasBuildSetupFontBakedFallback: already set up")
    font :: font_baked_owner_font(baked)
    fallback_glyph : ptr[mut ImFontGlyph]? = null
    if font.fallback_char != 0 {
        fallback_glyph = font_baked_find_glyph_no_fallback(baked, font.fallback_char)
    }
    glyph :: fallback_glyph or_else compute[ptr[mut ImFontGlyph]] {
            space_glyph :: font_baked_find_glyph_no_fallback(baked, cast[u32](' '))
            made := ImFontGlyph.{}
            made.codepoint = 0
            match space_glyph {
                case Some(space) => made.advance_x = space.advance_x
                case None => made.advance_x = im_round(baked.size * 0.40)
            }
            atlas :: font.owner_atlas or_else compute[ptr[mut ImFontAtlas]] {
                    assert(false, "ImFontAtlasBuildSetupFontBakedFallback: the font has no atlas")
                    intrinsics.trap()
                }
            give im_font_atlas_baked_add_font_glyph(atlas, baked, null, &made)
        }
    // Storing index avoid need to update pointer on growth and simplify inner loop code
    baked.fallback_glyph_index = font_baked_glyph_index(baked, glyph)
    baked.fallback_advance_x = glyph.advance_x
}

im_font_atlas_build_setup_font_baked_blanks :: fn(atlas : ptr[mut ImFontAtlas], baked : ptr[mut ImFontBaked]) {
    /*
     * Mark space as always hidden (not strictly correct/necessary. but some e.g. icons fonts don't have a space. it
     * tends to look neater in previews)
     */
    space_glyph :: font_baked_find_glyph_no_fallback(baked, cast[u32](' '))
    match space_glyph {
        case Some(space) => space.visible = 0
        case None => {}
    }

    /*
     * Setup Tab character.
     * FIXME: Needs proper TAB handling but it needs to be contextualized (or we could arbitrary say that each string
     * starts at "column 0" ?)
     */
    if font_baked_find_glyph_no_fallback(baked, cast[u32]('\t')) is_none {
        match font_baked_find_glyph_no_fallback(baked, cast[u32](' ')) {
            case Some(space) => {
                tab_glyph := ImFontGlyph.{}
                tab_glyph.codepoint = cast[u32]('\t')
                tab_glyph.advance_x = space.advance_x * IM_TABSIZE
                im_font_atlas_baked_add_font_glyph(atlas, baked, null, &tab_glyph)
            }
            case None => {}
        }
    }
}

/*
 * Load/identify special glyphs
 * (note that this is called again for fonts with MergeMode)
 */
im_font_atlas_build_setup_font_special_glyphs :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    src : ptr[mut ImFontConfig]
) {
    assert(
        runtime.array_find(font.sources, src) is_some,
        "ImFontAtlasBuildSetupFontSpecialGlyphs: src isn't one of the font's"
    )

    // Find Fallback character. Actual glyph loaded in font_get_font_baked().
    fallback_chars :: u32.[font.fallback_char, IM_UNICODE_CODEPOINT_INVALID, cast[u32]('?'), cast[u32](' ')]
    if font.fallback_char == 0 {
        for candidate_char in fallback_chars {
            if candidate_char != 0 && font_is_glyph_in_font(font, candidate_char) {
                font.fallback_char = candidate_char
                break
            }
        }
    }

    /*
     * Setup Ellipsis character. It is required for rendering elided text. We prefer using U+2026 (horizontal ellipsis).
     * However some old fonts may contain ellipsis at U+0085. Here we auto-detect most suitable ellipsis character.
     * FIXME: Note that 0x2026 is rarely included in our font ranges. Because of this we are more likely to use three
     * individual dots.
     */
    ellipsis_chars :: u32.[src.ellipsis_char, 0x2026, 0x0085]
    if font.ellipsis_char == 0 {
        for candidate_char in ellipsis_chars {
            if candidate_char != 0 && font_is_glyph_in_font(font, candidate_char) {
                font.ellipsis_char = candidate_char
                break
            }
        }
    }
    if font.ellipsis_char == 0 {
        font.ellipsis_char = 0x0085
        font.ellipsis_auto_bake = true
    }
}

im_font_atlas_baked_discard_font_glyph :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    baked : ptr[mut ImFontBaked],
    glyph : ptr[mut ImFontGlyph]
) {
    if glyph.pack_id != ImFontAtlasRectId_Invalid {
        im_font_atlas_pack_discard_rect(atlas, glyph.pack_id)
        glyph.pack_id = ImFontAtlasRectId_Invalid
    }
    c :: glyph.codepoint
    assert(font.fallback_char != c && font.ellipsis_char != c, "ImFontAtlasBakedDiscardFontGlyph: a special glyph") // Unsupported for simplicity
    font_baked_glyph_index(baked, glyph) // Asserts glyph is in baked.glyphs, as upstream does
    at :: cast[usize](c)
    assert(
        at < baked.index_lookup.count && at < baked.index_advance_x.count,
        "ImFontAtlasBakedDiscardFontGlyph: a glyph not in the index"
    )
    baked.index_lookup[at] = IM_FONTGLYPH_INDEX_UNUSED
    baked.index_advance_x[at] = baked.fallback_advance_x
}

/** The sum of the sources' loaders' FontBakedSrcLoaderDataSize: the bytes a baked font's FontLoaderDatas has. */
im_font_atlas_baked_loader_datas_size :: fn(atlas : ptr[ImFontAtlas], font : ptr[ImFont]) -> usize {
    loader_data_size := cast[usize](0)
    for src in font.sources {
        // Cannot easily be cached as we allow changing backend
        loader_data_size += im_font_atlas_get_source_loader(atlas, src).font_baked_src_loader_data_size
    }
    return loader_data_size
}

/**
 * ImFontAtlasBakedAdd: a new baked size of a font, empty but for its blank glyphs.
 *
 * @param font One of atlas.fonts.
 * @return The baked font, which lives in the builder's pool until it's discarded; good for the frame.
 */
im_font_atlas_baked_add :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    font_size : f32,
    font_rasterizer_density : f32,
    baked_id : ImGuiID
) -> ptr[mut ImFontBaked] {
    imgui_debug_log_font(atlas.owner_context, "[font] Created baked %{.2}px\n", font_size)
    builder :: im_font_atlas_get_builder(atlas)
    blank := ImFontBaked.{}
    baked :: stable_vector_push_back(&builder.baked_pool, &blank)
    baked.size = font_size
    baked.rasterizer_density = font_rasterizer_density
    baked.baked_id = baked_id
    // Upstream stores font; the atlas's own pointer to it, so font needn't escape
    baked.owner_font = im_font_atlas_find_font(atlas, font)
    baked.last_used_frame = builder.frame_count

    // Initialize backend data
    loader_data_size :: im_font_atlas_baked_loader_datas_size(atlas, font)
    baked.font_loader_datas = null
    if loader_data_size > 0 {
        datas, error :: runtime.new_array(u8, loader_data_size)
        assert(error == null && datas.count == loader_data_size, "ImFontAtlasBakedAdd: out of memory")
        baked.font_loader_datas = &datas[0]
    }
    loader_data_p := baked.font_loader_datas
    for src in font.sources {
        loader :: im_font_atlas_get_source_loader(atlas, src)
        match loader.font_baked_init {
            case Some(init) => init(atlas, src, baked, loader_data_p)
            case None => {}
        }
        if loader_data_p != null {
            loader_data_p = loader_data_p + loader.font_baked_src_loader_data_size
        }
    }

    im_font_atlas_build_setup_font_baked_blanks(atlas, baked)
    return baked
}

/*
 * FIXME-OPT: This is not a fast query. Adding a BakedCount field in Font might allow to take a shortcut for the most
 * common case.
 */
im_font_atlas_baked_get_closest_match :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    font_size : f32,
    font_rasterizer_density : f32
) -> ptr[mut ImFontBaked]? {
    builder :: im_font_atlas_get_builder(atlas)
    for step_n in 0..<2 {
        closest_larger_match : ptr[mut ImFontBaked]? = null
        closest_smaller_match : ptr[mut ImFontBaked]? = null
        for baked_n in 0..<builder.baked_pool.size {
            baked :: stable_vector_at(&builder.baked_pool, baked_n)
            if baked.owner_font != font || baked.want_destroy != 0 {
                continue
            }
            if step_n == 0 && baked.rasterizer_density != font_rasterizer_density {
                // First try with same density
                continue
            }
            if baked.size > font_size {
                match closest_larger_match {
                    case Some(larger) => {
                        if baked.size < larger.size {
                            closest_larger_match = baked
                        }
                    }
                    case None => closest_larger_match = baked
                }
            }
            if baked.size < font_size {
                match closest_smaller_match {
                    case Some(smaller) => {
                        if baked.size > smaller.size {
                            closest_smaller_match = baked
                        }
                    }
                    case None => closest_smaller_match = baked
                }
            }
        }
        match closest_larger_match {
            case Some(larger) => {
                match closest_smaller_match {
                    case Some(smaller) => {
                        if larger.size >= font_size * 2.0 && smaller.size > font_size * 0.5 {
                            return larger
                        }
                    }
                    case None => return larger
                }
            }
            case None => {}
        }
        if closest_smaller_match is_some {
            return closest_smaller_match
        }
    }
    return null
}

im_font_atlas_baked_discard :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont], baked : ptr[mut ImFontBaked]) {
    builder :: im_font_atlas_get_builder(atlas)
    imgui_debug_log_font(
        atlas.owner_context,
        "[font] Discard baked %{.2} for \"%\"\n",
        baked.size,
        font_get_debug_name(font)
    )

    for glyph in baked.glyphs {
        if glyph.pack_id != ImFontAtlasRectId_Invalid {
            im_font_atlas_pack_discard_rect(atlas, glyph.pack_id)
        }
    }

    loader_data_p := baked.font_loader_datas
    for src in font.sources {
        loader :: im_font_atlas_get_source_loader(atlas, src)
        match loader.font_baked_destroy {
            case Some(destroy) => destroy(atlas, src, baked, loader_data_p)
            case None => {}
        }
        if loader_data_p != null {
            loader_data_p = loader_data_p + loader.font_baked_src_loader_data_size
        }
    }
    if baked.font_loader_datas != null {
        // Upstream's IM_FREE; new_array gave them, so free_array takes them back with their size
        runtime.free_array(
            view_of(cast[ptr[mut u8]](baked.font_loader_datas), im_font_atlas_baked_loader_datas_size(atlas, font))
        )
        baked.font_loader_datas = null
    }
    storage_set_void_ptr(&builder.baked_map, baked.baked_id, null)
    builder.baked_discarded_count += 1
    font_baked_clear_output_data(baked)
    baked.want_destroy = 1
    font.last_baked = null
}

// use unused_frames==0 to discard everything.
im_font_atlas_font_discard_bakes :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont], unused_frames : i32) {
    builder :: atlas.builder or_return void // This can be called from font destructor
    for baked_n in 0..<builder.baked_pool.size {
        baked :: stable_vector_at(&builder.baked_pool, baked_n)
        if baked.last_used_frame + unused_frames > builder.frame_count {
            continue
        }
        if baked.owner_font != font || baked.want_destroy != 0 {
            continue
        }
        im_font_atlas_baked_discard(atlas, font, baked)
    }
}

// use unused_frames==0 to discard everything.
im_font_atlas_build_discard_bakes :: fn(atlas : ptr[mut ImFontAtlas], unused_frames : i32) {
    builder :: im_font_atlas_get_builder(atlas)
    for baked_n in 0..<builder.baked_pool.size {
        baked :: stable_vector_at(&builder.baked_pool, baked_n)
        if baked.last_used_frame + unused_frames > builder.frame_count {
            continue
        }
        owner_font :: font_baked_owner_font(baked)
        if baked.want_destroy != 0 || (owner_font.flags & ImFontFlags_LockBakedSizes) != 0 {
            continue
        }
        im_font_atlas_baked_discard(atlas, owner_font, baked)
    }
}

/*
 * Those functions are designed to facilitate changing the underlying structures for ImFontAtlas to store an array of
 * ImDrawListSharedData*
 */
im_font_atlas_add_draw_list_shared_data :: fn(
    atlas : ptr[mut ImFontAtlas],
    data #escaping : ptr[mut ImDrawListSharedData]
) {
    assert(
        runtime.array_find(atlas.draw_list_shared_datas, data) is_none,
        "ImFontAtlasAddDrawListSharedData: added twice"
    )
    runtime.array_add(&atlas.draw_list_shared_datas, data)
}

im_font_atlas_remove_draw_list_shared_data :: fn(atlas : ptr[mut ImFontAtlas], data : ptr[mut ImDrawListSharedData]) {
    at :: runtime.array_find(atlas.draw_list_shared_datas, data)
    assert(at is_some, "ImFontAtlasRemoveDrawListSharedData: not added")
    match at {
        case Some(i) => runtime.array_remove(&atlas.draw_list_shared_datas, i)
        case None => {}
    }
}

// Update texture identifier in all active draw lists
im_font_atlas_update_draw_lists_textures :: fn(
    atlas : ptr[mut ImFontAtlas],
    old_tex : ImTextureRef,
    new_tex #escaping : ImTextureRef
) {
    for shared_data in atlas.draw_list_shared_datas {
        /*
         * If Context 2 uses font owned by Context 1 which already called EndFrame()/Render(), we don't want to mess
         * with draw commands for Context 1
         */
        match shared_data.context_ {
            case Some(ctx) => {
                if !ctx.within_frame_scope {
                    continue
                }
            }
            case None => {}
        }

        for draw_list in shared_data.draw_lists {
            /*
             * Replace in command-buffer
             * (there is not need to replace in ImDrawListSplitter: current channel is in ImDrawList's CmdBuffer[],
             *  other channels will be on SetCurrentChannel() which already needs to compare CmdHeader anyhow)
             */
            if draw_list.cmd_buffer.count > 0 && draw_list.cmd_header.tex_ref == old_tex {
                draw_list_set_texture(draw_list, new_tex)
            }

            // Replace in stack
            for &stacked_tex in draw_list.texture_stack {
                if stacked_tex^ == old_tex {
                    stacked_tex^ = new_tex
                }
            }
        }
    }
}

/*
 * Update texture coordinates in all draw list shared context
 * FIXME-NEWATLAS FIXME-OPT: Doesn't seem necessary to update for all, only one bound to current context?
 */
im_font_atlas_update_draw_lists_shared_data :: fn(atlas : ptr[mut ImFontAtlas]) {
    builder :: im_font_atlas_get_builder(atlas)
    for shared_data in atlas.draw_list_shared_datas {
        if shared_data.font_atlas == atlas {
            shared_data.tex_uv_white_pixel = atlas.tex_uv_white_pixel
            shared_data.tex_uv_lines = &builder.tex_uv_lines
            shared_data.tex_uv_corners = &builder.tex_uv_corners
        }
    }
}

// Set current texture. This is mostly called from AddTexture() + to handle a failed resize.
im_font_atlas_build_set_texture :: fn(atlas : ptr[mut ImFontAtlas], tex #escaping : ptr[mut ImTextureData]) {
    old_tex_ref :: atlas.tex_ref
    atlas.tex_data = tex
    atlas.tex_uv_scale = f32.[1.0 / cast[f32](tex.width), 1.0 / cast[f32](tex.height)]
    atlas.tex_ref.tex_data = tex
    /*
     * atlas->TexRef._TexID = tex->TexID; // <-- We intentionally don't do that. It would be misleading and betray
     * promise that both fields aren't set.
     */
    im_font_atlas_update_draw_lists_textures(atlas, old_tex_ref, atlas.tex_ref)
}

im_font_atlas_build_update_tex_data :: fn(atlas : ptr[mut ImFontAtlas]) {
    im_font_atlas_build_update_tex_data_basic(atlas)
    im_font_atlas_build_update_tex_data_lines(atlas)
    im_font_atlas_build_update_tex_data_corners(atlas)
}

// Create a new texture, discard previous one
im_font_atlas_texture_add :: fn(atlas : ptr[mut ImFontAtlas], w : i32, h : i32) -> ptr[mut ImTextureData] {
    old_tex :: atlas.tex_data

    /*
     * FIXME: Cannot reuse texture because old UV may have been used already (unless we remap UV).
     * Add new
     */
    new_tex :: new(ImTextureData)
    new_tex.unique_id = atlas.tex_next_unique_id
    atlas.tex_next_unique_id += 1
    runtime.array_add(&atlas.tex_list, new_tex)
    match old_tex {
        case Some(old) => {
            // Queue old as to destroy next frame
            old.want_destroy_next_frame = true
            assert(
                old.status == .OK || old.status == .WantCreate || old.status == .WantUpdates,
                "ImFontAtlasTextureAdd: the old texture's status"
            )
        }
        case None => {}
    }

    texture_data_create(new_tex, atlas.tex_desired_format, w, h)
    atlas.tex_is_built = false

    im_font_atlas_build_set_texture(atlas, new_tex)

    return new_tex
}

im_font_atlas_texture_repack :: fn(atlas : ptr[mut ImFontAtlas], w : i32, h : i32) {
    builder :: im_font_atlas_get_builder(atlas)
    builder.lock_disable_resize = true

    old_tex :: im_font_atlas_get_tex_data(atlas)
    new_tex :: im_font_atlas_texture_add(atlas, w, h)
    new_tex.use_colors = old_tex.use_colors
    imgui_debug_log_font(
        atlas.owner_context,
        "[font] Texture #%{03}: resize+repack %x% => Texture #%{03}: %x%\n",
        old_tex.unique_id,
        old_tex.width,
        old_tex.height,
        new_tex.unique_id,
        new_tex.width,
        new_tex.height
    )

    /*
     * Repack, lose discarded rectangle, copy pixels
     * FIXME-NEWATLAS: This is unstable because packing order is based on RectsIndex
     * FIXME-NEWATLAS-V2: Repacking in batch would be beneficial to packing heuristic, and fix stability.
     * FIXME-NEWATLAS-TESTS: Test calling RepackTexture with size too small to fit existing rects.
     */
    im_font_atlas_pack_init(atlas)
    old_rects : ImTextureRect[..]
    old_index : ImFontAtlasRectEntry[..]
    runtime.array_copy(builder.rects_index[0..<builder.rects_index.count], &old_index)
    old_rects, builder.rects = builder.rects, old_rects

    for index_n in cast[usize](0)..<builder.rects_index.count {
        // Bounds: repacking reuses entries, so the index keeps its count, which the checks don't see
        assert(index_n < builder.rects_index.count, "ImFontAtlasTextureRepack: the index shrank")
        index_entry :: &builder.rects_index[index_n]
        if index_entry.is_used == 0 {
            continue
        }
        target :: cast[usize](index_entry.target_index)
        assert(target < old_rects.count, "ImFontAtlasTextureRepack: an entry past the rectangles")
        old_r :: old_rects[target]
        if old_r.w == 0 && old_r.h == 0 {
            continue
        }
        new_r_id :: im_font_atlas_pack_add_rect(atlas, cast[i32](old_r.w), cast[i32](old_r.h), index_entry)
        if new_r_id == ImFontAtlasRectId_Invalid {
            /*
             * Undo, grow texture and try repacking again.
             * FIXME-NEWATLAS-TESTS: This is a very rarely exercised path! It needs to be automatically tested properly.
             */
            imgui_debug_log_font(
                atlas.owner_context,
                "[font] Texture #%{03}: resize failed. Will grow.\n",
                new_tex.unique_id
            )
            new_tex.want_destroy_next_frame = true
            builder.rects, old_rects = old_rects, builder.rects
            runtime.array_reset(&builder.rects_index)
            runtime.array_copy(old_index[0..<old_index.count], &builder.rects_index)
            runtime.array_free(&old_rects)
            runtime.array_free(&old_index)
            im_font_atlas_build_set_texture(atlas, old_tex)
            im_font_atlas_texture_grow(atlas, w, h) // Recurse
            return void
        }
        assert(
            cast[usize](im_font_atlas_rect_id_get_index(new_r_id)) == index_n,
            "ImFontAtlasTextureRepack: the entry moved"
        )
        new_r :: im_font_atlas_pack_get_rect(atlas, new_r_id)
        im_font_atlas_texture_block_copy(
            old_tex,
            cast[i32](old_r.x),
            cast[i32](old_r.y),
            new_tex,
            cast[i32](new_r.x),
            cast[i32](new_r.y),
            cast[i32](new_r.w),
            cast[i32](new_r.h)
        )
    }
    assert(
        old_rects.count == builder.rects.count + cast[usize](builder.rects_discarded_count),
        "ImFontAtlasTextureRepack: rectangles lost"
    )
    runtime.array_free(&old_rects)
    runtime.array_free(&old_index)
    builder.rects_discarded_count = 0
    builder.rects_discarded_surface = 0

    // Patch glyphs UV
    for baked_n in 0..<builder.baked_pool.size {
        baked :: stable_vector_at(&builder.baked_pool, baked_n)
        for &glyph in baked.glyphs {
            if glyph.pack_id != ImFontAtlasRectId_Invalid {
                r :: im_font_atlas_pack_get_rect(atlas, glyph.pack_id)
                glyph.u0 = cast[f32](r.x) * atlas.tex_uv_scale.x
                glyph.v0 = cast[f32](r.y) * atlas.tex_uv_scale.y
                glyph.u1 = cast[f32](r.x + r.w) * atlas.tex_uv_scale.x
                glyph.v1 = cast[f32](r.y + r.h) * atlas.tex_uv_scale.y
            }
        }
    }

    // Update other cached UV
    im_font_atlas_build_update_tex_data(atlas)

    builder.lock_disable_resize = false
    im_font_atlas_update_draw_lists_shared_data(atlas)
}

/**
 * ImFontAtlasTextureGrow: a bigger texture, the rectangles repacked into it.
 *
 * @param old_tex_w_in The width to grow from, or -1 for the current texture's.
 * @param old_tex_h_in The height to grow from, or -1 for the current texture's.
 */
im_font_atlas_texture_grow :: fn(atlas : ptr[mut ImFontAtlas], old_tex_w_in : i32 = -1, old_tex_h_in : i32 = -1) {
    builder :: im_font_atlas_get_builder(atlas)
    old_tex_w :: if old_tex_w_in == -1 { im_font_atlas_get_tex_data(atlas).width } else { old_tex_w_in }
    old_tex_h :: if old_tex_h_in == -1 { im_font_atlas_get_tex_data(atlas).height } else { old_tex_h_in }

    /*
     * FIXME-NEWATLAS-V2: What to do when reaching limits exposed by backend?
     * FIXME-NEWATLAS-V2: Does ImFontAtlasFlags_NoPowerOfTwoHeight makes sense now? Allow 'lock' and 'compact'
     * operations?
     */
    assert(
        im_is_power_of_two(old_tex_w) && im_is_power_of_two(old_tex_h),
        "ImFontAtlasTextureGrow: a size not a power of two"
    )
    assert(
        im_is_power_of_two(atlas.tex_min_width)
            && im_is_power_of_two(atlas.tex_max_width)
            && im_is_power_of_two(atlas.tex_min_height)
            && im_is_power_of_two(atlas.tex_max_height),
        "ImFontAtlasTextureGrow: a limit not a power of two"
    )

    /*
     * Grow texture so it follows roughly a square.
     * - Grow height before width, as width imply more packing nodes.
     * - Caller should be taking account of RectsDiscardedSurface and may not need to grow.
     */
    new_tex_w := if old_tex_h <= old_tex_w { old_tex_w } else { old_tex_w * 2 }
    new_tex_h := if old_tex_h <= old_tex_w { old_tex_h * 2 } else { old_tex_h }

    // Handle minimum size first (for pathologically large packed rects)
    pack_padding :: atlas.tex_glyph_padding
    new_tex_w = max(new_tex_w, im_upper_power_of_two(builder.max_rect_size.x + pack_padding))
    new_tex_h = max(new_tex_h, im_upper_power_of_two(builder.max_rect_size.y + pack_padding))
    new_tex_w = clamp(new_tex_w, atlas.tex_min_width, atlas.tex_max_width)
    new_tex_h = clamp(new_tex_h, atlas.tex_min_height, atlas.tex_max_height)
    if new_tex_w == old_tex_w && new_tex_h == old_tex_h {
        return void
    }

    im_font_atlas_texture_repack(atlas, new_tex_w, new_tex_h)
}

im_font_atlas_texture_make_space :: fn(atlas : ptr[mut ImFontAtlas]) {
    /*
     * Can some baked contents be ditched?
     * IMGUI_DEBUG_LOG_FONT("[font] ImFontAtlasBuildMakeSpace()\n");
     */
    builder :: im_font_atlas_get_builder(atlas)
    im_font_atlas_build_discard_bakes(atlas, 2)

    // Currently using a heuristic for repack without growing.
    if cast[f32](builder.rects_discarded_surface) < cast[f32](builder.rects_packed_surface) * 0.20 {
        im_font_atlas_texture_grow(atlas)
    }
    else {
        tex :: im_font_atlas_get_tex_data(atlas)
        im_font_atlas_texture_repack(atlas, tex.width, tex.height)
    }
}

im_font_atlas_texture_get_size_estimate :: fn(atlas : ptr[mut ImFontAtlas]) -> ImVec2i {
    min_w := im_upper_power_of_two(atlas.tex_min_width)
    min_h := im_upper_power_of_two(atlas.tex_min_height)
    builder :: atlas.builder or_return ImVec2i.{x = min_w, y = min_h}
    tex :: atlas.tex_data or_return ImVec2i.{x = min_w, y = min_h}
    if tex.status == .WantDestroy {
        return ImVec2i.{x = min_w, y = min_h}
    }

    min_w = max(im_upper_power_of_two(builder.max_rect_size.x), min_w)
    min_h = max(im_upper_power_of_two(builder.max_rect_size.y), min_h)
    surface_approx :: builder.rects_packed_surface - builder.rects_discarded_surface // Expected surface after repack
    surface_sqrt :: cast[i32](intrinsics.square_root(cast[f32](surface_approx)))

    new_tex_w := cast[i32](0)
    new_tex_h := cast[i32](0)
    if min_w >= min_h {
        new_tex_w = max(min_w, im_upper_power_of_two(surface_sqrt))
        new_tex_h = max(min_h, (surface_approx + new_tex_w - 1) / new_tex_w)
        if (atlas.flags & ImFontAtlasFlags_NoPowerOfTwoHeight) == 0 {
            new_tex_h = im_upper_power_of_two(new_tex_h)
        }
    }
    else {
        new_tex_h = max(min_h, im_upper_power_of_two(surface_sqrt))
        if (atlas.flags & ImFontAtlasFlags_NoPowerOfTwoHeight) == 0 {
            new_tex_h = im_upper_power_of_two(new_tex_h)
        }
        new_tex_w = max(min_w, (surface_approx + new_tex_h - 1) / new_tex_h)
    }

    assert(
        im_is_power_of_two(new_tex_w) && im_is_power_of_two(new_tex_h),
        "ImFontAtlasTextureGetSizeEstimate: a size not a power of two"
    )
    return ImVec2i.{x = new_tex_w, y = new_tex_h}
}

// Clear all output. Invalidates all AddCustomRect() return values!
im_font_atlas_build_clear :: fn(atlas #escaping : ptr[mut ImFontAtlas]) {
    new_tex_size :: im_font_atlas_texture_get_size_estimate(atlas)
    im_font_atlas_build_destroy(atlas)
    im_font_atlas_texture_add(atlas, new_tex_size.x, new_tex_size.y)
    im_font_atlas_build_init(atlas)
    for &src in atlas.sources {
        im_font_atlas_font_source_init(atlas, src)
    }
    for font in atlas.fonts {
        for src in font.sources {
            im_font_atlas_font_source_add_to_font(atlas, font, src)
        }
    }
}

/*
 * You should not need to call this manually!
 * If you think you do, let us know and we can advise about policies auto-compact.
 */
im_font_atlas_texture_compact :: fn(atlas : ptr[mut ImFontAtlas]) {
    builder :: im_font_atlas_get_builder(atlas)
    im_font_atlas_build_discard_bakes(atlas, 1)

    old_tex :: im_font_atlas_get_tex_data(atlas)
    old_tex_size :: ImVec2i.{x = old_tex.width, y = old_tex.height}
    new_tex_size :: im_font_atlas_texture_get_size_estimate(atlas)
    if builder.rects_discarded_count == 0 && new_tex_size.x == old_tex_size.x && new_tex_size.y == old_tex_size.y {
        return void
    }

    im_font_atlas_texture_repack(atlas, new_tex_size.x, new_tex_size.y)
}

// Start packing over current empty texture
im_font_atlas_build_init :: fn(atlas : ptr[mut ImFontAtlas]) {
    /*
     * Select Backend
     * - Note that we do not reassign to atlas->FontLoader, since it is likely to point to static data which
     *   may mess with some hot-reloading schemes. If you need to assign to this (for dynamic selection) AND are
     *   using a hot-reloading scheme that messes up static data, store your own instance of FontLoader somewhere
     *   and point to it instead of pointing directly to return value of the GetFontLoaderXXX functions.
     * Upstream picks FreeType or stb_truetype; Hemera's loader reads fonts with std:fonts.
     */
    if atlas.font_loader is_none {
        font_atlas_set_font_loader(atlas, im_font_atlas_get_font_loader_for_stb_truetype())
    }

    // Create initial texture size
    needs_texture := true
    match atlas.tex_data {
        case Some(tex) => needs_texture = tex.pixels.count == 0
        case None => {}
    }
    if needs_texture {
        im_font_atlas_texture_add(
            atlas,
            im_upper_power_of_two(atlas.tex_min_width),
            im_upper_power_of_two(atlas.tex_min_height)
        )
    }

    atlas.builder = new(ImFontAtlasBuilder)
    loader :: atlas.font_loader or_else im_font_atlas_get_font_loader_for_stb_truetype()
    match loader.loader_init {
        case Some(init) => init(atlas)
        case None => {}
    }

    im_font_atlas_build_update_renderer_has_textures_from_context(atlas)

    im_font_atlas_pack_init(atlas)

    // Add required texture data
    im_font_atlas_build_update_tex_data(atlas)

    // Register fonts
    im_font_atlas_build_update_pointers(atlas)

    // Update UV coordinates etc. stored in bound ImDrawListSharedData instance
    im_font_atlas_update_draw_lists_shared_data(atlas)

    // atlas->TexIsBuilt = true;

    /*
     * Lazily initialize char/text classifier
     * FIXME: This could be practically anywhere, and should eventually be parameters to CalcTextSize/word-wrapping
     * code, but there's no obvious spot now. Here the classifiers are compile-time constants (draw_font.hsc).
     */
    im_text_init_classifiers()
}

// Destroy builder and all cached glyphs. Do not destroy actual fonts.
im_font_atlas_build_destroy :: fn(atlas : ptr[mut ImFontAtlas]) {
    for font in atlas.fonts {
        im_font_atlas_font_destroy_output(atlas, font)
    }
    builder :: atlas.builder or_return void
    match atlas.font_loader {
        case Some(loader) => {
            match loader.loader_shutdown {
                case Some(shutdown) => {
                    shutdown(atlas)
                    assert(atlas.font_loader_data == null, "ImFontAtlasBuildDestroy: the loader left its data")
                }
                case None => {}
            }
        }
        case None => {}
    }
    // Upstream's IM_DELETE: ~ImFontAtlasBuilder frees what its members hold
    for baked_n in 0..<builder.baked_pool.size {
        font_baked_clear_output_data(stable_vector_at(&builder.baked_pool, baked_n))
    }
    free_stable_vector(&builder.baked_pool)
    runtime.array_free(&builder.baked_map.data) // Upstream's ImGuiStorage destructor
    runtime.array_free(&builder.pack_nodes)
    runtime.array_free(&builder.rects)
    runtime.array_free(&builder.rects_index)
    runtime.array_free(&builder.temp_buffer)
    free(builder)
    atlas.builder = null
}

im_font_atlas_pack_init :: fn(atlas : ptr[mut ImFontAtlas]) {
    tex :: im_font_atlas_get_tex_data(atlas)
    builder :: im_font_atlas_get_builder(atlas)

    /*
     * In theory we could decide to reduce the number of nodes, e.g. halve them, and waste a little texture space, but
     * it doesn't seem worth it.
     */
    pack_node_count :: tex.width / 2
    runtime.array_resize(&builder.pack_nodes, cast[usize](pack_node_count))
    stbrp_init_target(&builder.pack_context, tex.width, tex.height, builder.pack_nodes[0..<builder.pack_nodes.count])
    builder.rects_packed_surface = 0
    builder.rects_packed_count = 0
    builder.max_rect_size = ImVec2i.{x = 0, y = 0}
    builder.max_rect_bounds = ImVec2i.{x = 0, y = 0}
}

// This is essentially a free-list pattern, it may be nice to wrap it into a dedicated type.
im_font_atlas_pack_alloc_rect_entry :: fn(atlas : ptr[mut ImFontAtlas], rect_idx : i32) -> ImFontAtlasRectId {
    builder :: im_font_atlas_get_builder(atlas)
    index_idx := cast[i32](0)
    if builder.rects_index_free_list_start < 0 {
        runtime.array_add(&builder.rects_index, ImFontAtlasRectEntry.{})
        index_idx = cast[i32](builder.rects_index.count) - 1
    }
    else {
        index_idx = builder.rects_index_free_list_start
        assert(
            index_idx >= 0 && cast[usize](index_idx) < builder.rects_index.count,
            "ImFontAtlasPackAllocRectEntry: a free entry past the index"
        )
        entry :: &builder.rects_index[cast[usize](index_idx)]
        // Generation is incremented during DiscardRect
        assert(entry.is_used == 0 && entry.generation > 0, "ImFontAtlasPackAllocRectEntry: a free entry in use")
        builder.rects_index_free_list_start = entry.target_index
    }
    assert(
        index_idx >= 0 && cast[usize](index_idx) < builder.rects_index.count,
        "ImFontAtlasPackAllocRectEntry: an entry past the index"
    )
    index_entry :: &builder.rects_index[cast[usize](index_idx)]
    index_entry.target_index = rect_idx
    index_entry.is_used = 1
    return im_font_atlas_rect_id_make(index_idx, cast[i32](index_entry.generation))
}

// Overwrite existing entry
im_font_atlas_pack_reuse_rect_entry :: fn(
    atlas : ptr[mut ImFontAtlas],
    index_entry : ptr[mut ImFontAtlasRectEntry]
) -> ImFontAtlasRectId {
    assert(index_entry.is_used != 0, "ImFontAtlasPackReuseRectEntry: the entry isn't in use")
    builder :: im_font_atlas_get_builder(atlas)
    index_entry.target_index = cast[i32](builder.rects.count) - 1
    // Upstream's index_from_ptr
    index_idx := cast[i32](-1)
    for i in cast[usize](0)..<builder.rects_index.count {
        if &builder.rects_index[i] == index_entry {
            index_idx = cast[i32](i)
            break
        }
    }
    assert(index_idx >= 0, "ImFontAtlasPackReuseRectEntry: the entry isn't the builder's")
    return im_font_atlas_rect_id_make(index_idx, cast[i32](index_entry.generation))
}

// This is expected to be called in batches and followed by a repack
im_font_atlas_pack_discard_rect :: fn(atlas : ptr[mut ImFontAtlas], id : ImFontAtlasRectId) {
    assert(id != ImFontAtlasRectId_Invalid, "ImFontAtlasPackDiscardRect: an invalid id")

    rect :: im_font_atlas_pack_get_rect(atlas, id)

    builder :: im_font_atlas_get_builder(atlas)
    index_idx :: im_font_atlas_rect_id_get_index(id)
    assert(
        index_idx >= 0 && cast[usize](index_idx) < builder.rects_index.count,
        "ImFontAtlasPackDiscardRect: an id past the index"
    )
    index_entry :: &builder.rects_index[cast[usize](index_idx)]
    assert(
        index_entry.is_used != 0 && index_entry.target_index >= 0,
        "ImFontAtlasPackDiscardRect: the entry isn't in use"
    )
    index_entry.is_used = 0
    index_entry.target_index = builder.rects_index_free_list_start
    // Generation is a 10-bit bitfield upstream: wrap as it does
    index_entry.generation = (index_entry.generation + 1) & 0x3FF
    if index_entry.generation == 0 {
        index_entry.generation += 1 // Keep non-zero on overflow
    }

    pack_padding :: atlas.tex_glyph_padding
    builder.rects_index_free_list_start = index_idx
    builder.rects_discarded_count += 1
    builder.rects_discarded_surface += (cast[i32](rect.w) + pack_padding) * (cast[i32](rect.h) + pack_padding)
    rect.w = 0 // Clear rectangle so it won't be packed again
    rect.h = 0
}

/*
 * Important: Calling this may recreate a new texture and therefore change atlas->TexData
 * FIXME-NEWFONTS: Expose other glyph padding settings for custom alteration (e.g. drop shadows). See #7962
 */
/**
 * ImFontAtlasPackAddRect: room for a w by h rectangle, the texture grown or repacked if it's full.
 *
 * @param overwrite_entry An entry to reuse, when repacking; null adds one.
 * @return The rectangle's id, or ImFontAtlasRectId_Invalid when it can't fit.
 */
im_font_atlas_pack_add_rect :: fn(
    atlas : ptr[mut ImFontAtlas],
    w : i32,
    h : i32,
    overwrite_entry : ptr[mut ImFontAtlasRectEntry]? = null
) -> ImFontAtlasRectId {
    assert(w > 0 && w <= 0xFFFF, "ImFontAtlasPackAddRect: a width out of range")
    assert(h > 0 && h <= 0xFFFF, "ImFontAtlasPackAddRect: a height out of range")

    builder :: im_font_atlas_get_builder(atlas)
    pack_padding :: atlas.tex_glyph_padding
    builder.max_rect_size.x = max(builder.max_rect_size.x, w)
    builder.max_rect_size.y = max(builder.max_rect_size.y, h)

    // Pack
    r := ImTextureRect.{x = 0, y = 0, w = cast[u16](w), h = cast[u16](h)}
    for attempts_remaining in 0..=3 #reverse {
        // Try packing
        pack_r : stbrp_rect[1]
        pack_r[0].w = w + pack_padding
        pack_r[0].h = h + pack_padding
        stbrp_pack_rects(&builder.pack_context, builder.pack_nodes[0..<builder.pack_nodes.count], pack_r[0..<1])
        r.x = cast[u16](pack_r[0].x)
        r.y = cast[u16](pack_r[0].y)
        if pack_r[0].was_packed != 0 {
            break
        }

        // If we ran out of attempts, return fallback
        if attempts_remaining == 0 || builder.lock_disable_resize {
            imgui_debug_log_font(
                atlas.owner_context,
                "[font] Failed packing %x% rectangle. Returning fallback.\n",
                w,
                h
            )
            return ImFontAtlasRectId_Invalid
        }

        // Resize or repack atlas! (this should be a rare event)
        im_font_atlas_texture_make_space(atlas)
    }

    builder.max_rect_bounds.x = max(builder.max_rect_bounds.x, cast[i32](r.x) + cast[i32](r.w) + pack_padding)
    builder.max_rect_bounds.y = max(builder.max_rect_bounds.y, cast[i32](r.y) + cast[i32](r.h) + pack_padding)
    builder.rects_packed_count += 1
    builder.rects_packed_surface += (w + pack_padding) * (h + pack_padding)

    runtime.array_add(&builder.rects, r)
    match overwrite_entry {
        // Write into an existing entry instead of adding one (used during repack)
        case Some(entry) => return im_font_atlas_pack_reuse_rect_entry(atlas, entry)
        case None => return im_font_atlas_pack_alloc_rect_entry(atlas, cast[i32](builder.rects.count) - 1)
    }
}

/**
 * Generally for non-user facing functions: assert on invalid ID.
 * Upstream returns ImTextureRect*, never NULL past its asserts.
 *
 * @return The rectangle, good until the next rectangle is added.
 */
im_font_atlas_pack_get_rect :: fn(atlas : ptr[mut ImFontAtlas], id : ImFontAtlasRectId) -> ptr[mut ImTextureRect] {
    assert(id != ImFontAtlasRectId_Invalid, "ImFontAtlasPackGetRect: an invalid id")
    index_idx :: cast[usize](im_font_atlas_rect_id_get_index(id))
    builder :: im_font_atlas_get_builder(atlas)
    assert(index_idx < builder.rects_index.count, "ImFontAtlasPackGetRect: an id past the index")
    index_entry :: &builder.rects_index[index_idx]
    assert(index_entry.generation == im_font_atlas_rect_id_get_generation(id), "ImFontAtlasPackGetRect: a stale id")
    assert(index_entry.is_used != 0, "ImFontAtlasPackGetRect: a discarded id")
    target :: cast[usize](index_entry.target_index)
    assert(
        index_entry.target_index >= 0 && target < builder.rects.count,
        "ImFontAtlasPackGetRect: an entry past the rectangles"
    )
    return &builder.rects[target]
}

/*
 * For user-facing functions: return NULL on invalid ID.
 * Important: return pointer is valid until next call to AddRect(), e.g. FindGlyph(), CalcTextSize() can all
 * potentially invalidate previous pointers.
 */
im_font_atlas_pack_get_rect_safe :: fn(
    atlas : ptr[mut ImFontAtlas],
    id : ImFontAtlasRectId
) -> ptr[mut ImTextureRect]? {
    if id == ImFontAtlasRectId_Invalid {
        return null
    }
    index_idx :: cast[usize](im_font_atlas_rect_id_get_index(id))
    if atlas.builder is_none {
        im_font_atlas_build_init(atlas)
    }
    builder :: im_font_atlas_get_builder(atlas)
    if index_idx >= builder.rects_index.count {
        return null
    }
    index_entry :: &builder.rects_index[index_idx]
    if index_entry.generation != im_font_atlas_rect_id_get_generation(id) || index_entry.is_used == 0 {
        return null
    }
    target :: cast[usize](index_entry.target_index)
    assert(
        index_entry.target_index >= 0 && target < builder.rects.count,
        "ImFontAtlasPackGetRectSafe: an entry past the rectangles"
    )
    return &builder.rects[target]
}

/*
 * Important! This assume by ImFontConfig::GlyphExcludeRanges[] is a SMALL ARRAY (e.g. <10 entries)
 * Use "Input Glyphs Overlap Detection Tool" to display a list of glyphs provided by multiple sources in order to set
 * this array up.
 */
im_font_atlas_build_accept_codepoint_for_source :: fn(src : ptr[ImFontConfig], codepoint : u32) -> bool {
    exclude_list :: src.glyph_exclude_ranges
    n := cast[usize](0)
    loop {
        first, last, ok :: im_glyph_ranges_pair_at(exclude_list, n)
        if !ok {
            break
        }
        if codepoint >= first && codepoint <= last {
            return false
        }
        n += 2
    }
    return true
}

im_font_baked_build_grow_index :: fn(baked : ptr[mut ImFontBaked], new_size : i32) {
    assert(baked.index_advance_x.count == baked.index_lookup.count, "ImFontBaked_BuildGrowIndex: the indexes differ")
    size :: cast[usize](new_size)
    old_size :: baked.index_lookup.count
    if size <= old_size {
        return void
    }
    runtime.array_resize(&baked.index_advance_x, size)
    // Hemera: a generic bound to u16[..] and to ImDrawIdx[..] collides, so u16[..] goes as the alias's
    runtime.array_resize(cast[ptr[mut ImDrawIdx[..]]](&baked.index_lookup), size)
    for i in old_size..<baked.index_advance_x.count {
        baked.index_advance_x[i] = -1.0
    }
    for i in old_size..<baked.index_lookup.count {
        baked.index_lookup[i] = IM_FONTGLYPH_INDEX_UNUSED
    }
}

// Remap a codepoint to another codepoint
/**
 * Makes 'from_codepoint' character points to 'to_codepoint' glyph.
 *
 * @param from_codepoint The code point text asks for.
 * @param to_codepoint The code point whose glyph it gets, below 1 << 31.
 */
font_add_remap_codepoint :: fn(font : ptr[mut ImFont], from_codepoint : u32, to_codepoint : u32) {
    data :: to_codepoint
    assert((data & (cast[u32](1) << 31)) == 0, "ImFont::AddRemapCodepoint: a code point out of range")
    storage_set_int(&font.remap_pairs, cast[ImGuiID](from_codepoint), bit_cast[i32](data))
}

IMFONT_REMAPVALUE_GLYPHIDX_SHIFT : u32 : 0

IMFONT_REMAPVALUE_GLYPHIDX_MASK : u32 : 0xFFFF

IMFONT_REMAPVALUE_FONTSRCIDX_SHIFT : u32 : 16

IMFONT_REMAPVALUE_FONTSRCIDX_MASK : u32 : 0xFF0000

/*
 * Remap a codepoint to a raw glyph index inside the font. Allows accessing glyphs which are not mapped to codepoints.
 * (#9559)
 *  font_src_idx = index in font->Sources[], or -1 for last added source.
 *  glyph_idx    = index in TTF or OTF file.
 */
/** Makes 'from_codepoint' character points to a raw glyph in a source. */
font_add_remap_codepoint_to_glyph_index :: fn(
    font : ptr[mut ImFont],
    from_codepoint : u32,
    font_src_idx_in : i32,
    glyph_idx : i32
) {
    font_src_idx :: if font_src_idx_in == -1 { cast[i32](font.sources.count) - 1 } else { font_src_idx_in }
    assert(
        font_src_idx >= 0
            && font_src_idx < cast[i32](font.sources.count)
            && ((cast[u32](font_src_idx) << IMFONT_REMAPVALUE_FONTSRCIDX_SHIFT) & ~IMFONT_REMAPVALUE_FONTSRCIDX_MASK)
                == 0,
        "ImFont::AddRemapCodepointToGlyphIndex: a source index out of range"
    )
    assert(
        glyph_idx >= 0
            && ((cast[u32](glyph_idx) << IMFONT_REMAPVALUE_GLYPHIDX_SHIFT) & ~IMFONT_REMAPVALUE_GLYPHIDX_MASK) == 0,
        "ImFont::AddRemapCodepointToGlyphIndex: a glyph index out of range"
    )
    data :: (cast[u32](glyph_idx) << IMFONT_REMAPVALUE_GLYPHIDX_SHIFT)
        | (cast[u32](font_src_idx) << IMFONT_REMAPVALUE_FONTSRCIDX_SHIFT)
        | (cast[u32](1) << 31)
    storage_set_int(&font.remap_pairs, cast[ImGuiID](from_codepoint), bit_cast[i32](data))
}

/** Upstream's ImWchar)-1: a remap to a raw glyph index rather than to a code point. */
IMFONT_REMAP_TO_GLYPH_INDEX : u32 : 0xFFFFFFFF

/**
 * ImFontAtlas_FontHookRemapCodepoint: the font's remap of a code point.
 *
 * @param out_codepoint The code point to load instead, or IMFONT_REMAP_TO_GLYPH_INDEX for a raw glyph; untouched with
 *     no remap.
 * @param out_font_src_idx With a raw glyph, the source's index; untouched otherwise.
 * @param out_glyph_idx With a raw glyph, its index in the source; untouched otherwise.
 */
im_font_atlas_font_hook_remap_codepoint :: fn(
    atlas : ptr[ImFontAtlas],
    font : ptr[ImFont],
    codepoint : u32,
    out_codepoint : ptr[mut u32],
    out_font_src_idx : ptr[mut i32],
    out_glyph_idx : ptr[mut i32]
) {
    if font.remap_pairs.data.count == 0 {
        return void
    }
    data :: bit_cast[u32](storage_get_int(&font.remap_pairs, cast[ImGuiID](codepoint), bit_cast[i32](codepoint)))
    if (data & (cast[u32](1) << 31)) != 0 {
        out_codepoint^ = IMFONT_REMAP_TO_GLYPH_INDEX
        out_font_src_idx^ = cast[i32]((data & IMFONT_REMAPVALUE_FONTSRCIDX_MASK) >> IMFONT_REMAPVALUE_FONTSRCIDX_SHIFT)
        out_glyph_idx^ = cast[i32]((data & IMFONT_REMAPVALUE_GLYPHIDX_MASK) >> IMFONT_REMAPVALUE_GLYPHIDX_SHIFT)
        return void
    }
    out_codepoint^ = data
}

/**
 * ImFontBaked_BuildLoadGlyph: load a code point's glyph from the first source that has it.
 *
 * @param only_load_advance_x Null to load the glyph whole; otherwise only its advance, stored here and in the index.
 * @return The glyph, good until the next is added; null when no source has it, the advance only was loaded, or the
 *     atlas is locked.
 */
im_font_baked_build_load_glyph :: fn(
    baked : ptr[mut ImFontBaked],
    codepoint : u32,
    only_load_advance_x : ptr[mut f32]?
) -> ptr[mut ImFontGlyph]? {
    font :: font_baked_owner_font(baked)
    atlas :: font.owner_atlas or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "ImFontBaked_BuildLoadGlyph: the font has no atlas")
            intrinsics.trap()
        }
    if atlas.locked || (font.flags & ImFontFlags_NoLoadGlyphs) != 0 {
        // Lazily load fallback glyph
        if baked.fallback_glyph_index == -1 && baked.load_no_fallback == 0 {
            im_font_atlas_build_setup_font_baked_fallback(baked)
        }
        return null
    }

    // User remapping hooks
    src_codepoint := codepoint
    src_font_idx := cast[i32](-1)
    src_glyph_idx := cast[i32](-1)
    im_font_atlas_font_hook_remap_codepoint(atlas, font, codepoint, &src_codepoint, &src_font_idx, &src_glyph_idx)

    /*
     * Special hook
     * FIXME-NEWATLAS: it would be nicer if this used a more standardized way of hooking
     */
    if codepoint == font.ellipsis_char && font.ellipsis_auto_bake {
        match im_font_atlas_build_setup_font_baked_ellipsis(atlas, baked) {
            case Some(glyph) => return glyph
            case None => {}
        }
    }

    // Call backend
    loader_user_data_p := baked.font_loader_datas
    for src, src_n in font.sources {
        loader :: im_font_atlas_get_source_loader(atlas, src)
        loader_user_data_p_this :: loader_user_data_p
        if loader_user_data_p != null {
            loader_user_data_p = loader_user_data_p + loader.font_baked_src_loader_data_size
        }

        glyph_index := cast[i32](0)
        if src_codepoint != IMFONT_REMAP_TO_GLYPH_INDEX {
            if src.glyph_exclude_ranges.count != 0
                && !im_font_atlas_build_accept_codepoint_for_source(src, src_codepoint) {
                continue
            }
            get_index :: loader.font_src_get_glyph_index_from_codepoint or_continue
            glyph_index = get_index(atlas, src, src_codepoint)
        }
        else {
            if cast[i32](src_n) != src_font_idx {
                continue
            }
            glyph_index = src_glyph_idx
        }
        if glyph_index == 0 {
            continue
        }
        load_glyph :: loader.font_baked_load_glyph or_continue

        match only_load_advance_x {
            case None => {
                glyph_buf := ImFontGlyph.{}
                glyph_buf.codepoint = codepoint
                if !load_glyph(atlas, src, baked, loader_user_data_p_this, glyph_index, &glyph_buf, null) {
                    continue
                }
                // FIXME: Add hooks for e.g. #7962
                glyph_buf.source_idx = cast[u32](src_n)
                return im_font_atlas_baked_add_font_glyph(atlas, baked, src, &glyph_buf)
            }
            case Some(advance_x) => {
                // Special mode but only loading glyphs metrics. Will rasterize and pack later.
                if !load_glyph(atlas, src, baked, loader_user_data_p_this, glyph_index, null, advance_x) {
                    continue
                }
                im_font_atlas_baked_add_font_glyph_advanced_x(atlas, baked, src, codepoint, advance_x^)
                return null
            }
        }
    }

    // Lazily load fallback glyph
    if baked.load_no_fallback != 0 {
        return null
    }
    if baked.fallback_glyph_index == -1 {
        im_font_atlas_build_setup_font_baked_fallback(baked)
    }

    // Mark index as not found, so we don't attempt the search twice
    im_font_baked_build_grow_index(baked, cast[i32](codepoint) + 1)
    at :: cast[usize](codepoint)
    assert(
        at < baked.index_lookup.count && at < baked.index_advance_x.count,
        "ImFontBaked_BuildLoadGlyph: the index didn't grow"
    )
    baked.index_advance_x[at] = baked.fallback_advance_x
    baked.index_lookup[at] = IM_FONTGLYPH_INDEX_NOT_FOUND
    return null
}

im_font_baked_build_load_glyph_advance_x :: fn(baked : ptr[mut ImFontBaked], codepoint : u32) -> f32 {
    if baked.size >= IMGUI_FONT_SIZE_THRESHOLD_FOR_LOADADVANCEXONLYMODE || baked.load_no_render_on_layout != 0 {
        // First load AdvanceX value used by CalcTextSize() API then load the rest when loaded by drawing API.
        only_advance_x := cast[f32](0.0)
        glyph :: im_font_baked_build_load_glyph(baked, codepoint, &only_advance_x)
        match glyph {
            case Some(loaded) => return loaded.advance_x
            case None => return only_advance_x
        }
    }
    glyph :: im_font_baked_build_load_glyph(baked, codepoint, null)
    match glyph {
        case Some(loaded) => return loaded.advance_x
        case None => return baked.fallback_advance_x
    }
}

// The point of this indirection is to not be inlined in debug mode in order to not bloat inner loop.b
build_load_glyph_get_advance_or_fallback :: fn(baked : ptr[mut ImFontBaked], codepoint : u32) -> f32 {
    return im_font_baked_build_load_glyph_advance_x(baked, codepoint)
}

/** [DEBUG] Log texture update requests, to the atlas's owner context's debug log. */
im_font_atlas_debug_log_texture_requests :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    for tex in atlas.tex_list {
        if (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) == 0 {
            assert(tex.updates.count == 0, "ImFontAtlasDebugLogTextureRequests: updates without RendererHasTextures")
        }
        if tex.status == .WantCreate {
            imgui_debug_log_font(g, "[font] Texture #%{03}: create %x%\n", tex.unique_id, tex.width, tex.height)
        }
        else if tex.status == .WantDestroy {
            imgui_debug_log_font(
                g,
                "[font] Texture #%{03}: destroy %x%, texid=0x%{X}, backend_data=%\n",
                tex.unique_id,
                tex.width,
                tex.height,
                tex.tex_id,
                tex.backend_user_data
            )
        }
        else if tex.status == .WantUpdates {
            imgui_debug_log_font(
                g,
                "[font] Texture #%{03}: update % regions, texid=0x%{X}, backend_data=%\n",
                tex.unique_id,
                tex.updates.count,
                tex.tex_id,
                tex.backend_user_data
            )
            for r in tex.updates {
                /*
                 * In theory should subtract PackPadding but it's currently part of atlas and mid-frame change would
                 * wreck assert.
                 */
                assert(
                    cast[i32](r.x) + cast[i32](r.w) <= tex.width && cast[i32](r.y) + cast[i32](r.h) <= tex.height,
                    "ImFontAtlasDebugLogTextureRequests: an update past the texture"
                )
            }
        }
    }
}
