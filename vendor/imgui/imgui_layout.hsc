package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section LAYOUT. Upstream's GetContentRegionMax, GetWindowContentRegionMin and GetWindowContentRegionMax
 * are obsolete, so not ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LAYOUT_PORTED :: true

// [SECTION] LAYOUT

/*
 * Advance cursor given item size for layout.
 * Register minimum needed size so it can extend the bounding box used for auto-fit calculation.
 * See comments in ItemAdd() about how/why the size provided to ItemSize() vs ItemAdd() may often different.
 * THIS IS IN THE PERFORMANCE CRITICAL PATH.
 */
/**
 * ItemSize: the layout cursor moved past an item, to the start of the next line, and the window's contents grown to
 * hold it.
 *
 * @param size The item's size, in pixels.
 * @param text_baseline_y Where its text's baseline is from its top, to line it up with the line's other items; below 0
 *     for none.
 */
item_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, text_baseline_y : f32 = -1.0) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    /*
     * We increase the height in this function to accommodate for baseline offset.
     * In theory we should be offsetting the starting position (window.dc.cursor_pos), that will be the topic of a
     * larger refactor, but since ItemSize() is not yet an API that moves the cursor (to handle e.g. wrapping) enlarging
     * the height has the same effect.
     */
    offset_to_match_baseline_y :: if text_baseline_y >= 0 {
        max(cast[f32](0), window.dc.curr_line_text_base_offset - text_baseline_y)
    }
    else {
        cast[f32](0)
    }

    line_y1 :: if window.dc.is_same_line { window.dc.cursor_pos_prev_line.y } else { window.dc.cursor_pos.y }
    line_height :: max(
        window.dc.curr_line_size.y,
        window.dc.cursor_pos.y - line_y1 + size.y + offset_to_match_baseline_y
    )

    // Always align ourselves on pixel boundaries
    window.dc.cursor_pos_prev_line.x = window.dc.cursor_pos.x + size.x
    window.dc.cursor_pos_prev_line.y = line_y1
    window.dc.cursor_pos.x = im_trunc(window.pos.x + window.dc.indent.x + window.dc.columns_offset.x) // Next line
    window.dc.cursor_pos.y = im_trunc(line_y1 + line_height + g.style.item_spacing.y) // Next line
    window.dc.cursor_max_pos.x = max(window.dc.cursor_max_pos.x, window.dc.cursor_pos_prev_line.x)
    window.dc.cursor_max_pos.y = max(window.dc.cursor_max_pos.y, window.dc.cursor_pos.y - g.style.item_spacing.y)

    window.dc.prev_line_size.y = line_height
    window.dc.curr_line_size.y = 0
    window.dc.prev_line_text_base_offset = max(window.dc.curr_line_text_base_offset, text_baseline_y)
    window.dc.curr_line_text_base_offset = 0
    window.dc.is_same_line = false
    window.dc.is_set_pos = false

    // Horizontal layout mode
    if window.dc.layout_type == .Horizontal {
        same_line(g)
    }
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
 * SameLine: the next item on the line just finished, rather than below it.
 *
 * @param offset_from_start_x Where it starts, in pixels from the window's left (scrolled, and within the group and
 *     column); 0 for right after the last item.
 * @param spacing_w The gap before it, in pixels; below 0 for the style's item spacing after the last item, or none at
 *     an offset.
 */
same_line :: fn(g : ptr[mut ImGuiContext], offset_from_start_x : f32 = 0.0, spacing_w : f32 = -1.0) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    spacing := spacing_w
    if offset_from_start_x != 0 {
        if spacing < 0 {
            spacing = 0
        }
        window.dc.cursor_pos.x = window.pos.x
            - window.scroll.x
            + offset_from_start_x
            + spacing
            + window.dc.group_offset.x
            + window.dc.columns_offset.x
        window.dc.cursor_pos.y = window.dc.cursor_pos_prev_line.y
    }
    else {
        if spacing < 0 {
            spacing = g.style.item_spacing.x
        }
        window.dc.cursor_pos.x = window.dc.cursor_pos_prev_line.x + spacing
        window.dc.cursor_pos.y = window.dc.cursor_pos_prev_line.y
    }
    window.dc.curr_line_size = window.dc.prev_line_size
    window.dc.curr_line_text_base_offset = window.dc.prev_line_text_base_offset
    window.dc.is_same_line = true
}

/** GetCursorScreenPos: where the next item goes, in screen coordinates. */
get_cursor_screen_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    window :: get_current_window(g)
    return window.dc.cursor_pos
}

/** SetCursorScreenPos: where the next item goes, in screen coordinates. */
set_cursor_screen_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2) {
    window :: get_current_window(g)
    window.dc.cursor_pos = pos
    // window.dc.cursor_max_pos = ImMax(window.dc.cursor_max_pos, window.dc.cursor_pos);
    window.dc.is_set_pos = true
}

/*
 * User generally sees positions in window coordinates. Internally we store CursorPos in absolute screen coordinates
 * because it is more convenient. Conversion happens as we pass the value to user, but it makes our naming convention
 * confusing because GetCursorPos() == (DC.CursorPos - window.Pos). May want to rename 'DC.CursorPos'.
 */
/** GetCursorPos: where the next item goes, from the window's top left, scrolling included. */
get_cursor_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    window :: get_current_window(g)
    return window.dc.cursor_pos - window.pos + window.scroll
}

/** GetCursorPosX: get_cursor_pos's x. */
get_cursor_pos_x :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: get_current_window(g)
    return window.dc.cursor_pos.x - window.pos.x + window.scroll.x
}

/** GetCursorPosY: get_cursor_pos's y. */
get_cursor_pos_y :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: get_current_window(g)
    return window.dc.cursor_pos.y - window.pos.y + window.scroll.y
}

/** SetCursorPos: where the next item goes, from the window's top left, scrolling included. */
set_cursor_pos :: fn(g : ptr[mut ImGuiContext], local_pos : ImVec2) {
    window :: get_current_window(g)
    window.dc.cursor_pos = window.pos - window.scroll + local_pos
    // window.dc.cursor_max_pos = ImMax(window.dc.cursor_max_pos, window.dc.cursor_pos);
    window.dc.is_set_pos = true
}

/** SetCursorPosX: set_cursor_pos's x, leaving y. */
set_cursor_pos_x :: fn(g : ptr[mut ImGuiContext], x : f32) {
    window :: get_current_window(g)
    window.dc.cursor_pos.x = window.pos.x - window.scroll.x + x
    // window.dc.cursor_max_pos.x = ImMax(window.dc.cursor_max_pos.x, window.dc.cursor_pos.x);
    window.dc.is_set_pos = true
}

/** SetCursorPosY: set_cursor_pos's y, leaving x. */
set_cursor_pos_y :: fn(g : ptr[mut ImGuiContext], y : f32) {
    window :: get_current_window(g)
    window.dc.cursor_pos.y = window.pos.y - window.scroll.y + y
    // window.dc.cursor_max_pos.y = ImMax(window.dc.cursor_max_pos.y, window.dc.cursor_pos.y);
    window.dc.is_set_pos = true
}

/** GetCursorStartPos: where the window's first item went, from its top left. */
get_cursor_start_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    window :: get_current_window(g)
    return window.dc.cursor_start_pos - window.pos
}

/**
 * Indent: the items after this moved right, until Unindent.
 *
 * @param indent_w How far, in pixels; 0 for the style's indent spacing.
 */
indent :: fn(g : ptr[mut ImGuiContext], indent_w : f32 = 0.0) {
    window :: get_current_window(g)
    window.dc.indent.x += if indent_w != 0 { indent_w } else { g.style.indent_spacing }
    window.dc.cursor_pos.x = window.pos.x + window.dc.indent.x + window.dc.columns_offset.x
}

/**
 * Unindent: the items after this moved back left, as Indent moved them right.
 *
 * @param indent_w How far, in pixels; 0 for the style's indent spacing.
 */
unindent :: fn(g : ptr[mut ImGuiContext], indent_w : f32 = 0.0) {
    window :: get_current_window(g)
    window.dc.indent.x -= if indent_w != 0 { indent_w } else { g.style.indent_spacing }
    window.dc.cursor_pos.x = window.pos.x + window.dc.indent.x + window.dc.columns_offset.x
}

// Affect large frame+labels widgets only.
/**
 * SetNextItemWidth: the next item's width, for the widgets with a frame and a label.
 *
 * @param item_width In pixels when above 0; below 0, that far from the right of the space left; 0 for the default.
 */
set_next_item_width :: fn(g : ptr[mut ImGuiContext], item_width : f32) {
    g.next_item_data.has_flags |= ImGuiNextItemDataFlags_HasWidth
    g.next_item_data.width = item_width
}

// FIXME: Remove the == 0.0f behavior?
/**
 * PushItemWidth: the width of the items after this, the ones with a frame and a label, until PopItemWidth.
 *
 * @param item_width In pixels when above 0; below 0, that far from the right of the space left; 0 for the window's
 *     default.
 */
push_item_width :: fn(g : ptr[mut ImGuiContext], item_width : f32) {
    window :: get_current_window(g)
    array_add(&window.dc.item_width_stack, window.dc.item_width) // Backup current width
    window.dc.item_width = if item_width == 0 { window.dc.item_width_default } else { item_width }
    g.next_item_data.has_flags &= ~ImGuiNextItemDataFlags_HasWidth
}

/**
 * PushMultiItemsWidths: a width split between several items on one line, each a whole number of pixels and the gaps
 * between them the style's inner item spacing; each PopItemWidth gives the next one's.
 *
 * @param components How many items, at least 1.
 * @param w_full All of them, gaps included, in pixels.
 */
push_multi_items_widths :: fn(g : ptr[mut ImGuiContext], components : i32, w_full : f32) {
    window :: get_current_window(g)
    assert(components > 0, "PushMultiItemsWidths takes at least one component")
    style :: &g.style
    array_add(&window.dc.item_width_stack, window.dc.item_width) // Backup current width
    w_items :: w_full - style.item_inner_spacing.x * cast[f32](components - 1)
    prev_split := w_items
    for i in 1..<components #reverse {
        next_split :: im_trunc(w_items * cast[f32](i) / cast[f32](components))
        array_add(&window.dc.item_width_stack, max(prev_split - next_split, cast[f32](1)))
        prev_split = next_split
    }
    window.dc.item_width = max(prev_split, cast[f32](1))
    g.next_item_data.has_flags &= ~ImGuiNextItemDataFlags_HasWidth
}

/**
 * PopItemWidth: the item width PushItemWidth (or PushMultiItemsWidths) replaced back; an error (ErrorLog) when none.
 */
pop_item_width :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.dc.item_width_stack.count <= 0 {
        if error_log(g, "Calling PopItemWidth() too many times!") {
            assert(false, "Calling PopItemWidth() too many times!")
        }
        return void
    }
    window.dc.item_width = runtime.pop(&window.dc.item_width_stack)
}

/*
 * Calculate default item width given value passed to PushItemWidth() or SetNextItemWidth().
 * The SetNextItemWidth() data is generally cleared/consumed by ItemAdd() or NextItemData.ClearFlags()
 */
/** CalcItemWidth: the next item's width, in whole pixels, at least 1 when it's set from the right edge. */
calc_item_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: get_current_window(g)
    w := if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasWidth) != 0 {
        g.next_item_data.width
    }
    else {
        window.dc.item_width
    }
    if w < 0 {
        region_avail_x :: get_content_region_avail(g).x
        w = max(cast[f32](1), region_avail_x + w)
    }
    w = im_trunc(w)
    return w
}

/*
 * [Internal] Calculate full item size given user provided 'size' parameter and default width/height. Default width is
 * often == CalcItemWidth(). Those two functions CalcItemWidth vs CalcItemSize are awkwardly named because they are not
 * fully symmetrical. Note that only CalcItemWidth() is publicly exposed.
 * The 4.0f here may be changed to match CalcItemWidth() and/or BeginChild() (right now we have a mismatch which is
 * harmless but undesirable)
 */
/**
 * CalcItemSize: an item's size from the one asked for.
 *
 * @param size_arg Each of x and y: above 0, that many pixels; 0 for the default; below 0, that far from the right or
 *     bottom of the space left, at least 4.
 * @param default_w The width for an x of 0.
 * @param default_h The height for a y of 0.
 */
calc_item_size :: fn(g : ptr[mut ImGuiContext], size_arg : ImVec2, default_w : f32, default_h : f32) -> ImVec2 {
    size := size_arg
    avail : ImVec2
    if size.x < 0 || size.y < 0 {
        avail = get_content_region_avail(g)
    }

    if size.x == 0 {
        size.x = default_w
    }
    else if size.x < 0 {
        size.x = max(cast[f32](4), avail.x + size.x) // <-- size.x is negative here so we are subtracting
    }

    if size.y == 0 {
        size.y = default_h
    }
    else if size.y < 0 {
        size.y = max(cast[f32](4), avail.y + size.y) // <-- size.y is negative here so we are subtracting
    }

    return size
}

/** GetTextLineHeight: a line of text's height, the font's size, in pixels. */
get_text_line_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.font_size
}

/** GetTextLineHeightWithSpacing: a line of text's height and the style's item spacing under it, in pixels. */
get_text_line_height_with_spacing :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.font_size + g.style.item_spacing.y
}

/** GetFrameHeight: a framed widget's height, a line of text and the frame's padding above and below, in pixels. */
get_frame_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.font_size + g.style.frame_padding.y * 2
}

/** GetFrameHeightWithSpacing: get_frame_height and the style's item spacing under it, in pixels. */
get_frame_height_with_spacing :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.font_size + g.style.frame_padding.y * 2 + g.style.item_spacing.y
}

/**
 * GetContentRegionAvail: the space left from the cursor to the right and bottom of the window's contents (or the
 * column's or table cell's), in pixels.
 */
get_content_region_avail :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    window :: get_current_window(g)
    mx :: if window.dc.current_columns != null || g.current_table != null {
        window.work_rect.max
    }
    else {
        window.content_region_rect.max
    }
    return mx - window.dc.cursor_pos
}

/*
 * Lock horizontal starting position + capture group bounding box into one "item" (so you can use IsItemHovered() or
 * layout primitives such as SameLine() on whole group, etc.) Groups are currently a mishmash of functionalities which
 * should perhaps be clarified and separated. FIXME-OPT: Could we safely early out on ->SkipItems?
 */
/** BeginGroup: the items until EndGroup laid out from here, and then taken as one item. */
begin_group :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)

    array_resize(&g.group_stack, g.group_stack.count + 1)
    group_data :: &g.group_stack[g.group_stack.count - 1]
    group_data.window_id = window.id
    group_data.backup_cursor_pos = window.dc.cursor_pos
    group_data.backup_cursor_pos_prev_line = window.dc.cursor_pos_prev_line
    group_data.backup_cursor_max_pos = window.dc.cursor_max_pos
    group_data.backup_indent = window.dc.indent
    group_data.backup_group_offset = window.dc.group_offset
    group_data.backup_curr_line_size = window.dc.curr_line_size
    group_data.backup_curr_line_text_base_offset = window.dc.curr_line_text_base_offset
    group_data.backup_active_id_is_alive = g.active_id_is_alive
    group_data.backup_hovered_id_is_alive = g.hovered_id != 0
    group_data.backup_is_same_line = window.dc.is_same_line
    group_data.backup_any_id_has_been_edited_this_frame = g.any_id_has_been_edited_this_frame
    group_data.backup_deactivated_id_is_alive = g.deactivated_item_data.is_alive
    group_data.emit_item = true

    window.dc.group_offset.x = window.dc.cursor_pos.x - window.pos.x - window.dc.columns_offset.x
    window.dc.indent = window.dc.group_offset
    window.dc.cursor_max_pos = window.dc.cursor_pos
    window.dc.curr_line_size = f32.[0, 0]
    if g.log_enabled {
        g.log_line_pos_y = -FLT_MAX // To enforce a carriage return
    }
}

/** EndGroup: the items since BeginGroup taken as one item, its rectangle theirs, and the cursor moved past it. */
end_group :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    assert(g.group_stack.count > 0, "Mismatched BeginGroup()/EndGroup() calls")

    group_data :: g.group_stack[g.group_stack.count - 1]
    assert(group_data.window_id == window.id, "EndGroup() in wrong window?")

    if window.dc.is_set_pos {
        error_check_using_set_cursor_pos_to_extend_parent_boundaries(g)
    }

    // Include LastItemData.Rect.Max as a workaround for e.g. EndTable() undershooting with CursorMaxPos report. (#7543)
    group_max :: im_max_vec2(
        im_max_vec2(window.dc.cursor_max_pos, g.last_item_data.rect.max),
        group_data.backup_cursor_pos
    )
    group_bb :: ImRect.{group_data.backup_cursor_pos, group_max}
    window.dc.cursor_pos = group_data.backup_cursor_pos
    window.dc.cursor_pos_prev_line = group_data.backup_cursor_pos_prev_line
    window.dc.cursor_max_pos = im_max_vec2(group_data.backup_cursor_max_pos, group_bb.max)
    window.dc.indent = group_data.backup_indent
    window.dc.group_offset = group_data.backup_group_offset
    window.dc.curr_line_size = group_data.backup_curr_line_size
    window.dc.curr_line_text_base_offset = group_data.backup_curr_line_text_base_offset
    window.dc.is_same_line = group_data.backup_is_same_line
    if g.log_enabled {
        g.log_line_pos_y = -FLT_MAX // To enforce a carriage return
    }

    if !group_data.emit_item {
        _ = runtime.pop(&g.group_stack)
        return void
    }

    // FIXME: Incorrect, we should grab the base offset from the *first line* of the group but it is hard to obtain now.
    window.dc.curr_line_text_base_offset = max(
        window.dc.prev_line_text_base_offset,
        group_data.backup_curr_line_text_base_offset
    )
    item_size(g, rect_get_size(&group_bb))
    _ = item_add(g, group_bb, 0, null, ImGuiItemFlags_NoTabStop)

    /*
     * If the current ActiveId was declared within the boundary of our group, we copy it to LastItemId so
     * IsItemActive(), IsItemDeactivated() etc. will be functional on the entire group. It would be neater if we
     * replaced window.DC.LastItemId by e.g. 'bool LastItemIsActive', but would put a little more burden on individual
     * widgets. Also if you grep for LastItemId you'll notice it is only used in that context.
     * (The two tests not the same because ActiveIdIsAlive is an ID itself, in order to be able to handle ActiveId being
     * overwritten during the frame.)
     */
    group_contains_curr_active_id :: group_data.backup_active_id_is_alive != g.active_id
        && g.active_id_is_alive == g.active_id
        && g.active_id != 0
    group_contains_deactivated_id :: group_data.backup_deactivated_id_is_alive == false
        && g.deactivated_item_data.is_alive == true
    if group_contains_curr_active_id {
        g.last_item_data.id = g.active_id
    }
    else if group_contains_deactivated_id {
        g.last_item_data.id = g.deactivated_item_data.id
    }
    g.last_item_data.rect = group_bb

    // Forward Hovered flag
    group_contains_curr_hovered_id :: group_data.backup_hovered_id_is_alive == false && g.hovered_id != 0
    if group_contains_curr_hovered_id {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredWindow
    }

    // Forward Edited flag
    if g.any_id_has_been_edited_this_frame && !group_data.backup_any_id_has_been_edited_this_frame {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_Edited
    }

    // Forward Deactivated flag
    g.last_item_data.status_flags |= ImGuiItemStatusFlags_HasDeactivated
    if group_contains_deactivated_id {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_Deactivated
    }

    _ = runtime.pop(&g.group_stack)
    if g.debug_show_group_rects {
        draw_list_add_rect(&window.draw_list, group_bb.min, group_bb.max, im_col32(255, 0, 255, 255)) // [Debug]
    }
}

/** ImMax(ImVec2, ImVec2): each of two vectors' components, the larger; the port's, beside its users, for upstream's. */
im_max_vec2 :: fn(lhs : ImVec2, rhs : ImVec2) -> ImVec2 {
    return f32.[max(lhs.x, rhs.x), max(lhs.y, rhs.y)]
}
