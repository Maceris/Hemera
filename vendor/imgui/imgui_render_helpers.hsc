package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section RENDER HELPERS. The text helpers draw through the spike's one-font atlas (g.atlas, and
 * draw_list_add_text_font's spike signature) until FONTS lands: upstream's draw with g.font through
 * ImDrawList::AddText. RenderTextWrapped and RenderTextEllipsis wait on that (AddText's wrap width,
 * ImFont::CalcTextSizeA and RenderChar), and RenderMouseCursor on the draw list's ImTextureRef and the atlas's mouse
 * cursor data.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_RENDER_HELPERS_PORTED :: false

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
    window :: get_current_window(g)
    bytes :: string_bytes(text)

    // Hide anything after a '##' string
    text_display_end :: if hide_text_after_hash { find_rendered_text_end(bytes) } else { bytes.count }
    if text_display_end == 0 {
        return void
    }

    draw_list_add_text_font(
        &window.draw_list,
        g.atlas,
        g.font_size,
        pos,
        get_color_u32(g, .Text),
        bytes[0..<text_display_end]
    )
    if g.log_enabled {
        log_rendered_text(g, &pos, string_of_bytes(bytes[0..<text_display_end]))
    }
}

/** RenderTextWrapped: text drawn wrapped at a width; waits on FONTS (AddText's wrap width). */
render_text_wrapped :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, text : string, wrap_width : f32) {
    not_ported("RenderTextWrapped isn't ported")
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
        case None => calc_text_size(g, text, false)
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
        fine_clip_rect :: f32.[clip_min.x, clip_min.y, clip_max.x, clip_max.y]
        font_render_text(draw_list, g.atlas, g.font_size, pos, col, fine_clip_rect, bytes, true)
    }
    else {
        draw_list_add_text_font(draw_list, g.atlas, g.font_size, pos, col, bytes)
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

    window :: get_current_window(g)
    shown :: string_of_bytes(bytes[0..<text_display_end])
    render_text_clipped_ex(g, &window.draw_list, pos_min, pos_max, shown, text_size_if_known, align, clip_rect)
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
/** RenderTextEllipsis: text cut with "..." when it doesn't fit; waits on FONTS (ImFont::CalcTextSizeA, RenderChar). */
render_text_ellipsis :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos_min : ImVec2,
    pos_max : ImVec2,
    ellipsis_max_x : f32,
    text : string,
    text_end_full : string,
    text_size_if_known : ptr[ImVec2]? = null
) {
    not_ported("RenderTextEllipsis isn't ported")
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
    window :: get_current_window(g)
    draw_list_add_rect_filled(&window.draw_list, p_min, p_max, fill_col, rounding)
    border_size :: g.style.frame_border_size
    if borders && border_size > 0 {
        draw_list_add_rect(
            &window.draw_list,
            p_min + f32.[1, 1],
            p_max + f32.[1, 1],
            get_color_u32(g, .BorderShadow),
            rounding,
            border_size
        )
        draw_list_add_rect(&window.draw_list, p_min, p_max, get_color_u32(g, .Border), rounding, border_size)
    }
}

/** RenderFrameBorder: the style's frame border (and its shadow) around a rectangle, when it has one. */
render_frame_border :: fn(g : ptr[mut ImGuiContext], p_min : ImVec2, p_max : ImVec2, rounding : f32 = 0.0) {
    window :: get_current_window(g)
    border_size :: g.style.frame_border_size
    if border_size > 0 {
        draw_list_add_rect(
            &window.draw_list,
            p_min + f32.[1, 1],
            p_max + f32.[1, 1],
            get_color_u32(g, .BorderShadow),
            rounding,
            border_size
        )
        draw_list_add_rect(&window.draw_list, p_min, p_max, get_color_u32(g, .Border), rounding, border_size)
    }
}

/** RenderColorComponentMarker: a strip of colour at a rectangle's left, the style's colour marker size wide. */
render_color_component_marker :: fn(g : ptr[mut ImGuiContext], bb : ImRect, col : u32, rounding : f32) {
    if bb.min.x + 1 >= bb.max.x {
        return void
    }
    window :: get_current_window(g)
    render_rect_filled_in_range_h(
        &window.draw_list,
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
    window :: get_current_window(g)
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
            &window.draw_list,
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
            draw_list_push_clip_rect(&window.draw_list, display_rect.min, display_rect.max)
        }
        draw_list_add_rect(
            &window.draw_list,
            display_rect.min,
            display_rect.max,
            get_color_u32(g, .NavCursor),
            corner,
            thickness
        )
        if !fully_visible {
            draw_list_pop_clip_rect(&window.draw_list)
        }
    }
}

/** RenderMouseCursor: a software mouse cursor drawn; waits on the draw list's ImTextureRef and the atlas's cursors. */
render_mouse_cursor :: fn(
    g : ptr[mut ImGuiContext],
    base_pos : ImVec2,
    base_scale : f32,
    mouse_cursor : ImGuiMouseCursor,
    col_fill : u32,
    col_border : u32,
    col_shadow : u32
) {
    not_ported("RenderMouseCursor isn't ported")
}
