package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING, its part Docking: Builder Functions. The section's constant, IMGUI_DOCKING_PORTED, is
 * in imgui_docking.hsc.
 */

// Docking: Builder Functions

/*
 * Very early end-user API to manipulate dock nodes.
 * Only available in imgui_internal.h. Expect this API to change/break!
 * It is expected that those functions are all called _before_ the dockspace node submission.
 */

/*
 * - DockBuilderDockWindow()
 * - DockBuilderGetNode()
 * - DockBuilderSetNodePos()
 * - DockBuilderSetNodeSize()
 * - DockBuilderAddNode()
 * - DockBuilderRemoveNode()
 * - DockBuilderRemoveNodeChildNodes()
 * - DockBuilderRemoveNodeDockedWindows()
 * - DockBuilderSplitNode()
 * - DockBuilderCopyNodeRec()
 * - DockBuilderCopyNode()
 * - DockBuilderCopyWindowSettings()
 * - DockBuilderCopyDockSpace()
 * - DockBuilderFinish()
 */

/**
 * DockBuilderDockWindow: a window docked into a node: the window if it exists, else its settings (made if missing),
 * from its next Begin.
 *
 * @param window_name The window's name, as Begin takes it.
 * @param node_id The node's ID; 0 to undock it.
 */
dock_builder_dock_window :: fn(g : ptr[mut ImGuiContext], window_name : string, node_id : ImGuiID) {
    // We don't preserve relative order of multiple docked windows (by clearing DockOrder back to -1)
    imgui_debug_log_docking(g, "[docking] DockBuilderDockWindow '%' to node 0x%{08X}\n", window_name, node_id)
    window_id :: im_hash_str(window_name, 0)
    match find_window_by_id(g, window_id) {
        case Some(window) => {
            // Apply to created window
            prev_node_id :: window.dock_id
            set_window_dock(g, window, node_id, .Always)
            if window.dock_id != prev_node_id {
                window.dock_order = -1
            }
        }
        case None => {
            // Apply to settings
            settings :: find_window_settings_by_id(g, window_id) or_else create_new_window_settings(g, window_name)
            if settings.dock_id != node_id {
                settings.dock_order = -1
            }
            settings.dock_id = node_id
        }
    }
}

/** DockBuilderGetNode: the node with an ID; null when there's none. */
dock_builder_get_node :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID) -> ptr[mut ImGuiDockNode]? {
    return dock_context_find_node_by_id(g, node_id)
}

/** DockBuilderSetNodePos: a (floating) node's position, in pixels; nothing when there's no node with the ID. */
dock_builder_set_node_pos :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID, pos : ImVec2) {
    node :: dock_context_find_node_by_id(g, node_id) or_return void
    node.pos = pos
    node.authority_for_pos = cast[u8](ImGuiDataAuthority.DockNode)
}

/** DockBuilderSetNodeSize: a node's size, in pixels, over 0 on both axes; nothing when there's no node with the ID. */
dock_builder_set_node_size :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID, size : ImVec2) {
    node :: dock_context_find_node_by_id(g, node_id) or_return void
    assert(size.x > 0.0 && size.y > 0.0, "DockBuilderSetNodeSize: an empty size")
    node.size = size
    node.size_ref = size
    node.authority_for_size = cast[u8](ImGuiDataAuthority.DockNode)
}

/*
 * Make sure to use the ImGuiDockNodeFlags_DockSpace flag to create a dockspace node! Otherwise this will create a
 * floating node!
 * - Floating node: you can then call DockBuilderSetNodePos()/DockBuilderSetNodeSize() to position and size the floating
 *   node.
 * - Dockspace node: calling DockBuilderSetNodePos() is unnecessary.
 * - If you intend to split a node immediately after creation using DockBuilderSplitNode(), make sure to call
 *   DockBuilderSetNodeSize() beforehand! For various reasons, the splitting code currently needs a base size otherwise
 *   space may not be allocated as precisely as you would expect.
 * - Use (id == 0) to let the system allocate a node identifier.
 * - Existing node with the same id will be removed.
 */
/**
 * DockBuilderAddNode: a new node, replacing the one with its ID.
 *
 * @param node_id Its ID; 0 to have one made (not with ImGuiDockNodeFlags_DockSpace, which needs one).
 * @param flags ImGuiDockNodeFlags_; with ImGuiDockNodeFlags_DockSpace, a dockspace, kept alive like dock_space's
 *     ImGuiDockNodeFlags_KeepAliveOnly does, which needs a current window.
 * @return The node's ID.
 */
dock_builder_add_node :: fn(
    g : ptr[mut ImGuiContext],
    node_id : ImGuiID = 0,
    flags : ImGuiDockNodeFlags = 0
) -> ImGuiID {
    imgui_debug_log_docking(g, "[docking] DockBuilderAddNode 0x%{08X} flags=%{08X}\n", node_id, flags)

    if node_id != 0 {
        dock_builder_remove_node(g, node_id)
    }

    node : ptr[mut ImGuiDockNode]? = null
    if (flags & ImGuiDockNodeFlags_DockSpace) != 0 {
        _ = dock_space(
            g,
            node_id,
            f32.[0, 0],
            (flags & ~ImGuiDockNodeFlags_DockSpace) | ImGuiDockNodeFlags_KeepAliveOnly
        )
        node = dock_context_find_node_by_id(g, node_id)
    }
    else {
        added :: dock_context_add_node(g, node_id)
        dock_node_set_local_flags(added, flags)
        node = added
    }
    added_node :: dock_node_must(node)
    // Set this otherwise BeginDocked will undock during the same frame.
    added_node.last_frame_alive = g.frame_count
    return added_node.id
}

/** DockBuilderRemoveNode: a node removed, with its children, its windows undocked; nothing when there's none. */
dock_builder_remove_node :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID) {
    imgui_debug_log_docking(g, "[docking] DockBuilderRemoveNode 0x%{08X}\n", node_id)

    if dock_context_find_node_by_id(g, node_id) == null {
        return void
    }
    dock_builder_remove_node_docked_windows(g, node_id, true)
    dock_builder_remove_node_child_nodes(g, node_id)
    // Node may have moved or been deleted if e.g. any merge happened
    node :: dock_context_find_node_by_id(g, node_id) or_return void
    if dock_node_is_central_node(node) {
        match node.parent_node {
            case Some(parent_node) => {
                dock_node_set_local_flags(parent_node, parent_node.local_flags | ImGuiDockNodeFlags_CentralNode)
            }
            case None => {}
        }
    }
    dock_context_remove_node(g, node, true)
}

/**
 * DockBuilderRemoveNodeChildNodes: the nodes under a node removed, their windows moved into it.
 *
 * @param root_id The node's ID; 0 to remove every node (its windows then are undocked by the caller first).
 */
dock_builder_remove_node_child_nodes :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID) {
    dc :: &g.dock_context

    root_node : ptr[mut ImGuiDockNode]? = if root_id != 0 { dock_context_find_node_by_id(g, root_id) } else { null }
    if root_id != 0 && root_node == null {
        return void
    }
    has_central_node := false

    backup_root_node_authority_for_pos : u8 = match root_node {
        case Some(it) => it.authority_for_pos
        case None => cast[u8](ImGuiDataAuthority.Auto)
    }
    backup_root_node_authority_for_size : u8 = match root_node {
        case Some(it) => it.authority_for_size
        case None => cast[u8](ImGuiDataAuthority.Auto)
    }

    // Process active windows
    nodes_to_remove : ptr[mut ImGuiDockNode][..]
    defer runtime.array_free(&nodes_to_remove)
    for n in 0..<dc.nodes.data.count {
        node :: dock_context_node_at(g, n) or_continue
        want_removal :: root_id == 0 || (node.id != root_id && dock_node_get_root_node(node).id == root_id)
        if want_removal {
            if dock_node_is_central_node(node) {
                has_central_node = true
            }
            if root_id != 0 {
                dock_context_queue_notify_removed_node(g, node)
            }
            match root_node {
                case Some(it) => {
                    dock_node_move_windows(g, it, node)
                    dock_settings_rename_node_references(g, node.id, it.id)
                }
                case None => {}
            }
            array_add(&nodes_to_remove, node)
        }
    }

    /*
     * DockNodeMoveWindows->DockNodeAddWindow will normally set those when reaching two windows (which is only adequate
     * during interactive merge) Make sure we don't lose our current pos/size. (FIXME-DOCK: Consider tidying up that
     * code in DockNodeAddWindow instead)
     */
    match root_node {
        case Some(it) => {
            it.authority_for_pos = backup_root_node_authority_for_pos
            it.authority_for_size = backup_root_node_authority_for_size
        }
        case None => {}
    }

    // Apply to settings
    settings_it := chunk_stream_begin(&g.settings_windows)
    loop {
        settings :: settings_it or_break
        settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
        window_settings_dock_id :: settings.dock_id
        if window_settings_dock_id == 0 {
            continue
        }
        for node in nodes_to_remove {
            if node.id == window_settings_dock_id {
                settings.dock_id = root_id
                break
            }
        }
    }

    /*
     * Not really efficient, but easier to destroy a whole hierarchy considering DockContextRemoveNode is attempting to
     * merge nodes
     */
    if nodes_to_remove.count > 1 {
        im_qsort(
            cast[mut rawptr](nodes_to_remove.data),
            nodes_to_remove.count,
            size_of(ptr[mut ImGuiDockNode]),
            dock_node_comparer_depth_most_first
        )
    }
    for node in nodes_to_remove {
        dock_context_remove_node(g, node, false)
    }

    if root_id == 0 {
        storage_clear(g, &dc.nodes)
        runtime.array_resize(&dc.requests, 0)
    }
    else if has_central_node {
        it :: dock_node_must(root_node)
        it.central_node = it
        dock_node_set_local_flags(it, it.local_flags | ImGuiDockNodeFlags_CentralNode)
    }
}

/**
 * DockBuilderRemoveNodeDockedWindows: the windows docked in a node's tree undocked.
 *
 * @param root_id The tree's root node's ID; 0 for every docked window.
 * @param clear_settings_refs Whether to clear the windows' settings' dock IDs too.
 */
dock_builder_remove_node_docked_windows :: fn(
    g : ptr[mut ImGuiContext],
    root_id : ImGuiID,
    clear_settings_refs : bool = true
) {
    // Clear references in settings
    if clear_settings_refs {
        settings_it := chunk_stream_begin(&g.settings_windows)
        loop {
            settings :: settings_it or_break
            settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
            want_removal := root_id == 0 || settings.dock_id == root_id
            if !want_removal && settings.dock_id != 0 {
                match dock_context_find_node_by_id(g, settings.dock_id) {
                    case Some(node) => {
                        if dock_node_get_root_node(node).id == root_id {
                            want_removal = true
                        }
                    }
                    case None => {}
                }
            }
            if want_removal {
                settings.dock_id = 0
            }
        }
    }

    // Clear references in windows
    for n in 0..<g.windows.count {
        // Bounds: undocking doesn't add or remove windows, but the checks forget the count across its calls
        if n >= g.windows.count {
            break
        }
        window :: g.windows[n]
        want_removal := root_id == 0
        match window.dock_node {
            case Some(node) => want_removal = want_removal || dock_node_get_root_node(node).id == root_id
            case None => {}
        }
        match window.dock_node_as_host {
            case Some(node) => want_removal = want_removal || node.id == root_id
            case None => {}
        }
        if want_removal {
            backup_dock_id :: window.dock_id
            dock_context_process_undock_window(g, window, clear_settings_refs)
            if !clear_settings_refs {
                assert(window.dock_id == backup_dock_id, "DockBuilderRemoveNodeDockedWindows: a dock ID lost")
            }
        }
    }
}

/*
 * If 'out_id_at_dir' or 'out_id_at_opposite_dir' are non NULL, the function will write out the ID of the two new nodes
 * created. Return value is ID of the node at the specified direction, so same as (*out_id_at_dir) if that pointer is
 * set. FIXME-DOCK: We are not exposing nor using split_outer.
 */
/**
 * DockBuilderSplitNode: a node split in two, what it held moved to the node away from split_dir.
 *
 * @param id The node's ID, which must exist.
 * @param split_dir The side of the new node the result names; not ImGuiDir.None.
 * @param size_ratio_for_node_at_dir That node's share of the size, from 0 to 1.
 * @param out_id_at_dir Where to write the result too; null for nowhere.
 * @param out_id_at_opposite_dir Where to write the other node's ID; null for nowhere.
 * @return The ID of the node on split_dir's side; 0 when there's no node with the ID.
 */
dock_builder_split_node :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    split_dir : ImGuiDir,
    size_ratio_for_node_at_dir : f32,
    out_id_at_dir : ptr[mut ImGuiID]? = null,
    out_id_at_opposite_dir : ptr[mut ImGuiID]? = null
) -> ImGuiID {
    assert(split_dir != .None, "DockBuilderSplitNode: no direction")
    imgui_debug_log_docking(
        g,
        "[docking] DockBuilderSplitNode: node 0x%{08X}, split_dir %\n",
        id,
        cast[i32](dock_dir_debug_value(split_dir))
    )

    node :: dock_context_find_node_by_id(g, id) or_else compute[ptr[mut ImGuiDockNode]] {
            assert(false, "DockBuilderSplitNode: no node with the ID")
            return 0
        }

    at_dir_is_first :: split_dir == .Left || split_dir == .Up
    req := ImGuiDockRequest.{}
    req.type_ = .Split
    req.dock_target_window = null
    req.dock_target_node = node
    req.dock_payload = null
    req.dock_split_dir = split_dir
    req.dock_split_ratio = im_saturate(
        if at_dir_is_first { size_ratio_for_node_at_dir } else { 1.0 - size_ratio_for_node_at_dir }
    )
    req.dock_split_outer = false
    dock_context_process_dock(g, &req)

    id_at_dir :: dock_node_must(node.child_nodes[if at_dir_is_first { 0 } else { 1 }]).id
    id_at_opposite_dir :: dock_node_must(node.child_nodes[if at_dir_is_first { 1 } else { 0 }]).id
    match out_id_at_dir {
        case Some(it) => it^ = id_at_dir
        case None => {}
    }
    match out_id_at_opposite_dir {
        case Some(it) => it^ = id_at_opposite_dir
        case None => {}
    }
    return id_at_dir
}

/**
 * DockBuilderCopyNodeRec: a copy of a node and the nodes under it.
 *
 * @param dst_node_id_if_known The copy's ID; 0 to have one made.
 * @param out_node_remap_pairs Gets each source node's ID followed by its copy's.
 */
dock_builder_copy_node_rec :: fn(
    g : ptr[mut ImGuiContext],
    src_node #escaping : ptr[mut ImGuiDockNode],
    dst_node_id_if_known : ImGuiID,
    out_node_remap_pairs : ptr[mut ImGuiID[..]]
) -> ptr[mut ImGuiDockNode] {
    dst_node :: dock_context_add_node(g, dst_node_id_if_known)
    dst_node.shared_flags = src_node.shared_flags
    dst_node.local_flags = src_node.local_flags
    dst_node.local_flags_in_windows = ImGuiDockNodeFlags_None
    dst_node.pos = src_node.pos
    dst_node.size = src_node.size
    dst_node.size_ref = src_node.size_ref
    dst_node.split_axis = src_node.split_axis
    dock_node_update_merged_flags(dst_node)

    array_add(out_node_remap_pairs, src_node.id)
    array_add(out_node_remap_pairs, dst_node.id)

    for child_n in 0..<src_node.child_nodes.count {
        match src_node.child_nodes[child_n] {
            case Some(src_child) => {
                dst_child :: dock_builder_copy_node_rec(g, src_child, 0, out_node_remap_pairs)
                dst_node.child_nodes[child_n] = dst_child
                dst_child.parent_node = dst_node
            }
            case None => {}
        }
    }

    imgui_debug_log_docking(
        g,
        "[docking] Fork node %{08X} -> %{08X} (% childs)\n",
        src_node.id,
        dst_node.id,
        if dock_node_is_split_node(dst_node) { 2 } else { 0 }
    )
    return dst_node
}

/**
 * DockBuilderCopyNode: a copy of a node tree, replacing the node with the copy's ID.
 *
 * @param src_node_id The source tree's root node's ID, not 0, which must exist.
 * @param dst_node_id The copy's ID, not 0.
 * @param out_node_remap_pairs Cleared, then gets each source node's ID followed by its copy's.
 */
dock_builder_copy_node :: fn(
    g : ptr[mut ImGuiContext],
    src_node_id : ImGuiID,
    dst_node_id : ImGuiID,
    out_node_remap_pairs : ptr[mut ImGuiID[..]]
) {
    assert(src_node_id != 0, "DockBuilderCopyNode: source ID 0")
    assert(dst_node_id != 0, "DockBuilderCopyNode: destination ID 0")

    dock_builder_remove_node(g, dst_node_id)

    src_node :: dock_context_find_node_by_id(g, src_node_id) or_else compute[ptr[mut ImGuiDockNode]] {
            assert(false, "DockBuilderCopyNode: no node with the source ID")
            return void
        }

    runtime.array_resize(out_node_remap_pairs, 0)
    _ = dock_builder_copy_node_rec(g, src_node, dst_node_id, out_node_remap_pairs)

    assert((out_node_remap_pairs.count % 2) == 0, "DockBuilderCopyNode: an odd count of remap pairs")
}

/**
 * DockBuilderCopyWindowSettings: a window's position, size and collapsed state copied to another window, or to its
 * settings when it doesn't exist; nothing when the source window doesn't exist.
 */
dock_builder_copy_window_settings :: fn(g : ptr[mut ImGuiContext], src_name : string, dst_name : string) {
    src_window :: find_window_by_name(g, src_name) or_return void
    match find_window_by_name(g, dst_name) {
        case Some(dst_window) => {
            dst_window.pos = src_window.pos
            dst_window.size = src_window.size
            dst_window.size_full = src_window.size_full
            dst_window.collapsed = src_window.collapsed
        }
        case None => {
            dst_settings :: find_window_settings_by_id(g, im_hash_str(dst_name, 0))
                or_else create_new_window_settings(g, dst_name)
            window_pos_2ih :: vec2ih_of(src_window.pos)
            if src_window.viewport_id != 0 && src_window.viewport_id != IMGUI_VIEWPORT_DEFAULT_ID {
                dst_settings.viewport_pos = window_pos_2ih
                dst_settings.viewport_id = src_window.viewport_id
                dst_settings.pos = i16.[0, 0]
            }
            else {
                dst_settings.pos = window_pos_2ih
            }
            dst_settings.size = vec2ih_of(src_window.size_full)
            dst_settings.collapsed = src_window.collapsed
        }
    }
}

/** A window to dock into a node, once the copied tree is built. */
DockRemainingWindowTask :: struct {
    window : ptr[mut ImGuiWindow],
    dock_id : ImGuiID,
}

// FIXME: Will probably want to change this signature, in particular how the window remapping pairs are passed.
/**
 * DockBuilderCopyDockSpace: a copy of a dockspace's node tree, with windows remapped into it.
 *
 * @param src_dockspace_id The source dockspace's ID, not 0.
 * @param dst_dockspace_id The copy's ID, not 0.
 * @param in_window_remap_pairs Window names in pairs: each source window followed by the window that takes its place in
 *     the copy; an even count.
 */
dock_builder_copy_dock_space :: fn(
    g : ptr[mut ImGuiContext],
    src_dockspace_id : ImGuiID,
    dst_dockspace_id : ImGuiID,
    in_window_remap_pairs : string[]
) {
    assert(src_dockspace_id != 0, "DockBuilderCopyDockSpace: source ID 0")
    assert(dst_dockspace_id != 0, "DockBuilderCopyDockSpace: destination ID 0")
    assert((in_window_remap_pairs.count % 2) == 0, "DockBuilderCopyDockSpace: an odd count of remap pairs")

    /*
     * Duplicate entire dock
     * FIXME: When overwriting dst_dockspace_id, windows that aren't part of our dockspace window class but that are
     * docked in a same node will be split apart, whereas we could attempt to at least keep them together in a new,
     * same floating node.
     */
    node_remap_pairs : ImGuiID[..]
    defer runtime.array_free(&node_remap_pairs)
    dock_builder_copy_node(g, src_dockspace_id, dst_dockspace_id, &node_remap_pairs)

    /*
     * Attempt to transition all the upcoming windows associated to dst_dockspace_id into the newly created hierarchy
     * of dock nodes (The windows associated to src_dockspace_id are staying in place)
     */
    src_windows : ImGuiID[..]
    defer runtime.array_free(&src_windows)
    remap_window_n : usize = 0
    loop {
        // Bounds: the pairs' count is even
        if remap_window_n + 1 >= in_window_remap_pairs.count {
            break
        }
        src_window_name :: in_window_remap_pairs[remap_window_n]
        dst_window_name :: in_window_remap_pairs[remap_window_n + 1]
        src_window_id :: im_hash_str(src_window_name, 0)
        array_add(&src_windows, src_window_id)

        // Search in the remapping tables
        src_dock_id : ImGuiID = 0
        match find_window_by_id(g, src_window_id) {
            case Some(src_window) => src_dock_id = src_window.dock_id
            case None => {
                match find_window_settings_by_id(g, src_window_id) {
                    case Some(src_window_settings) => src_dock_id = src_window_settings.dock_id
                    case None => {}
                }
            }
        }
        dst_dock_id : ImGuiID = 0
        dock_remap_n : usize = 0
        loop {
            if dock_remap_n + 1 >= node_remap_pairs.count {
                break
            }
            if node_remap_pairs[dock_remap_n] == src_dock_id {
                dst_dock_id = node_remap_pairs[dock_remap_n + 1]
                // node_remap_pairs[dock_remap_n] = node_remap_pairs[dock_remap_n + 1] = 0; // Clear
                break
            }
            dock_remap_n += 2
        }

        if dst_dock_id != 0 {
            // Docked windows get redocked into the new node hierarchy.
            imgui_debug_log_docking(
                g,
                "[docking] Remap live window '%' 0x%{08X} -> '%' 0x%{08X}\n",
                src_window_name,
                src_dock_id,
                dst_window_name,
                dst_dock_id
            )
            dock_builder_dock_window(g, dst_window_name, dst_dock_id)
        }
        else {
            /*
             * Floating windows get their settings transferred (regardless of whether the new window already exists or
             * not) When this is leading to a Copy and not a Move, we would get two overlapping floating windows. Could
             * we possibly dock them together?
             */
            imgui_debug_log_docking(g, "[docking] Remap window settings '%' -> '%'\n", src_window_name, dst_window_name)
            dock_builder_copy_window_settings(g, src_window_name, dst_window_name)
        }
        remap_window_n += 2
    }

    /*
     * Anything else in the source nodes of 'node_remap_pairs' are windows that are not included in the remapping list.
     * Find those windows and move them to the cloned dock node. This may be optional?
     * Dock those as a second step as undocking would invalidate source dock nodes.
     */
    dock_remaining_windows : DockRemainingWindowTask[..]
    defer runtime.array_free(&dock_remaining_windows)
    dock_remap_n : usize = 0
    loop {
        // Bounds: upstream's < Size test, kept as the checks forget the count across the calls below
        if dock_remap_n >= node_remap_pairs.count || dock_remap_n + 1 >= node_remap_pairs.count {
            break
        }
        src_dock_id :: node_remap_pairs[dock_remap_n]
        dst_dock_id :: node_remap_pairs[dock_remap_n + 1]
        dock_remap_n += 2
        if src_dock_id == 0 {
            continue
        }
        node :: dock_node_must(dock_builder_get_node(g, src_dock_id))
        for window in node.windows {
            remapped := false
            for src_window_id in src_windows {
                if src_window_id == window.id {
                    remapped = true
                    break
                }
            }
            if remapped {
                continue
            }

            // Docked windows get redocked into the new node hierarchy.
            imgui_debug_log_docking(
                g,
                "[docking] Remap window '%' %{08X} -> %{08X}\n",
                window_name(window),
                src_dock_id,
                dst_dock_id
            )
            array_add(&dock_remaining_windows, DockRemainingWindowTask.{window, dst_dock_id})
        }
    }
    for task in dock_remaining_windows {
        dock_builder_dock_window(g, window_name(task.window), task.dock_id)
    }
}

/**
 * DockBuilderFinish: the windows docked by ID into a tree's nodes bound to them now, rather than on their next Begin.
 * FIXME-DOCK: This is awkward because in series of split user is likely to lose access to its root node.
 *
 * @param root_id The tree's root node's ID; 0 for every node.
 */
dock_builder_finish :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID) {
    // DockContextRebuild(&g);
    dock_context_build_add_windows_to_nodes(g, root_id)
}
