package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section METRICS/DEBUGGER WINDOW, up to DebugNodeColumns; imgui_metrics_nodes.hsc has the rest (the
 * DebugNode* functions). The port has no IMGUI_DISABLE_DEBUG_TOOLS nor IMGUI_DISABLE_DEMO_WINDOWS: these are always
 * here, as upstream's are by default. ShowMetricsWindow's function statics are g.metrics_window_statics.
 */

/**
 * Whether this file's part of the section is ported: ShowMetricsWindow and the helpers before the DebugNode* functions.
 */
IMGUI_METRICS_WINDOW_PORTED :: true

/** Whether all of this section is ported (both files), so the suite's tests that need it run. */
IMGUI_METRICS_PORTED :: IMGUI_METRICS_WINDOW_PORTED && IMGUI_METRICS_NODES_PORTED

// [SECTION] METRICS/DEBUGGER WINDOW

/*
 * - MetricsHelpMarker() [Internal]
 * - DebugRenderViewportThumbnail() [Internal]
 * - RenderViewportsThumbnails() [Internal]
 * - DebugRenderKeyboardPreview() [Internal]
 * - DebugTextEncoding()
 * - DebugFlashStyleColorStop() [Internal]
 * - DebugFlashStyleColor()
 * - UpdateDebugToolFlashStyleColor() [Internal]
 * - ShowFontAtlas() [Internal but called by Demo!]
 * - DebugNodeTexture() [Internal]
 * - ShowMetricsWindow()
 * - DebugNodeColumns() [Internal]
 * - DebugNodeDockNode() [Internal]
 * - DebugNodeDrawList() [Internal]
 * - DebugNodeDrawCmdShowMeshAndBoundingBox() [Internal]
 * - DebugNodeFont() [Internal]
 * - DebugNodeFontGlyph() [Internal]
 * - DebugNodeStorage() [Internal]
 * - DebugNodeTabBar() [Internal]
 * - DebugNodeViewport() [Internal]
 * - DebugNodeWindow() [Internal]
 * - DebugNodeWindowSettings() [Internal]
 * - DebugNodeWindowsList() [Internal]
 * - DebugNodeWindowsListByBeginStackParent() [Internal]
 * - ShowFontSelector()
 */

// Avoid naming collision with imgui_demo.cpp's HelpMarker() for unity builds.
metrics_help_marker :: fn(g : ptr[mut ImGuiContext], desc : string) {
    text_disabled(g, "(?)")
    if begin_item_tooltip(g) {
        push_text_wrap_pos(g, get_font_size(g) * 35.0)
        text_unformatted(g, desc)
        pop_text_wrap_pos(g)
        end_tooltip(g)
    }
}

/**
 * A viewport drawn small into bb, in the current window: its windows as outlined rectangles with their title bars.
 *
 * @param draw_list Where the outline of bb is drawn; the rest goes into the current window's draw list, as upstream's.
 * @param bb Where the viewport goes, in screen coordinates; the viewport's area is scaled to fill it.
 */
debug_render_viewport_thumbnail :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    viewport : ptr[mut ImGuiViewportP],
    bb : ImRect
) {
    window :: current_window_must(g)

    scale :: rect_get_size(&bb) / viewport.size
    off :: bb.min - viewport.pos * scale
    alpha_mul : f32 = if (viewport.flags & ImGuiViewportFlags_IsMinimized) != 0 { 0.30 } else { 1.00 }
    draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, get_color_u32(g, ImGuiCol.Border, alpha_mul * 0.40))
    for thumb_window in g.windows {
        if !thumb_window.was_active || (thumb_window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
            continue
        }
        if thumb_window.viewport != viewport {
            continue
        }

        thumb_r := window_rect(thumb_window)
        title_r := window_title_bar_rect(thumb_window)
        thumb_r = ImRect.{im_trunc_vec2(off + thumb_r.min * scale), im_trunc_vec2(off + thumb_r.max * scale)}
        // Exaggerate title bar height
        title_r = ImRect.{
            im_trunc_vec2(off + title_r.min * scale),
            im_trunc_vec2(off + f32.[title_r.max.x, title_r.min.y + rect_get_height(&title_r) * 3.0] * scale)
        }
        rect_clip_with_full(&thumb_r, bb)
        rect_clip_with_full(&title_r, bb)
        window_is_focused :: match g.nav_window {
            case Some(
                nav_window
            ) => thumb_window.root_window_for_title_bar_highlight == nav_window.root_window_for_title_bar_highlight
            case None => false
        }
        draw_list_add_rect_filled(
            window.draw_list,
            thumb_r.min,
            thumb_r.max,
            get_color_u32(g, ImGuiCol.WindowBg, alpha_mul)
        )
        draw_list_add_rect_filled(
            window.draw_list,
            title_r.min,
            title_r.max,
            get_color_u32(g, if window_is_focused { ImGuiCol.TitleBgActive } else { ImGuiCol.TitleBg }, alpha_mul)
        )
        draw_list_add_rect(window.draw_list, thumb_r.min, thumb_r.max, get_color_u32(g, ImGuiCol.Border, alpha_mul))
        name_bytes :: string_bytes(window_name(thumb_window))
        draw_list_add_text_font(
            window.draw_list,
            g.font,
            g.font_size * 1.0,
            title_r.min,
            get_color_u32(g, ImGuiCol.Text, alpha_mul),
            string_of_bytes(name_bytes[0..<find_rendered_text_end(name_bytes)])
        )
    }
    draw_list_add_rect(draw_list, bb.min, bb.max, get_color_u32(g, ImGuiCol.Border, alpha_mul))
    if viewport.id == g.debug_metrics_config.highlight_viewport_id {
        draw_list_add_rect(window.draw_list, bb.min, bb.max, im_col32(255, 255, 0, 255))
    }
}

/** The monitors and the viewports on them, drawn at an eighth of their size, as a dummy item of that size. */
render_viewports_thumbnails :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)

    // Draw monitor and calculate their boundaries
    SCALE : f32 : 1.0 / 8.0
    bb_full := ImRect.{f32.[FLT_MAX, FLT_MAX], f32.[-FLT_MAX, -FLT_MAX]}
    for monitor in g.platform_io.monitors {
        rect_add_rect(&bb_full, ImRect.{monitor.main_pos, monitor.main_pos + monitor.main_size})
    }
    p :: window.dc.cursor_pos
    off :: p - bb_full.min * SCALE
    for monitor, monitor_n in g.platform_io.monitors {
        monitor_draw_bb :: ImRect.{off + monitor.main_pos * SCALE, off + (monitor.main_pos + monitor.main_size) * SCALE}
        draw_list_add_rect(
            window.draw_list,
            monitor_draw_bb.min,
            monitor_draw_bb.max,
            if g.debug_metrics_config.highlight_monitor_idx == cast[i32](monitor_n) {
                im_col32(255, 255, 0, 255)
            }
            else {
                get_color_u32(g, ImGuiCol.Border)
            },
            4.0
        )
        draw_list_add_rect_filled(
            window.draw_list,
            monitor_draw_bb.min,
            monitor_draw_bb.max,
            get_color_u32(g, ImGuiCol.Border, 0.10),
            4.0
        )
    }

    // Draw viewports
    for viewport in g.viewports {
        viewport_draw_bb :: ImRect.{off + viewport.pos * SCALE, off + (viewport.pos + viewport.size) * SCALE}
        debug_render_viewport_thumbnail(g, window.draw_list, viewport, viewport_draw_bb)
    }
    dummy(g, rect_get_size(&bb_full) * SCALE)
}

/** Most recently focused first, for im_qsort over an array of ptr[mut ImGuiViewportP]. */
viewport_comparer_by_last_focused_stamp_count :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[ptr[mut ImGuiViewportP]]](lhs)^
    b :: cast[ptr[ptr[mut ImGuiViewportP]]](rhs)^
    return b.last_focused_stamp_count - a.last_focused_stamp_count
}

/** A key of DebugRenderKeyboardPreview's keyboard: where it is, its label and the key it shows. Upstream's local. */
KeyLayoutData :: struct {
    row   : i32,
    col   : i32,
    label : string,
    key   : ImGuiKey,
}

/** DebugRenderKeyboardPreview's keys_to_display. */
DEBUG_RENDER_KEYBOARD_PREVIEW_KEYS :: KeyLayoutData.[
    KeyLayoutData.{0, 0, "", ImGuiKey.Tab},
    KeyLayoutData.{0, 1, "Q", ImGuiKey.Q},
    KeyLayoutData.{0, 2, "W", ImGuiKey.W},
    KeyLayoutData.{0, 3, "E", ImGuiKey.E},
    KeyLayoutData.{0, 4, "R", ImGuiKey.R},
    KeyLayoutData.{1, 0, "", ImGuiKey.CapsLock},
    KeyLayoutData.{1, 1, "A", ImGuiKey.A},
    KeyLayoutData.{1, 2, "S", ImGuiKey.S},
    KeyLayoutData.{1, 3, "D", ImGuiKey.D},
    KeyLayoutData.{1, 4, "F", ImGuiKey.F},
    KeyLayoutData.{2, 0, "", ImGuiKey.LeftShift},
    KeyLayoutData.{2, 1, "Z", ImGuiKey.Z},
    KeyLayoutData.{2, 2, "X", ImGuiKey.X},
    KeyLayoutData.{2, 3, "C", ImGuiKey.C},
    KeyLayoutData.{2, 4, "V", ImGuiKey.V}
]

// Draw an arbitrary US keyboard layout to visualize translated keys
/**
 * DebugRenderKeyboardPreview: a dummy item the size of the board at the cursor, and, when it's visible, the keys drawn
 * over it, red where held.
 *
 * @param draw_list Where the keys are drawn, clipped to the board.
 */
debug_render_keyboard_preview :: fn(g : ptr[mut ImGuiContext], draw_list : ptr[mut ImDrawList]) {
    scale :: get_font_size(g) / 13.0
    key_size :: f32.[35.0, 35.0] * scale
    key_rounding :: 3.0 * scale
    key_face_size :: f32.[25.0, 25.0] * scale
    key_face_pos :: f32.[5.0, 3.0] * scale
    key_face_rounding :: 2.0 * scale
    key_label_pos :: f32.[7.0, 4.0] * scale
    key_step :: f32.[key_size.x - 1.0, key_size.y - 1.0]
    key_row_offset :: 9.0 * scale

    board_min :: get_cursor_screen_pos(g)
    board_max :: f32.[board_min.x + 3 * key_step.x + 2 * key_row_offset + 10.0, board_min.y + 3 * key_step.y + 10.0]
    start_pos :: f32.[board_min.x + 5.0 - key_step.x, board_min.y]

    keys_to_display :: DEBUG_RENDER_KEYBOARD_PREVIEW_KEYS

    /*
     * Elements rendered manually via ImDrawList API are not clipped automatically. While not strictly necessary, here
     * IsItemVisible() is used to avoid rendering these shapes when they are out of view.
     */
    dummy(g, board_max - board_min)
    if !is_item_visible(g) {
        return void
    }
    draw_list_push_clip_rect(draw_list, board_min, board_max, true)
    for n in 0..<keys_to_display.count {
        key_data :: keys_to_display[n]
        key_min :: f32.[
            start_pos.x + cast[f32](key_data.col) * key_step.x + cast[f32](key_data.row) * key_row_offset,
            start_pos.y + cast[f32](key_data.row) * key_step.y
        ]
        key_max :: key_min + key_size
        draw_list_add_rect_filled(draw_list, key_min, key_max, im_col32(204, 204, 204, 255), key_rounding)
        draw_list_add_rect(draw_list, key_min, key_max, im_col32(24, 24, 24, 255), key_rounding)
        face_min :: f32.[key_min.x + key_face_pos.x, key_min.y + key_face_pos.y]
        face_max :: f32.[face_min.x + key_face_size.x, face_min.y + key_face_size.y]
        draw_list_add_rect(draw_list, face_min, face_max, im_col32(193, 193, 193, 255), key_face_rounding, 2.0)
        draw_list_add_rect_filled(draw_list, face_min, face_max, im_col32(252, 252, 252, 255), key_face_rounding)
        label_min :: f32.[key_min.x + key_label_pos.x, key_min.y + key_label_pos.y]
        draw_list_add_text(draw_list, label_min, im_col32(64, 64, 64, 255), key_data.label)
        if is_key_down(g, key_data.key) {
            draw_list_add_rect_filled(draw_list, key_min, key_max, im_col32(255, 0, 0, 128), key_rounding)
        }
    }
    draw_list_pop_clip_rect(draw_list)
}

/*
 * Helper tool to diagnose between text encoding issues and font loading issues. Pass your UTF-8 string and verify that
 * there are correct.
 */
/**
 * DebugTextEncoding: the text, then a table of its characters: each one's offset, UTF-8 bytes, glyph ("[missing]"
 * when the current font has none) and code point.
 *
 * @param str The text, possibly malformed UTF-8; it stops at its end or at a 0 byte. Upstream's parameter is text,
 *     which would hide the function text here.
 */
debug_text_encoding :: fn(g : ptr[mut ImGuiContext], str : string) {
    text(g, "Text: \"%\"", str)
    if !begin_table(
        g,
        "##DebugTextEncoding",
        4,
        ImGuiTableFlags_Borders | ImGuiTableFlags_RowBg | ImGuiTableFlags_SizingFixedFit | ImGuiTableFlags_Resizable
    ) {
        return void
    }
    table_setup_column(g, "Offset")
    table_setup_column(g, "UTF-8")
    table_setup_column(g, "Glyph")
    table_setup_column(g, "Codepoint")
    table_headers_row(g)
    /*
     * As we may receive malformed UTF-8, pass an explicit end instead of relying on ImTextCharFromUtf8() assuming
     * enough space. (The string's end is that end.)
     */
    p : usize = 0
    loop {
        c : u32 = 0
        rest :: str[p..]
        // Bounds: the bytes it took are at most what's left, which the checks don't know of its result
        c_utf8_len :: min(cast[usize](im_text_char_from_utf8(&c, rest)), rest.count)
        _ = table_next_column(g)
        text(g, "%", p)
        _ = table_next_column(g)
        for byte_index in 0..<c_utf8_len {
            if byte_index > 0 {
                same_line(g)
            }
            text(g, "0x%{02X}", cast[u8](rest[byte_index]))
        }
        _ = table_next_column(g)
        text_unformatted(g, rest[0..<c_utf8_len])
        glyph_in_font :: match get_font(g) {
            case Some(font) => font_is_glyph_in_font(font, c)
            case None => false
        }
        if !glyph_in_font {
            same_line(g)
            text_unformatted(g, "[missing]")
        }
        _ = table_next_column(g)
        text(g, "U+%{04X}", c)
        p += c_utf8_len
    }
    while p < str.count && str_char_at(str, p) != 0
    end_table(g)
}

/** The color DebugFlashStyleColor flashes put back, and the flashing stopped. */
debug_flash_style_color_stop :: fn(g : ptr[mut ImGuiContext]) {
    if g.debug_flash_style_color_idx != cast[ImGuiCol](ImGuiCol_COUNT) {
        g.style.colors[cast[usize](g.debug_flash_style_color_idx)] = g.debug_flash_style_color_backup
    }
    g.debug_flash_style_color_idx = cast[ImGuiCol](ImGuiCol_COUNT)
}

// Flash a given style color for some + inhibit modifications of this color via PushStyleColor() calls.
/**
 * DebugFlashStyleColor: cycle a style color's hue for half a second, then put it back; one flashing already stops.
 *
 * @param idx The color, below ImGuiCol_COUNT.
 */
debug_flash_style_color :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol) {
    debug_flash_style_color_stop(g)
    g.debug_flash_style_color_time = 0.5
    g.debug_flash_style_color_idx = idx
    g.debug_flash_style_color_backup = g.style.colors[cast[usize](idx)]
}

/** The color DebugFlashStyleColor flashes cycled for this frame, and put back once its time is up. */
update_debug_tool_flash_style_color :: fn(g : ptr[mut ImGuiContext]) {
    if g.debug_flash_style_color_time <= 0.0 {
        return void
    }
    col :: &g.style.colors[cast[usize](g.debug_flash_style_color_idx)]
    color_convert_hsv_to_rgb(
        math.cos(g.debug_flash_style_color_time * 6.0) * 0.5 + 0.5,
        0.5,
        0.5,
        &col.x,
        &col.y,
        &col.z
    )
    col.w = 1.0
    g.debug_flash_style_color_time -= g.io.delta_time
    if g.debug_flash_style_color_time <= 0.0 {
        debug_flash_style_color_stop(g)
    }
}

/** A texture ID's bits, as a number to show. ImTextureID is a u64 here, so it's the ID itself. */
debug_texture_id_to_u64 :: fn(tex_id : ImTextureID) -> u64 {
    return cast[u64](tex_id)
}

/**
 * A texture reference as the metrics window shows it: "#003: " with its texture's unique ID when it has one, then
 * its texture ID in hexadecimal.
 *
 * @param buf Where the text is written, cut to its size.
 * @return The text, in buf.
 */
format_texture_ref_for_debug_display :: fn(buf : mut u8[], tex_ref #escaping : ImTextureRef) -> string {
    tb := text_buffer.make(buf)
    match tex_ref.tex_data {
        case Some(tex_data) => text_buffer.append_format(&tb, "#%{03}: ", tex_data.unique_id)
        case None => {}
    }
    text_buffer.append_format(&tb, "0x%{X}", debug_texture_id_to_u64(texture_ref_get_tex_id(&tex_ref)))
    return string_of_bytes(buf[0..<min(tb.count, buf.count)])
}

// [DEBUG] List fonts in a font atlas and display its texture
/**
 * ShowFontAtlas: the font settings, each of the atlas's fonts, its packed rectangles and its textures, in the current
 * window, with buttons that compact, grow or clear it.
 *
 * @param atlas The atlas, which has a builder (a font added or the atlas built).
 */
show_font_atlas :: fn(g : ptr[mut ImGuiContext], atlas #escaping : ptr[mut ImFontAtlas]) {
    io :: &g.io
    style :: &g.style

    begin_disabled(g)
    _ = checkbox_flags(
        g,
        "io.BackendFlags: RendererHasTextures",
        &io.backend_flags,
        ImGuiBackendFlags_RendererHasTextures
    )
    end_disabled(g)
    show_font_selector(g, "Font")
    // BeginDisabled((io.BackendFlags & ImGuiBackendFlags_RendererHasTextures) == 0);
    if drag_float(g, "FontSizeBase", &style.font_size_base, 0.20, 5.0, 100.0, "%{.0}") {
        // FIXME: Temporary hack until we finish remaining work.
        style.next_frame_font_size_base = style.font_size_base
    }
    same_line(g, 0.0, 0.0)
    text(g, " (out %{.2})", get_font_size(g))
    same_line(g)
    metrics_help_marker(g, "- This is scaling font only. General scaling will come later.")
    _ = drag_float(g, "FontScaleMain", &style.font_scale_main, 0.02, 0.5, 4.0)
    // BeginDisabled(io.ConfigDpiScaleFonts);
    _ = drag_float(g, "FontScaleDpi", &style.font_scale_dpi, 0.02, 0.5, 4.0)
    /*
     * SetItemTooltip("When io.ConfigDpiScaleFonts is set, this value is automatically overwritten.");
     * EndDisabled();
     */
    if (io.backend_flags & ImGuiBackendFlags_RendererHasTextures) == 0 {
        bullet_text(
            g,
            "Warning: Font scaling will NOT be smooth, because\nImGuiBackendFlags_RendererHasTextures is not set!"
        )
        bullet_text(g, "For instructions, see:")
        same_line(g)
        _ = text_link_open_url(g, "docs/BACKENDS.md", "https://github.com/ocornut/imgui/blob/master/docs/BACKENDS.md")
    }
    bullet_text(g, "Load a nice font for better results!")
    bullet_text(g, "Please submit feedback:")
    same_line(g)
    _ = text_link_open_url(g, "#8465", "https://github.com/ocornut/imgui/issues/8465")
    bullet_text(g, "Read FAQ for more details:")
    same_line(g)
    _ = text_link_open_url(g, "dearimgui.com/faq", "https://www.dearimgui.com/faq/")
    // EndDisabled();

    separator_text(g, "Font List")

    cfg :: &g.debug_metrics_config
    _ = checkbox(g, "Show font preview", &cfg.show_font_preview)

    // Font loaders
    if tree_node_str(
        g,
        "Loader",
        "Loader: '%'",
        if atlas.font_loader_name != "" { atlas.font_loader_name } else { "NULL" }
    ) {
        /*
         * Upstream: IMGUI_ENABLE_STB_TRUETYPE's radio button, and IMGUI_ENABLE_FREETYPE's with its flags. The port has
         * neither loader (README, What Isn't Ported: its glyphs come from std/fonts), so both are disabled, as
         * upstream's are when neither is defined.
         */
        begin_disabled(g, !atlas.renderer_has_textures)
        begin_disabled(g)
        _ = radio_button_bool(g, "stb_truetype", false)
        set_item_tooltip(g, "Requires #define IMGUI_ENABLE_STB_TRUETYPE")
        end_disabled(g)
        same_line(g)
        begin_disabled(g)
        _ = radio_button_bool(g, "FreeType", false)
        set_item_tooltip(g, "Requires #define IMGUI_ENABLE_FREETYPE + imgui_freetype.cpp.")
        end_disabled(g)
        end_disabled(g)
        tree_pop(g)
    }

    // Font list
    for font in atlas.fonts {
        push_id_ptr(g, cast[rawptr](font))
        debug_node_font(g, font)
        pop_id(g)
    }

    separator_text(g, "Font Atlas")
    if button(g, "Compact") {
        font_atlas_compact_cache(atlas)
    }
    same_line(g)
    if button(g, "Grow") {
        im_font_atlas_texture_grow(atlas)
    }
    same_line(g)
    if button(g, "Clear All") {
        im_font_atlas_build_clear(atlas)
    }
    set_item_tooltip(g, "Destroy cache and custom rectangles.")

    for tex, tex_n in atlas.tex_list {
        if tex_n > 0 {
            same_line(g)
        }
        text(g, "Tex: %x%", tex.width, tex.height)
    }
    builder :: im_font_atlas_get_builder(atlas)
    packed_surface_sqrt :: cast[i32](intrinsics.square_root(cast[f32](builder.rects_packed_surface)))
    discarded_surface_sqrt :: cast[i32](intrinsics.square_root(cast[f32](builder.rects_discarded_surface)))
    text(
        g,
        "Packed rects: %, area: about % px ~%x% px",
        builder.rects_packed_count,
        builder.rects_packed_surface,
        packed_surface_sqrt,
        packed_surface_sqrt
    )
    text(
        g,
        "incl. Discarded rects: %, area: about % px ~%x% px",
        builder.rects_discarded_count,
        builder.rects_discarded_surface,
        discarded_surface_sqrt,
        discarded_surface_sqrt
    )

    highlight_r_id : ImFontAtlasRectId = ImFontAtlasRectId_Invalid
    // <-- Use count of used rectangles
    if tree_node_str(g, "Rects Index", "Rects Index (%)", builder.rects_packed_count) {
        push_style_var_float(g, ImGuiStyleVar.ImageBorderSize, 1.0)
        if begin_table(
            g,
            "##table",
            2,
            ImGuiTableFlags_RowBg | ImGuiTableFlags_Borders | ImGuiTableFlags_ScrollY,
            f32.[0.0, get_text_line_height_with_spacing(g) * 12]
        ) {
            for entry, entry_n in builder.rects_index {
                if entry.is_used != 0 {
                    id :: im_font_atlas_rect_id_make(cast[i32](entry_n), cast[i32](entry.generation))
                    r := ImFontAtlasRect.{}
                    _ = font_atlas_get_custom_rect(atlas, id, &r)
                    buf :: im_format_string_to_temp_buffer(
                        g,
                        "ID:%{08X}, used:%, { w:%{3}, h:%{3} } { x:%{4}, y:%{4} }",
                        cast[u32](id),
                        entry.is_used,
                        r.w,
                        r.h,
                        r.x,
                        r.y
                    )
                    _ = table_next_column(g)
                    _ = selectable(g, buf)
                    if is_item_hovered(g) {
                        highlight_r_id = id
                    }
                    _ = table_next_column(g)
                    image(g, atlas.tex_ref, f32.[cast[f32](r.w), cast[f32](r.h)], r.uv0, r.uv1)
                }
            }
            end_table(g)
        }
        pop_style_var(g)
        tree_pop(g)
    }

    /*
     * Texture list
     * (ensure the last texture always use the same ID, so we can keep it open neatly)
     */
    highlight_r := ImFontAtlasRect.{}
    if highlight_r_id != ImFontAtlasRectId_Invalid {
        _ = font_atlas_get_custom_rect(atlas, highlight_r_id, &highlight_r)
    }
    for tex, tex_n in atlas.tex_list {
        tex_count :: atlas.tex_list.count
        if tex_n == tex_count - 1 {
            set_next_item_open(g, true, ImGuiCond.Once)
        }
        debug_node_texture(
            g,
            tex,
            cast[i32](tex_count - 1 - tex_n),
            if highlight_r_id != ImFontAtlasRectId_Invalid { &highlight_r } else { null }
        )
    }
}

/**
 * A tree node of the metrics window showing a texture: its pixels, status, format and reference.
 *
 * @param int_id The ID the node is pushed under, so a texture keeps its node's open state when others come and go.
 * @param highlight_rect A rectangle of the texture to outline, the rest darkened; null for none.
 */
debug_node_texture :: fn(
    g : ptr[mut ImGuiContext],
    tex #escaping : ptr[mut ImTextureData],
    int_id : i32,
    highlight_rect : ptr[ImFontAtlasRect]? = null
) {
    push_id_int(g, int_id)
    if tree_node_str(g, "", "Texture #%{03} (%x% pixels)", tex.unique_id, tex.width, tex.height) {
        cfg :: &g.debug_metrics_config
        _ = checkbox(g, "Show used rect", &cfg.show_texture_used_rect)
        push_style_var_float(g, ImGuiStyleVar.ImageBorderSize, max(1.0, g.style.image_border_size))
        p :: get_cursor_screen_pos(g)
        if tex.status == ImTextureStatus.WantDestroy || tex.status == ImTextureStatus.Destroyed {
            dummy(g, f32.[cast[f32](tex.width), cast[f32](tex.height)])
        }
        else {
            image_with_bg(
                g,
                texture_data_get_tex_ref(tex),
                f32.[cast[f32](tex.width), cast[f32](tex.height)],
                f32.[0.0, 0.0],
                f32.[1.0, 1.0],
                f32.[0.0, 0.0, 0.0, 1.0]
            )
        }
        if cfg.show_texture_used_rect {
            used :: tex.used_rect
            draw_list_add_rect(
                get_window_draw_list(g),
                f32.[p.x + cast[f32](used.x), p.y + cast[f32](used.y)],
                f32.[p.x + cast[f32](used.x) + cast[f32](used.w), p.y + cast[f32](used.y) + cast[f32](used.h)],
                im_col32(255, 0, 255, 255)
            )
        }
        match highlight_rect {
            case Some(hr) => {
                r_outer :: ImRect.{p, f32.[p.x + cast[f32](tex.width), p.y + cast[f32](tex.height)]}
                r_inner :: ImRect.{
                    f32.[p.x + cast[f32](hr.x), p.y + cast[f32](hr.y)],
                    f32.[p.x + cast[f32](hr.x) + cast[f32](hr.w), p.y + cast[f32](hr.y) + cast[f32](hr.h)]
                }
                render_rect_filled_with_hole(get_window_draw_list(g), r_outer, r_inner, im_col32(0, 0, 0, 100), 0.0)
                draw_list_add_rect(
                    get_window_draw_list(g),
                    r_inner.min - f32.[1, 1],
                    r_inner.max + f32.[1, 1],
                    im_col32(255, 255, 0, 255)
                )
            }
            case None => {}
        }
        pop_style_var(g)

        texref_desc : u8[30]
        text(
            g,
            "Status = % (%), Format = % (%), UseColors = %{d}",
            im_texture_data_get_status_name(tex.status),
            cast[i32](tex.status),
            im_texture_data_get_format_name(tex.format),
            cast[i32](tex.format),
            tex.use_colors
        )
        text(
            g,
            "TexRef = %, BackendUserData = %",
            format_texture_ref_for_debug_display(texref_desc[..], texture_data_get_tex_ref(tex)),
            tex.backend_user_data
        )
        tree_pop(g)
    }
    pop_id(g)
}

// Debugging enums

// Windows Rect Type
WRT_OuterRect         : i32 : 0
WRT_OuterRectClipped  : i32 : 1
WRT_InnerRect         : i32 : 2
WRT_InnerClipRect     : i32 : 3
WRT_WorkRect          : i32 : 4
WRT_Content           : i32 : 5
WRT_ContentIdeal      : i32 : 6
WRT_ContentRegionRect : i32 : 7
WRT_Count             : i32 : 8
WRT_RECTS_NAMES :: string.[
    "OuterRect",
    "OuterRectClipped",
    "InnerRect",
    "InnerClipRect",
    "WorkRect",
    "Content",
    "ContentIdeal",
    "ContentRegionRect"
]
#assert (WRT_RECTS_NAMES.count == cast[usize](WRT_Count))

// Tables Rect Type
TRT_OuterRect                  : i32 : 0
TRT_InnerRect                  : i32 : 1
TRT_WorkRect                   : i32 : 2
TRT_HostClipRect               : i32 : 3
TRT_InnerClipRect              : i32 : 4
TRT_BackgroundClipRect         : i32 : 5
TRT_ColumnsRect                : i32 : 6
TRT_ColumnsWorkRect            : i32 : 7
TRT_ColumnsClipRect            : i32 : 8
TRT_ColumnsContentHeadersUsed  : i32 : 9
TRT_ColumnsContentHeadersIdeal : i32 : 10
TRT_ColumnsContentFrozen       : i32 : 11
TRT_ColumnsContentUnfrozen     : i32 : 12
TRT_Count                      : i32 : 13
TRT_RECTS_NAMES :: string.[
    "OuterRect",
    "InnerRect",
    "WorkRect",
    "HostClipRect",
    "InnerClipRect",
    "BackgroundClipRect",
    "ColumnsRect",
    "ColumnsWorkRect",
    "ColumnsClipRect",
    "ColumnsContentHeadersUsed",
    "ColumnsContentHeadersIdeal",
    "ColumnsContentFrozen",
    "ColumnsContentUnfrozen"
]
#assert (TRT_RECTS_NAMES.count == cast[usize](TRT_Count))

/*
 * ShowMetricsWindow's local struct Funcs, its GetTableRect: one of a table's rectangles.
 *
 * @param rect_type A TRT_ value but TRT_Count.
 * @param n The column, for TRT_ColumnsRect and after; ignored before.
 */
metrics_funcs_get_table_rect :: fn(table : ptr[mut ImGuiTable], rect_type : i32, n : i32) -> ImRect {
    // Always using last submitted instance
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    if rect_type == TRT_OuterRect {
        return table.outer_rect
    }
    else if rect_type == TRT_InnerRect {
        return table.inner_rect
    }
    else if rect_type == TRT_WorkRect {
        return table.work_rect
    }
    else if rect_type == TRT_HostClipRect {
        return table.host_clip_rect
    }
    else if rect_type == TRT_InnerClipRect {
        return table.inner_clip_rect
    }
    else if rect_type == TRT_BackgroundClipRect {
        return table.bg_clip_rect
    }
    else if rect_type == TRT_ColumnsRect {
        c :: table_column(table, n)
        return ImRect.{
            f32.[c.min_x, table.inner_clip_rect.min.y],
            f32.[c.max_x, table.inner_clip_rect.min.y + table_instance.last_outer_height]
        }
    }
    else if rect_type == TRT_ColumnsWorkRect {
        c :: table_column(table, n)
        return ImRect.{f32.[c.work_min_x, table.work_rect.min.y], f32.[c.work_max_x, table.work_rect.max.y]}
    }
    else if rect_type == TRT_ColumnsClipRect {
        c :: table_column(table, n)
        return c.clip_rect
    }
    else if rect_type == TRT_ColumnsContentHeadersUsed {
        // Note: y1/y2 not always accurate
        c :: table_column(table, n)
        return ImRect.{
            f32.[c.work_min_x, table.inner_clip_rect.min.y],
            f32.[c.content_max_x_headers_used, table.inner_clip_rect.min.y + table_instance.last_top_headers_row_height]
        }
    }
    else if rect_type == TRT_ColumnsContentHeadersIdeal {
        c :: table_column(table, n)
        return ImRect.{
            f32.[c.work_min_x, table.inner_clip_rect.min.y],
            f32.[
                c.content_max_x_headers_ideal,
                table.inner_clip_rect.min.y + table_instance.last_top_headers_row_height
            ]
        }
    }
    else if rect_type == TRT_ColumnsContentFrozen {
        c :: table_column(table, n)
        return ImRect.{
            f32.[c.work_min_x, table.inner_clip_rect.min.y],
            f32.[c.content_max_x_frozen, table.inner_clip_rect.min.y + table_instance.last_frozen_height]
        }
    }
    else if rect_type == TRT_ColumnsContentUnfrozen {
        c :: table_column(table, n)
        return ImRect.{
            f32.[c.work_min_x, table.inner_clip_rect.min.y + table_instance.last_frozen_height],
            f32.[c.content_max_x_unfrozen, table.inner_clip_rect.max.y]
        }
    }
    assert(false, "ImGui: no such table rectangle type")
    return ImRect.{}
}

/**
 * ShowMetricsWindow's local struct Funcs, its GetWindowRect: one of a window's rectangles.
 *
 * @param rect_type A WRT_ value but WRT_Count.
 */
metrics_funcs_get_window_rect :: fn(window : ptr[mut ImGuiWindow], rect_type : i32) -> ImRect {
    if rect_type == WRT_OuterRect {
        return window_rect(window)
    }
    else if rect_type == WRT_OuterRectClipped {
        return window.outer_rect_clipped
    }
    else if rect_type == WRT_InnerRect {
        return window.inner_rect
    }
    else if rect_type == WRT_InnerClipRect {
        return window.inner_clip_rect
    }
    else if rect_type == WRT_WorkRect {
        return window.work_rect
    }
    else if rect_type == WRT_Content {
        min :: window.inner_rect.min - window.scroll + window.window_padding
        return ImRect.{min, min + window.content_size}
    }
    else if rect_type == WRT_ContentIdeal {
        min :: window.inner_rect.min - window.scroll + window.window_padding
        return ImRect.{min, min + window.content_size_ideal}
    }
    else if rect_type == WRT_ContentRegionRect {
        return window.content_region_rect
    }
    assert(false, "ImGui: no such window rectangle type")
    return ImRect.{}
}

/** ShowMetricsWindow's local struct Func, its WindowComparerByBeginOrder, for im_qsort over window pointers. */
metrics_func_window_comparer_by_begin_order :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[ptr[mut ImGuiWindow]]](lhs)^
    b :: cast[ptr[ptr[mut ImGuiWindow]]](rhs)^
    return cast[i32](a.begin_order_within_context) - cast[i32](b.begin_order_within_context)
}

/** A window's name, or "NULL" for none, as the metrics window shows it. The port's own. */
metrics_window_name_or_null :: fn(window : ptr[mut ImGuiWindow]?) -> string {
    return match window {
        case Some(it) => window_name(it)
        case None => "NULL"
    }
}

/**
 * ShowMetricsWindow's local struct ScopedHighlightOlderThan, its constructor: the text colored when a settings entry
 * is older than the cutoff.
 *
 * @return Whether it was colored, for metrics_scoped_highlight_older_than_end.
 */
metrics_scoped_highlight_older_than_begin :: fn(
    g : ptr[mut ImGuiContext],
    cutoff_date : i32,
    in_date : ImGuiPackedDate
) -> bool {
    highlight :: cutoff_date != 0 && packed_date_unpack(&in_date) < cutoff_date
    if highlight {
        push_style_color(g, ImGuiCol.Text, f32.[1.0, 0.4, 0.4, 1.0])
    }
    return highlight
}

/** ShowMetricsWindow's local struct ScopedHighlightOlderThan, its destructor. */
metrics_scoped_highlight_older_than_end :: fn(g : ptr[mut ImGuiContext], highlight : bool) {
    if highlight {
        pop_style_color(g)
    }
}

/**
 * The Dear ImGui Metrics/Debugger window: the context's state, its windows, draw lists, viewports, fonts, popups, tab
 * bars, tables, settings, inputs and more, with tools to visualize them.
 *
 * @param p_open Set to false when the window's close button is pressed; null for no close button.
 */
show_metrics_window :: fn(g : ptr[mut ImGuiContext], p_open : ptr[mut bool]? = null) {
    io :: &g.io
    platform_io :: &g.platform_io
    cfg :: &g.debug_metrics_config
    if cfg.show_debug_log {
        show_debug_log_window(g, &cfg.show_debug_log)
    }
    if cfg.show_id_stack_tool {
        show_id_stack_tool_window(g, &cfg.show_id_stack_tool)
    }

    if !begin(g, "Dear ImGui Metrics/Debugger", p_open) || get_current_window(g).begin_count > 1 {
        end(g)
        return void
    }

    // [DEBUG] Clear debug breaks hooks after exactly one cycle.
    debug_break_clear_data(g)

    // Basic info
    text(g, "Dear ImGui % (%)", DEAR_IMGUI_VERSION, DEAR_IMGUI_VERSION_NUM)
    if g.context_name[0] != 0 {
        same_line(g)
        text(g, "(Context Name: \"%\")", text_before_zero(g.context_name[..]))
    }
    text(g, "Application average %{.3} ms/frame (%{.1} FPS)", 1000.0 / io.framerate, io.framerate)
    text(
        g,
        "% vertices, % indices (% triangles)",
        io.metrics_render_vertices,
        io.metrics_render_indices,
        io.metrics_render_indices / 3
    )
    text(
        g,
        "% visible windows, % current allocations",
        io.metrics_render_windows,
        g.debug_alloc_info.total_alloc_count - g.debug_alloc_info.total_free_count
    )
    // SameLine(); if (SmallButton("GC")) { g.GcCompactAll = true; }

    separator(g)

    // Debugging enums
    wrt_rects_names :: WRT_RECTS_NAMES
    trt_rects_names :: TRT_RECTS_NAMES
    if cfg.show_windows_rects_type < 0 {
        cfg.show_windows_rects_type = WRT_WorkRect
    }
    if cfg.show_tables_rects_type < 0 {
        cfg.show_tables_rects_type = TRT_WorkRect
    }

    // Tools
    if tree_node(g, "Tools") {
        /*
         * Debug Break features
         * The Item Picker tool is super useful to visually select an item and break into the call-stack of where it was
         * submitted.
         */
        separator_text_ex(g, 0, "Debug breaks", calc_text_size(g, "(?)").x + g.style.separator_text_padding.x)
        same_line(g)
        metrics_help_marker(
            g,
            "Will call the IM_DEBUG_BREAK() macro to break in debugger.\nWarning: If you don't have a debugger attached, this will probably crash."
        )
        if checkbox(g, "Show Item Picker", &g.debug_item_picker_active) && g.debug_item_picker_active {
            debug_start_item_picker(g)
        }
        _ = checkbox(
            g,
            "Show \"Debug Break\" buttons in other sections (io.ConfigDebugIsDebuggerPresent)",
            &g.io.config_debug_is_debugger_present
        )

        separator_text(g, "Visualize")

        _ = checkbox(g, "Show Debug Log", &cfg.show_debug_log)
        same_line(g)
        metrics_help_marker(g, "You can also call ImGui::ShowDebugLogWindow() from your code.")

        _ = checkbox(g, "Show ID Stack Tool", &cfg.show_id_stack_tool)
        same_line(g)
        metrics_help_marker(g, "You can also call ImGui::ShowIDStackToolWindow() from your code.")

        _ = checkbox(g, "Show windows begin order", &cfg.show_windows_begin_order)
        _ = checkbox(g, "Show windows rectangles", &cfg.show_windows_rects)
        same_line(g)
        set_next_item_width(g, get_font_size(g) * 12)
        cfg.show_windows_rects |= combo_str_array(
            g,
            "##show_windows_rect_type",
            &cfg.show_windows_rects_type,
            wrt_rects_names[..],
            WRT_Count
        )
        if cfg.show_windows_rects {
            match g.nav_window {
                case Some(nav_window) => {
                    bullet_text(g, "'%':", window_name(nav_window))
                    indent(g)
                    for rect_n in 0..<WRT_Count {
                        r :: metrics_funcs_get_window_rect(nav_window, rect_n)
                        text(
                            g,
                            "(%{6.1},%{6.1}) (%{6.1},%{6.1}) Size (%{6.1},%{6.1}) %",
                            r.min.x,
                            r.min.y,
                            r.max.x,
                            r.max.y,
                            rect_get_width(&r),
                            rect_get_height(&r),
                            wrt_rects_names[rect_n]
                        )
                    }
                    unindent(g)
                }
                case None => {}
            }
        }

        _ = checkbox(g, "Show tables rectangles", &cfg.show_tables_rects)
        same_line(g)
        set_next_item_width(g, get_font_size(g) * 12)
        cfg.show_tables_rects |= combo_str_array(
            g,
            "##show_table_rects_type",
            &cfg.show_tables_rects_type,
            trt_rects_names[..],
            TRT_Count
        )
        if cfg.show_tables_rects && g.nav_window != null {
            for table_n in 0..<pool_get_map_size(&g.tables) {
                table :: pool_try_get_map_data(&g.tables, table_n) or_continue
                if table.last_frame_active < g.frame_count - 1
                    || (table.outer_window != g.nav_window && table.inner_window != g.nav_window) {
                    continue
                }
                outer_window :: window_must(table.outer_window)

                bullet_text(
                    g,
                    "Table 0x%{08X} (% columns, in '%')",
                    table.id,
                    table.columns_count,
                    window_name(outer_window)
                )
                if is_item_hovered(g) {
                    draw_list_add_rect(
                        get_foreground_draw_list_window(g, outer_window),
                        table.outer_rect.min - f32.[1, 1],
                        table.outer_rect.max + f32.[1, 1],
                        im_col32(255, 255, 0, 255),
                        0.0,
                        2.0
                    )
                }
                indent(g)
                for rect_n in 0..<TRT_Count {
                    if rect_n >= TRT_ColumnsRect {
                        if rect_n != TRT_ColumnsRect && rect_n != TRT_ColumnsClipRect {
                            continue
                        }
                        for column_n in 0..<table.columns_count {
                            r :: metrics_funcs_get_table_rect(table, rect_n, column_n)
                            buf :: im_format_string_to_temp_buffer(
                                g,
                                "(%{6.1},%{6.1}) (%{6.1},%{6.1}) Size (%{6.1},%{6.1}) Col % %",
                                r.min.x,
                                r.min.y,
                                r.max.x,
                                r.max.y,
                                rect_get_width(&r),
                                rect_get_height(&r),
                                column_n,
                                trt_rects_names[rect_n]
                            )
                            _ = selectable(g, buf)
                            if is_item_hovered(g) {
                                draw_list_add_rect(
                                    get_foreground_draw_list_window(g, outer_window),
                                    r.min - f32.[1, 1],
                                    r.max + f32.[1, 1],
                                    im_col32(255, 255, 0, 255),
                                    0.0,
                                    2.0
                                )
                            }
                        }
                    }
                    else {
                        r :: metrics_funcs_get_table_rect(table, rect_n, -1)
                        buf :: im_format_string_to_temp_buffer(
                            g,
                            "(%{6.1},%{6.1}) (%{6.1},%{6.1}) Size (%{6.1},%{6.1}) %",
                            r.min.x,
                            r.min.y,
                            r.max.x,
                            r.max.y,
                            rect_get_width(&r),
                            rect_get_height(&r),
                            trt_rects_names[rect_n]
                        )
                        _ = selectable(g, buf)
                        if is_item_hovered(g) {
                            draw_list_add_rect(
                                get_foreground_draw_list_window(g, outer_window),
                                r.min - f32.[1, 1],
                                r.max + f32.[1, 1],
                                im_col32(255, 255, 0, 255),
                                0.0,
                                2.0
                            )
                        }
                    }
                }
                unindent(g)
            }
        }
        // Storing in context as this is used by group code and prefers to be in hot-data
        _ = checkbox(g, "Show groups rectangles", &g.debug_show_group_rects)

        separator_text(g, "Validate")

        _ = checkbox(g, "Debug Begin/BeginChild return value", &io.config_debug_begin_return_value_loop)
        same_line(g)
        metrics_help_marker(
            g,
            "Some calls to Begin()/BeginChild() will return false.\n\nWill cycle through window depths then repeat. Windows should be flickering while running."
        )

        _ = checkbox(g, "UTF-8 Encoding viewer", &cfg.show_text_encoding_viewer)
        same_line(g)
        metrics_help_marker(
            g,
            "You can also call ImGui::DebugTextEncoding() from your code with a given string to test that your UTF-8 encoding settings are correct."
        )
        if cfg.show_text_encoding_viewer {
            buf :: &g.metrics_window_statics.text_encoding_buf
            set_next_item_width(g, -FLT_MIN)
            _ = input_text(g, "##DebugTextEncodingBuf", buf[..])
            if buf[0] != 0 {
                debug_text_encoding(g, text_before_zero(buf[..]))
            }
        }

        tree_pop(g)
    }

    // Windows
    if tree_node_str(g, "Windows", "Windows (%)", g.windows.count) {
        // SetNextItemOpen(true, ImGuiCond_Once);
        debug_node_windows_list(g, &g.windows, "By display order")
        debug_node_windows_list(g, &g.windows_focus_order, "By focus order (root windows)")
        if tree_node(g, "By submission order (begin stack)") {
            /*
             * Here we display windows in their submitted order/hierarchy, however note that the Begin stack doesn't
             * constitute a Parent<>Child relationship!
             */
            temp_buffer :: &g.windows_temp_sort_buffer
            runtime.array_resize(temp_buffer, 0)
            for window in g.windows {
                if window.last_frame_active + 1 >= g.frame_count {
                    array_add(temp_buffer, window)
                }
            }
            im_qsort(
                cast[mut rawptr](temp_buffer.data),
                temp_buffer.count,
                size_of(ptr[mut ImGuiWindow]),
                metrics_func_window_comparer_by_begin_order
            )
            debug_node_windows_list_by_begin_stack_parent(g, temp_buffer^[..], null)
            tree_pop(g)
        }

        tree_pop(g)
    }

    // DrawLists
    drawlist_count : i32 = 0
    for viewport in g.viewports {
        drawlist_count += cast[i32](viewport.draw_data_p.cmd_lists.count)
    }
    if tree_node_str(g, "DrawLists", "DrawLists (%)", drawlist_count) {
        _ = checkbox(g, "Show ImDrawCmd mesh when hovering", &cfg.show_draw_cmd_mesh)
        _ = checkbox(g, "Show ImDrawCmd bounding boxes when hovering", &cfg.show_draw_cmd_bounding_boxes)
        for viewport in g.viewports {
            viewport_has_drawlist := false
            for draw_list in viewport.draw_data_p.cmd_lists {
                if !viewport_has_drawlist {
                    text(g, "Active DrawLists in Viewport #%, ID: 0x%{08X}", viewport.idx, viewport.id)
                }
                viewport_has_drawlist = true
                debug_node_draw_list(g, null, viewport, draw_list, "DrawList")
            }
        }
        tree_pop(g)
    }

    // Viewports
    if tree_node_str(g, "Viewports", "Viewports (%)", g.viewports.count) {
        cfg.highlight_monitor_idx = -1
        open :: tree_node_str(g, "Monitors", "Monitors (%)", g.platform_io.monitors.count)
        same_line(g)
        metrics_help_marker(
            g,
            "Dear ImGui uses monitor data:\n- to query DPI settings on a per monitor basis\n- to position popup/tooltips so they don't straddle monitors."
        )
        if open {
            for &monitor, i in g.platform_io.monitors {
                debug_node_platform_monitor(g, monitor, "Monitor", cast[i32](i))
                if is_item_hovered(g) {
                    cfg.highlight_monitor_idx = cast[i32](i)
                }
            }
            debug_node_platform_monitor(g, &g.fallback_monitor, "Fallback", 0)
            tree_pop(g)
        }

        set_next_item_open(g, true, ImGuiCond.Once)
        if tree_node(g, "Windows Minimap") {
            render_viewports_thumbnails(g)
            tree_pop(g)
        }
        cfg.highlight_viewport_id = 0

        bullet_text(
            g,
            "MouseViewport: 0x%{08X} (UserHovered 0x%{08X}, LastHovered 0x%{08X})",
            match g.mouse_viewport {
                case Some(it) => it.id
                case None => 0
            },
            g.io.mouse_hovered_viewport,
            match g.mouse_last_hovered_viewport {
                case Some(it) => it.id
                case None => 0
            }
        )
        if tree_node(g, "Inferred Z order (front-to-back)") {
            viewports :: &g.metrics_window_statics.viewports
            runtime.array_resize(viewports, 0)
            for viewport in g.viewports {
                array_add(viewports, viewport)
            }
            if viewports.count > 1 {
                im_qsort(
                    cast[mut rawptr](viewports.data),
                    viewports.count,
                    size_of(ptr[mut ImGuiViewportP]),
                    viewport_comparer_by_last_focused_stamp_count
                )
            }
            for viewport in viewports^ {
                platform_focused :: match g.platform_io.platform_get_window_focus {
                    case Some(get_window_focus) => if viewport.platform_window_created {
                        if get_window_focus(g, cast[ptr[mut ImGuiViewport]](viewport)) {
                            "1"
                        }
                        else {
                            "0"
                        }
                    }
                    else {
                        "N/A"
                    }
                    case None => "N/A"
                }
                bullet_text(
                    g,
                    "Viewport #%, ID: 0x%{08X}, LastFocused = %{08}, PlatformFocused = %, Window: \"%\"",
                    viewport.idx,
                    viewport.id,
                    viewport.last_focused_stamp_count,
                    platform_focused,
                    match viewport.window {
                        case Some(it) => window_name(it)
                        case None => "N/A"
                    }
                )
                if is_item_hovered(g) {
                    cfg.highlight_viewport_id = viewport.id
                }
            }
            tree_pop(g)
        }

        for viewport in g.viewports {
            debug_node_viewport(g, viewport)
        }
        tree_pop(g)
    }

    // Details for Fonts
    for atlas in g.font_atlases {
        if tree_node_ptr(g, cast[rawptr](atlas), "Fonts (%), Textures (%)", atlas.fonts.count, atlas.tex_list.count) {
            show_font_atlas(g, atlas)
            tree_pop(g)
        }
    }

    // Details for Popups
    if tree_node_str(g, "Popups", "Popups (%)", g.open_popup_stack.count) {
        for popup_data in g.open_popup_stack {
            // As it's difficult to interact with tree nodes while popups are open, we display everything inline.
            window :: popup_data.window
            is_child := false
            is_menu := false
            parent_window : ptr[mut ImGuiWindow]? = null
            match window {
                case Some(it) => {
                    is_child = (it.flags & ImGuiWindowFlags_ChildWindow) != 0
                    is_menu = (it.flags & ImGuiWindowFlags_ChildMenu) != 0
                    parent_window = it.parent_window
                }
                case None => {}
            }
            bullet_text(
                g,
                "PopupID: %{08x}, Window: '%' (%{<}%{<}), RestoreNavWindow '%', ParentWindow '%'",
                popup_data.popup_id,
                metrics_window_name_or_null(window),
                if is_child { "Child;" } else { "" },
                if is_menu { "Menu;" } else { "" },
                metrics_window_name_or_null(popup_data.restore_nav_window),
                metrics_window_name_or_null(parent_window)
            )
        }
        tree_pop(g)
    }

    // Details for TabBars
    if tree_node_str(g, "TabBars", "Tab Bars (%)", pool_get_alive_count(&g.tab_bars)) {
        for n in 0..<pool_get_map_size(&g.tab_bars) {
            match pool_try_get_map_data(&g.tab_bars, n) {
                case Some(tab_bar) => {
                    push_id_ptr(g, cast[rawptr](tab_bar))
                    debug_node_tab_bar(g, tab_bar, "TabBar")
                    pop_id(g)
                }
                case None => {}
            }
        }
        tree_pop(g)
    }

    // Details for Tables
    if tree_node_str(g, "Tables", "Tables (%)", pool_get_alive_count(&g.tables)) {
        for n in 0..<pool_get_map_size(&g.tables) {
            match pool_try_get_map_data(&g.tables, n) {
                case Some(table) => debug_node_table(g, table)
                case None => {}
            }
        }
        tree_pop(g)
    }

    // Details for InputText
    if tree_node(g, "InputText") {
        debug_node_input_text_state(g, &g.input_text_state)
        tree_pop(g)
    }

    // Details for TypingSelect
    if tree_node_str(
        g,
        "TypingSelect",
        "TypingSelect (%)",
        if g.typing_select_state.search_buffer[0] != 0 { 1 } else { 0 }
    ) {
        debug_node_typing_select_state(g, &g.typing_select_state)
        tree_pop(g)
    }

    // Details for MultiSelect
    if tree_node_str(g, "MultiSelect", "MultiSelect (%)", pool_get_alive_count(&g.multi_select_storage)) {
        bs :: &g.box_select_state
        bullet_text(g, "BoxSelect ID=0x%{08X}, Starting = %{d}, Active %{d}", bs.id, bs.is_starting, bs.is_active)
        for n in 0..<pool_get_map_size(&g.multi_select_storage) {
            match pool_try_get_map_data(&g.multi_select_storage, n) {
                case Some(state) => debug_node_multi_select_state(g, state)
                case None => {}
            }
        }
        tree_pop(g)
    }

    // Details for Docking
    if tree_node(g, "Docking") {
        root_nodes_only :: &g.metrics_window_statics.root_nodes_only
        dc :: &g.dock_context
        _ = checkbox(g, "List root nodes", root_nodes_only)
        _ = checkbox(g, "Ctrl shows window dock info", &cfg.show_docking_nodes)
        if small_button(g, "Clear nodes") {
            dock_context_clear_nodes(g, 0, true)
        }
        same_line(g)
        if small_button(g, "Rebuild all") {
            dc.want_full_rebuild = true
        }
        for n in 0..<dc.nodes.data.count {
            match dock_context_node_at(g, n) {
                case Some(node) => if !root_nodes_only^ || dock_node_is_root_node(node) {
                    debug_node_dock_node(g, node, "Node")
                }
                case None => {}
            }
        }
        tree_pop(g)
    }

    // Settings
    if tree_node(g, "Settings") {
        if small_button(g, "Clear") {
            clear_ini_settings(g)
        }
        same_line(g)
        if small_button(g, "Save to memory") {
            _ = save_ini_settings_to_memory(g)
        }
        same_line(g)
        if small_button(g, "Save to disk") {
            save_ini_settings_to_disk(g, g.io.ini_filename)
        }
        same_line(g)
        if g.io.ini_filename != "" {
            text(g, "\"%\"", g.io.ini_filename)
        }
        else {
            text_unformatted(g, "<NULL>")
        }
        text(g, "SettingsDirtyTimer %{.2}", g.settings_dirty_timer)

        highlight_older_than_date : i32 = 0
        text(g, "SessionDate: %", platform_io.platform_session_date)
        begin_disabled(g, platform_io.platform_session_date == 0)
        _ = checkbox(g, "Highlight Entries Older Than", &cfg.settings_highlight_old_entries)
        set_next_item_width(g, get_font_size(g) * 8)
        same_line(g)
        _ = slider_int(g, "Months", &cfg.settings_discard_months, 1, 24)
        if cfg.settings_highlight_old_entries && cfg.settings_discard_months > 0 {
            cutoff_date := make_packed_date(platform_io.platform_session_date)
            packed_date_subtract_months(&cutoff_date, cfg.settings_discard_months)
            highlight_older_than_date = packed_date_unpack(&cutoff_date)
            same_line(g)
            cleanup_args := ImGuiSettingsCleanupArgs.{}
            cleanup_args.discard_older_than_months = cfg.settings_discard_months
            if button(g, "Discard") {
                cleanup_ini_settings(g, &cleanup_args)
            }
        }
        end_disabled(g)
        _ = checkbox(g, "io.ConfigDebugIniSettings", &io.config_debug_ini_settings)

        if tree_node_str(g, "SettingsHandlers", "Settings handlers: (%)", g.settings_handlers.count) {
            for handler in g.settings_handlers {
                bullet_text(g, "\"%\"", handler.type_name)
            }
            tree_pop(g)
        }
        if tree_node_str(
            g,
            "SettingsWindows",
            "Settings packed data: Windows: % bytes",
            chunk_stream_size(&g.settings_windows)
        ) {
            settings_it := chunk_stream_begin(&g.settings_windows)
            loop {
                settings :: settings_it or_break
                settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
                scoped_highlight :: metrics_scoped_highlight_older_than_begin(
                    g,
                    highlight_older_than_date,
                    settings.last_used_date
                )
                debug_node_window_settings(g, settings)
                metrics_scoped_highlight_older_than_end(g, scoped_highlight)
            }
            tree_pop(g)
        }

        if tree_node_str(
            g,
            "SettingsTables",
            "Settings packed data: Tables: % bytes",
            chunk_stream_size(&g.settings_tables)
        ) {
            settings_it := chunk_stream_begin(&g.settings_tables)
            loop {
                settings :: settings_it or_break
                settings_it = chunk_stream_next_chunk(&g.settings_tables, settings)
                scoped_highlight :: metrics_scoped_highlight_older_than_begin(
                    g,
                    highlight_older_than_date,
                    settings.last_used_date
                )
                debug_node_table_settings(g, settings, null)
                metrics_scoped_highlight_older_than_end(g, scoped_highlight)
            }
            tree_pop(g)
        }

        if tree_node_str(g, "SettingsDocking", "Settings packed data: Docking") {
            dc :: &g.dock_context
            text(g, "In SettingsWindows:")
            settings_it := chunk_stream_begin(&g.settings_windows)
            loop {
                settings :: settings_it or_break
                settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
                if settings.dock_id != 0 {
                    bullet_text(
                        g,
                        "Window '%' -> DockId %{08X} DockOrder=%",
                        window_settings_get_name(settings),
                        settings.dock_id,
                        settings.dock_order
                    )
                }
            }
            text(g, "In SettingsNodes:")
            for &settings in dc.nodes_settings {
                selected_tab_name : string? = null
                if settings.selected_tab_id != 0 {
                    match find_window_by_id(g, settings.selected_tab_id) {
                        case Some(window) => selected_tab_name = window_name(window)
                        case None => match find_window_settings_by_id(g, settings.selected_tab_id) {
                            case Some(window_settings) => selected_tab_name = window_settings_get_name(window_settings)
                            case None => {}
                        }
                    }
                }
                bullet_text(
                    g,
                    "Node %{08X}, Parent %{08X}, SelectedTab %{08X} ('%')",
                    settings.id,
                    settings.parent_node_id,
                    settings.selected_tab_id,
                    selected_tab_name or_else (if settings.selected_tab_id != 0 { "N/A" } else { "" })
                )
            }
            tree_pop(g)
        }

        if tree_node_str(
            g,
            "SettingsIniData",
            "Settings unpacked data (.ini): % bytes",
            text_buffer_size(&g.settings_ini_data)
        ) {
            _ = input_text_multiline(
                g,
                "##Ini",
                g.settings_ini_data.buf[..],
                f32.[-FLT_MIN, get_text_line_height(g) * 20],
                ImGuiInputTextFlags_ReadOnly
            )
            tree_pop(g)
        }
        tree_pop(g)
    }

    // Settings
    if tree_node(g, "Memory allocations") {
        info :: &g.debug_alloc_info
        text(g, "% current allocations", info.total_alloc_count - info.total_free_count)
        text(g, "Releasing selected unused buffers after: %{.2} secs", g.io.config_memory_compact_timer)
        if small_button(g, "GC now") {
            g.gc_compact_all = true
        }
        text(g, "Recent frames with allocations:")
        buf_size :: cast[i32](info.last_entries_buf.count)
        for n in 0..<buf_size #reverse {
            at :: cast[usize]((cast[i32](info.last_entries_idx) - n + buf_size) % buf_size)
            // Bounds: at is below buf_size, the array's count, which the checks don't follow through the %
            if at >= info.last_entries_buf.count {
                continue
            }
            entry :: &info.last_entries_buf[at]
            bullet_text(
                g,
                "Frame %{06}: %{+3} ( %{2} alloc, %{2} free )",
                entry.frame_count,
                cast[i32](entry.alloc_count) - cast[i32](entry.free_count),
                entry.alloc_count,
                entry.free_count
            )
            if n == 0 {
                same_line(g)
                text(g, "<- % frames ago", g.frame_count - entry.frame_count)
            }
        }
        tree_pop(g)
    }

    if tree_node(g, "Inputs") {
        text(g, "KEYBOARD/GAMEPAD/MOUSE KEYS")
        {
            /*
             * User code should never have to go through such hoops! You can generally iterate between
             * ImGuiKey_NamedKey_BEGIN and ImGuiKey_NamedKey_END.
             */
            indent(g)
            text(g, "Keys down:")
            for k in ImGuiKey_NamedKey_BEGIN..<ImGuiKey_NamedKey_END {
                key :: cast[ImGuiKey](k)
                if !is_key_down(g, key) {
                    continue
                }
                same_line(g)
                metrics_text_key(g, key)
                same_line(g)
                text(g, "(%{.2})", get_key_data(g, key).down_duration)
            }
            text(g, "Keys pressed:")
            for k in ImGuiKey_NamedKey_BEGIN..<ImGuiKey_NamedKey_END {
                key :: cast[ImGuiKey](k)
                if !is_key_pressed(g, key) {
                    continue
                }
                same_line(g)
                metrics_text_key(g, key)
            }
            text(g, "Keys released:")
            for k in ImGuiKey_NamedKey_BEGIN..<ImGuiKey_NamedKey_END {
                key :: cast[ImGuiKey](k)
                if !is_key_released(g, key) {
                    continue
                }
                same_line(g)
                metrics_text_key(g, key)
            }
            text(
                g,
                "Keys mods: %{<}%{<}%{<}%{<}",
                if io.key_ctrl { "Ctrl " } else { "" },
                if io.key_shift { "Shift " } else { "" },
                if io.key_alt { "Alt " } else { "" },
                if io.key_super { "Super " } else { "" }
            )
            text(g, "Chars queue:")
            for c in io.input_queue_characters {
                same_line(g)
                // FIXME: We should convert 'c' to UTF-8 here but the functions are not public.
                shown :: if c > 0x20 && c <= 255 { cast[char](cast[u8](c)) } else { '?' }
                text(g, "'%' (0x%{04X})", shown, c)
            }
            debug_render_keyboard_preview(g, get_window_draw_list(g))
            unindent(g)
        }

        text(g, "MOUSE STATE")
        {
            indent(g)
            if is_mouse_pos_valid(g) {
                text(g, "Mouse pos: (%{g}, %{g})", io.mouse_pos.x, io.mouse_pos.y)
            }
            else {
                text(g, "Mouse pos: <INVALID>")
            }
            text(g, "Mouse delta: (%{g}, %{g})", io.mouse_delta.x, io.mouse_delta.y)
            count :: io.mouse_down.count
            text(g, "Mouse down:")
            for i in 0..<count {
                if is_mouse_down(g, cast[ImGuiMouseButton](i)) {
                    same_line(g)
                    text(g, "b% (%{.2} secs)", i, io.mouse_down_duration[i])
                }
            }
            text(g, "Mouse clicked:")
            for i in 0..<count {
                if is_mouse_clicked(g, cast[ImGuiMouseButton](i)) {
                    same_line(g)
                    text(g, "b% (%)", i, io.mouse_clicked_count[i])
                }
            }
            text(g, "Mouse released:")
            for i in 0..<count {
                if is_mouse_released(g, cast[ImGuiMouseButton](i)) {
                    same_line(g)
                    text(g, "b%", i)
                }
            }
            text(g, "Mouse wheel: %{.1}", io.mouse_wheel)
            text(g, "MouseStationaryTimer: %{.2}", g.mouse_stationary_timer)
            text(g, "Mouse source: %", get_mouse_source_name(io.mouse_source))
            // Note: currently unused
            text(g, "Pen Pressure: %{.1}", io.pen_pressure)
            unindent(g)
        }

        text(g, "MOUSE WHEELING")
        {
            indent(g)
            text(g, "WheelingWindow: '%'", metrics_window_name_or_null(g.wheeling_window))
            text(g, "WheelingWindowReleaseTimer: %{.2}", g.wheeling_window_release_timer)
            text(
                g,
                "WheelingAxisAvg[] = { %{.3}, %{.3} }, Main Axis: %",
                g.wheeling_axis_avg.x,
                g.wheeling_axis_avg.y,
                if g.wheeling_axis_avg.x > g.wheeling_axis_avg.y {
                    "X"
                }
                else if g.wheeling_axis_avg.x < g.wheeling_axis_avg.y {
                    "Y"
                }
                else {
                    "<none>"
                }
            )
            unindent(g)
        }

        text(g, "KEY OWNERS")
        {
            indent(g)
            if begin_child(
                g,
                "##owners",
                f32.[-FLT_MIN, get_text_line_height_with_spacing(g) * 8],
                ImGuiChildFlags_FrameStyle | ImGuiChildFlags_ResizeY,
                ImGuiWindowFlags_NoSavedSettings
            ) {
                for k in ImGuiKey_NamedKey_BEGIN..<ImGuiKey_NamedKey_END {
                    key :: cast[ImGuiKey](k)
                    owner_data :: get_key_owner_data(g, key)
                    if owner_data.owner_curr == ImGuiKeyOwner_NoOwner {
                        continue
                    }
                    text(
                        g,
                        "%: 0x%{08X}%{<}",
                        get_key_name(key),
                        owner_data.owner_curr,
                        if owner_data.lock_until_release {
                            " LockUntilRelease"
                        }
                        else if owner_data.lock_this_frame {
                            " LockThisFrame"
                        }
                        else {
                            ""
                        }
                    )
                    debug_locate_item_on_hover(g, owner_data.owner_curr)
                }
            }
            end_child(g)
            unindent(g)
        }
        text(g, "SHORTCUT ROUTING")
        same_line(g)
        metrics_help_marker(g, "Declared shortcut routes automatically set key owner when mods matches.")
        {
            indent(g)
            if begin_child(
                g,
                "##routes",
                f32.[-FLT_MIN, get_text_line_height_with_spacing(g) * 8],
                ImGuiChildFlags_FrameStyle | ImGuiChildFlags_ResizeY,
                ImGuiWindowFlags_NoSavedSettings
            ) {
                for k in ImGuiKey_NamedKey_BEGIN..<ImGuiKey_NamedKey_END {
                    key :: cast[ImGuiKey](k)
                    rt :: &g.keys_routing_table
                    idx := rt.index[k - ImGuiKey_NamedKey_BEGIN]
                    loop {
                        // Bounds: the routing table's links are entries' indices, which the checks can't follow
                        at :: cast[usize](idx)
                        if at >= rt.entries.count {
                            break
                        }
                        routing_data :: &rt.entries[at]
                        key_chord :: cast[ImGuiKeyChord](key) | cast[ImGuiKeyChord](routing_data.mods)
                        text(
                            g,
                            "%: 0x%{08X} (scored %)",
                            get_key_chord_name(g, key_chord),
                            routing_data.routing_curr,
                            routing_data.routing_curr_score
                        )
                        debug_locate_item_on_hover(g, routing_data.routing_curr)
                        if g.io.config_debug_is_debugger_present {
                            same_line(g)
                            if debug_break_button(g, "**DebugBreak**", "in SetShortcutRouting() for this KeyChord") {
                                g.debug_break_in_shortcut_routing = key_chord
                            }
                        }
                        idx = routing_data.next_entry_index
                    }
                    while idx != -1
                }
            }
            end_child(g)
            text(
                g,
                "(ActiveIdUsing: AllKeyboardKeys: %{d}, NavDirMask: 0x%{X})",
                g.active_id_using_all_keyboard_keys,
                g.active_id_using_nav_dir_mask
            )
            unindent(g)
        }
        tree_pop(g)
    }

    if tree_node(g, "Internal state") {
        text(g, "WINDOWING")
        indent(g)
        text(g, "HoveredWindow: '%'", metrics_window_name_or_null(g.hovered_window))
        text(g, "HoveredWindow->Root: '%'", match g.hovered_window {
            case Some(it) => metrics_window_name_or_null(it.root_window_dock_tree)
            case None => "NULL"
        })
        text(
            g,
            "HoveredWindowUnderMovingWindow: '%'",
            metrics_window_name_or_null(g.hovered_window_under_moving_window)
        )
        text(g, "HoveredDockNode: 0x%{08X}", match g.debug_hovered_dock_node {
            case Some(it) => it.id
            case None => 0
        })
        text(g, "MovingWindow: '%'", metrics_window_name_or_null(g.moving_window))
        // Upstream reads g.MouseViewport unchecked: it's set from the first NewFrame on
        text(
            g,
            "MouseViewport: 0x%{08X} (UserHovered 0x%{08X}, LastHovered 0x%{08X})",
            match g.mouse_viewport {
                case Some(it) => it.id
                case None => 0
            },
            g.io.mouse_hovered_viewport,
            match g.mouse_last_hovered_viewport {
                case Some(it) => it.id
                case None => 0
            }
        )
        unindent(g)

        text(g, "ITEMS")
        indent(g)
        text(
            g,
            "ActiveId: 0x%{08X}/0x%{08X} (%{.2} sec), AllowOverlap: %{d}, Source: %",
            g.active_id,
            g.active_id_previous_frame,
            g.active_id_timer,
            g.active_id_allow_overlap,
            get_input_source_name(g.active_id_source)
        )
        debug_locate_item_on_hover(g, g.active_id)
        text(g, "ActiveIdWindow: '%'", metrics_window_name_or_null(g.active_id_window))
        text(
            g,
            "ActiveIdUsing: AllKeyboardKeys: %{d}, NavDirMask: %{X}",
            g.active_id_using_all_keyboard_keys,
            g.active_id_using_nav_dir_mask
        )
        // Not displaying g.HoveredId as it is update mid-frame
        text(
            g,
            "HoveredId: 0x%{08X} (%{.2} sec), AllowOverlap: %{d}",
            g.hovered_id_previous_frame,
            g.hovered_id_timer,
            g.hovered_id_allow_overlap
        )
        text(
            g,
            "HoverItemDelayId: 0x%{08X}, Timer: %{.2}, ClearTimer: %{.2}",
            g.hover_item_delay_id,
            g.hover_item_delay_timer,
            g.hover_item_delay_clear_timer
        )
        text(
            g,
            "DragDrop: %{d}, SourceId = 0x%{08X}, Payload \"%\" (% bytes)",
            g.drag_drop_active,
            g.drag_drop_payload.source_id,
            text_before_zero(g.drag_drop_payload.data_type[..]),
            g.drag_drop_payload.data_size
        )
        debug_locate_item_on_hover(g, g.drag_drop_payload.source_id)
        unindent(g)

        text(g, "NAV,FOCUS")
        indent(g)
        text(g, "NavWindow: '%'", metrics_window_name_or_null(g.nav_window))
        text(g, "NavId: 0x%{08X}, NavLayer: %", g.nav_id, cast[i32](g.nav_layer))
        debug_locate_item_on_hover(g, g.nav_id)
        text(g, "NavInputSource: %", get_input_source_name(g.nav_input_source))
        text(
            g,
            "NavLastValidSelectionUserData = % (0x%{X})",
            g.nav_last_valid_selection_user_data,
            // IM_PRIX64 shows the 64 bits unsigned, so ImGuiSelectionUserData_Invalid is 0xFFFFFFFFFFFFFFFF
            cast[u64](g.nav_last_valid_selection_user_data)
        )
        text(g, "NavActive: %{d}, NavVisible: %{d}", g.io.nav_active, g.io.nav_visible)
        text(
            g,
            "NavActivateId/DownId/PressedId: %{08X}/%{08X}/%{08X}",
            g.nav_activate_id,
            g.nav_activate_down_id,
            g.nav_activate_pressed_id
        )
        text(g, "NavActivateFlags: %{04X}", g.nav_activate_flags)
        text(
            g,
            "NavCursorVisible: %{d}, NavHighlightItemUnderNav: %{d}",
            g.nav_cursor_visible,
            g.nav_highlight_item_under_nav
        )
        text(g, "NavFocusScopeId = 0x%{08X}", g.nav_focus_scope_id)
        text(g, "NavFocusRoute[] = ")
        for focus_scope in g.nav_focus_route #reverse {
            same_line(g, 0.0, 0.0)
            text(g, "0x%{08X}/", focus_scope.id)
            set_item_tooltip(
                g,
                "In window \"%\"",
                window_name(window_must(find_window_by_id(g, focus_scope.window_id)))
            )
        }
        text(g, "NavWindowingTarget: '%'", metrics_window_name_or_null(g.nav_windowing_target))
        unindent(g)

        tree_pop(g)
    }

    // Overlay: Display windows Rectangles and Begin Order
    if cfg.show_windows_rects || cfg.show_windows_begin_order {
        for window in g.windows {
            if !window.was_active {
                continue
            }
            draw_list :: get_foreground_draw_list_window(g, window)
            if cfg.show_windows_rects {
                r :: metrics_funcs_get_window_rect(window, cfg.show_windows_rects_type)
                draw_list_add_rect(draw_list, r.min, r.max, im_col32(255, 0, 128, 255))
            }
            if cfg.show_windows_begin_order && (window.flags & ImGuiWindowFlags_ChildWindow) == 0 {
                buf_bytes : u8[32]
                tb := text_buffer.make(buf_bytes[..])
                text_buffer.append_format(&tb, "%", window.begin_order_within_context)
                buf_len :: min(tb.count, buf_bytes.count)
                font_size :: get_font_size(g)
                draw_list_add_rect_filled(
                    draw_list,
                    window.pos,
                    window.pos + f32.[font_size, font_size],
                    im_col32(200, 100, 100, 255)
                )
                draw_list_add_text(
                    draw_list,
                    window.pos,
                    im_col32(255, 255, 255, 255),
                    string_of_bytes(buf_bytes[0..<buf_len])
                )
            }
        }
    }

    // Overlay: Display Tables Rectangles
    if cfg.show_tables_rects {
        for table_n in 0..<pool_get_map_size(&g.tables) {
            table :: pool_try_get_map_data(&g.tables, table_n) or_continue
            if table.last_frame_active < g.frame_count - 1 {
                continue
            }
            draw_list :: get_foreground_draw_list_window(g, window_must(table.outer_window))
            if cfg.show_tables_rects_type >= TRT_ColumnsRect {
                for column_n in 0..<table.columns_count {
                    r :: metrics_funcs_get_table_rect(table, cfg.show_tables_rects_type, column_n)
                    col :: if table.hovered_column_body == column_n {
                        im_col32(255, 255, 128, 255)
                    }
                    else {
                        im_col32(255, 0, 128, 255)
                    }
                    thickness : f32 = if table.hovered_column_body == column_n { 3.0 } else { 1.0 }
                    draw_list_add_rect(draw_list, r.min, r.max, col, 0.0, thickness)
                }
            }
            else {
                r :: metrics_funcs_get_table_rect(table, cfg.show_tables_rects_type, -1)
                draw_list_add_rect(draw_list, r.min, r.max, im_col32(255, 0, 128, 255))
            }
        }
    }

    // Overlay: Display Docking info
    if cfg.show_docking_nodes && g.io.key_ctrl {
        match g.debug_hovered_dock_node {
            case Some(node) => {
                buf_bytes : u8[64]
                tb := text_buffer.make(buf_bytes[..])
                overlay_draw_list :: match node.host_window {
                    case Some(host_window) => get_foreground_draw_list_window(g, host_window)
                    case None => get_foreground_draw_list(g, get_main_viewport(g)) or_else intrinsics.trap()
                }
                text_buffer.append_format(
                    &tb,
                    "DockId: %{X}%{<}\n",
                    node.id,
                    if dock_node_is_central_node(node) { " *CentralNode*" } else { "" }
                )
                text_buffer.append_format(&tb, "WindowClass: %{08X}\n", node.window_class.class_id)
                text_buffer.append_format(&tb, "Size: (%{.0}, %{.0})\n", node.size.x, node.size.y)
                text_buffer.append_format(&tb, "SizeRef: (%{.0}, %{.0})\n", node.size_ref.x, node.size_ref.y)
                buf :: string_of_bytes(buf_bytes[0..<min(tb.count, buf_bytes.count)])
                depth :: dock_node_get_depth(node)
                draw_list_add_rect(
                    overlay_draw_list,
                    node.pos + f32.[3, 3] * cast[f32](depth),
                    node.pos + node.size - f32.[3, 3] * cast[f32](depth),
                    im_col32(200, 100, 100, 255)
                )
                pos :: node.pos + f32.[3, 3] * cast[f32](depth)
                draw_list_add_rect_filled(
                    overlay_draw_list,
                    pos - f32.[1, 1],
                    pos + calc_text_size(g, buf) + f32.[1, 1],
                    im_col32(200, 100, 100, 255)
                )
                draw_list_add_text_font(overlay_draw_list, null, 0.0, pos, im_col32(255, 255, 255, 255), buf)
            }
            case None => {}
        }
    }

    end(g)
}

/** A key as the Inputs node lists it: its name quoted, and its number after it when it isn't a named key. */
metrics_text_key :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) {
    // Upstream picks the format with IsNamedKey(key) ? "\"%s\"" : "\"%s\" %d"; here a branch picks the call
    if is_named_key(key) {
        text(g, "\"%\"", get_key_name(key))
    }
    else {
        text(g, "\"%\" %", get_key_name(key), cast[i32](key))
    }
}

/** The debug breaks the metrics window's buttons asked for, cleared after a frame. */
debug_break_clear_data :: fn(g : ptr[mut ImGuiContext]) {
    // Those fields are scattered in their respective subsystem to stay in hot-data locations
    g.debug_break_in_window = 0
    g.debug_break_in_table = 0
    g.debug_break_in_shortcut_routing = cast[ImGuiKeyChord](ImGuiKey.None)
}

/**
 * The tooltip of a debug break button, saying how to break.
 *
 * @param keyboard_only Whether only the Pause key breaks; otherwise a click or nav activation does too.
 * @param description_of_location Where it breaks, as "in BeginTable()".
 */
debug_break_button_tooltip :: fn(g : ptr[mut ImGuiContext], keyboard_only : bool, description_of_location : string) {
    if !begin_item_tooltip(g) {
        return void
    }
    text(g, "To call IM_DEBUG_BREAK() %:", description_of_location)
    separator(g)
    text_unformatted(
        g,
        if keyboard_only {
            "- Press 'Pause/Break' on keyboard."
        }
        else {
            "- Press 'Pause/Break' on keyboard.\n- or Click (may alter focus/active id).\n- or navigate using keyboard and press space."
        }
    )
    separator(g)
    text_unformatted(
        g,
        "Choose one way that doesn't interfere with what you are trying to debug!\nYou need a debugger attached or this will crash!"
    )
    end_tooltip(g)
}

/*
 * Special button that doesn't take focus, doesn't take input owner, and can be activated without a click etc.
 * In order to reduce interferences with the contents we are trying to debug into.
 */
/**
 * DebugBreakButton: a small button, with debug_break_button_tooltip's tooltip.
 *
 * @param label The button's text and ID, cut at a "##" as a label is.
 * @param description_of_location Where it breaks, for the tooltip, as "in BeginTable()".
 * @return Whether it was pressed this frame while hovered: by g.debug_break_key_chord, a left click or nav activation.
 */
debug_break_button :: fn(g : ptr[mut ImGuiContext], label : string, description_of_location : string) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    id :: window_get_id(g, window, label)
    label_size :: calc_text_size(g, label, true)
    pos :: window.dc.cursor_pos + f32.[0.0, window.dc.curr_line_text_base_offset]
    size :: f32.[label_size.x + g.style.frame_padding.x * 2.0, label_size.y]

    bb :: ImRect.{pos, pos + size}
    item_size(g, size, 0.0)
    if !item_add(g, bb, id) {
        return false
    }

    // WE DO NOT USE ButtonEx() or ButtonBehavior() in order to reduce our side-effects.
    hovered :: item_hoverable(g, bb, id, g.current_item_flags)
    pressed :: hovered
        && (is_key_chord_pressed(g, g.debug_break_key_chord) || is_mouse_clicked(g, .Left) || g.nav_activate_id == id)
    debug_break_button_tooltip(g, false, description_of_location)

    col4f := get_style_color_vec4(g, if hovered { ImGuiCol.ButtonHovered } else { ImGuiCol.Button })
    hsv : ImVec4
    color_convert_rgb_to_hsv(col4f.x, col4f.y, col4f.z, &hsv.x, &hsv.y, &hsv.z)
    color_convert_hsv_to_rgb(hsv.x + 0.20, hsv.y, hsv.z, &col4f.x, &col4f.y, &col4f.z)

    render_nav_cursor(g, bb, id)
    render_frame(g, bb.min, bb.max, get_color_u32_vec4(g, col4f), true, g.style.frame_rounding)
    render_text_clipped(g, bb.min, bb.max, label, &label_size, g.style.button_text_align, &bb)

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return pressed
}
