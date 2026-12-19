package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING, its part Docking: ImGuiDockNode Tree manipulation functions. The section's constant,
 * IMGUI_DOCKING_PORTED, is in imgui_docking.hsc.
 */

// Docking: ImGuiDockNode Tree manipulation functions

/*
 * - DockNodeTreeSplit()
 * - DockNodeTreeMerge()
 * - DockNodeTreeUpdatePosSize()
 * - DockNodeTreeUpdateSplitterFindTouchingNode()
 * - DockNodeTreeUpdateSplitter()
 * - DockNodeTreeFindFallbackLeafNode()
 * - DockNodeTreeFindNodeByPos()
 */

/**
 * An axis as an index into an ImVec2, where upstream indexes with the axis itself: 0 for X, 1 for Y (and None, which
 * upstream never indexes with). The port's own.
 */
dock_axis_index :: fn(axis : ImGuiAxis) -> usize {
    return if axis == .Y { 1 } else { 0 }
}

/** The other axis's index into an ImVec2, upstream's axis ^ 1: 1 for X, 0 for Y. The port's own. */
dock_axis_other_index :: fn(axis : ImGuiAxis) -> usize {
    return if axis == .Y { 0 } else { 1 }
}

/**
 * DockNodeTreeSplit: a node split in two along an axis, its windows and children moved to one of the two.
 *
 * @param split_inheritor_child_idx The child, 0 or 1, that gets what the node held.
 * @param split_ratio Child 0's share of the node's size, from 0 to 1.
 * @param new_node A node to use as the other child; null to make one.
 */
dock_node_tree_split :: fn(
    g : ptr[mut ImGuiContext],
    parent_node #escaping : ptr[mut ImGuiDockNode],
    split_axis : ImGuiAxis,
    split_inheritor_child_idx : i32,
    split_ratio : f32,
    new_node #escaping : ptr[mut ImGuiDockNode]?
) {
    assert(split_axis != .None, "DockNodeTreeSplit: no axis")

    child_0 :: match new_node {
        case Some(it) => if split_inheritor_child_idx != 0 {
            it
        }
        else {
            dock_context_add_node(g, 0)
        }
        case None => dock_context_add_node(g, 0)
    }
    child_0.parent_node = parent_node

    child_1 :: match new_node {
        case Some(it) => if split_inheritor_child_idx != 1 {
            it
        }
        else {
            dock_context_add_node(g, 0)
        }
        case None => dock_context_add_node(g, 0)
    }
    child_1.parent_node = parent_node

    child_inheritor :: if split_inheritor_child_idx == 0 { child_0 } else { child_1 }
    dock_node_move_child_nodes(child_inheritor, parent_node)
    parent_node.child_nodes[0] = child_0
    parent_node.child_nodes[1] = child_1
    child_inheritor.visible_window = parent_node.visible_window
    parent_node.split_axis = split_axis
    parent_node.visible_window = null
    parent_node.authority_for_pos = cast[u8](ImGuiDataAuthority.DockNode)
    parent_node.authority_for_size = cast[u8](ImGuiDataAuthority.DockNode)

    a :: dock_axis_index(split_axis)
    size_avail := parent_node.size[a] - g.style.docking_separator_size
    size_avail = max(size_avail, g.style.window_min_size[a] * 2.0)
    /*
     * If you created a node manually with DockBuilderAddNode(), you need to also call DockBuilderSetNodeSize() before
     * splitting.
     */
    assert(size_avail > 0.0, "DockNodeTreeSplit: a node without a size")
    child_0.size_ref = parent_node.size
    child_1.size_ref = parent_node.size
    child_0.size_ref[a] = im_trunc(size_avail * split_ratio)
    child_1.size_ref[a] = im_trunc(size_avail - child_0.size_ref[a])

    dock_node_move_windows(g, child_inheritor, parent_node)
    dock_settings_rename_node_references(g, parent_node.id, child_inheritor.id)
    dock_node_update_has_central_node_child(dock_node_get_root_node(parent_node))
    dock_node_tree_update_pos_size(g, parent_node, parent_node.pos, parent_node.size)

    // Flags transfer (e.g. this is where we transfer the ImGuiDockNodeFlags_CentralNode property)
    child_0.shared_flags = parent_node.shared_flags & ImGuiDockNodeFlags_SharedFlagsInheritMask_
    child_1.shared_flags = parent_node.shared_flags & ImGuiDockNodeFlags_SharedFlagsInheritMask_
    child_inheritor.local_flags = parent_node.local_flags & ImGuiDockNodeFlags_LocalFlagsTransferMask_
    parent_node.local_flags &= ~ImGuiDockNodeFlags_LocalFlagsTransferMask_
    dock_node_update_merged_flags(child_0)
    dock_node_update_merged_flags(child_1)
    dock_node_update_merged_flags(parent_node)
    if dock_node_is_central_node(child_inheritor) {
        dock_node_get_root_node(parent_node).central_node = child_inheritor
    }
}

/**
 * DockNodeTreeMerge: a split node's children merged back into it, then deleted.
 *
 * @param merge_lead_child The child whose own children and visible window the node takes; one of its two (which may
 *     be null, when the other is).
 */
dock_node_tree_merge :: fn(
    g : ptr[mut ImGuiContext],
    parent_node #escaping : ptr[mut ImGuiDockNode],
    merge_lead_child #escaping : ptr[mut ImGuiDockNode]?
) {
    // When called from DockContextProcessUndockNode() it is possible that one of the children is NULL.
    child_0 :: parent_node.child_nodes[0]
    child_1 :: parent_node.child_nodes[1]
    assert(child_0 != null || child_1 != null, "DockNodeTreeMerge: a node without children")
    assert(
        merge_lead_child == child_0 || merge_lead_child == child_1,
        "DockNodeTreeMerge: a lead child of another node"
    )
    child_0_windows :: match child_0 {
        case Some(it) => it.windows.count
        case None => 0
    }
    child_1_windows :: match child_1 {
        case Some(it) => it.windows.count
        case None => 0
    }
    if child_0_windows > 0 || child_1_windows > 0 {
        assert(parent_node.tab_bar == null, "DockNodeTreeMerge: a split node with a tab bar")
        assert(parent_node.windows.count == 0, "DockNodeTreeMerge: a split node with windows")
    }
    imgui_debug_log_docking(
        g,
        "[docking] DockNodeTreeMerge: 0x%{08X} + 0x%{08X} back into parent 0x%{08X}\n",
        match child_0 {
            case Some(it) => it.id
            case None => 0
        },
        match child_1 {
            case Some(it) => it.id
            case None => 0
        },
        parent_node.id
    )

    backup_last_explicit_size :: parent_node.size_ref
    lead :: dock_node_must(merge_lead_child)
    dock_node_move_child_nodes(parent_node, lead)
    match child_0 {
        case Some(it) => {
            // Generally only 1 of the 2 child nodes will have windows
            dock_node_move_windows(g, parent_node, it)
            dock_settings_rename_node_references(g, it.id, parent_node.id)
        }
        case None => {}
    }
    match child_1 {
        case Some(it) => {
            dock_node_move_windows(g, parent_node, it)
            dock_settings_rename_node_references(g, it.id, parent_node.id)
        }
        case None => {}
    }
    dock_node_apply_pos_size_to_windows(g, parent_node)
    parent_node.authority_for_pos = cast[u8](ImGuiDataAuthority.Auto)
    parent_node.authority_for_size = cast[u8](ImGuiDataAuthority.Auto)
    parent_node.authority_for_viewport = cast[u8](ImGuiDataAuthority.Auto)
    parent_node.visible_window = lead.visible_window
    parent_node.size_ref = backup_last_explicit_size

    /*
     * Flags transfer
     * Preserve Dockspace flag
     */
    parent_node.local_flags &= ~ImGuiDockNodeFlags_LocalFlagsTransferMask_
    child_0_local_flags :: match child_0 {
        case Some(it) => it.local_flags
        case None => 0
    }
    child_1_local_flags :: match child_1 {
        case Some(it) => it.local_flags
        case None => 0
    }
    parent_node.local_flags |= child_0_local_flags & ImGuiDockNodeFlags_LocalFlagsTransferMask_
    parent_node.local_flags |= child_1_local_flags & ImGuiDockNodeFlags_LocalFlagsTransferMask_
    // FIXME: Would be more consistent to update from actual windows
    child_0_flags_in_windows :: match child_0 {
        case Some(it) => it.local_flags_in_windows
        case None => 0
    }
    child_1_flags_in_windows :: match child_1 {
        case Some(it) => it.local_flags_in_windows
        case None => 0
    }
    parent_node.local_flags_in_windows = child_0_flags_in_windows | child_1_flags_in_windows
    dock_node_update_merged_flags(parent_node)

    match child_0 {
        case Some(it) => dock_context_delete_node(g, it)
        case None => {}
    }
    match child_1 {
        case Some(it) => dock_context_delete_node(g, it)
        case None => {}
    }
}

/*
 * Update Pos/Size for a node hierarchy (don't affect child Windows yet)
 * (Depth-first, Pre-Order)
 */
dock_node_tree_update_pos_size :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    pos : ImVec2,
    size : ImVec2,
    only_write_to_single_node #escaping : ptr[mut ImGuiDockNode]? = null
) {
    /*
     * During the regular dock node update we write to all nodes.
     * 'only_write_to_single_node' is only set when turning a node visible mid-frame and we need its size right-away.
     */
    write_to_node :: only_write_to_single_node == null || only_write_to_single_node == node
    if write_to_node {
        node.pos = pos
        node.size = size
    }

    if dock_node_is_leaf_node(node) {
        return void
    }

    child_0 :: dock_node_must(node.child_nodes[0])
    child_1 :: dock_node_must(node.child_nodes[1])
    child_0_pos := pos
    child_1_pos := pos
    child_0_size := size
    child_1_size := size

    child_0_is_toward_single_node :: only_write_to_single_node != null
        && dock_node_is_in_hierarchy_of(only_write_to_single_node, child_0)
    child_1_is_toward_single_node :: only_write_to_single_node != null
        && dock_node_is_in_hierarchy_of(only_write_to_single_node, child_1)
    child_0_is_or_will_be_visible :: child_0.is_visible || child_0_is_toward_single_node
    child_1_is_or_will_be_visible :: child_1.is_visible || child_1_is_toward_single_node

    if child_0_is_or_will_be_visible && child_1_is_or_will_be_visible {
        spacing :: g.style.docking_separator_size
        axis :: dock_axis_index(node.split_axis)
        size_avail :: max(size[axis] - spacing, 0.0)

        /*
         * Size allocation policy
         * 1) The first 0..WindowMinSize[axis]*2 are allocated evenly to both windows.
         */
        size_min_each :: im_trunc(min(size_avail, g.style.window_min_size[axis] * 2.0) * 0.5)

        /*
         * FIXME: Blocks 2) and 3) are essentially doing nearly the same thing.
         * Differences are: write-back to SizeRef; application of a minimum size; rounding before ImTrunc()
         * Clarify and rework differences between Size & SizeRef and purpose of WantLockSizeOnce
         */

        /*
         * 2) Process locked absolute size (during a splitter resize we preserve the child of nodes not touching the
         * splitter edge)
         */
        if child_0.want_lock_size_once && !child_1.want_lock_size_once {
            child_0.size_ref[axis] = min(size_avail - 1.0, child_0.size[axis])
            child_0_size[axis] = child_0.size_ref[axis]
            child_1.size_ref[axis] = size_avail - child_0_size[axis]
            child_1_size[axis] = child_1.size_ref[axis]
            assert(
                child_0.size_ref[axis] > 0.0 && child_1.size_ref[axis] > 0.0,
                "DockNodeTreeUpdatePosSize: a locked size leaves no room"
            )
        }
        else if child_1.want_lock_size_once && !child_0.want_lock_size_once {
            child_1.size_ref[axis] = min(size_avail - 1.0, child_1.size[axis])
            child_1_size[axis] = child_1.size_ref[axis]
            child_0.size_ref[axis] = size_avail - child_1_size[axis]
            child_0_size[axis] = child_0.size_ref[axis]
            assert(
                child_0.size_ref[axis] > 0.0 && child_1.size_ref[axis] > 0.0,
                "DockNodeTreeUpdatePosSize: a locked size leaves no room"
            )
        }
        else if child_0.want_lock_size_once && child_1.want_lock_size_once {
            /*
             * FIXME-DOCK: We cannot honor the requested size, so apply ratio.
             * Currently this path will only be taken if code programmatically sets WantLockSizeOnce
             */
            split_ratio :: child_0_size[axis] / (child_0_size[axis] + child_1_size[axis])
            child_0.size_ref[axis] = im_trunc(size_avail * split_ratio)
            child_0_size[axis] = child_0.size_ref[axis]
            child_1.size_ref[axis] = size_avail - child_0_size[axis]
            child_1_size[axis] = child_1.size_ref[axis]
            assert(
                child_0.size_ref[axis] > 0.0 && child_1.size_ref[axis] > 0.0,
                "DockNodeTreeUpdatePosSize: a locked size leaves no room"
            )
        }
        else if child_0.size_ref[axis] != 0.0 && child_1.has_central_node_child {
            /*
             * 3) If one window is the central node (~ use remaining space, should be made explicit!), use explicit
             * size from the other, and remainder for the central node
             */
            child_0_size[axis] = min(size_avail - size_min_each, child_0.size_ref[axis])
            child_1_size[axis] = size_avail - child_0_size[axis]
        }
        else if child_1.size_ref[axis] != 0.0 && child_0.has_central_node_child {
            child_1_size[axis] = min(size_avail - size_min_each, child_1.size_ref[axis])
            child_0_size[axis] = size_avail - child_1_size[axis]
        }
        else {
            // 4) Otherwise distribute according to the relative ratio of each SizeRef value
            split_ratio :: child_0.size_ref[axis] / (child_0.size_ref[axis] + child_1.size_ref[axis])
            child_0_size[axis] = max(size_min_each, im_trunc(size_avail * split_ratio + 0.5))
            child_1_size[axis] = size_avail - child_0_size[axis]
        }

        child_1_pos[axis] += spacing + child_0_size[axis]
    }

    if only_write_to_single_node == null {
        child_0.want_lock_size_once = false
        child_1.want_lock_size_once = false
    }

    child_0_recurse :: if only_write_to_single_node != null {
        child_0_is_toward_single_node
    }
    else {
        child_0.is_visible
    }
    child_1_recurse :: if only_write_to_single_node != null {
        child_1_is_toward_single_node
    }
    else {
        child_1.is_visible
    }
    if child_0_recurse {
        dock_node_tree_update_pos_size(g, child_0, child_0_pos, child_0_size)
    }
    if child_1_recurse {
        dock_node_tree_update_pos_size(g, child_1, child_1_pos, child_1_size)
    }
}

/** DockNodeTreeUpdateSplitterFindTouchingNode: the visible leaf nodes under a node touching one side of a splitter. */
dock_node_tree_update_splitter_find_touching_node :: fn(
    node #escaping : ptr[mut ImGuiDockNode],
    axis : ImGuiAxis,
    side : i32,
    touching_nodes : ptr[mut ptr[mut ImGuiDockNode][..]]
) {
    if dock_node_is_leaf_node(node) {
        array_add(touching_nodes, node)
        return void
    }
    child_0 :: dock_node_must(node.child_nodes[0])
    child_1 :: dock_node_must(node.child_nodes[1])
    if child_0.is_visible {
        if node.split_axis != axis || side == 0 || !child_1.is_visible {
            dock_node_tree_update_splitter_find_touching_node(child_0, axis, side, touching_nodes)
        }
    }
    if child_1.is_visible {
        if node.split_axis != axis || side == 1 || !child_0.is_visible {
            dock_node_tree_update_splitter_find_touching_node(child_1, axis, side, touching_nodes)
        }
    }
}

// (Depth-First, Pre-Order)
dock_node_tree_update_splitter :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    if dock_node_is_leaf_node(node) {
        return void
    }

    child_0 :: dock_node_must(node.child_nodes[0])
    child_1 :: dock_node_must(node.child_nodes[1])
    if child_0.is_visible && child_1.is_visible {
        /*
         * Bounding box of the splitter covers the space between both nodes (w = Spacing, h = Size[xy^1] for when
         * splitting horizontally)
         */
        axis_value :: node.split_axis
        assert(axis_value != .None, "DockNodeTreeUpdateSplitter: a split node without an axis")
        axis :: dock_axis_index(axis_value)
        other_axis :: dock_axis_other_index(axis_value)
        bb := ImRect.{}
        bb.min = child_0.pos
        bb.max = child_1.pos
        bb.min[axis] += child_0.size[axis]
        bb.max[other_axis] += child_1.size[other_axis]
        /*
         * if (g.IO.KeyCtrl) GetForegroundDrawList(g.CurrentWindow->Viewport)->AddRect(bb.Min, bb.Max,
         * IM_COL32(255,0,255,255));
         */

        // Merged flags for BOTH children
        merged_flags :: child_0.merged_flags | child_1.merged_flags
        no_resize_axis_flag :: if axis_value == .X {
            ImGuiDockNodeFlags_NoResizeX
        }
        else {
            ImGuiDockNodeFlags_NoResizeY
        }
        if (merged_flags & ImGuiDockNodeFlags_NoResize) != 0 || (merged_flags & no_resize_axis_flag) != 0 {
            window :: current_window_must(g)
            draw_list_add_rect_filled(
                window.draw_list,
                bb.min,
                bb.max,
                get_color_u32(g, .Separator),
                g.style.frame_rounding
            )
        }
        else {
            /*
             * bb.Min[axis] += 1; // Display a little inward so highlight doesn't connect with nearby tabs on the
             * neighbor node. bb.Max[axis] -= 1;
             */
            push_id_int(g, cast[i32](node.id))

            // Find resizing limits by gathering list of nodes that are touching the splitter line.
            touching_nodes_0 : ptr[mut ImGuiDockNode][..]
            touching_nodes_1 : ptr[mut ImGuiDockNode][..]
            defer runtime.array_free(&touching_nodes_0)
            defer runtime.array_free(&touching_nodes_1)
            min_size :: g.style.window_min_size[axis]
            resize_limits_0 := child_0.pos[axis] + min_size
            resize_limits_1 := child_1.pos[axis] + child_1.size[axis] - min_size

            splitter_id :: get_id(g, "##Splitter")
            // Only process when splitter is active
            if g.active_id == splitter_id {
                dock_node_tree_update_splitter_find_touching_node(child_0, axis_value, 1, &touching_nodes_0)
                dock_node_tree_update_splitter_find_touching_node(child_1, axis_value, 0, &touching_nodes_1)
                for touching_node in touching_nodes_0 {
                    resize_limits_0 = max(resize_limits_0, dock_node_rect(touching_node).min[axis] + min_size)
                }
                for touching_node in touching_nodes_1 {
                    resize_limits_1 = min(resize_limits_1, dock_node_rect(touching_node).max[axis] - min_size)
                }

                /*
                 * [DEBUG] Render touching nodes & limits
                 * ImDrawList* draw_list = node->HostWindow ? GetForegroundDrawList(node->HostWindow) :
                 * GetForegroundDrawList(GetMainViewport()); for (int n = 0; n < 2; n++)
                 * {
                 *     for (int touching_node_n = 0; touching_node_n < touching_nodes[n].Size; touching_node_n++)
                 *         draw_list->AddRect(touching_nodes[n][touching_node_n]->Pos, touching_nodes[n][touching_node_n]->Pos + touching_nodes[n][touching_node_n]->Size, IM_COL32(0, 255, 0, 255));
                 *     if (axis == ImGuiAxis_X)
                 *         draw_list->AddLine(ImVec2(resize_limits[n], node->ChildNodes[n]->Pos.y), ImVec2(resize_limits[n], node->ChildNodes[n]->Pos.y + node->ChildNodes[n]->Size.y), IM_COL32(255, 0, 255, 255), 3.0f);
                 *     else
                 *         draw_list->AddLine(ImVec2(node->ChildNodes[n]->Pos.x, resize_limits[n]), ImVec2(node->ChildNodes[n]->Pos.x + node->ChildNodes[n]->Size.x, resize_limits[n]), IM_COL32(255, 0, 255, 255), 3.0f);
                 * }
                 */
            }

            /*
             * Use a short delay before highlighting the splitter (and changing the mouse cursor) in order for regular
             * mouse movement to not highlight many splitters
             */
            cur_size_0 := child_0.size[axis]
            cur_size_1 := child_1.size[axis]
            min_size_0 :: resize_limits_0 - child_0.pos[axis]
            min_size_1 :: child_1.pos[axis] + child_1.size[axis] - resize_limits_1
            bg_col :: get_color_u32(g, .WindowBg)
            if splitter_behavior(
                g,
                bb,
                get_id(g, "##Splitter"),
                axis_value,
                &cur_size_0,
                &cur_size_1,
                min_size_0,
                min_size_1,
                g.windows_border_hover_padding,
                WINDOWS_RESIZE_FROM_EDGES_FEEDBACK_TIMER,
                bg_col
            ) {
                if touching_nodes_0.count > 0 && touching_nodes_1.count > 0 {
                    child_0.size_ref[axis] = cur_size_0
                    child_0.size[axis] = cur_size_0
                    child_1.pos[axis] -= cur_size_1 - child_1.size[axis]
                    child_1.size_ref[axis] = cur_size_1
                    child_1.size[axis] = cur_size_1

                    /*
                     * Lock the size of every node that is a sibling of the node we are touching
                     * This might be less desirable if we can merge sibling of a same axis into the same parental level.
                     */
                    for side_n in 0..<2 {
                        touching_nodes :: if side_n == 0 { touching_nodes_0 } else { touching_nodes_1 }
                        for touching_node_start in touching_nodes {
                            /*
                             * ImDrawList* draw_list = node->HostWindow ? GetForegroundDrawList(node->HostWindow) :
                             * GetForegroundDrawList(GetMainViewport()); draw_list->AddRect(touching_node->Pos,
                             * touching_node->Pos + touching_node->Size, IM_COL32(255, 128, 0, 255));
                             */
                            touching_node := touching_node_start
                            loop {
                                touching_parent :: dock_node_must(touching_node.parent_node)
                                if touching_parent.split_axis == axis_value {
                                    /*
                                     * Mark other node so its size will be preserved during the upcoming call to
                                     * DockNodeTreeUpdatePosSize().
                                     */
                                    node_to_preserve :: dock_node_must(touching_parent.child_nodes[side_n])
                                    node_to_preserve.want_lock_size_once = true
                                    /*
                                     * draw_list->AddRect(touching_node->Pos, touching_node->Rect().Max, IM_COL32(255,
                                     * 0, 0, 255)); draw_list->AddRectFilled(node_to_preserve->Pos,
                                     * node_to_preserve->Rect().Max, IM_COL32(0, 255, 0, 100));
                                     */
                                }
                                touching_node = touching_parent
                            }
                            while touching_node.parent_node != node
                        }
                    }

                    dock_node_tree_update_pos_size(g, child_0, child_0.pos, child_0.size)
                    dock_node_tree_update_pos_size(g, child_1, child_1.pos, child_1.size)
                    mark_ini_settings_dirty_none(g)
                }
            }
            pop_id(g)
        }
    }

    if child_0.is_visible {
        dock_node_tree_update_splitter(g, child_0)
    }
    if child_1.is_visible {
        dock_node_tree_update_splitter(g, child_1)
    }
}

/** DockNodeTreeFindFallbackLeafNode: the first leaf node under a node, depth first. */
dock_node_tree_find_fallback_leaf_node :: fn(node #escaping : ptr[mut ImGuiDockNode]) -> ptr[mut ImGuiDockNode]? {
    if dock_node_is_leaf_node(node) {
        return node
    }
    match dock_node_tree_find_fallback_leaf_node(dock_node_must(node.child_nodes[0])) {
        case Some(leaf_node) => return leaf_node
        case None => {}
    }
    match dock_node_tree_find_fallback_leaf_node(dock_node_must(node.child_nodes[1])) {
        case Some(leaf_node) => return leaf_node
        case None => {}
    }
    return null
}

/**
 * DockNodeTreeFindVisibleNodeByPos: the deepest visible node under a node that a position is in; the split node
 * itself when it's over a splitter; null when it's outside.
 */
dock_node_tree_find_visible_node_by_pos :: fn(
    node #escaping : ptr[mut ImGuiDockNode],
    pos : ImVec2
) -> ptr[mut ImGuiDockNode]? {
    if !node.is_visible {
        return null
    }

    // g.Style.ItemInnerSpacing.x; // FIXME: Relation to DOCKING_SPLITTER_SIZE?
    dock_spacing : f32 = 0.0
    r := ImRect.{node.pos, node.pos + node.size}
    rect_expand(&r, dock_spacing * 0.5)
    inside :: rect_contains(r, pos)
    if !inside {
        return null
    }

    if dock_node_is_leaf_node(node) {
        return node
    }
    match dock_node_tree_find_visible_node_by_pos(dock_node_must(node.child_nodes[0]), pos) {
        case Some(hovered_node) => return hovered_node
        case None => {}
    }
    match dock_node_tree_find_visible_node_by_pos(dock_node_must(node.child_nodes[1]), pos) {
        case Some(hovered_node) => return hovered_node
        case None => {}
    }

    // This means we are hovering over the splitter/spacing of a parent node
    return node
}
