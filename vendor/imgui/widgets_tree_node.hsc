package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: TreeNode, CollapsingHeader, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TREE_NODE_PORTED :: true

// [SECTION] Widgets: TreeNode, CollapsingHeader, etc.

/*
 * - TreeNode()
 * - TreeNodeV()
 * - TreeNodeEx()
 * - TreeNodeExV()
 * - TreeNodeStoreStackData() [Internal]
 * - TreeNodeBehavior() [Internal]
 * - TreePush()
 * - TreePop()
 * - GetTreeNodeToLabelSpacing()
 * - SetNextItemOpen()
 * - CollapsingHeader()
 */

/**
 * TreeNode(str_id, fmt, ...) and TreeNodeV: a tree node whose ID is str_id's and whose label is formatted.
 *
 * @param str_id Its ID within the window's ID stack; not shown.
 * @param format_string The label, in Hemera's format syntax; all of it is shown, a "##" in it included.
 * @return Whether it's open: when it is, its children follow and tree_pop ends them.
 */
tree_node_str :: fn(g : ptr[mut ImGuiContext], str_id : string, format_string : string, args : any...) -> bool {
    return tree_node_ex_str(g, str_id, 0, format_string, args)
}

/**
 * TreeNode(ptr_id, fmt, ...) and TreeNodeV: a tree node whose ID is a pointer's and whose label is formatted.
 *
 * @param ptr_id Its ID within the window's ID stack, as push_id_ptr hashes it; not shown.
 * @param format_string The label, in Hemera's format syntax; all of it is shown, a "##" in it included.
 * @return Whether it's open: when it is, its children follow and tree_pop ends them.
 */
tree_node_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr, format_string : string, args : any...) -> bool {
    return tree_node_ex_ptr(g, ptr_id, 0, format_string, args)
}

/**
 * TreeNode(label): a tree node, closed at first; clicking it toggles it.
 *
 * @param label Shown up to any "##", and its ID within the window.
 * @return Whether it's open: when it is, its children follow and tree_pop ends them. False in a window that skips
 *     its items.
 */
tree_node :: fn(g : ptr[mut ImGuiContext], label : string) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }
    id :: window_get_id(g, window, label)
    return tree_node_behavior(g, id, ImGuiTreeNodeFlags_None, label)
}

/**
 * TreeNodeEx(label, flags): a tree node with flags.
 *
 * @param label Shown up to any "##", and its ID within the window.
 * @param flags ImGuiTreeNodeFlags_: how it's drawn, opened and laid out.
 * @return Whether it's open: when it is and ImGuiTreeNodeFlags_NoTreePushOnOpen isn't set, its children follow and
 *     tree_pop ends them.
 */
tree_node_ex :: fn(g : ptr[mut ImGuiContext], label : string, flags : ImGuiTreeNodeFlags = 0) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }
    id :: window_get_id(g, window, label)
    return tree_node_behavior(g, id, flags, label)
}

/**
 * TreeNodeEx(str_id, flags, fmt, ...) and TreeNodeExV: tree_node_ex with its ID a string's and its label formatted.
 *
 * @param str_id Its ID within the window's ID stack; not shown.
 * @param format_string The label, in Hemera's format syntax; all of it is shown, a "##" in it included.
 */
tree_node_ex_str :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    flags : ImGuiTreeNodeFlags,
    format_string : string,
    args : any...
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    id :: window_get_id(g, window, str_id)
    label :: im_format_string_to_temp_buffer(g, format_string, args)
    return tree_node_behavior(g, id, flags, label, true)
}

/**
 * TreeNodeEx(ptr_id, flags, fmt, ...) and TreeNodeExV: tree_node_ex with its ID a pointer's and its label formatted.
 *
 * @param ptr_id Its ID within the window's ID stack, as push_id_ptr hashes it; not shown.
 * @param format_string The label, in Hemera's format syntax; all of it is shown, a "##" in it included.
 */
tree_node_ex_ptr :: fn(
    g : ptr[mut ImGuiContext],
    ptr_id : rawptr,
    flags : ImGuiTreeNodeFlags,
    format_string : string,
    args : any...
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    id :: window_get_id_ptr(g, window, ptr_id)
    label :: im_format_string_to_temp_buffer(g, format_string, args)
    return tree_node_behavior(g, id, flags, label, true)
}

/** The current window's state storage, which Begin sets: upstream trusts it's set. */
tree_node_state_storage :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiStorage] {
    return window.dc.state_storage or_else &window.state_storage
}

/*
 * I would like to design a more feature-full and generic API for this.
 * (cc: #3823, #9251, #7553, #6754, #5423, #2958, #2079, #1947, #1131, #722, #9569)
 */
/**
 * TreeNodeGetOpen: whether a tree node is open, as the current window's storage has it.
 *
 * @param storage_id Where its state is kept: its ID, or what set_next_item_storage_id gave it.
 * @param flags Its flags: a leaf is always open, and ImGuiTreeNodeFlags_DefaultOpen is what's read when nothing is
 *     stored.
 */
tree_node_get_open :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID, flags : ImGuiTreeNodeFlags) -> bool {
    if (flags & ImGuiTreeNodeFlags_Leaf) != 0 {
        return true
    }
    storage :: tree_node_state_storage(current_window_must(g))
    return storage_get_int(storage, storage_id, if (flags & ImGuiTreeNodeFlags_DefaultOpen) != 0 { 1 } else { 0 }) != 0
}

/** TreeNodeSetOpen: a tree node's open state stored in the current window's storage, under storage_id. */
tree_node_set_open :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID, is_open : bool) {
    storage :: tree_node_state_storage(current_window_must(g))
    storage_set_int(storage, storage_id, if is_open { 1 } else { 0 })
}

/**
 * TreeNodeUpdateNextOpen: whether the tree node being submitted is open, what set_next_item_open asked applied and
 * stored.
 *
 * @param storage_id Where its state is kept.
 * @param flags Its flags: a leaf is always open; ImGuiTreeNodeFlags_DefaultOpen when nothing is stored.
 */
tree_node_update_next_open :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID, flags : ImGuiTreeNodeFlags) -> bool {
    // Leaf node always open a new tree/id scope. If you never use it, add ImGuiTreeNodeFlags_NoTreePushOnOpen.
    if (flags & ImGuiTreeNodeFlags_Leaf) != 0 {
        return true
    }

    // We only write to the tree storage if the user clicks, or explicitly use the SetNextItemOpen function
    window :: current_window_must(g)
    storage :: tree_node_state_storage(window)

    is_open := false
    if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasOpen) != 0 {
        if (cast[u32](g.next_item_data.open_cond) & cast[u32](ImGuiCond.Always)) != 0 {
            is_open = g.next_item_data.open_val
            tree_node_set_open(g, storage_id, is_open)
        }
        else {
            /*
             * We treat ImGuiCond_Once and ImGuiCond_FirstUseEver the same because tree node state are not saved
             * persistently.
             */
            stored_value :: storage_get_int(storage, storage_id, -1)
            if stored_value == -1 {
                is_open = g.next_item_data.open_val
                tree_node_set_open(g, storage_id, is_open)
            }
            else {
                is_open = stored_value != 0
            }
        }
    }
    else {
        is_open = storage_get_int(
            storage,
            storage_id,
            if (flags & ImGuiTreeNodeFlags_DefaultOpen) != 0 { 1 } else { 0 }
        )
            != 0
    }

    /*
     * When logging is enabled, we automatically expand tree nodes (but *NOT* collapsing headers.. seems like sensible
     * behavior).
     * NB- If we are above max depth we still allow manually opened nodes to be logged.
     */
    if g.log_enabled
        && (flags & ImGuiTreeNodeFlags_NoAutoOpenOnLog) == 0
        && (window.dc.tree_depth - g.log_depth_ref) < g.log_depth_to_expand {
        is_open = true
    }

    return is_open
}

/*
 * Store ImGuiTreeNodeStackData for just submitted node.
 * Currently only supports 32 level deep. Easy to increase to e.g. 64.
 */
/** TreeNodeStoreStackData: what tree_pop needs of the node just submitted, pushed on g.tree_node_stack. */
tree_node_store_stack_data :: fn(g : ptr[mut ImGuiContext], flags : ImGuiTreeNodeFlags, x1 : f32) {
    window :: current_window_must(g)

    array_add(&g.tree_node_stack, ImGuiTreeNodeStackData.{})
    tree_node_data :: &g.tree_node_stack[g.tree_node_stack.count - 1]
    tree_node_data.id = g.last_item_data.id
    tree_node_data.tree_flags = flags
    tree_node_data.item_flags = g.last_item_data.item_flags
    tree_node_data.nav_rect = g.last_item_data.nav_rect

    /*
     * Initially I tried to latch value for GetColorU32(ImGuiCol_TreeLines) but it's not a good trade-off for very
     * large trees.
     */
    draw_lines :: (flags & (ImGuiTreeNodeFlags_DrawLinesFull | ImGuiTreeNodeFlags_DrawLinesToNodes)) != 0
    tree_node_data.draw_lines_x1 = if draw_lines { x1 + g.font_size * 0.5 + g.style.frame_padding.x } else { FLT_MAX }
    tree_node_data.draw_lines_table_column = -1
    if draw_lines {
        match g.current_table {
            case Some(table) => {
                tree_node_data.draw_lines_table_column = cast[ImGuiTableColumnIdx](table.current_column)
            }
            case None => {}
        }
    }
    tree_node_data.draw_lines_to_nodes_y2 = -FLT_MAX
    window.dc.tree_has_stack_data_depth_mask |= tree_node_get_depth_mask(window.dc.tree_depth)
    if (flags & ImGuiTreeNodeFlags_DrawLinesToNodes) != 0 {
        window.dc.tree_records_clipped_nodes_y2_mask |= tree_node_get_depth_mask(window.dc.tree_depth)
    }
}

TREE_NODE_MAX_DEPTH :: 32

/** TREE_NODE_GET_DEPTH_MASK: a tree depth's bit in the window's depth masks; 0 at or past TREE_NODE_MAX_DEPTH. */
tree_node_get_depth_mask :: fn(depth : i32) -> u32 {
    // A depth of -1 is past the maximum as an unsigned number, as upstream's cast makes it
    if depth < 0 || depth >= TREE_NODE_MAX_DEPTH {
        return 0
    }
    return cast[u32](1) << cast[u32](depth)
}

/**
 * TreeNodeBehavior: a tree node or collapsing header submitted, drawn, and toggled by a click; what TreeNode,
 * TreeNodeEx and CollapsingHeader share.
 *
 * Upstream takes a label_end, which when given shows all the label up to it, and when NULL shows it up to any "##";
 * label_is_whole says which here.
 *
 * @param id Its ID.
 * @param flags_arg ImGuiTreeNodeFlags_.
 * @param label What's shown.
 * @param label_is_whole Whether all of the label is shown, as upstream's formatted labels are; false to stop at a "##".
 * @return Whether it's open. When it is and ImGuiTreeNodeFlags_NoTreePushOnOpen isn't set, it's pushed on the tree
 *     (indented, its ID pushed), and tree_pop ends it.
 */
tree_node_behavior :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    flags_arg : ImGuiTreeNodeFlags,
    label : string,
    label_is_whole : bool = false
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    flags := flags_arg
    style :: &g.style

    // When not framed, we vertically increase height up to typical framed widget height
    is_framed :: (flags & ImGuiTreeNodeFlags_Framed) != 0
    is_leaf :: (flags & ImGuiTreeNodeFlags_Leaf) != 0
    // Framed leaf without bullet has left-adjusted text (#2159)
    is_framed_undecorated :: is_framed
        && (flags & (ImGuiTreeNodeFlags_Leaf | ImGuiTreeNodeFlags_Bullet)) == ImGuiTreeNodeFlags_Leaf
    use_frame_padding :: is_framed || (flags & ImGuiTreeNodeFlags_FramePadding) != 0
    padding :: if use_frame_padding {
        style.frame_padding
    }
    else {
        f32.[style.frame_padding.x, min(window.dc.curr_line_text_base_offset, style.frame_padding.y)]
    }

    label_bytes :: string_bytes(label)
    label_end :: if label_is_whole { label_bytes.count } else { find_rendered_text_end(label_bytes) }
    label_shown :: string_of_bytes(label_bytes[0..<label_end])
    label_size :: calc_text_size(g, label_shown, false)

    icon_width :: if is_framed_undecorated { padding.x } else { g.font_size + padding.x * 2 }
    // Collapsing arrow width + Spacing
    text_offset_x :: if is_framed { icon_width + padding.x } else { icon_width }
    // Latch before ItemSize changes it
    text_offset_y :: if use_frame_padding {
        max(style.frame_padding.y, window.dc.curr_line_text_base_offset)
    }
    else {
        window.dc.curr_line_text_base_offset
    }
    // Include collapsing arrow
    text_width :: icon_width + label_size.x + (if is_framed { padding.x * 2 } else { 0 })

    frame_height :: label_size.y + padding.y * 2
    span_all_columns :: (flags & ImGuiTreeNodeFlags_SpanAllColumns) != 0 && g.current_table != null
    span_all_columns_label :: (flags & ImGuiTreeNodeFlags_LabelSpanAllColumns) != 0 && g.current_table != null
    frame_bb := ImRect.{}
    frame_bb.min.x = if span_all_columns {
        window.parent_work_rect.min.x
    }
    else if (flags & ImGuiTreeNodeFlags_SpanFullWidth) != 0 {
        window.work_rect.min.x
    }
    else {
        window.dc.cursor_pos.x
    }
    frame_bb.max.x = if span_all_columns {
        window.parent_work_rect.max.x
    }
    else if (flags & ImGuiTreeNodeFlags_SpanLabelWidth) != 0 {
        window.dc.cursor_pos.x + text_width + padding.x
    }
    else {
        window.work_rect.max.x
    }
    frame_bb.min.y = window.dc.cursor_pos.y + (text_offset_y - padding.y)
    frame_bb.max.y = window.dc.cursor_pos.y + (text_offset_y - padding.y) + frame_height
    /*
     * if (display_frame) // Removed 2026/11/24
     * {
     *     const float outer_extend = IM_TRUNC(window->WindowPadding.x * 0.5f); // Framed header expand a little outside of current limits
     *     frame_bb.Min.x -= outer_extend;
     *     frame_bb.Max.x += outer_extend;
     * }
     */

    text_pos :: f32.[window.dc.cursor_pos.x + text_offset_x, window.dc.cursor_pos.y + text_offset_y]
    item_size(g, f32.[text_width, frame_height], padding.y)

    // For regular tree nodes, we arbitrary allow to click past 2 worth of ItemSpacing
    interact_bb := frame_bb
    if (flags
        & (ImGuiTreeNodeFlags_Framed
            | ImGuiTreeNodeFlags_SpanAvailWidth
            | ImGuiTreeNodeFlags_SpanFullWidth
            | ImGuiTreeNodeFlags_SpanLabelWidth
            | ImGuiTreeNodeFlags_SpanAllColumns))
        == 0 {
        interact_bb.max.x = frame_bb.min.x + text_width + (if label_size.x > 0 { style.item_spacing.x * 2 } else { 0 })
    }

    // Compute open and multi-select states before ItemAdd() as it clear NextItem data.
    storage_id :: if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasStorageID) != 0 {
        g.next_item_data.storage_id
    }
    else {
        id
    }
    is_open := tree_node_update_next_open(g, storage_id, flags)

    is_visible := false
    if span_all_columns || span_all_columns_label {
        /*
         * Modify ClipRect for the ItemAdd(), faster than doing a PushColumnsBackground/PushTableBackgroundChannel for
         * every Selectable..
         * FIXME: Investigate moving this to an item flag, along duplicate code in Selectable(). How to do optimally?
         */
        backup_clip_rect_min_x :: window.clip_rect.min.x
        backup_clip_rect_max_x :: window.clip_rect.max.x
        window.clip_rect.min.x = window.parent_work_rect.min.x
        window.clip_rect.max.x = window.parent_work_rect.max.x
        is_visible = item_add(g, interact_bb, id)
        window.clip_rect.min.x = backup_clip_rect_min_x
        window.clip_rect.max.x = backup_clip_rect_max_x
    }
    else {
        is_visible = item_add(g, interact_bb, id)
    }
    g.last_item_data.status_flags |= ImGuiItemStatusFlags_HasDisplayRect
    g.last_item_data.display_rect = frame_bb

    /*
     * If a NavLeft request is happening and ImGuiTreeNodeFlags_NavLeftJumpsToParent enabled:
     * Store data for the current depth to allow returning to this node from any child item.
     * For this purpose we essentially compare if g.NavIdIsAlive went from 0 to 1 between TreeNode() and TreePop().
     * It will become tempting to enable ImGuiTreeNodeFlags_NavLeftJumpsToParent by default or move it to ImGuiStyle.
     */
    store_tree_node_stack_data := false
    if (flags & ImGuiTreeNodeFlags_DrawLinesMask_) == 0 {
        flags |= g.style.tree_lines_flags
    }
    draw_tree_lines :: (flags & (ImGuiTreeNodeFlags_DrawLinesFull | ImGuiTreeNodeFlags_DrawLinesToNodes)) != 0
        && frame_bb.min.y < window.clip_rect.max.y
        && g.style.tree_lines_size > 0
    if (flags & ImGuiTreeNodeFlags_NoTreePushOnOpen) == 0 && window.dc.tree_depth < TREE_NODE_MAX_DEPTH {
        store_tree_node_stack_data = draw_tree_lines
        if (flags & ImGuiTreeNodeFlags_NavLeftJumpsToParent) != 0 && !g.nav_id_is_alive {
            if g.nav_move_dir == .Left && g.nav_window == window && nav_move_request_but_no_result_yet(g) {
                store_tree_node_stack_data = true
            }
        }
    }

    if !is_visible {
        if (flags & ImGuiTreeNodeFlags_DrawLinesToNodes) != 0 {
            tree_depth_mask :: tree_node_get_depth_mask(window.dc.tree_depth - 1)
            if (window.dc.tree_records_clipped_nodes_y2_mask & tree_depth_mask) != 0 {
                // Bounds: the mask's bit is set only with a node's data pushed on g.tree_node_stack
                if g.tree_node_stack.count == 0 {
                    intrinsics.trap()
                }
                parent_data :: &g.tree_node_stack[g.tree_node_stack.count - 1]
                // Don't need to aim to mid Y position as we are clipped anyway.
                parent_data.draw_lines_to_nodes_y2 = max(parent_data.draw_lines_to_nodes_y2, window.dc.cursor_pos.y)
                if frame_bb.min.y >= window.clip_rect.max.y {
                    // Done
                    window.dc.tree_records_clipped_nodes_y2_mask &= ~tree_depth_mask
                }
            }
        }
        if is_open && store_tree_node_stack_data {
            // Call before TreePushOverrideID()
            tree_node_store_stack_data(g, flags, text_pos.x - text_offset_x)
        }
        if is_open && (flags & ImGuiTreeNodeFlags_NoTreePushOnOpen) == 0 {
            tree_push_override_id(g, id)
        }
        imgui_test_engine_item_info(
            g,
            g.last_item_data.id,
            label,
            g.last_item_data.status_flags
                | (if is_leaf { 0 } else { ImGuiItemStatusFlags_Openable })
                | (if is_open { ImGuiItemStatusFlags_Opened } else { 0 })
        )
        return is_open
    }

    if span_all_columns || span_all_columns_label {
        // Until Tables: Drawing is ported
        if TABLES_DRAWING_PORTED {
            table_push_background_channel(g)
        }
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_HasClipRect
        g.last_item_data.clip_rect = window.clip_rect
    }

    button_flags := cast[ImGuiButtonFlags](ImGuiTreeNodeFlags_None)
    if (flags & ImGuiTreeNodeFlags_AllowOverlap) != 0
        || (g.last_item_data.item_flags & ImGuiItemFlags_AllowOverlap) != 0 {
        button_flags |= ImGuiButtonFlags_AllowOverlap
    }
    if !is_leaf {
        button_flags |= ImGuiButtonFlags_PressedOnDragDropHold
    }

    /*
     * We allow clicking on the arrow section with keyboard modifiers held, in order to easily
     * allow browsing a tree while preserving selection with code implementing multi-selection patterns.
     * When clicking on the rest of the tree node we always disallow keyboard modifiers.
     */
    arrow_hit_x1 :: (text_pos.x - text_offset_x) - style.touch_extra_padding.x
    arrow_hit_x2 :: (text_pos.x - text_offset_x) + (g.font_size + padding.x * 2) + style.touch_extra_padding.x
    is_mouse_x_over_arrow :: g.io.mouse_pos.x >= arrow_hit_x1 && g.io.mouse_pos.x < arrow_hit_x2

    is_multi_select :: (g.last_item_data.item_flags & ImGuiItemFlags_IsMultiSelect) != 0
    // We absolutely need to distinguish open vs select so _OpenOnArrow comes by default
    if is_multi_select {
        flags |= if (flags & ImGuiTreeNodeFlags_OpenOnMask_) == 0 {
            ImGuiTreeNodeFlags_OpenOnArrow | ImGuiTreeNodeFlags_OpenOnDoubleClick
        }
        else {
            ImGuiTreeNodeFlags_OpenOnArrow
        }
    }

    /*
     * Open behaviors can be altered with the _OpenOnArrow and _OnOnDoubleClick flags.
     * Some alterations have subtle effects (e.g. toggle on MouseUp vs MouseDown events) due to requirements for
     * multi-selection and drag and drop support.
     * - Single-click on label = Toggle on MouseUp (default, when _OpenOnArrow=0)
     * - Single-click on arrow = Toggle on MouseDown (when _OpenOnArrow=0)
     * - Single-click on arrow = Toggle on MouseDown (when _OpenOnArrow=1)
     * - Double-click on label = Toggle on MouseDoubleClick (when _OpenOnDoubleClick=1)
     * - Double-click on arrow = Toggle on MouseDoubleClick (when _OpenOnDoubleClick=1 and _OpenOnArrow=0)
     * It is rather standard that arrow clicks react on Down rather than Up.
     * We set ImGuiButtonFlags_PressedOnClickRelease on OpenOnDoubleClick because we want the item to be active on the
     * initial MouseDown in order for drag and drop to work.
     */
    if is_mouse_x_over_arrow {
        button_flags |= ImGuiButtonFlags_PressedOnClick
    }
    else if (flags & ImGuiTreeNodeFlags_OpenOnDoubleClick) != 0 {
        button_flags |= ImGuiButtonFlags_PressedOnClickRelease | ImGuiButtonFlags_PressedOnDoubleClick
    }
    else {
        button_flags |= ImGuiButtonFlags_PressedOnClickRelease
    }
    if (flags & ImGuiTreeNodeFlags_NoNavFocus) != 0 {
        button_flags |= ImGuiButtonFlags_NoNavFocus
    }

    selected := (flags & ImGuiTreeNodeFlags_Selected) != 0
    was_selected :: selected

    // Multi-selection support (header)
    if is_multi_select {
        // Until Widgets: Multi-Select support is ported
        if WIDGETS_MULTI_SELECT_PORTED {
            // Handle multi-select + alter button flags for it
            multi_select_item_header(g, id, &selected, &button_flags)
        }
        if is_mouse_x_over_arrow {
            button_flags = (button_flags | ImGuiButtonFlags_PressedOnClick) & ~ImGuiButtonFlags_PressedOnClickRelease
        }
    }
    else {
        if window != g.hovered_window || !is_mouse_x_over_arrow {
            button_flags |= ImGuiButtonFlags_NoKeyModsAllowed
        }
    }

    hovered := false
    held := false
    pressed := button_behavior_flags(g, interact_bb, id, &hovered, &held, button_flags)
    toggled := false
    if !is_leaf {
        if pressed && g.drag_drop_hold_just_pressed_id != id {
            if (flags & ImGuiTreeNodeFlags_OpenOnMask_) == 0 || (g.nav_activate_id == id && !is_multi_select) {
                // Single click
                toggled = true
            }
            if (flags & ImGuiTreeNodeFlags_OpenOnArrow) != 0 {
                // Lightweight equivalent of IsMouseHoveringRect() since ButtonBehavior() already did the job
                toggled = toggled || (is_mouse_x_over_arrow && !g.nav_highlight_item_under_nav)
            }
            if (flags & ImGuiTreeNodeFlags_OpenOnDoubleClick) != 0 && g.io.mouse_clicked_count[0] == 2 {
                // Double click
                toggled = true
            }
        }
        else if pressed && g.drag_drop_hold_just_pressed_id == id {
            assert((button_flags & ImGuiButtonFlags_PressedOnDragDropHold) != 0, "a drag and drop hold press")
            if !is_open {
                /*
                 * When using Drag and Drop "hold to open" we keep the node highlighted after opening, but never close
                 * it again.
                 */
                toggled = true
            }
            else {
                // Cancel press so it doesn't trigger selection.
                pressed = false
            }
        }

        if g.nav_id == id && g.nav_move_dir == .Left && is_open {
            toggled = true
            nav_clear_preferred_pos_for_axis(g, .X)
            nav_move_request_cancel(g)
        }
        // If there's something upcoming on the line we may want to give it the priority?
        if g.nav_id == id && g.nav_move_dir == .Right && !is_open {
            toggled = true
            nav_clear_preferred_pos_for_axis(g, .X)
            nav_move_request_cancel(g)
        }

        if toggled {
            is_open = !is_open
            storage_set_int(tree_node_state_storage(window), storage_id, if is_open { 1 } else { 0 })
            g.last_item_data.status_flags |= ImGuiItemStatusFlags_ToggledOpen
        }
    }

    // Multi-selection support (footer)
    if is_multi_select {
        // Until Widgets: Multi-Select support is ported
        if WIDGETS_MULTI_SELECT_PORTED {
            pressed_copy := pressed && !toggled
            multi_select_item_footer(g, id, &selected, &pressed_copy, ImGuiMultiSelectFlags_None)
        }
        // Until Keyboard/Gamepad Navigation is ported
        if pressed && IMGUI_NAVIGATION_PORTED {
            set_nav_id(g, id, window.dc.nav_layer_current, g.current_focus_scope_id, interact_bb)
        }
    }

    if selected != was_selected {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_ToggledSelection
    }

    // Render
    {
        text_col :: get_color_u32(g, .Text)
        nav_render_cursor_flags := ImGuiNavRenderCursorFlags_Compact
        if is_multi_select {
            // Always show the nav rectangle
            nav_render_cursor_flags |= ImGuiNavRenderCursorFlags_AlwaysDraw
        }
        arrow_dir :: if !is_open {
            ImGuiDir.Right
        }
        else if (flags & ImGuiTreeNodeFlags_UpsideDownArrow) != 0 {
            ImGuiDir.Up
        }
        else {
            ImGuiDir.Down
        }
        bg_col :: get_color_u32(
            g,
            if held && hovered {
                ImGuiCol.HeaderActive
            }
            else if hovered {
                ImGuiCol.HeaderHovered
            }
            else {
                ImGuiCol.Header
            }
        )
        if is_framed {
            // Framed type
            render_frame(g, frame_bb.min, frame_bb.max, bg_col, true, style.frame_rounding)
            render_nav_cursor(g, frame_bb, id, nav_render_cursor_flags)
            if span_all_columns && !span_all_columns_label {
                // Until Tables: Drawing is ported
                if TABLES_DRAWING_PORTED {
                    table_pop_background_channel(g)
                }
            }
            if (flags & ImGuiTreeNodeFlags_Bullet) != 0 {
                render_bullet(
                    window.draw_list,
                    f32.[text_pos.x - text_offset_x * 0.60, text_pos.y + g.font_size * 0.5],
                    text_col
                )
            }
            else if !is_leaf {
                render_arrow(
                    g,
                    window.draw_list,
                    f32.[text_pos.x - text_offset_x + padding.x, text_pos.y],
                    text_col,
                    arrow_dir,
                    1.0
                )
            }
            if (flags & ImGuiTreeNodeFlags_ClipLabelForTrailingButton) != 0 {
                frame_bb.max.x -= g.font_size + style.frame_padding.x
            }
            if g.log_enabled {
                log_set_next_text_decoration(g, "###", "###")
            }
        }
        else {
            // Unframed typed for tree nodes
            if hovered || selected {
                render_frame(g, frame_bb.min, frame_bb.max, bg_col, false, 0)
            }
            render_nav_cursor(g, frame_bb, id, nav_render_cursor_flags, 0)
            if span_all_columns && !span_all_columns_label {
                // Until Tables: Drawing is ported
                if TABLES_DRAWING_PORTED {
                    table_pop_background_channel(g)
                }
            }
            if (flags & ImGuiTreeNodeFlags_Bullet) != 0 {
                render_bullet(
                    window.draw_list,
                    f32.[text_pos.x - text_offset_x * 0.5, text_pos.y + g.font_size * 0.5],
                    text_col
                )
            }
            else if !is_leaf {
                render_arrow(
                    g,
                    window.draw_list,
                    f32.[text_pos.x + g.font_size * 0.15 - text_offset_x + padding.x, text_pos.y + g.font_size * 0.15],
                    text_col,
                    arrow_dir,
                    0.70
                )
            }
            if g.log_enabled {
                log_set_next_text_decoration(g, ">", "")
            }
        }

        if draw_tree_lines {
            tree_node_draw_line_to_child_node(
                g,
                f32.[text_pos.x - text_offset_x + padding.x, text_pos.y + g.font_size * 0.5]
            )
        }

        // Label
        if is_framed {
            /*
             * Upstream passes label_end, so a formatted label shows past a "##"; render_text_clipped always stops at
             * one, so a framed node's formatted label is cut there.
             */
            render_text_clipped(g, text_pos, frame_bb.max, label_shown, &label_size)
        }
        else {
            render_text(g, text_pos, label_shown, false)
        }

        if span_all_columns_label {
            // Until Tables: Drawing is ported
            if TABLES_DRAWING_PORTED {
                table_pop_background_channel(g)
            }
        }
    }

    if is_open && store_tree_node_stack_data {
        // Call before TreePushOverrideID()
        tree_node_store_stack_data(g, flags, text_pos.x - text_offset_x)
    }
    if is_open && (flags & ImGuiTreeNodeFlags_NoTreePushOnOpen) == 0 {
        // Could use TreePush(label) but this avoid computing twice
        tree_push_override_id(g, id)
    }

    imgui_test_engine_item_info(
        g,
        id,
        label,
        g.last_item_data.status_flags
            | (if is_leaf { 0 } else { ImGuiItemStatusFlags_Openable })
            | (if is_open { ImGuiItemStatusFlags_Opened } else { 0 })
    )
    return is_open
}

/*
 * Draw horizontal line from our parent node
 * This is only called for visible child nodes so we are not too fussy anymore about performances
 */
/** TreeNodeDrawLineToChildNode: the tree line from the parent node's vertical line across to target_pos. */
tree_node_draw_line_to_child_node :: fn(g : ptr[mut ImGuiContext], target_pos : ImVec2) {
    window :: current_window_must(g)
    if (window.dc.tree_has_stack_data_depth_mask & tree_node_get_depth_mask(window.dc.tree_depth - 1)) == 0 {
        return void
    }

    /*
     * FIXME: Could this be simplified using new stroke flags?
     * Bounds: the mask's bit is set only with a node's data pushed on g.tree_node_stack
     */
    if g.tree_node_stack.count == 0 {
        intrinsics.trap()
    }
    parent_data :: &g.tree_node_stack[g.tree_node_stack.count - 1]
    half_size :: g.style.tree_lines_size * 0.5
    // Draw line centered at X1, but snap to pixels boundary.
    x1 := im_trunc(parent_data.draw_lines_x1 - half_size) + half_size
    x2 :: im_trunc(target_pos.x - g.style.item_inner_spacing.x)
    y :: im_trunc(target_pos.y - half_size) + half_size
    rounding :: if g.style.tree_lines_rounding > 0 { min(x2 - x1, g.style.tree_lines_rounding) } else { 0 }
    parent_data.draw_lines_to_nodes_y2 = max(parent_data.draw_lines_to_nodes_y2, y - rounding)
    if x1 >= x2 {
        return void
    }
    if rounding > 0 && rounding > half_size {
        x1 += rounding
        draw_list_path_arc_to_fast(window.draw_list, f32.[x1, y - rounding], rounding, 6, 3)
        if x1 < x2 {
            draw_list_path_line_to(window.draw_list, f32.[x2, y])
        }
        draw_list_path_stroke(window.draw_list, get_color_u32(g, .TreeLines), g.style.tree_lines_size)
    }
    else {
        /*
         * We use AddLine() instead of AddLineH() as we provide coordinates for line center,
         * in order to make the code use same coordinates for both rounded and non-rounded version. (FIXME-OPT)
         */
        // Avoid overdraw
        x1 += half_size
        draw_list_add_line(
            window.draw_list,
            f32.[x1, y],
            f32.[x2, y],
            get_color_u32(g, .TreeLines),
            g.style.tree_lines_size
        )
    }
}

// Draw vertical line of the hierarchy
/** TreeNodeDrawLineToTreePop: a node's vertical tree line, from below it down to its last child or the cursor. */
tree_node_draw_line_to_tree_pop :: fn(g : ptr[mut ImGuiContext], data : ptr[ImGuiTreeNodeStackData]) {
    window :: current_window_must(g)
    y1 :: max(data.nav_rect.max.y, window.clip_rect.min.y)
    y2 := data.draw_lines_to_nodes_y2
    if (data.tree_flags & ImGuiTreeNodeFlags_DrawLinesFull) != 0 {
        y2_full := window.dc.cursor_pos.y
        match g.current_table {
            case Some(table) => {
                y2_full = max(table.row_pos_y2, y2_full)
            }
            case None => {}
        }
        y2_full = im_trunc(y2_full - g.style.item_spacing.y - g.font_size * 0.5)
        // FIXME: threshold to use ToNodes Y2 instead of Full Y2 when close by ItemSpacing.y
        if y2 + (g.style.item_spacing.y + g.style.tree_lines_rounding) < y2_full {
            y2 = y2_full
        }
    }
    y2 = min(y2, window.clip_rect.max.y)
    if y2 <= y1 {
        return void
    }
    // Draw line centered at X1, but snap to pixels boundary.
    x :: im_trunc(data.draw_lines_x1 - g.style.tree_lines_size * 0.5) + g.style.tree_lines_size * 0.5
    if data.draw_lines_table_column != -1 {
        // Until Tables: Drawing is ported
        if TABLES_DRAWING_PORTED {
            table_push_column_channel(g, cast[i32](data.draw_lines_table_column))
        }
    }

    // We use AddLine() instead of AddLineV() as we provide coordinates for line center (FIXME-OPT)
    draw_list_add_line(
        window.draw_list,
        f32.[x, y1],
        f32.[x, y2],
        get_color_u32(g, .TreeLines),
        g.style.tree_lines_size
    )
    if data.draw_lines_table_column != -1 {
        // Until Tables: Drawing is ported
        if TABLES_DRAWING_PORTED {
            table_pop_column_channel(g)
        }
    }
}

/** TreePush(str_id): indented a level and str_id's ID pushed, as an open tree node does; tree_pop ends it. */
tree_push :: fn(g : ptr[mut ImGuiContext], str_id : string) {
    window :: get_current_window(g)
    indent(g)
    window.dc.tree_depth += 1
    push_id(g, str_id)
}

/** TreePush(ptr_id): indented a level and a pointer's ID pushed, as an open tree node does; tree_pop ends it. */
tree_push_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr) {
    window :: get_current_window(g)
    indent(g)
    window.dc.tree_depth += 1
    push_id_ptr(g, ptr_id)
}

/** TreePushOverrideID: indented a level and an ID pushed as it is; tree_pop ends it. */
tree_push_override_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    window :: current_window_must(g)
    indent(g)
    window.dc.tree_depth += 1
    push_override_id(g, id)
}

/** TreePop: a tree level ended: unindented, its ID popped, and its tree lines drawn. */
tree_pop :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    unindent(g)

    window.dc.tree_depth -= 1
    tree_depth_mask :: tree_node_get_depth_mask(window.dc.tree_depth)
    if (window.dc.tree_has_stack_data_depth_mask & tree_depth_mask) != 0 {
        // Bounds: the mask's bit is set only with a node's data pushed on g.tree_node_stack
        if g.tree_node_stack.count == 0 || window.id_stack.count == 0 {
            intrinsics.trap()
        }
        data :: &g.tree_node_stack[g.tree_node_stack.count - 1]
        assert(data.id == window.id_stack[window.id_stack.count - 1], "the tree node's ID is the ID stack's top")

        // Handle Left arrow to move to parent tree node (when ImGuiTreeNodeFlags_NavLeftJumpsToParent is enabled)
        if (data.tree_flags & ImGuiTreeNodeFlags_NavLeftJumpsToParent) != 0 {
            if g.nav_id_is_alive
                && g.nav_move_dir == .Left
                && g.nav_window == window
                && nav_move_request_but_no_result_yet(g) {
                nav_move_request_resolve_with_past_tree_node(g, &g.nav_move_result_local, data)
            }
        }

        // Draw hierarchy lines
        if data.draw_lines_x1 != FLT_MAX && window.dc.cursor_pos.y >= window.clip_rect.min.y {
            tree_node_draw_line_to_tree_pop(g, data)
        }

        _ = runtime.pop(&g.tree_node_stack)
        window.dc.tree_has_stack_data_depth_mask &= ~tree_depth_mask
        window.dc.tree_records_clipped_nodes_y2_mask &= ~tree_depth_mask
    }

    /*
     * There should always be 1 element in the IDStack (pushed during window creation). If this triggers you called
     * TreePop/PopID too much.
     */
    assert(window.id_stack.count > 1, "TreePop() called too many times")
    pop_id(g)
}

// Horizontal distance preceding label when using TreeNode() or Bullet()
/** GetTreeNodeToLabelSpacing: the font size and two frame paddings, in pixels. */
get_tree_node_to_label_spacing :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.font_size + (g.style.frame_padding.x * 2)
}

// Set next TreeNode/CollapsingHeader open state.
/**
 * SetNextItemOpen: the next tree node or collapsing header opened or closed.
 *
 * @param cond When: ImGuiCond.None or .Always every time; .Once and .FirstUseEver only when nothing is stored for it.
 */
set_next_item_open :: fn(g : ptr[mut ImGuiContext], is_open : bool, cond : ImGuiCond = .None) {
    if current_window_must(g).skip_items {
        return void
    }
    g.next_item_data.has_flags |= ImGuiNextItemDataFlags_HasOpen
    g.next_item_data.open_val = is_open
    g.next_item_data.open_cond = cast[u8](if cond != .None { cond } else { .Always })
}

// Set next TreeNode/CollapsingHeader storage id.
/** SetNextItemStorageID: where the next tree node or collapsing header keeps its open state, in place of its ID. */
set_next_item_storage_id :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID) {
    if current_window_must(g).skip_items {
        return void
    }
    g.next_item_data.has_flags |= ImGuiNextItemDataFlags_HasStorageID
    g.next_item_data.storage_id = storage_id
}

/*
 * CollapsingHeader returns true when opened but do not indent nor push into the ID stack (because of the
 * ImGuiTreeNodeFlags_NoTreePushOnOpen flag). This is basically the same as calling TreeNodeEx(label,
 * ImGuiTreeNodeFlags_CollapsingHeader). You can remove the _NoTreePushOnOpen flag if you want behavior closer to normal
 * TreeNode().
 */
/**
 * CollapsingHeader(label, flags): a framed header, full width, that opens and closes on a click.
 *
 * @param label Shown up to any "##", and its ID within the window.
 * @return Whether it's open. Nothing is pushed: no tree_pop follows.
 */
collapsing_header :: fn(g : ptr[mut ImGuiContext], label : string, flags : ImGuiTreeNodeFlags = 0) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }
    id :: window_get_id(g, window, label)
    return tree_node_behavior(g, id, flags | ImGuiTreeNodeFlags_CollapsingHeader, label)
}

/*
 * p_visible == NULL                        : regular collapsing header
 * p_visible != NULL && *p_visible == true  : show a small close button on the corner of the header, clicking the button
 * will set *p_visible = false
 * p_visible != NULL && *p_visible == false : do not show the header at all
 * Do not mistake this with the Open state of the header itself, which you can adjust with SetNextItemOpen() or
 * ImGuiTreeNodeFlags_DefaultOpen.
 */
/**
 * CollapsingHeader(label, p_visible, flags): a collapsing header with a close button.
 *
 * @param p_visible Null for no close button. Otherwise it's only shown while true, with a close button at its right
 *     that sets it false.
 * @return Whether it's open; false when it isn't shown.
 */
collapsing_header_bool_ptr :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    p_visible : ptr[mut bool]?,
    flags_arg : ImGuiTreeNodeFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    match p_visible {
        case Some(visible) => {
            if !visible^ {
                return false
            }
        }
        case None => {}
    }

    id :: window_get_id(g, window, label)
    flags := flags_arg | ImGuiTreeNodeFlags_CollapsingHeader
    if p_visible != null {
        flags |= ImGuiTreeNodeFlags_AllowOverlap | ImGuiTreeNodeFlags_ClipLabelForTrailingButton
    }
    is_open :: tree_node_behavior(g, id, flags, label)
    match p_visible {
        case Some(visible) => {
            /*
             * Create a small overlapping close button
             * FIXME: We can evolve this into user accessible helpers to add extra buttons on title bars, headers, etc.
             * FIXME: CloseButton can overlap into text, need find a way to clip the text somehow.
             */
            last_item_backup :: g.last_item_data
            button_size :: g.font_size
            button_x :: max(
                g.last_item_data.rect.min.x,
                g.last_item_data.rect.max.x - g.style.frame_padding.x - button_size
            )
            button_y :: g.last_item_data.rect.min.y + g.style.frame_padding.y
            close_button_id :: get_id_with_seed(g, "#CLOSE", id)
            if close_button(g, close_button_id, f32.[button_x, button_y]) {
                visible^ = false
            }
            g.last_item_data = last_item_backup
        }
        case None => {}
    }

    return is_open
}
