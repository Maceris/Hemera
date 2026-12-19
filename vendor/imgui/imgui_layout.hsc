package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section LAYOUT
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LAYOUT_PORTED :: false

// [SECTION] LAYOUT

/** ItemSize: the cursor moved past an item, to the next line. */
item_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, text_baseline_y : f32 = -1.0) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    dc :: &window.dc
    offset_to_match_baseline_y :: if text_baseline_y >= 0 {
        max(cast[f32](0), dc.curr_line_text_base_offset - text_baseline_y)
    }
    else {
        cast[f32](0)
    }
    line_y1 :: if dc.is_same_line { dc.cursor_pos_prev_line.y } else { dc.cursor_pos.y }
    line_height :: max(dc.curr_line_size.y, dc.cursor_pos.y - line_y1 + size.y + offset_to_match_baseline_y)
    dc.cursor_pos_prev_line.x = dc.cursor_pos.x + size.x
    dc.cursor_pos_prev_line.y = line_y1
    dc.cursor_pos.x = im_trunc(window.pos.x + dc.indent_x)
    dc.cursor_pos.y = im_trunc(line_y1 + line_height + g.style.item_spacing.y)
    dc.cursor_max_pos.x = max(dc.cursor_max_pos.x, dc.cursor_pos_prev_line.x)
    dc.cursor_max_pos.y = max(dc.cursor_max_pos.y, dc.cursor_pos.y - g.style.item_spacing.y)
    dc.prev_line_size.y = line_height
    dc.curr_line_size.y = 0
    dc.prev_line_text_base_offset = max(dc.curr_line_text_base_offset, text_baseline_y)
    dc.curr_line_text_base_offset = 0
    dc.is_same_line = false
}

/*
 * Gets back to previous line and continue with horizontal layout
 * - offset_from_start_x == 0 : follow right after previous item (COMMON)
 * - offset_from_start_x != 0 : align to specified x position (relative to window/group left) // (UNCOMMON) READ WARNING
 *   BELOW
 * - spacing_w < 0            : use default spacing if offset_from_start_x == 0 (COMMON), no spacing if
 *   offset_from_start_x != 0
 * - spacing_w >= 0           : enforce spacing amount (COMMON)
 * WARNING CONFUSING LEGACY API DESIGN.
 * - When using offset_from_start_x != 0.0f the position is affected by group/columns.
 * - It's a unique legacy API thing, initially designed to allow passing hard-coded values e.g. SameLine(100).
 * - But it means the value are not compatible with neither window-local GetCursorPos() neither absolute
 *   GetCursorScreenPos().
 * - The way forward is likely that we will redesign low-level layout helper.
 * - Consider manipulating cursor position instead of using this if it gets confusing. See #9057 for details.
 */
/**
 * SameLine: the next item on the line just finished.
 *
 * @param offset_from_start_x Where it starts, from the window's left; 0 for right after the last item.
 * @param spacing_w_in The gap after the last item; below 0 for the style's.
 */
same_line :: fn(g : ptr[mut ImGuiContext], offset_from_start_x : f32 = 0.0, spacing_w_in : f32 = -1.0) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    dc :: &window.dc
    spacing_w := spacing_w_in
    if offset_from_start_x != 0 {
        if spacing_w < 0 {
            spacing_w = 0
        }
        dc.cursor_pos.x = window.pos.x + offset_from_start_x + spacing_w
        dc.cursor_pos.y = dc.cursor_pos_prev_line.y
    }
    else {
        if spacing_w < 0 {
            spacing_w = g.style.item_spacing.x
        }
        dc.cursor_pos.x = dc.cursor_pos_prev_line.x + spacing_w
        dc.cursor_pos.y = dc.cursor_pos_prev_line.y
    }
    dc.curr_line_size = dc.prev_line_size
    dc.curr_line_text_base_offset = dc.prev_line_text_base_offset
    dc.is_same_line = true
}

get_cursor_screen_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetCursorScreenPos isn't ported")
}

set_cursor_screen_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2) {
    not_ported("SetCursorScreenPos isn't ported")
}

/*
 * User generally sees positions in window coordinates. Internally we store CursorPos in absolute screen coordinates
 * because it is more convenient. Conversion happens as we pass the value to user, but it makes our naming convention
 * confusing because GetCursorPos() == (DC.CursorPos - window.Pos). May want to rename 'DC.CursorPos'.
 */
get_cursor_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetCursorPos isn't ported")
}

get_cursor_pos_x :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetCursorPosX isn't ported")
}

get_cursor_pos_y :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetCursorPosY isn't ported")
}

set_cursor_pos :: fn(g : ptr[mut ImGuiContext], local_pos : ImVec2) {
    not_ported("SetCursorPos isn't ported")
}

set_cursor_pos_x :: fn(g : ptr[mut ImGuiContext], x : f32) {
    not_ported("SetCursorPosX isn't ported")
}

set_cursor_pos_y :: fn(g : ptr[mut ImGuiContext], y : f32) {
    not_ported("SetCursorPosY isn't ported")
}

get_cursor_start_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetCursorStartPos isn't ported")
}

indent :: fn(g : ptr[mut ImGuiContext], indent_w : f32) {
    not_ported("Indent isn't ported")
}

unindent :: fn(g : ptr[mut ImGuiContext], indent_w : f32) {
    not_ported("Unindent isn't ported")
}

// Affect large frame+labels widgets only.
set_next_item_width :: fn(g : ptr[mut ImGuiContext], item_width : f32) {
    not_ported("SetNextItemWidth isn't ported")
}

// FIXME: Remove the == 0.0f behavior?
push_item_width :: fn(g : ptr[mut ImGuiContext], item_width : f32) {
    not_ported("PushItemWidth isn't ported")
}

push_multi_items_widths :: fn(g : ptr[mut ImGuiContext], components : i32, w_full : f32) {
    not_ported("PushMultiItemsWidths isn't ported")
}

pop_item_width :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopItemWidth isn't ported")
}

/*
 * Calculate default item width given value passed to PushItemWidth() or SetNextItemWidth().
 * The SetNextItemWidth() data is generally cleared/consumed by ItemAdd() or NextItemData.ClearFlags()
 */
calc_item_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("CalcItemWidth isn't ported")
}

/*
 * [Internal] Calculate full item size given user provided 'size' parameter and default width/height. Default width is
 * often == CalcItemWidth(). Those two functions CalcItemWidth vs CalcItemSize are awkwardly named because they are not
 * fully symmetrical. Note that only CalcItemWidth() is publicly exposed.
 * The 4.0f here may be changed to match CalcItemWidth() and/or BeginChild() (right now we have a mismatch which is
 * harmless but undesirable)
 */
/** CalcItemSize: a size asked for, 0 for the default's, below 0 for that far from the right edge. */
calc_item_size :: fn(g : ptr[mut ImGuiContext], size_arg : ImVec2, default_w : f32, default_h : f32) -> ImVec2 {
    window :: get_current_window(g)
    size := size_arg
    if size.x == 0 {
        size.x = default_w
    }
    else if size.x < 0 {
        size.x = max(
            window.pos.x + window.size.x - g.style.window_padding.x - window.dc.cursor_pos.x + size.x,
            cast[f32](4)
        )
    }
    if size.y == 0 {
        size.y = default_h
    }
    else if size.y < 0 {
        size.y = max(
            window.pos.y + window.size.y - g.style.window_padding.y - window.dc.cursor_pos.y + size.y,
            cast[f32](4)
        )
    }
    return size
}

get_text_line_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetTextLineHeight isn't ported")
}

get_text_line_height_with_spacing :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetTextLineHeightWithSpacing isn't ported")
}

get_frame_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetFrameHeight isn't ported")
}

get_frame_height_with_spacing :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetFrameHeightWithSpacing isn't ported")
}

get_content_region_avail :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetContentRegionAvail isn't ported")
}

/*
 * Lock horizontal starting position + capture group bounding box into one "item" (so you can use IsItemHovered() or
 * layout primitives such as SameLine() on whole group, etc.) Groups are currently a mishmash of functionalities which
 * should perhaps be clarified and separated. FIXME-OPT: Could we safely early out on ->SkipItems?
 */
begin_group :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("BeginGroup isn't ported")
}

end_group :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndGroup isn't ported")
}
