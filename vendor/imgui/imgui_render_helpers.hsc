package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section RENDER HELPERS.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_RENDER_HELPERS_PORTED :: true

/*
 * [SECTION] RENDER HELPERS
 * Some of those (internal) functions are currently quite a legacy mess - their signature and behavior will change,
 * we need a nicer separation between low-level functions and high-level functions relying on the ImGui context.
 * Also see imgui_draw.cpp for some more which have been reworked to not rely on ImGui:: context.
 */

/**
 * FindRenderedTextEnd: where a label's shown part ends, at its first "##" (what follows is only for its ID).
 *
 * @param text The label's bytes.
 * @return The index of the first '#' of the "##", or text.count when there's none.
 */
find_rendered_text_end :: fn(text : u8[]) -> usize {
    text_display_end := cast[usize](0)
    loop {
        if text[text_display_end] == '#' && text_display_end + 1 < text.count && text[text_display_end + 1] == '#' {
            return text_display_end
        }
        text_display_end += 1
    }
    while text_display_end < text.count
    return text.count
}

/*
 * Internal ImGui functions to render text
 * RenderText***() functions calls ImDrawList::AddText() calls ImBitmapFont::RenderText()
 */
/**
 * RenderText: text drawn in the current window at a position, in the style's text colour.
 *
 * @param pos Its top left, in screen coordinates.
 * @param hide_text_after_hash Whether a "##" and what follows it is left out, as labels have it.
 */
render_text :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, text : string, hide_text_after_hash : bool = true) {
    window :: current_window_must(g)
    bytes :: string_bytes(text)

    // Hide anything after a '##' string
    text_display_end :: if hide_text_after_hash { find_rendered_text_end(bytes) } else { bytes.count }
    if text_display_end == 0 {
        return void
    }

    draw_list_add_text_font(
        window.draw_list,
        g.font,
        g.font_size,
        pos,
        get_color_u32(g, .Text),
        string_of_bytes(bytes[0..<text_display_end])
    )
    if g.log_enabled {
        log_rendered_text(g, &pos, string_of_bytes(bytes[0..<text_display_end]))
    }
}

/**
 * RenderTextWrapped: text drawn in the current window, its lines wrapped at a width, in the style's text colour.
 *
 * @param pos Its top left, in screen coordinates.
 * @param text Drawn as it is, "##" included.
 * @param wrap_width The width its lines wrap at, in pixels; 0 for none.
 */
render_text_wrapped :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, text : string, wrap_width : f32) {
    window :: current_window_must(g)

    if text.count == 0 {
        return void
    }

    draw_list_add_text_font(window.draw_list, g.font, g.font_size, pos, get_color_u32(g, .Text), text, wrap_width)
    if g.log_enabled {
        log_rendered_text(g, &pos, text)
    }
}

/*
 * Default clip_rect uses (pos_min,pos_max)
 * Handle clipping on CPU immediately (vs typically let the GPU clip the triangles that are overlapping the clipping
 * rectangle edges) FIXME-OPT: Since we have or calculate text_size we could coarse clip whole block immediately,
 * especially for text above draw_list->DrawList. Effectively as this is called from widget doing their own coarse
 * clipping it's not very valuable presently. Next time function will take better advantage of the render function
 * taking size into account for coarse clipping. DOES NOT CALL LogRenderedText(), unlike RenderTextClipped!!!
 */
/**
 * RenderTextClippedEx: text drawn aligned in a rectangle, cut on the CPU to a clip rectangle when it doesn't fit.
 *
 * @param text Drawn as it is, "##" included.
 * @param text_size_if_known Its size, or null to measure it.
 * @param align 0 to 1 across and down: 0 at the left or top, 0.5 in the middle.
 * @param clip_rect Where it's cut, or null for pos_min to pos_max.
 */
render_text_clipped_ex :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos_min : ImVec2,
    pos_max : ImVec2,
    text : string,
    text_size_if_known : ptr[ImVec2]? = null,
    align : ImVec2 = f32.[0, 0],
    clip_rect : ptr[ImRect]? = null
) {
    if text.count == 0 {
        return void
    }

    // Perform CPU side clipping for single clipped element to avoid using scissor state
    pos := pos_min
    text_size :: match text_size_if_known {
        case Some(known) => known^
        case None => calc_text_size(g, text, false, 0.0)
    }

    clip_min :: match clip_rect {
        case Some(clip) => clip.min
        case None => pos_min
    }
    clip_max :: match clip_rect {
        case Some(clip) => clip.max
        case None => pos_max
    }
    need_clipping := pos.x + text_size.x >= clip_max.x || pos.y + text_size.y >= clip_max.y
    if clip_rect != null {
        // If we had no explicit clipping rectangle then pos==clip_min
        need_clipping = need_clipping || pos.x < clip_min.x || pos.y < clip_min.y
    }

    /*
     * Align whole block. We should defer that to the better rendering function when we'll have support for individual
     * line alignment.
     */
    if align.x > 0 {
        pos.x = max(pos.x, pos.x + (pos_max.x - pos.x - text_size.x) * align.x)
    }
    if align.y > 0 {
        pos.y = max(pos.y, pos.y + (pos_max.y - pos.y - text_size.y) * align.y)
    }

    // Render
    bytes :: string_bytes(text)
    col :: get_color_u32(g, .Text)
    if need_clipping {
        fine_clip_rect : ImVec4 = f32.[clip_min.x, clip_min.y, clip_max.x, clip_max.y]
        draw_list_add_text_font(draw_list, null, 0.0, pos, col, text, 0.0, &fine_clip_rect)
    }
    else {
        draw_list_add_text_font(draw_list, null, 0.0, pos, col, text, 0.0, null)
    }
}

/**
 * RenderTextClipped: a label drawn aligned in a rectangle in the current window, its "##" part hidden, cut to a clip
 * rectangle when it doesn't fit.
 *
 * @param text_size_if_known The shown part's size, or null to measure it.
 * @param align 0 to 1 across and down: 0 at the left or top, 0.5 in the middle.
 * @param clip_rect Where it's cut, or null for pos_min to pos_max.
 */
render_text_clipped :: fn(
    g : ptr[mut ImGuiContext],
    pos_min : ImVec2,
    pos_max : ImVec2,
    text : string,
    text_size_if_known : ptr[ImVec2]? = null,
    align : ImVec2 = f32.[0, 0],
    clip_rect : ptr[ImRect]? = null
) {
    // Hide anything after a '##' string
    bytes :: string_bytes(text)
    text_display_end :: find_rendered_text_end(bytes)
    text_len :: text_display_end
    if text_len == 0 {
        return void
    }

    window :: current_window_must(g)
    shown :: string_of_bytes(bytes[0..<text_display_end])
    render_text_clipped_ex(g, window.draw_list, pos_min, pos_max, shown, text_size_if_known, align, clip_rect)
    if g.log_enabled {
        log_rendered_text(g, &pos_min, shown)
    }
}

/*
 * Another overly complex function until we reorganize everything into a nice all-in-one helper.
 * This is made more complex because we have dissociated the layout rectangle (pos_min..pos_max) from 'ellipsis_max_x'
 * which may be beyond it. This is because in the context of tabs we selectively hide part of the text when the Close
 * Button appears, but we don't want the ellipsis to move. (BREAKING) On 2025/04/16 we removed the 'float clip_max_x'
 * parameters which was preceding 'float ellipsis_max' and was the same value for 99% of users.
 */
/**
 * RenderTextEllipsis: text drawn in a rectangle, cut short with the font's ellipsis when it's wider than it.
 *
 * Upstream's text_end_full of NULL, for up to the "##", isn't kept: every caller gives the end, so text is the whole of
 * what's drawn.
 *
 * @param draw_list Where it's drawn, in its shared data's font and size.
 * @param pos_min The rectangle's top left, where the text starts.
 * @param pos_max Its bottom right; the text is clipped to the rectangle.
 * @param ellipsis_max_x Where the ellipsis may reach, at or beyond pos_max.x (a tab's close button's room).
 * @param text Drawn as it is, "##" included.
 * @param text_size_if_known Its size, or null to measure it.
 */
render_text_ellipsis :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos_min : ImVec2,
    pos_max : ImVec2,
    ellipsis_max_x : f32,
    text : string,
    text_size_if_known : ptr[ImVec2]? = null
) {
    text_size :: match text_size_if_known {
        case Some(known) => known^
        case None => calc_text_size(g, text, false, 0.0)
    }

    /*
     * draw_list_add_line_v(draw_list, pos_max.x, pos_min.y - 4, pos_max.y + 6, IM_COL32(0, 0, 255, 255));
     * draw_list_add_line_v(draw_list, ellipsis_max_x, pos_min.y - 2, pos_max.y + 3, IM_COL32(0, 255, 0, 255));
     */

    /*
     * FIXME: We could technically remove (last_glyph->AdvanceX - last_glyph->X1) from text_size.x here and save a few
     * pixels.
     */
    if text_size.x > pos_max.x - pos_min.x {
        /*
         * Hello wo...
         * |       |   |
         * min   max   ellipsis_max
         *          <-> this is generally some padding value
         */
        data :: draw_list.data or_else compute[ptr[mut ImDrawListSharedData]] {
                assert(false, "ImGui: a draw list with no shared data")
                intrinsics.trap()
            }
        font :: data.font or_else compute[ptr[mut ImFont]] {
                assert(false, "ImGui: a draw list's shared data with no font")
                intrinsics.trap()
            }
        font_size :: data.font_size
        font_scale :: data.font_scale
        text_end_ellipsis := cast[usize](0)
        baked :: font_get_font_baked(font, font_size) or_else compute[ptr[mut ImFontBaked]] {
                assert(false, "ImGui: a font with no baked size")
                intrinsics.trap()
            }
        ellipsis_width :: font_baked_get_char_advance(baked, font.ellipsis_char) * font_scale

        // We can now claim the space between pos_max.x and ellipsis_max.x
        text_avail_width :: max((max(pos_max.x, ellipsis_max_x) - ellipsis_width) - pos_min.x, 1.0)
        text_size_clipped_x :: font_calc_text_size_a(font, font_size, text_avail_width, 0.0, text, &text_end_ellipsis).x

        // Render text, render ellipsis
        bytes :: string_bytes(text)
        // Bounds: CalcTextSizeA stops within the text, which the checks can't see through its out parameter
        shown :: if text_end_ellipsis <= bytes.count { string_of_bytes(bytes[0..<text_end_ellipsis]) } else { text }
        render_text_clipped_ex(g, draw_list, pos_min, pos_max, shown, &text_size, f32.[0.0, 0.0])
        cpu_fine_clip_rect : ImVec4 = f32.[pos_min.x, pos_min.y, pos_max.x, pos_max.y]
        ellipsis_pos :: im_trunc_vec2(f32.[pos_min.x + text_size_clipped_x, pos_min.y])
        font_render_char(
            font,
            draw_list,
            font_size,
            ellipsis_pos,
            get_color_u32(g, .Text),
            font.ellipsis_char,
            &cpu_fine_clip_rect
        )
    }
    else {
        render_text_clipped_ex(g, draw_list, pos_min, pos_max, text, &text_size, f32.[0.0, 0.0])
    }

    if g.log_enabled {
        log_rendered_text(g, &pos_min, text)
    }
}

// Render a rectangle shaped with optional rounding and borders
/**
 * RenderFrame: a filled rectangle in the current window, with the style's frame border (and its shadow) when it has
 * one.
 *
 * @param borders Whether the border is drawn.
 * @param rounding Its corners' radius, in pixels.
 */
render_frame :: fn(
    g : ptr[mut ImGuiContext],
    p_min : ImVec2,
    p_max : ImVec2,
    fill_col : u32,
    borders : bool = true,
    rounding : f32 = 0.0
) {
    window :: current_window_must(g)
    draw_list_add_rect_filled(window.draw_list, p_min, p_max, fill_col, rounding)
    border_size :: g.style.frame_border_size
    if borders && border_size > 0 {
        draw_list_add_rect(
            window.draw_list,
            p_min + f32.[1, 1],
            p_max + f32.[1, 1],
            get_color_u32(g, .BorderShadow),
            rounding,
            border_size
        )
        draw_list_add_rect(window.draw_list, p_min, p_max, get_color_u32(g, .Border), rounding, border_size)
    }
}

/** RenderFrameBorder: the style's frame border (and its shadow) around a rectangle, when it has one. */
render_frame_border :: fn(g : ptr[mut ImGuiContext], p_min : ImVec2, p_max : ImVec2, rounding : f32 = 0.0) {
    window :: current_window_must(g)
    border_size :: g.style.frame_border_size
    if border_size > 0 {
        draw_list_add_rect(
            window.draw_list,
            p_min + f32.[1, 1],
            p_max + f32.[1, 1],
            get_color_u32(g, .BorderShadow),
            rounding,
            border_size
        )
        draw_list_add_rect(window.draw_list, p_min, p_max, get_color_u32(g, .Border), rounding, border_size)
    }
}

/** RenderColorComponentMarker: a strip of colour at a rectangle's left, the style's colour marker size wide. */
render_color_component_marker :: fn(g : ptr[mut ImGuiContext], bb : ImRect, col : u32, rounding : f32) {
    if bb.min.x + 1 >= bb.max.x {
        return void
    }
    window :: current_window_must(g)
    render_rect_filled_in_range_h(
        window.draw_list,
        bb,
        col,
        bb.min.x,
        min(bb.min.x + g.style.color_marker_size, bb.max.x),
        rounding
    )
}

/**
 * RenderNavCursor: the navigation cursor's rectangle around an item, when it's the navigated one and the cursor shows.
 *
 * @param rounding Its corners' radius, in pixels; below 0 for the style's frame rounding.
 */
render_nav_cursor :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    flags : ImGuiNavRenderCursorFlags = ImGuiNavRenderCursorFlags_None,
    rounding : f32 = -1.0
) {
    if id != g.nav_id {
        return void
    }
    if !g.nav_cursor_visible && (flags & ImGuiNavRenderCursorFlags_AlwaysDraw) == 0 {
        return void
    }
    if id == g.last_item_data.id && (g.last_item_data.item_flags & ImGuiItemFlags_NoNav) != 0 {
        return void
    }

    /*
     * We don't early out on 'window->Flags & ImGuiWindowFlags_NoNavInputs' because it would be inconsistent with
     * other code directly checking NavCursorVisible. Instead we aim for NavCursorVisible to always be false.
     */
    window :: current_window_must(g)
    if window.dc.nav_hide_highlight_one_frame {
        return void
    }

    // Upstream's ImGuiNavRenderCursorFlags_NoRounding is obsolete, so not ported.
    corner := rounding
    if corner < 0 {
        corner = g.style.frame_rounding
    }

    display_rect := rect_clip_with(bb, window.clip_rect)
    scale_factor :: get_scale(g) // FIXME-DPI
    thickness :: im_trunc(max(cast[f32](2), 1.5 * scale_factor))
    if (flags & ImGuiNavRenderCursorFlags_Compact) != 0 {
        draw_list_add_rect(
            window.draw_list,
            display_rect.min,
            display_rect.max,
            get_color_u32(g, .NavCursor),
            corner,
            thickness
        )
    }
    else {
        distance :: im_trunc(3 + thickness * 0.5)
        rect_expand_vec2(&display_rect, f32.[distance, distance])
        fully_visible :: rect_contains_rect(&window.clip_rect, display_rect)
        if !fully_visible {
            draw_list_push_clip_rect(window.draw_list, display_rect.min, display_rect.max)
        }
        draw_list_add_rect(
            window.draw_list,
            display_rect.min,
            display_rect.max,
            get_color_u32(g, .NavCursor),
            corner,
            thickness
        )
        if !fully_visible {
            draw_list_pop_clip_rect(window.draw_list)
        }
    }
}

/**
 * RenderMouseCursor: a software mouse cursor drawn from the atlas's cursor shapes, into the foreground draw list of
 * each viewport it overlaps.
 *
 * @param base_pos The mouse's position, the cursor's hot spot, in screen coordinates.
 * @param base_scale Its size, 1 for the atlas's; each viewport's DPI scale multiplies it.
 * @param mouse_cursor_in Its shape; None (or out of range) draws the arrow.
 * @param col_fill Its inside's colour.
 * @param col_border Its outline's colour.
 * @param col_shadow Its shadow's colour, drawn 1 and 2 pixels to its right.
 */
render_mouse_cursor :: fn(
    g : ptr[mut ImGuiContext],
    base_pos : ImVec2,
    base_scale : f32,
    mouse_cursor_in : ImGuiMouseCursor,
    col_fill : u32,
    col_border : u32,
    col_shadow : u32
) {
    // We intentionally accept out of bound values.
    mouse_cursor := mouse_cursor_in
    // Upstream: ImGuiMouseCursor_None is -1, below the others; it's after them here
    if mouse_cursor == .None || cast[i32](mouse_cursor) >= ImGuiMouseCursor_COUNT {
        mouse_cursor = .Arrow
    }
    font_atlas :: g.draw_list_shared_data.font_atlas or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "ImGui: the draw lists' shared data has no font atlas")
            intrinsics.trap()
        }
    for viewport in g.viewports {
        /*
         * We scale cursor with current viewport/monitor, however Windows 10 for its own hardware cursor seems to be
         * using a different scale factor.
         */
        offset : ImVec2 = f32.[0.0, 0.0]
        size : ImVec2 = f32.[0.0, 0.0]
        uv_border : ImVec2[2]
        uv_fill : ImVec2[2]
        if !im_font_atlas_get_mouse_cursor_tex_data(font_atlas, mouse_cursor, &offset, &size, &uv_border, &uv_fill) {
            continue
        }
        pos :: base_pos - offset
        scale :: base_scale * viewport.dpi_scale
        cursor_rect :: ImRect.{pos, pos + f32.[size.x + 2, size.y + 2] * scale}
        if !rect_overlaps(viewport_p_get_main_rect(viewport), cursor_rect) {
            continue
        }
        draw_list :: get_viewport_bg_fg_draw_list(g, viewport, 1, "##Foreground") or_else compute[ptr[mut ImDrawList]] {
                assert(false, "ImGui: no foreground draw list")
                intrinsics.trap()
            }
        tex_ref :: font_atlas.tex_ref
        draw_list_push_texture(draw_list, tex_ref)
        draw_list_add_image(
            draw_list,
            tex_ref,
            pos + f32.[1, 0] * scale,
            pos + (f32.[1, 0] + size) * scale,
            uv_border[0],
            uv_border[1],
            col_shadow
        )
        draw_list_add_image(
            draw_list,
            tex_ref,
            pos + f32.[2, 0] * scale,
            pos + (f32.[2, 0] + size) * scale,
            uv_border[0],
            uv_border[1],
            col_shadow
        )
        draw_list_add_image(draw_list, tex_ref, pos, pos + size * scale, uv_border[0], uv_border[1], col_border)
        draw_list_add_image(draw_list, tex_ref, pos, pos + size * scale, uv_fill[0], uv_fill[1], col_fill)
        if mouse_cursor == .Wait || mouse_cursor == .Progress {
            a_min :: im_mod(cast[f32](g.time) * 5.0, 2.0 * IM_PI)
            a_max :: a_min + IM_PI * 1.65
            draw_list_path_arc_to(draw_list, pos + f32.[14, -1] * scale, 6.0 * scale, a_min, a_max)
            draw_list_path_stroke(draw_list, col_fill, 3.0 * scale)
        }
        draw_list_pop_texture(draw_list)
    }
}
