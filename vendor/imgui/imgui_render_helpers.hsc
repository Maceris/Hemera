package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section RENDER HELPERS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_RENDER_HELPERS_PORTED :: false

// [SECTION] RENDER HELPERS

/** FindRenderedTextEnd: a label up to its "##", which is hidden. */
find_rendered_text_end :: fn(text : u8[]) -> usize {
    at := cast[usize](0)
    loop {
        if text[at] == '#' && at + 1 < text.count && text[at + 1] == '#' {
            return at
        }
        at += 1
    }
    while at < text.count
    return text.count
}

/*
 * Internal ImGui functions to render text
 * RenderText***() functions calls ImDrawList::AddText() calls ImBitmapFont::RenderText()
 */
/** RenderText: text in the current window, its "##" part hidden. */
render_text :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, text : string) {
    bytes :: string_bytes(text)
    end :: find_rendered_text_end(bytes)
    if end == 0 {
        return void
    }
    draw_list_add_text_font(
        &get_current_window(g).draw_list,
        g.atlas,
        g.font_size,
        pos,
        get_color_u32(g, .Text),
        bytes[0..<end]
    )
}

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
render_text_clipped_ex :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos_min : ImVec2,
    pos_max : ImVec2,
    text : string,
    text_size_if_known : ptr[ImVec2],
    align : ImVec2,
    clip_rect : ptr[ImRect]
) {
    not_ported("RenderTextClippedEx isn't ported")
}

/**
 * RenderTextClipped: text aligned within a rectangle, cut to it or to a clip rectangle when it doesn't fit.
 *
 * @param align 0 to 1 across and down: 0 at the left or top, 0.5 in the middle.
 * @param clip_rect Where it's cut, or null for the rectangle it's in.
 */
render_text_clipped :: fn(
    g : ptr[mut ImGuiContext],
    pos_min : ImVec2,
    pos_max : ImVec2,
    text : string,
    align : ImVec2,
    clip_rect : ImRect?
) {
    bytes :: string_bytes(text)
    end :: find_rendered_text_end(bytes)
    if end == 0 {
        return void
    }
    shown :: bytes[0..<end]
    pos := pos_min
    measured :: font_calc_text_size_a(g.atlas, g.font_size, shown)
    text_size :: f32.[im_trunc(measured.x + 0.99999), measured.y]
    clip :: clip_rect or_else ImRect.{pos_min, pos_max}
    need_clipping := pos.x + text_size.x >= clip.max.x || pos.y + text_size.y >= clip.max.y
    if clip_rect != null {
        need_clipping = need_clipping || pos.x < clip.min.x || pos.y < clip.min.y
    }
    if align.x > 0 {
        pos.x = max(pos.x, pos.x + (pos_max.x - pos.x - text_size.x) * align.x)
    }
    if align.y > 0 {
        pos.y = max(pos.y, pos.y + (pos_max.y - pos.y - text_size.y) * align.y)
    }
    dl :: &get_current_window(g).draw_list
    col :: get_color_u32(g, .Text)
    if need_clipping {
        font_render_text(
            dl,
            g.atlas,
            g.font_size,
            pos,
            col,
            f32.[clip.min.x, clip.min.y, clip.max.x, clip.max.y],
            shown,
            true
        )
    }
    else {
        draw_list_add_text_font(dl, g.atlas, g.font_size, pos, col, shown)
    }
}

/*
 * Another overly complex function until we reorganize everything into a nice all-in-one helper.
 * This is made more complex because we have dissociated the layout rectangle (pos_min..pos_max) from 'ellipsis_max_x'
 * which may be beyond it. This is because in the context of tabs we selectively hide part of the text when the Close
 * Button appears, but we don't want the ellipsis to move. (BREAKING) On 2025/04/16 we removed the 'float clip_max_x'
 * parameters which was preceding 'float ellipsis_max' and was the same value for 99% of users.
 */
render_text_ellipsis :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos_min : ImVec2,
    pos_max : ImVec2,
    ellipsis_max_x : f32,
    text : string,
    text_end_full : string,
    text_size_if_known : ptr[ImVec2]
) {
    not_ported("RenderTextEllipsis isn't ported")
}

// Render a rectangle shaped with optional rounding and borders
/** RenderFrame: a filled frame, with a border when the style has one. */
render_frame :: fn(
    g : ptr[mut ImGuiContext],
    p_min : ImVec2,
    p_max : ImVec2,
    fill_col : u32,
    borders : bool = true,
    rounding : f32 = 0
) {
    dl :: &get_current_window(g).draw_list
    draw_list_add_rect_filled(dl, p_min, p_max, fill_col, rounding)
    border_size :: g.style.frame_border_size
    if borders && border_size > 0 {
        draw_list_add_rect(dl, p_min + 1, p_max + 1, get_color_u32(g, .BorderShadow), rounding, border_size)
        draw_list_add_rect(dl, p_min, p_max, get_color_u32(g, .Border), rounding, border_size)
    }
}

render_frame_border :: fn(g : ptr[mut ImGuiContext], p_min : ImVec2, p_max : ImVec2, rounding : f32) {
    not_ported("RenderFrameBorder isn't ported")
}

render_color_component_marker :: fn(g : ptr[mut ImGuiContext], bb : ImRect, col : u32, rounding : f32) {
    not_ported("RenderColorComponentMarker isn't ported")
}

render_nav_cursor :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    flags : ImGuiNavRenderCursorFlags,
    rounding : f32
) {
    not_ported("RenderNavCursor isn't ported")
}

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
