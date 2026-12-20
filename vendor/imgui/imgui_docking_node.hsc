package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING, its part Docking: ImGuiDockNode. The section's constant, IMGUI_DOCKING_PORTED, is in
 * imgui_docking.hsc.
 */

// Docking: ImGuiDockNode

/*
 * - DockNodeGetTabOrder()
 * - DockNodeAddWindow()
 * - DockNodeRemoveWindow()
 * - DockNodeMoveChildNodes()
 * - DockNodeMoveWindows()
 * - DockNodeApplyPosSizeToWindows()
 * - DockNodeHideHostWindow()
 * - ImGuiDockNodeFindInfoResults
 * - DockNodeFindInfo()
 * - DockNodeFindWindowByID()
 * - DockNodeUpdateFlagsAndCollapse()
 * - DockNodeUpdateHasCentralNodeFlag()
 * - DockNodeUpdateVisibleFlag()
 * - DockNodeStartMouseMovingWindow()
 * - DockNodeUpdate()
 * - DockNodeUpdateWindowMenu()
 * - DockNodeBeginAmendTabBar()
 * - DockNodeEndAmendTabBar()
 * - DockNodeUpdateTabBar()
 * - DockNodeAddTabBar()
 * - DockNodeRemoveTabBar()
 * - DockNodeIsDropAllowedOne()
 * - DockNodeIsDropAllowed()
 * - DockNodeCalcTabBarLayout()
 * - DockNodeCalcSplitRects()
 * - DockNodeCalcDropRectsAndTestMousePos()
 * - DockNodePreviewDockSetup()
 * - DockNodePreviewDockRender()
 */

/**
 * ImGuiDockNode(id): a new node on the heap, its fields upstream's constructor's (the struct's defaults).
 *
 * @return The node, the caller's until free_dock_node.
 */
make_dock_node :: fn(id : ImGuiID) -> ptr[mut ImGuiDockNode] {
    node :: new(ImGuiDockNode)
    node.id = id
    return node
}

/** ~ImGuiDockNode: a node and what it holds freed; its tab bar has to be removed first. */
free_dock_node :: fn(node #escaping : ptr[mut ImGuiDockNode]) {
    assert(node.tab_bar == null, "~ImGuiDockNode: a node with a tab bar")
    node.child_nodes[0] = null
    node.child_nodes[1] = null
    runtime.array_free(&node.windows)
    free(node)
}

/** DockNodeGetTabOrder: the order of a docked window's tab in its node's tab bar; -1 when it has none. */
dock_node_get_tab_order :: fn(window #escaping : ptr[mut ImGuiWindow]) -> i32 {
    tab_bar :: window_must_dock_node(window).tab_bar or_return -1
    tab :: tab_bar_find_tab_by_id(tab_bar, window.tab_id) or_return -1
    return tab_bar_get_tab_order(tab_bar, tab)
}

/** DockNodeHideWindowDuringHostWindowCreation: a window hidden for a frame or two, while its host window is made. */
dock_node_hide_window_during_host_window_creation :: fn(window #escaping : ptr[mut ImGuiWindow]) {
    window.hidden = true
    window.hidden_frames_can_skip_items = if window.active { 1 } else { 2 }
}

/**
 * DockNodeAddWindow: a window added to a node, out of the node it was in.
 *
 * @param add_to_tab_bar Whether its tab is added to the node's tab bar, made if there's none.
 */
dock_node_add_window :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    window #escaping : ptr[mut ImGuiWindow],
    add_to_tab_bar : bool
) {
    match window.dock_node {
        case Some(old_node) => {
            // Can overwrite an existing window->DockNode (e.g. pointing to a disabled DockSpace node)
            assert(old_node.id != node.id, "DockNodeAddWindow: a window added to the node it's in")
            dock_node_remove_window(g, old_node, window, 0)
        }
        case None => {}
    }
    assert(
        window.dock_node == null || window.dock_node_as_host == null,
        "DockNodeAddWindow: a window both docked and a dock host"
    )
    imgui_debug_log_docking(g, "[docking] DockNodeAddWindow node 0x%{08X} window '%'\n", node.id, window_name(window))

    /*
     * If more than 2 windows appeared on the same frame leading to the creation of a new hosting window,
     * we'll hide windows until the host window is ready. Hide the 1st window after it's been output (so it is not
     * visible for one frame). We will call DockNodeHideWindowDuringHostWindowCreation() on ourselves in Begin()
     */
    if node.host_window == null && node.windows.count == 1 && node.windows[0].was_active == false {
        dock_node_hide_window_during_host_window_creation(node.windows[0])
    }

    array_add(&node.windows, window)
    node.want_hidden_tab_bar_update = true
    window.dock_node = node
    window.dock_id = node.id
    window.dock_is_active = node.windows.count > 1
    window.dock_tab_want_close = false

    /*
     * When reactivating a node with one or two loose windows, the window pos/size/viewport are authoritative over the
     * node storage. In particular it is important we init the viewport from the first window so we don't create two
     * viewports and drop one.
     */
    if node.host_window == null && dock_node_is_floating_node(node) {
        if node.authority_for_pos == cast[u8](ImGuiDataAuthority.Auto) {
            node.authority_for_pos = cast[u8](ImGuiDataAuthority.Window)
        }
        if node.authority_for_size == cast[u8](ImGuiDataAuthority.Auto) {
            node.authority_for_size = cast[u8](ImGuiDataAuthority.Window)
        }
        if node.authority_for_viewport == cast[u8](ImGuiDataAuthority.Auto) {
            node.authority_for_viewport = cast[u8](ImGuiDataAuthority.Window)
        }
    }

    // Add to tab bar if requested
    if add_to_tab_bar {
        if node.tab_bar == null {
            dock_node_add_tab_bar(g, node)
            tab_bar :: dock_node_must_tab_bar(node)
            tab_bar.next_selected_tab_id = node.selected_tab_id
            tab_bar.selected_tab_id = node.selected_tab_id

            // Add existing windows
            for n in 0..<node.windows.count - 1 {
                // Bounds: adding a tab doesn't change the node's windows, which the checks can't see
                if n >= node.windows.count {
                    break
                }
                tab_bar_add_tab(g, tab_bar, ImGuiTabItemFlags_None, node.windows[n])
            }
        }
        tab_bar_add_tab(g, dock_node_must_tab_bar(node), ImGuiTabItemFlags_Unsorted, window)
    }

    dock_node_update_visible_flag(node)

    /*
     * Update this without waiting for the next time we Begin() in the window, so our host window will have the proper
     * title bar color on its first frame.
     */
    match node.host_window {
        case Some(host_window) => {
            update_window_parent_and_root_links(window, window.flags | ImGuiWindowFlags_ChildWindow, host_window)
        }
        case None => {}
    }
}

/**
 * DockNodeRemoveWindow: a window taken out of its node; the node removed when it's an automatic one left empty.
 *
 * @param save_dock_id The dock ID the window keeps: 0, or the node's.
 */
dock_node_remove_window :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    window #escaping : ptr[mut ImGuiWindow],
    save_dock_id : ImGuiID
) {
    assert(window.dock_node == node, "DockNodeRemoveWindow: a window not in the node")
    /*
     * IM_ASSERT(window->RootWindowDockTree == node->HostWindow);
     * IM_ASSERT(window->LastFrameActive < g.FrameCount);    // We may call this from Begin()
     */
    assert(save_dock_id == 0 || save_dock_id == node.id, "DockNodeRemoveWindow: a dock ID kept of another node")
    imgui_debug_log_docking(
        g,
        "[docking] DockNodeRemoveWindow node 0x%{08X} window '%'\n",
        node.id,
        window_name(window)
    )

    window.dock_node = null
    window.dock_is_active = false
    window.dock_tab_want_close = false
    window.dock_id = save_dock_id
    window.flags &= ~ImGuiWindowFlags_ChildWindow
    match window.parent_window {
        case Some(parent_window) => window_child_windows_find_erase(parent_window, window)
        case None => {}
    }
    // Update immediately
    update_window_parent_and_root_links(window, window.flags, null)

    match node.host_window {
        case Some(host_window) => {
            if host_window.viewport_owned {
                /*
                 * When undocking from a user interaction this will always run in NewFrame() and have not much effect.
                 * But mid-frame, if we clear viewport we need to mark window as hidden as well.
                 */
                window.viewport = null
                window.viewport_id = 0
                window.viewport_owned = false
                window.hidden = true
            }
        }
        case None => {}
    }

    // Remove window
    erased := false
    for n in 0..<node.windows.count {
        if node.windows[n] == window {
            runtime.array_remove(&node.windows, n)
            erased = true
            break
        }
    }
    if !erased {
        assert(erased, "DockNodeRemoveWindow: a window not among the node's")
    }
    if node.visible_window == window {
        node.visible_window = null
    }

    // Remove tab and possibly tab bar
    node.want_hidden_tab_bar_update = true
    match node.tab_bar {
        case Some(tab_bar) => {
            tab_bar_remove_tab(tab_bar, window.tab_id)
            tab_count_threshold_for_tab_bar : usize = if dock_node_is_central_node(node) { 1 } else { 2 }
            if node.windows.count < tab_count_threshold_for_tab_bar {
                dock_node_remove_tab_bar(node)
            }
        }
        case None => {}
    }

    if node.windows.count == 0
        && !dock_node_is_central_node(node)
        && !dock_node_is_dock_space(node)
        && window.dock_id != node.id {
        // Automatic dock nodes delete themselves if they are not holding at least one tab
        dock_context_remove_node(g, node, true)
        return void
    }

    if node.windows.count == 1 && !dock_node_is_central_node(node) {
        match node.host_window {
            case Some(host_window) => {
                remaining_window :: node.windows[0]
                // Note: we used to transport viewport ownership here.
                remaining_window.collapsed = host_window.collapsed
            }
            case None => {}
        }
    }

    /*
     * Updating visibility immediately is required so the DockNodeUpdateRemoveInactiveChilds() processing can reflect
     * changes up the tree
     */
    dock_node_update_visible_flag(node)
}

/** DockNodeMoveChildNodes: src_node's two child nodes moved to dst_node, which has no windows. */
dock_node_move_child_nodes :: fn(
    dst_node #escaping : ptr[mut ImGuiDockNode],
    src_node #escaping : ptr[mut ImGuiDockNode]
) {
    assert(dst_node.windows.count == 0, "DockNodeMoveChildNodes: into a node with windows")
    dst_node.child_nodes[0] = src_node.child_nodes[0]
    dst_node.child_nodes[1] = src_node.child_nodes[1]
    match dst_node.child_nodes[0] {
        case Some(child) => child.parent_node = dst_node
        case None => {}
    }
    match dst_node.child_nodes[1] {
        case Some(child) => child.parent_node = dst_node
        case None => {}
    }
    dst_node.split_axis = src_node.split_axis
    dst_node.size_ref = src_node.size_ref
    src_node.child_nodes[0] = null
    src_node.child_nodes[1] = null
}

/** DockNodeMoveWindows: src_node's windows moved to dst_node, its tab bar with them when dst_node has none. */
dock_node_move_windows :: fn(
    g : ptr[mut ImGuiContext],
    dst_node #escaping : ptr[mut ImGuiDockNode],
    src_node #escaping : ptr[mut ImGuiDockNode]
) {
    // Insert tabs in the same order as currently ordered (node->Windows isn't ordered)
    assert(dst_node != src_node, "DockNodeMoveWindows: a node into itself")
    src_tab_bar :: src_node.tab_bar
    match src_tab_bar {
        case Some(it) => {
            assert(src_node.windows.count <= it.tabs.count, "DockNodeMoveWindows: more windows than tabs")
        }
        case None => {}
    }

    // If the dst_node is empty we can just move the entire tab bar (to preserve selection, scrolling, etc.)
    move_tab_bar :: src_tab_bar != null && dst_node.tab_bar == null
    if move_tab_bar {
        dst_node.tab_bar = src_node.tab_bar
        src_node.tab_bar = null
    }

    // Tab order is not important here, it is preserved by sorting in DockNodeUpdateTabBar().
    for window in src_node.windows {
        window.dock_node = null
        window.dock_is_active = false
        dock_node_add_window(g, dst_node, window, !move_tab_bar)
    }
    runtime.array_free(&src_node.windows)

    if !move_tab_bar {
        match src_node.tab_bar {
            case Some(src) => {
                match dst_node.tab_bar {
                    case Some(dst) => dst.selected_tab_id = src.selected_tab_id
                    case None => {}
                }
                dock_node_remove_tab_bar(src_node)
            }
            case None => {}
        }
    }
}

/** DockNodeApplyPosSizeToWindows: the node's position and size given to each of its windows. */
dock_node_apply_pos_size_to_windows :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    for window in node.windows {
        // We don't assign directly to Pos because it can break the calculation of SizeContents on next frame
        set_window_pos_window(g, window, node.pos, .Always)
        set_window_size_window(g, window, node.size, .Always)
    }
}

/** DockNodeHideHostWindow: the node unbound from its host window, and its tab bar removed. */
dock_node_hide_host_window :: fn(node #escaping : ptr[mut ImGuiDockNode]) {
    match node.host_window {
        case Some(host_window) => {
            if host_window.dock_node_as_host == node {
                host_window.dock_node_as_host = null
            }
            node.host_window = null
        }
        case None => {}
    }

    if node.windows.count == 1 {
        node.visible_window = node.windows[0]
        node.windows[0].dock_is_active = false
    }

    if node.tab_bar != null {
        dock_node_remove_tab_bar(node)
    }
}

// Search function called once by root node in DockNodeUpdate()
ImGuiDockNodeTreeInfo :: struct {
    central_node : ptr[mut ImGuiDockNode]?,
    first_node_with_windows : ptr[mut ImGuiDockNode]?,
    count_nodes_with_windows : i32,
    // ImGuiWindowClass  WindowClassForMerges;
}

/** DockNodeFindInfo: the tree under a node searched for its central node and its nodes with windows. */
dock_node_find_info :: fn(node #escaping : ptr[mut ImGuiDockNode], info : ptr[mut ImGuiDockNodeTreeInfo]) {
    if node.windows.count > 0 {
        if info.first_node_with_windows == null {
            info.first_node_with_windows = node
        }
        info.count_nodes_with_windows += 1
    }
    if dock_node_is_central_node(node) {
        // Should be only one
        assert(info.central_node == null, "DockNodeFindInfo: two central nodes")
        assert(
            dock_node_is_leaf_node(node),
            "If you get this assert: please submit .ini file + repro of actions leading to this."
        )
        info.central_node = node
    }
    if info.count_nodes_with_windows > 1 && info.central_node != null {
        return void
    }
    match node.child_nodes[0] {
        case Some(child) => dock_node_find_info(child, info)
        case None => {}
    }
    match node.child_nodes[1] {
        case Some(child) => dock_node_find_info(child, info)
        case None => {}
    }
}

/** DockNodeFindWindowByID: the node's window of an ID (not 0); null when it has none. */
dock_node_find_window_by_id :: fn(node #escaping : ptr[mut ImGuiDockNode], id : ImGuiID) -> ptr[mut ImGuiWindow]? {
    assert(id != 0, "DockNodeFindWindowByID: ID 0")
    for window in node.windows {
        if window.id == id {
            return window
        }
    }
    return null
}

/*
 * - Remove inactive windows/nodes.
 * - Update visibility flag.
 */
dock_node_update_flags_and_collapse :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    match node.parent_node {
        case Some(parent_node) => {
            assert(
                parent_node.child_nodes[0] == node || parent_node.child_nodes[1] == node,
                "DockNodeUpdateFlagsAndCollapse: a node not among its parent's children"
            )
            // Inherit most flags
            node.shared_flags = parent_node.shared_flags & ImGuiDockNodeFlags_SharedFlagsInheritMask_
        }
        case None => {}
    }

    /*
     * Recurse into children
     * There is the possibility that one of our children becoming empty will delete itself and move its sibling
     * contents into 'node'. If 'node->ChildNode[0]' deletes itself, then 'node->ChildNode[1]->Windows' will be moved
     * into 'node' If 'node->ChildNode[1]' deletes itself, then 'node->ChildNode[0]->Windows' will be moved into 'node'
     * and the "remove inactive windows" loop will have run twice on those windows (harmless)
     */
    node.has_central_node_child = false
    match node.child_nodes[0] {
        case Some(child) => dock_node_update_flags_and_collapse(g, child)
        case None => {}
    }
    match node.child_nodes[1] {
        case Some(child) => dock_node_update_flags_and_collapse(g, child)
        case None => {}
    }

    /*
     * Remove inactive windows, collapse nodes
     * Merge node flags overrides stored in windows
     */
    node.local_flags_in_windows = ImGuiDockNodeFlags_None
    window_n : usize = 0
    loop {
        // Bounds: the loop's condition checks it, which the checks forget across the calls in it
        if window_n >= node.windows.count {
            break
        }
        window :: node.windows[window_n]
        assert(window.dock_node == node, "DockNodeUpdateFlagsAndCollapse: a node's window docked elsewhere")

        node_was_active :: node.last_frame_active + 1 == g.frame_count
        remove := false
        // Can't use 'window->LastFrameActive + 1 < g.FrameCount'. (see #9151)
        remove |= node_was_active && window.was_active == false
        // Submit all _expected_ closures from last frame
        remove |= node_was_active
            && (node.want_close_all || node.want_close_tab_id == window.tab_id)
            && window.has_close_button
            && (window.flags & ImGuiWindowFlags_UnsavedDocument) == 0
        remove |= window.dock_tab_want_close
        if remove {
            window.dock_tab_want_close = false
            if node.windows.count == 1 && !dock_node_is_central_node(node) {
                dock_node_hide_host_window(node)
                node.state = .HostWindowHiddenBecauseSingleWindow
                // Will delete the node so it'll be invalid on return
                dock_node_remove_window(g, node, window, node.id)
                return void
            }
            dock_node_remove_window(g, node, window, node.id)
            continue
        }

        /*
         * FIXME-DOCKING: Missing policies for conflict resolution, hence the "Experimental" tag on this.
         * node->LocalFlagsInWindow &= ~window->WindowClass.DockNodeFlagsOverrideClear;
         */
        node.local_flags_in_windows |= window.window_class.dock_node_flags_override_set
        window_n += 1
    }
    while window_n < node.windows.count
    dock_node_update_merged_flags(node)

    // Auto-hide tab bar option
    node_flags :: node.merged_flags
    if node.want_hidden_tab_bar_update
        && node.windows.count == 1
        && (node_flags & ImGuiDockNodeFlags_AutoHideTabBar) != 0
        && !dock_node_is_hidden_tab_bar(node) {
        node.want_hidden_tab_bar_toggle = true
    }
    node.want_hidden_tab_bar_update = false

    // Cancel toggling if we know our tab bar is enforced to be hidden at all times
    if node.want_hidden_tab_bar_toggle {
        match node.visible_window {
            case Some(visible_window) => {
                if (visible_window.window_class.dock_node_flags_override_set & ImGuiDockNodeFlags_HiddenTabBar) != 0 {
                    node.want_hidden_tab_bar_toggle = false
                }
            }
            case None => {}
        }
    }

    // Apply toggles at a single point of the frame (here!)
    prev_local_flags :: node.local_flags
    if node.windows.count > 1 {
        dock_node_set_local_flags(node, node.local_flags & ~ImGuiDockNodeFlags_HiddenTabBar)
    }
    else if node.want_hidden_tab_bar_toggle {
        dock_node_set_local_flags(node, node.local_flags ~ ImGuiDockNodeFlags_HiddenTabBar)
    }
    if ((node.local_flags ~ prev_local_flags) & ImGuiDockNodeFlags_SavedFlagsMask_) != 0 {
        // Bit flaky to only do this here. Perhaps compare node flags every frame? #9380
        mark_ini_settings_dirty_none(g)
    }
    node.want_hidden_tab_bar_toggle = false

    dock_node_update_visible_flag(node)
}

// This is rarely called as DockNodeUpdateForRootNode() generally does it most frames.
dock_node_update_has_central_node_child :: fn(node #escaping : ptr[mut ImGuiDockNode]) {
    node.has_central_node_child = false
    match node.child_nodes[0] {
        case Some(child) => dock_node_update_has_central_node_child(child)
        case None => {}
    }
    match node.child_nodes[1] {
        case Some(child) => dock_node_update_has_central_node_child(child)
        case None => {}
    }
    if dock_node_is_root_node(node) {
        mark_node := node.central_node
        loop {
            it :: mark_node or_break
            it.has_central_node_child = true
            mark_node = it.parent_node
        }
    }
}

/** DockNodeUpdateVisibleFlag: is_visible worked out again from the node's kind, windows and children. */
dock_node_update_visible_flag :: fn(node #escaping : ptr[mut ImGuiDockNode]) {
    // Update visibility flag
    is_visible := if node.parent_node == null { dock_node_is_dock_space(node) } else { dock_node_is_central_node(node) }
    is_visible |= node.windows.count > 0
    match node.child_nodes[0] {
        case Some(child) => is_visible |= child.is_visible
        case None => {}
    }
    match node.child_nodes[1] {
        case Some(child) => is_visible |= child.is_visible
        case None => {}
    }
    node.is_visible = is_visible
}

/** DockNodeStartMouseMovingWindow: the window that a node wanting to be moved is in starts moving with the mouse. */
dock_node_start_mouse_moving_window :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    window #escaping : ptr[mut ImGuiWindow]
) {
    assert(node.want_mouse_move == true, "DockNodeStartMouseMovingWindow: a node not wanting to move")
    start_mouse_moving_window(g, window)
    g.active_id_click_offset = g.io.mouse_clicked_pos[0] - node.pos
    /*
     * If we are docked into a non moveable root window, StartMouseMovingWindow() won't set g.MovingWindow. Override
     * that decision.
     */
    g.moving_window = window
    node.want_mouse_move = false
}

// Update CentralNode, OnlyNodeWithWindows, LastFocusedNodeID. Copy window class.
dock_node_update_for_root_node :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    dock_node_update_flags_and_collapse(g, node)

    /*
     * - Setup central node pointers
     * - Find if there's only a single visible window in the hierarchy (in which case we need to display a regular
     *   title bar -> FIXME-DOCK: that last part is not done yet!)
     * Cannot merge this with DockNodeUpdateFlagsAndCollapse() because FirstNodeWithWindows is found after window
     * removal and child collapsing
     */
    info := ImGuiDockNodeTreeInfo.{}
    dock_node_find_info(node, &info)
    node.central_node = info.central_node
    node.only_node_with_windows = if info.count_nodes_with_windows == 1 { info.first_node_with_windows } else { null }
    node.count_node_with_windows = info.count_nodes_with_windows
    if node.last_focused_node_id == 0 {
        match info.first_node_with_windows {
            case Some(it) => node.last_focused_node_id = it.id
            case None => {}
        }
    }

    /*
     * Copy the window class from our first window so it can be used for proper dock filtering.
     * When node has mixed windows, prioritize the class with the most constraint (DockingAllowUnclassed = false) as
     * the reference to copy. FIXME-DOCK: We don't recurse properly, this code could be reworked to work from
     * DockNodeUpdateScanRec.
     */
    match info.first_node_with_windows {
        case Some(first_node_with_windows) => {
            // Bounds: a node with windows has one, which the checks can't see
            if first_node_with_windows.windows.count == 0 {
                intrinsics.trap()
            }
            node.window_class = first_node_with_windows.windows[0].window_class
            for n in 1..<first_node_with_windows.windows.count {
                if first_node_with_windows.windows[n].window_class.docking_allow_unclassed == false {
                    node.window_class = first_node_with_windows.windows[n].window_class
                    break
                }
            }
        }
        case None => {}
    }

    mark_node := node.central_node
    loop {
        it :: mark_node or_break
        it.has_central_node_child = true
        mark_node = it.parent_node
    }
}

/** DockNodeSetupHostWindow: a window made the node's host, unbinding the node from any other. */
dock_node_setup_host_window :: fn(
    node #escaping : ptr[mut ImGuiDockNode],
    host_window #escaping : ptr[mut ImGuiWindow]
) {
    /*
     * Remove ourselves from any previous different host window
     * This can happen if a user mistakenly does (see #4295 for details):
     *  - N+0: DockBuilderAddNode(id, 0)    // missing ImGuiDockNodeFlags_DockSpace
     *  - N+1: NewFrame()                   // will create floating host window for that node
     *  - N+1: DockSpace(id)                // requalify node as dockspace, moving host window
     */
    match node.host_window {
        case Some(old_host_window) => {
            if old_host_window != host_window && old_host_window.dock_node_as_host == node {
                old_host_window.dock_node_as_host = null
            }
        }
        case None => {}
    }

    host_window.dock_node_as_host = node
    node.host_window = host_window
}

/**
 * DockNodeUpdate: a node updated for the frame: its host window begun (for a floating root), its splitters, its
 * background and tab bar drawn, and its child nodes updated.
 */
dock_node_update :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    assert(node.last_frame_active != g.frame_count, "DockNodeUpdate: a node updated twice in a frame")
    node.last_frame_alive = g.frame_count
    node.is_bg_drawn_this_frame = false

    node.central_node = null
    node.only_node_with_windows = null
    if dock_node_is_root_node(node) {
        dock_node_update_for_root_node(g, node)
    }

    // Remove tab bar if not needed
    if node.tab_bar != null && dock_node_is_no_tab_bar(node) {
        dock_node_remove_tab_bar(node)
    }

    /*
     * Early out for hidden root dock nodes (when all DockId references are in inactive windows, or there is only 1
     * floating window holding on the DockId)
     */
    want_to_hide_host_window := false
    if dock_node_is_floating_node(node) {
        if node.windows.count <= 1 && dock_node_is_leaf_node(node) {
            if !g.io.config_docking_always_tab_bar
                && (node.windows.count == 0 || !node.windows[0].window_class.docking_always_tab_bar) {
                want_to_hide_host_window = true
            }
        }
        if node.count_node_with_windows == 0 {
            want_to_hide_host_window = true
        }
    }
    if want_to_hide_host_window {
        if node.windows.count == 1 {
            // Floating window pos/size is authoritative
            single_window :: node.windows[0]
            node.pos = single_window.pos
            node.size = single_window.size_full
            node.authority_for_pos = cast[u8](ImGuiDataAuthority.Window)
            node.authority_for_size = cast[u8](ImGuiDataAuthority.Window)
            node.authority_for_viewport = cast[u8](ImGuiDataAuthority.Window)

            // Transfer focus immediately so when we revert to a regular window it is immediately selected
            match node.host_window {
                case Some(host_window) => {
                    if g.nav_window == host_window {
                        focus_window(g, single_window)
                    }
                    imgui_debug_log_viewport(
                        g,
                        "[viewport] Node %{08X} transfer Viewport %{08X}->%{08X} to Window '%'\n",
                        node.id,
                        window_must_viewport(host_window).id,
                        single_window.id,
                        window_name(single_window)
                    )
                    single_window.viewport = host_window.viewport
                    single_window.viewport_id = host_window.viewport_id
                    if host_window.viewport_owned {
                        viewport :: window_must_viewport(single_window)
                        viewport.id = single_window.id
                        viewport.window = single_window
                        single_window.viewport_owned = true
                    }
                }
                case None => {}
            }
            node.ref_viewport_id = single_window.viewport_id
        }

        dock_node_hide_host_window(node)
        node.state = .HostWindowHiddenBecauseSingleWindow
        node.want_close_all = false
        node.want_close_tab_id = 0
        node.has_close_button = false
        node.has_window_menu_button = false
        node.last_frame_active = g.frame_count

        if node.want_mouse_move && node.windows.count == 1 {
            dock_node_start_mouse_moving_window(g, node, node.windows[0])
        }
        return void
    }

    /*
     * In some circumstances we will defer creating the host window (so everything will be kept hidden),
     * while the expected visible window is resizing itself.
     * This is important for first-time (no ini settings restored) single window when io.ConfigDockingAlwaysTabBar is
     * enabled, otherwise the node ends up using the minimum window size. Effectively those windows will take an extra
     * frame to show up:
     *   N+0: Begin(): window created (with no known size), node is created
     *   N+1: DockNodeUpdate(): node skips creating host window / Begin(): window size applied, not visible
     *   N+2: DockNodeUpdate(): node can create host window / Begin(): window becomes visible
     * We could remove this frame if we could reliably calculate the expected window size during node update, before
     * the Begin() code. It would require a generalization of CalcWindowExpectedSize(), probably extracting code away
     * from Begin(). In reality it isn't very important as user quickly ends up with size data in .ini file.
     */
    if node.is_visible && node.host_window == null && dock_node_is_floating_node(node) && dock_node_is_leaf_node(node) {
        assert(node.windows.count > 0, "DockNodeUpdate: a visible floating leaf without windows")
        ref_window : ptr[mut ImGuiWindow]? = null
        // Note that we prune single-window-node settings on .ini loading, so this is generally 0 for them!
        if node.selected_tab_id != 0 {
            ref_window = dock_node_find_window_by_id(node, node.selected_tab_id)
        }
        if ref_window == null {
            ref_window = node.windows[0]
        }
        ref :: window_must(ref_window)
        if ref.auto_fit_frames_x > 0 || ref.auto_fit_frames_y > 0 {
            node.state = .HostWindowHiddenBecauseWindowsAreResizing
            return void
        }
    }

    node_flags :: node.merged_flags

    // Decide if the node will have a close button and a window menu button
    node.has_window_menu_button = node.windows.count > 0 && (node_flags & ImGuiDockNodeFlags_NoWindowMenuButton) == 0
    node.has_close_button = false
    for window in node.windows {
        /*
         * FIXME-DOCK: Setting DockIsActive here means that for single active window in a leaf node, DockIsActive will
         * be cleared until the next Begin() call.
         */
        node.has_close_button |= window.has_close_button
        window.dock_is_active = node.windows.count > 1
    }
    if (node_flags & ImGuiDockNodeFlags_NoCloseButton) != 0 || !g.style.docking_node_has_close_button {
        node.has_close_button = false
    }

    // Bind or create host window
    host_window_opt : ptr[mut ImGuiWindow]? = null
    beginned_into_host_window := false
    if dock_node_is_dock_space(node) {
        // [Explicit root dockspace node]
        assert(node.host_window != null, "DockNodeUpdate: a dockspace node without its host window")
        host_window_opt = node.host_window
    }
    else {
        // [Automatic root or child nodes]
        if dock_node_is_root_node(node) && node.is_visible {
            ref_window : ptr[mut ImGuiWindow]? = if node.windows.count > 0 { node.windows[0] } else { null }

            // Sync Pos
            match ref_window {
                case Some(it) => {
                    if node.authority_for_pos == cast[u8](ImGuiDataAuthority.Window) {
                        set_next_window_pos(g, it.pos)
                    }
                    else if node.authority_for_pos == cast[u8](ImGuiDataAuthority.DockNode) {
                        set_next_window_pos(g, node.pos)
                    }
                }
                case None => {
                    if node.authority_for_pos == cast[u8](ImGuiDataAuthority.DockNode) {
                        set_next_window_pos(g, node.pos)
                    }
                }
            }

            // Sync Size
            match ref_window {
                case Some(it) => {
                    if node.authority_for_size == cast[u8](ImGuiDataAuthority.Window) {
                        set_next_window_size(g, it.size_full)
                    }
                    else if node.authority_for_size == cast[u8](ImGuiDataAuthority.DockNode) {
                        set_next_window_size(g, node.size)
                    }
                }
                case None => {
                    if node.authority_for_size == cast[u8](ImGuiDataAuthority.DockNode) {
                        set_next_window_size(g, node.size)
                    }
                }
            }

            // Sync Collapsed
            match ref_window {
                case Some(it) => {
                    if node.authority_for_size == cast[u8](ImGuiDataAuthority.Window) {
                        set_next_window_collapsed(g, it.collapsed)
                    }
                }
                case None => {}
            }

            // Sync Viewport
            match ref_window {
                case Some(it) => {
                    if node.authority_for_viewport == cast[u8](ImGuiDataAuthority.Window) {
                        set_next_window_viewport(g, it.viewport_id)
                    }
                }
                case None => {
                    if node.authority_for_viewport == cast[u8](ImGuiDataAuthority.Window) && node.ref_viewport_id != 0 {
                        set_next_window_viewport(g, node.ref_viewport_id)
                    }
                }
            }

            set_next_window_class(g, &node.window_class)

            // Begin into the host window
            window_label : u8[20]
            label :: dock_node_get_host_window_title(node, window_label[..])
            window_flags := ImGuiWindowFlags_NoScrollbar
                | ImGuiWindowFlags_NoScrollWithMouse
                | ImGuiWindowFlags_DockNodeHost
            window_flags |= ImGuiWindowFlags_NoFocusOnAppearing
            window_flags |= ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoNavFocus | ImGuiWindowFlags_NoCollapse
            window_flags |= ImGuiWindowFlags_NoTitleBar

            // Don't set ImGuiWindowFlags_NoBackground because it disables borders
            set_next_window_bg_alpha(g, 0.0)
            push_style_var(g, .WindowPadding, f32.[0, 0])
            _ = begin(g, label, null, window_flags)
            pop_style_var(g)
            beginned_into_host_window = true

            host_window :: current_window_must(g)
            host_window_opt = host_window
            dock_node_setup_host_window(node, host_window)
            host_window.dc.cursor_pos = host_window.pos
            node.pos = host_window.pos
            node.size = host_window.size

            /*
             * We set ImGuiWindowFlags_NoFocusOnAppearing because we don't want the host window to take full focus
             * (e.g. steal NavWindow) But we still bring it to the front of display. There's no way to choose this
             * precise behavior via window flags. One simple case to ponder is: window A has a toggle to create windows
             * B/C/D. Dock B/C/D together, clear the toggle and enable it again. When reappearing B/C/D will request
             * focus and be moved to the top of the display pile, but they are not linked to the dock host window
             * during the frame they appear. The dock host window would keep its old display order, and the sorting
             * in EndFrame would move B/C/D back after the dock host window, losing their top-most status.
             */
            if host_window.appearing {
                bring_window_to_display_front(g, host_window)
            }

            node.authority_for_pos = cast[u8](ImGuiDataAuthority.Auto)
            node.authority_for_size = cast[u8](ImGuiDataAuthority.Auto)
            node.authority_for_viewport = cast[u8](ImGuiDataAuthority.Auto)
        }
        else {
            match node.parent_node {
                case Some(parent_node) => {
                    host_window_opt = parent_node.host_window
                    node.host_window = host_window_opt
                    node.authority_for_pos = cast[u8](ImGuiDataAuthority.Auto)
                    node.authority_for_size = cast[u8](ImGuiDataAuthority.Auto)
                    node.authority_for_viewport = cast[u8](ImGuiDataAuthority.Auto)
                }
                case None => {}
            }
        }
        if node.want_mouse_move {
            match node.host_window {
                case Some(host_window) => dock_node_start_mouse_moving_window(g, node, host_window)
                case None => {}
            }
        }
    }
    // Clear when we have a host window
    node.ref_viewport_id = 0

    // Update focused node (the one whose title bar is highlighted) within a node tree
    if dock_node_is_split_node(node) {
        assert(node.tab_bar == null, "DockNodeUpdate: a split node with a tab bar")
    }
    if dock_node_is_root_node(node) {
        p_window : ptr[mut ImGuiWindow]? = match g.nav_window {
            case Some(nav_window) => nav_window.root_window
            case None => null
        }
        loop {
            it :: p_window or_break
            it_dock_node :: it.dock_node or_break
            p_node :: dock_node_get_root_node(it_dock_node)
            if p_node == node {
                // Note: not using root node ID!
                node.last_focused_node_id = it_dock_node.id
                break
            }
            match p_node.host_window {
                case Some(p_host_window) => p_window = p_host_window.root_window
                case None => p_window = null
            }
        }
    }

    /*
     * Register a hit-test hole in the window unless we are currently dragging a window that is compatible with our
     * dockspace
     */
    central_node_opt :: node.central_node
    central_node_hole := false
    if dock_node_is_root_node(node)
        && host_window_opt != null
        && (node_flags & ImGuiDockNodeFlags_PassthruCentralNode) != 0 {
        match central_node_opt {
            case Some(it) => central_node_hole = dock_node_is_empty(it)
            case None => {}
        }
    }
    central_node_hole_register_hit_test_hole := central_node_hole
    if central_node_hole {
        match get_drag_drop_payload(g) {
            case Some(payload) => {
                if payload_is_data_type(payload, IMGUI_PAYLOAD_TYPE_WINDOW)
                    && dock_node_is_drop_allowed(
                        g,
                        window_must(host_window_opt),
                        cast[ptr[ptr[mut ImGuiWindow]]](payload.data)^
                    ) {
                    central_node_hole_register_hit_test_hole = false
                }
            }
            case None => {}
        }
    }
    if central_node_hole_register_hit_test_hole {
        /*
         * We add a little padding to match the "resize from edges" behavior and allow grabbing the splitter easily.
         * (But we only add it if there's something else on the other side of the hole, otherwise for e.g. fullscreen
         * covering passthru node we'd have a gap on the edge not covered by the hole)
         * We cannot pass this flag without the DockSpace() api. Testing this because we also setup the hole in
         * host_window->ParentNode
         */
        assert(dock_node_is_dock_space(node), "DockNodeUpdate: PassthruCentralNode on a node that isn't a dockspace")
        central_node :: dock_node_must(central_node_opt)
        host_window :: window_must(host_window_opt)
        root_node :: dock_node_get_root_node(central_node)
        root_rect :: ImRect.{root_node.pos, root_node.pos + root_node.size}
        hole_rect := ImRect.{central_node.pos, central_node.pos + central_node.size}
        if hole_rect.min.x > root_rect.min.x {
            hole_rect.min.x += g.windows_border_hover_padding
        }
        if hole_rect.max.x < root_rect.max.x {
            hole_rect.max.x -= g.windows_border_hover_padding
        }
        if hole_rect.min.y > root_rect.min.y {
            hole_rect.min.y += g.windows_border_hover_padding
        }
        if hole_rect.max.y < root_rect.max.y {
            hole_rect.max.y -= g.windows_border_hover_padding
        }
        // GetForegroundDrawList()->AddRect(hole_rect.Min, hole_rect.Max, IM_COL32(255, 0, 0, 255));
        if central_node_hole && !rect_is_inverted(&hole_rect) {
            set_window_hit_test_hole(host_window, hole_rect.min, hole_rect.max - hole_rect.min)
            match host_window.parent_window {
                case Some(parent_window) => {
                    set_window_hit_test_hole(parent_window, hole_rect.min, hole_rect.max - hole_rect.min)
                }
                case None => {}
            }
        }
    }

    // Update position/size, process and draw resizing splitters
    if dock_node_is_root_node(node) {
        match host_window_opt {
            case Some(host_window) => {
                dock_node_tree_update_pos_size(g, node, host_window.pos, host_window.size)
                push_style_color(g, .Separator, g.style.colors[cast[usize](ImGuiCol.Border)])
                push_style_color(g, .SeparatorActive, g.style.colors[cast[usize](ImGuiCol.ResizeGripActive)])
                push_style_color(g, .SeparatorHovered, g.style.colors[cast[usize](ImGuiCol.ResizeGripHovered)])
                dock_node_tree_update_splitter(g, node)
                pop_style_color(g, 3)
            }
            case None => {}
        }
    }

    // Draw empty node background (currently can only be the Central Node)
    match host_window_opt {
        case Some(host_window) => {
            if dock_node_is_empty(node) && node.is_visible {
                draw_list_channels_set_current(host_window.draw_list, DOCKING_HOST_DRAW_CHANNEL_BG)
                node.last_bg_color = if (node_flags & ImGuiDockNodeFlags_PassthruCentralNode) != 0 {
                    0
                }
                else {
                    get_color_u32(g, .DockingEmptyBg)
                }
                if node.last_bg_color != 0 {
                    draw_list_add_rect_filled(host_window.draw_list, node.pos, node.pos + node.size, node.last_bg_color)
                }
                node.is_bg_drawn_this_frame = true
            }
        }
        case None => {}
    }

    /*
     * Draw whole dockspace background if ImGuiDockNodeFlags_PassthruCentralNode is set.
     * We need to draw a background at the root level if requested by ImGuiDockNodeFlags_PassthruCentralNode, but we
     * will only know the correct pos/size _after_ processing the resizing splitters. So we are using the DrawList
     * channel splitting facility to submit drawing primitives out of order!
     */
    render_dockspace_bg :: dock_node_is_root_node(node)
        && host_window_opt != null
        && (node_flags & ImGuiDockNodeFlags_PassthruCentralNode) != 0
    if render_dockspace_bg && node.is_visible {
        host_window :: window_must(host_window_opt)
        draw_list_channels_set_current(host_window.draw_list, DOCKING_HOST_DRAW_CHANNEL_BG)
        if central_node_hole {
            render_rect_filled_with_hole(
                host_window.draw_list,
                dock_node_rect(node),
                dock_node_rect(dock_node_must(central_node_opt)),
                get_color_u32(g, .WindowBg),
                0.0
            )
        }
        else {
            draw_list_add_rect_filled(
                host_window.draw_list,
                node.pos,
                node.pos + node.size,
                get_color_u32(g, .WindowBg),
                0.0
            )
        }
    }

    // Draw and populate Tab Bar
    match host_window_opt {
        case Some(host_window) => draw_list_channels_set_current(host_window.draw_list, DOCKING_HOST_DRAW_CHANNEL_FG)
        case None => {}
    }
    if host_window_opt != null && node.windows.count > 0 {
        dock_node_update_tab_bar(g, node, window_must(host_window_opt))
    }
    else {
        node.want_close_all = false
        node.want_close_tab_id = 0
        node.is_focused = false
    }
    selected_from_tab_bar := false
    match node.tab_bar {
        case Some(tab_bar) => {
            if tab_bar.selected_tab_id != 0 {
                node.selected_tab_id = tab_bar.selected_tab_id
                selected_from_tab_bar = true
            }
        }
        case None => {}
    }
    if !selected_from_tab_bar && node.windows.count > 0 {
        node.selected_tab_id = node.windows[0].tab_id
    }

    // Draw payload drop target
    match host_window_opt {
        case Some(host_window) => {
            if node.is_visible {
                moving_window_is_host := match g.moving_window {
                    case Some(moving_window) => moving_window.root_window_dock_tree == host_window
                    case None => false
                }
                if dock_node_is_root_node(node) && !moving_window_is_host {
                    begin_dockable_drag_drop_target(g, host_window)
                }
            }
        }
        case None => {}
    }

    // We update this after DockNodeUpdateTabBar()
    node.last_frame_active = g.frame_count

    /*
     * Recurse into children
     * FIXME-DOCK FIXME-OPT: Should not need to recurse into children
     */
    match host_window_opt {
        case Some(host_window) => {
            match node.child_nodes[0] {
                case Some(child) => dock_node_update(g, child)
                case None => {}
            }
            match node.child_nodes[1] {
                case Some(child) => dock_node_update(g, child)
                case None => {}
            }

            // Render outer borders last (after the tab bar)
            if dock_node_is_root_node(node) {
                render_window_outer_borders(g, host_window)
            }
        }
        case None => {}
    }

    /*
     * End host window
     * -V1020
     */
    if beginned_into_host_window {
        end(g)
    }
}

/*
 * Compare TabItem nodes given the last known DockOrder (will persist in .ini file as hint), used to sort tabs when
 * multiple tabs are added on the same frame.
 */
tab_item_comparer_by_dock_order :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: window_must(cast[ptr[ImGuiTabItem]](lhs).window)
    b :: window_must(cast[ptr[ImGuiTabItem]](rhs).window)
    a_order : i64 = if a.dock_order == -1 { 0x7FFFFFFF } else { cast[i64](a.dock_order) }
    b_order : i64 = if b.dock_order == -1 { 0x7FFFFFFF } else { cast[i64](b.dock_order) }
    d :: cast[i32](a_order - b_order)
    if d != 0 {
        return d
    }
    return cast[i32](a.begin_order_within_context) - cast[i32](b.begin_order_within_context)
}

/*
 * Default handler for g.DockNodeWindowMenuHandler(): display the list of windows for a given dock-node.
 * This is exceptionally stored in a function pointer to allow user applications to tweak this menu (undocumented)
 * Custom overrides may want to decorate, group, sort entries.
 * Please note those are internal structures: if you copy this expect occasional breakage.
 * (if you don't need to modify the "Tabs.Size == 1" behavior/path it is recommended you call this function in your
 * handler)
 */
dock_node_window_menu_handler_default :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    tab_bar : ptr[mut ImGuiTabBar]
) {
    if tab_bar.tabs.count == 1 {
        // "Hide tab bar" option. Being one of our rare user-facing strings we pull it from a table.
        if menu_item(g, localize_get_msg(g, .DockingHideTabBar), "", dock_node_is_hidden_tab_bar(node)) {
            node.want_hidden_tab_bar_toggle = true
        }
    }
    else {
        // Display a selectable list of windows in this docking node
        for tab_n in 0..<tab_bar.tabs.count {
            // Bounds: a selectable doesn't change the tabs, which the checks can't see
            if tab_n >= tab_bar.tabs.count {
                break
            }
            tab :: &tab_bar.tabs[tab_n]
            if (tab.flags & ImGuiTabItemFlags_Button) != 0 {
                continue
            }
            if selectable(g, tab_bar_get_tab_name(tab_bar, tab), tab.id == tab_bar.selected_tab_id) {
                tab_bar_queue_focus(tab_bar, tab)
            }
            same_line(g)
            text(g, "   ")
        }
    }
}

/**
 * DockNodeWindowMenuUpdate: the node's window menu popup, when it's open, filled by g.dock_node_window_menu_handler.
 */
dock_node_window_menu_update :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    tab_bar #escaping : ptr[mut ImGuiTabBar]
) {
    // Try to position the menu so it is more likely to stay within the same viewport
    if g.style.window_menu_button_position == .Left {
        set_next_window_pos(g, f32.[node.pos.x, node.pos.y + get_frame_height(g)], .Always, f32.[0.0, 0.0])
    }
    else {
        set_next_window_pos(
            g,
            f32.[node.pos.x + node.size.x, node.pos.y + get_frame_height(g)],
            .Always,
            f32.[1.0, 0.0]
        )
    }
    if begin_popup(g, "#WindowMenu") {
        node.is_focused = true
        match g.dock_node_window_menu_handler {
            case Some(handler) => handler(g, node, tab_bar)
            case None => {}
        }
        end_popup(g)
    }
}

// User helper to append/amend into a dock node tab bar. Most commonly used to add e.g. a "+" button.
dock_node_begin_amend_tab_bar :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) -> bool {
    tab_bar :: node.tab_bar or_return false
    host_window :: node.host_window or_return false
    if (node.merged_flags & ImGuiDockNodeFlags_KeepAliveOnly) != 0 {
        return false
    }
    if tab_bar.id == 0 {
        return false
    }
    _ = begin(g, window_name(host_window))
    push_override_id(g, node.id)
    ret :: begin_tab_bar_ex(g, tab_bar, tab_bar.bar_rect, tab_bar.flags)
    assert(ret, "DockNodeBeginAmendTabBar: the node's tab bar isn't visible")
    return true
}

/** DockNodeEndAmendTabBar: ends what dock_node_begin_amend_tab_bar began, when it returned true. */
dock_node_end_amend_tab_bar :: fn(g : ptr[mut ImGuiContext]) {
    end_tab_bar(g)
    pop_id(g)
    end(g)
}

/** IsDockNodeTitleBarHighlighted: whether a node's title bar shows as focused. */
is_dock_node_title_bar_highlighted :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    root_node #escaping : ptr[mut ImGuiDockNode]
) -> bool {
    // CTRL+Tab highlight (only highlighting leaf node, not whole hierarchy)
    match g.nav_windowing_target {
        case Some(target) => return target.dock_node == node
        case None => {}
    }

    // FIXME-DOCKING: May want alternative to treat central node void differently? e.g. if (g.NavWindow == host_window)
    match g.nav_window {
        case Some(nav_window) => {
            if root_node.last_focused_node_id == node.id {
                /*
                 * FIXME: This could all be backed in RootWindowForTitleBarHighlight? Probably need to reorganize for
                 * both dock nodes + other RootWindowForTitleBarHighlight users (not-node)
                 */
                parent_window := window_must(nav_window.root_window)
                loop {
                    parent_window = window_must(window_must(parent_window.parent_window).root_window)
                }
                while (parent_window.flags & ImGuiWindowFlags_ChildMenu) != 0
                start_parent_node :: if parent_window.dock_node_as_host != null {
                    parent_window.dock_node_as_host
                }
                else {
                    parent_window.dock_node
                }
                parent_node_it := start_parent_node
                loop {
                    it :: parent_node_it or_break
                    parent_node :: dock_node_get_root_node(it)
                    if parent_node == root_node {
                        return true
                    }
                    match parent_node.host_window {
                        case Some(host_window) => parent_node_it = window_must(host_window.root_window).dock_node
                        case None => parent_node_it = null
                    }
                }
            }
        }
        case None => {}
    }
    return false
}

// Submit the tab bar corresponding to a dock node and various housekeeping details.
dock_node_update_tab_bar :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    host_window #escaping : ptr[mut ImGuiWindow]
) {
    style :: &g.style

    node_was_active :: node.last_frame_active + 1 == g.frame_count
    node.want_close_all = false
    node.want_close_tab_id = 0

    // Decide if we should use a focused title bar color
    is_focused := false
    root_node :: dock_node_get_root_node(node)
    if is_dock_node_title_bar_highlighted(g, node, root_node) {
        is_focused = true
    }

    // Hidden tab bar will show a triangle on the upper-left (in Begin)
    if dock_node_is_hidden_tab_bar(node) || dock_node_is_no_tab_bar(node) {
        node.visible_window = if node.windows.count > 0 { node.windows[0] } else { null }
        node.is_focused = is_focused
        if is_focused {
            node.last_frame_focused = g.frame_count
        }
        match node.visible_window {
            case Some(visible_window) => {
                // Notify root of visible window (used to display title in OS task bar)
                if is_focused || root_node.visible_window == null {
                    root_node.visible_window = visible_window
                }
                match node.tab_bar {
                    case Some(tab_bar) => tab_bar.visible_tab_contents_id = visible_window.tab_id
                    case None => {}
                }
            }
            case None => {}
        }
        return void
    }

    /*
     * Move ourselves to the Menu layer (so we can be accessed by tapping Alt) + undo SkipItems flag in order to draw
     * over the title bar even if the window is collapsed
     */
    backup_skip_item :: host_window.skip_items
    if !dock_node_is_dock_space(node) {
        host_window.skip_items = false
        host_window.dc.nav_layer_current = .Menu
    }

    /*
     * Use PushOverrideID() instead of PushID() to use the node id _without_ the host window ID.
     * This is to facilitate computing those ID from the outside, and will affect more or less only the ID of the
     * collapse button, popup and tabs, as docked windows themselves will override the stack with their own root ID.
     */
    push_override_id(g, node.id)
    // Tab bars are automatically destroyed when a node gets hidden
    tab_bar_is_recreated :: node.tab_bar == null
    if tab_bar_is_recreated {
        dock_node_add_tab_bar(g, node)
    }
    tab_bar :: dock_node_must_tab_bar(node)

    focus_tab_id : ImGuiID = 0
    node.is_focused = is_focused

    node_flags :: node.merged_flags
    has_window_menu_button :: (node_flags & ImGuiDockNodeFlags_NoWindowMenuButton) == 0
        && style.window_menu_button_position != .None

    /*
     * In a dock node, the Collapse Button turns into the Window Menu button.
     * FIXME-DOCK FIXME-OPT: Could we recycle popups id across multiple dock nodes?
     */
    if has_window_menu_button && is_popup_open(g, "#WindowMenu") {
        next_selected_tab_id :: tab_bar.next_selected_tab_id
        dock_node_window_menu_update(g, node, tab_bar)
        if tab_bar.next_selected_tab_id != 0 && tab_bar.next_selected_tab_id != next_selected_tab_id {
            focus_tab_id = tab_bar.next_selected_tab_id
        }
        is_focused |= node.is_focused
    }

    // Layout
    title_bar_rect := ImRect.{}
    tab_bar_rect := ImRect.{}
    window_menu_button_pos := f32.[0, 0]
    close_button_pos := f32.[0, 0]
    dock_node_calc_tab_bar_layout(g, node, &title_bar_rect, &tab_bar_rect, &window_menu_button_pos, &close_button_pos)

    // Submit new tabs, they will be added as Unsorted and sorted below based on relative DockOrder value.
    tabs_count_old :: tab_bar.tabs.count
    for window in node.windows {
        if tab_bar_find_tab_by_id(tab_bar, window.tab_id) == null {
            tab_bar_add_tab(g, tab_bar, ImGuiTabItemFlags_Unsorted, window)
        }
    }

    // Title bar
    if is_focused {
        node.last_frame_focused = g.frame_count
    }
    title_bar_col :: get_color_u32(
        g,
        if host_window.collapsed {
            ImGuiCol.TitleBgCollapsed
        }
        else if is_focused {
            ImGuiCol.TitleBgActive
        }
        else {
            ImGuiCol.TitleBg
        }
    )
    rounding_flags :: calc_rounding_flags_for_rect_in_rect(
        title_bar_rect,
        window_rect(host_window),
        g.style.docking_separator_size
    )
    draw_list_add_rect_filled(
        host_window.draw_list,
        title_bar_rect.min,
        title_bar_rect.max,
        title_bar_col,
        host_window.window_rounding,
        rounding_flags
    )

    // Docking/Collapse button
    if has_window_menu_button {
        // == DockNodeGetWindowMenuButtonId(node)
        if collapse_button(g, window_get_id(g, host_window, "#COLLAPSE"), window_menu_button_pos, node) {
            _ = open_popup(g, "#WindowMenu")
        }
        if is_item_active(g) {
            focus_tab_id = tab_bar.selected_tab_id
        }
        if is_item_hovered(g, ImGuiHoveredFlags_ForTooltip | ImGuiHoveredFlags_DelayNormal)
            && g.hovered_id_timer > 0.5 {
            set_tooltip(g, "%", localize_get_msg(g, .DockingDragToUndockOrMoveNode))
        }
    }

    // If multiple tabs are appearing on the same frame, sort them based on their persistent DockOrder value
    tabs_unsorted_start := tab_bar.tabs.count
    for tab_n in 0..<tab_bar.tabs.count #reverse {
        if (tab_bar.tabs[tab_n].flags & ImGuiTabItemFlags_Unsorted) == 0 {
            break
        }
        /*
         * FIXME-DOCK: Consider only clearing the flag after the tab has been alive for a few consecutive frames,
         * allowing late comers to not break sorting?
         */
        tab_bar.tabs[tab_n].flags &= ~ImGuiTabItemFlags_Unsorted
        tabs_unsorted_start = tab_n
    }
    if tab_bar.tabs.count > tabs_unsorted_start {
        imgui_debug_log_docking(
            g,
            "[docking] In node 0x%{08X}: % new appearing tabs:%\n",
            node.id,
            tab_bar.tabs.count - tabs_unsorted_start,
            if tab_bar.tabs.count > tabs_unsorted_start + 1 { " (will sort)" } else { "" }
        )
        for tab_n in tabs_unsorted_start..<tab_bar.tabs.count {
            // Bounds: the debug log's calls forget the tabs' count
            if tab_n >= tab_bar.tabs.count {
                break
            }
            tab :: &tab_bar.tabs[tab_n]
            imgui_debug_log_docking(
                g,
                "[docking] - Tab 0x%{08X} '%' Order %\n",
                tab.id,
                tab_bar_get_tab_name(tab_bar, tab),
                match tab.window {
                    case Some(it) => cast[i32](it.dock_order)
                    case None => -1
                }
            )
        }
        imgui_debug_log_docking(
            g,
            "[docking] SelectedTabId = 0x%{08X}, NavWindow->TabId = 0x%{08X}\n",
            node.selected_tab_id,
            match g.nav_window {
                case Some(it) => it.tab_id
                case None => cast[ImGuiID](-1)
            }
        )
        // Bounds: the start's own check, which the debug log's calls before it forget
        if tab_bar.tabs.count > tabs_unsorted_start + 1 && tabs_unsorted_start < tab_bar.tabs.count {
            im_qsort(
                cast[mut rawptr](&tab_bar.tabs[tabs_unsorted_start]),
                tab_bar.tabs.count - tabs_unsorted_start,
                size_of(ImGuiTabItem),
                tab_item_comparer_by_dock_order
            )
        }
    }

    // Apply NavWindow focus back to the tab bar
    match g.nav_window {
        case Some(nav_window) => {
            nav_root_window :: window_must(nav_window.root_window)
            if nav_root_window.dock_node == node {
                tab_bar.selected_tab_id = nav_root_window.tab_id
            }
        }
        case None => {}
    }

    // Select newly added tabs, or persistent tab ID if the tab bar was just recreated
    if tab_bar_is_recreated && tab_bar_find_tab_by_id(tab_bar, node.selected_tab_id) != null {
        tab_bar.selected_tab_id = node.selected_tab_id
        tab_bar.next_selected_tab_id = node.selected_tab_id
    }
    else if tab_bar.tabs.count > tabs_count_old {
        last_tab_window :: window_must(tab_bar.tabs[tab_bar.tabs.count - 1].window)
        tab_bar.selected_tab_id = last_tab_window.tab_id
        tab_bar.next_selected_tab_id = last_tab_window.tab_id
    }

    // Begin tab bar
    tab_bar_flags := g.config_docking_tab_bar_flags
    if !host_window.collapsed && is_focused {
        tab_bar_flags |= ImGuiTabBarFlags_IsFocused
    }
    // GetID("#TabBar");
    tab_bar.id = node.id
    // Separator covers the whole node width
    tab_bar.separator_min_x = node.pos.x + host_window.window_border_size
    tab_bar.separator_max_x = node.pos.x + node.size.x - host_window.window_border_size
    _ = begin_tab_bar_ex(g, tab_bar, tab_bar_rect, tab_bar_flags)
    // host_window->DrawList->AddRect(tab_bar_rect.Min, tab_bar_rect.Max, IM_COL32(255,0,255,255));

    // Backup style colors
    backup_style_cols : ImVec4[ImGuiWindowDockStyleCol_COUNT]
    for color_n in 0..<ImGuiWindowDockStyleCol_COUNT {
        backup_style_cols[color_n] = g.style.colors[cast[usize](GWindowDockStyleColors[color_n])]
    }

    // Submit actual tabs
    node.visible_window = null
    for window_n in 0..<node.windows.count {
        // Bounds: submitting a tab doesn't change the node's windows, which the checks can't see
        if window_n >= node.windows.count {
            break
        }
        window :: node.windows[window_n]
        if window.last_frame_active + 1 < g.frame_count && node_was_active {
            /*
             * FIXME: Not sure if that's still taken/useful, as windows are normally removed in
             * DockNodeUpdateFlagsAndCollapse().
             */
            continue
        }

        tab_item_flags : ImGuiTabItemFlags = 0
        tab_item_flags |= window.window_class.tab_item_flags_override_set
        if (window.flags & ImGuiWindowFlags_UnsavedDocument) != 0 {
            tab_item_flags |= ImGuiTabItemFlags_UnsavedDocument
        }
        if (tab_bar.flags & ImGuiTabBarFlags_NoCloseWithMiddleMouseButton) != 0 {
            tab_item_flags |= ImGuiTabItemFlags_NoCloseWithMiddleMouseButton
        }

        // Apply stored style overrides for the window
        for color_n in 0..<ImGuiWindowDockStyleCol_COUNT {
            g.style.colors[cast[usize](GWindowDockStyleColors[color_n])] = color_convert_u32_to_float4(
                window.dock_style.colors[color_n]
            )
        }

        /*
         * Note that TabItemEx() calls TabBarCalcTabID() so our tab item ID will ignore the current ID stack (rightly
         * so)
         */
        tab_open := true
        _ = tab_item_ex(
            g,
            tab_bar,
            window_name(window),
            if window.has_close_button { &tab_open } else { null },
            tab_item_flags,
            window
        )
        if !tab_open {
            node.want_close_tab_id = window.tab_id
        }
        if tab_bar.visible_tab_contents_id == window.tab_id {
            node.visible_window = window
        }

        // Store last item data so it can be queried with IsItemXXX functions after the user Begin() call
        window.dc.dock_tab_item_status_flags = g.last_item_data.status_flags
        window.dc.dock_tab_item_rect = g.last_item_data.rect

        // Update navigation ID on menu layer
        match g.nav_window {
            case Some(nav_window) => {
                if nav_window.root_window == window
                    && (window.dc.nav_layers_active_mask & (cast[i16](1) << cast[u32](ImGuiNavLayer.Menu))) == 0 {
                    host_window.nav_last_ids[1] = window.tab_id
                }
            }
            case None => {}
        }
    }

    // Restore style colors
    for color_n in 0..<ImGuiWindowDockStyleCol_COUNT {
        g.style.colors[cast[usize](GWindowDockStyleColors[color_n])] = backup_style_cols[color_n]
    }

    // Notify root of visible window (used to display title in OS task bar)
    match node.visible_window {
        case Some(visible_window) => {
            if is_focused || root_node.visible_window == null {
                root_node.visible_window = visible_window
            }
        }
        case None => {}
    }

    /*
     * Close button (after VisibleWindow was updated)
     * Note that VisibleWindow may have been overridden by CTRL+Tabbing, so VisibleWindow->TabId may be != from
     * tab_bar->SelectedTabId
     */
    close_button_is_enabled := false
    match node.visible_window {
        case Some(it) => close_button_is_enabled = node.has_close_button && it.has_close_button
        case None => {}
    }
    close_button_is_visible :: node.has_close_button
    /*
     * const bool close_button_is_visible = close_button_is_enabled; // Most people would expect this behavior of not
     * even showing the button (leaving a hole since we can't claim that space as other windows in the tab bar have
     * one)
     */
    if close_button_is_visible {
        if !close_button_is_enabled {
            push_item_flag(g, ImGuiItemFlags_Disabled, true)
            push_style_color(g, .Text, style.colors[cast[usize](ImGuiCol.Text)] * f32.[1.0, 1.0, 1.0, 0.4])
        }
        if close_button(g, window_get_id(g, host_window, "#CLOSE"), close_button_pos) {
            node.want_close_all = true
            for n in 0..<tab_bar.tabs.count {
                tab_bar_close_tab(tab_bar, &tab_bar.tabs[n])
            }
        }
        /*
         * if (IsItemActive())
         *    focus_tab_id = tab_bar->SelectedTabId;
         */
        if !close_button_is_enabled {
            pop_style_color(g)
            pop_item_flag(g)
        }
    }

    /*
     * When clicking on the title bar outside of tabs, we still focus the selected tab for that node
     * FIXME: TabItems submitted earlier use AllowItemOverlap so we manually perform a more specific test for now
     * (hovered || held) in order to not cover them.
     */
    title_bar_id :: window_get_id(g, host_window, "#TITLEBAR")
    if g.hovered_id == 0 || g.hovered_id == title_bar_id || g.active_id == title_bar_id {
        /*
         * AllowOverlap mode required for appending into dock node tab bar,
         * otherwise dragging window will steal HoveredId and amended tabs cannot get them.
         */
        held := false
        keep_alive_id(g, title_bar_id)
        _ = button_behavior(g, title_bar_rect, title_bar_id, null, &held, ImGuiButtonFlags_AllowOverlap)
        if g.hovered_id == title_bar_id {
            g.last_item_data.id = title_bar_id
        }
        if held {
            if is_mouse_clicked(g, .Left) {
                focus_tab_id = tab_bar.selected_tab_id
            }

            // Forward moving request to selected window
            match tab_bar_find_tab_by_id(tab_bar, tab_bar.selected_tab_id) {
                case Some(tab) => {
                    // Undock from tab bar empty space
                    moved_window :: match tab.window {
                        case Some(it) => it
                        case None => window_must(node.host_window)
                    }
                    start_mouse_moving_window_or_node(g, moved_window, node, false)
                }
                case None => {}
            }
        }
    }

    /*
     * Forward focus from host node to selected window
     * if (is_focused && g.NavWindow == host_window && !g.NavWindowingTarget)
     *    focus_tab_id = tab_bar->SelectedTabId;
     */

    /*
     * When clicked on a tab we requested focus to the docked child
     * This overrides the value set by "forward focus from host node to selected window".
     */
    if tab_bar.next_selected_tab_id != 0 {
        focus_tab_id = tab_bar.next_selected_tab_id
    }

    // Apply navigation focus
    if focus_tab_id != 0 {
        match tab_bar_find_tab_by_id(tab_bar, focus_tab_id) {
            case Some(tab) => {
                match tab.window {
                    case Some(tab_window) => {
                        focus_window(g, tab_window)
                        // only init if FocusWindow() didn't restore anything.
                        if g.nav_id == 0 {
                            nav_init_window(g, tab_window, false)
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }

    end_tab_bar(g)
    pop_id(g)

    // Restore SkipItems flag
    if !dock_node_is_dock_space(node) {
        host_window.dc.nav_layer_current = .Main
        host_window.skip_items = backup_skip_item
    }
}

/** DockNodeAddTabBar: a new tab bar for a node that has none, on the heap, the node's. */
dock_node_add_tab_bar :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    assert(node.tab_bar == null, "DockNodeAddTabBar: a node with a tab bar already")
    node.tab_bar = new(ImGuiTabBar)
}

/** DockNodeRemoveTabBar: the node's tab bar, if any, freed. */
dock_node_remove_tab_bar :: fn(node #escaping : ptr[mut ImGuiDockNode]) {
    tab_bar :: node.tab_bar or_return void
    free_tab_bar(tab_bar)
    free(tab_bar)
    node.tab_bar = null
}

/** DockNodeIsDropAllowedOne: whether one window may be docked into a host window, by their classes and popups. */
dock_node_is_drop_allowed_one :: fn(
    g : ptr[mut ImGuiContext],
    payload #escaping : ptr[mut ImGuiWindow],
    host_window #escaping : ptr[mut ImGuiWindow]
) -> bool {
    match host_window.dock_node_as_host {
        case Some(host_node) => {
            if dock_node_is_dock_space(host_node)
                && payload.begin_order_within_context < host_window.begin_order_within_context {
                return false
            }
        }
        case None => {}
    }

    host_class :: match host_window.dock_node_as_host {
        case Some(host_node) => &host_node.window_class
        case None => &host_window.window_class
    }
    payload_class :: &payload.window_class
    if host_class.class_id != payload_class.class_id {
        pass := false
        if host_class.class_id != 0 && host_class.docking_allow_unclassed && payload_class.class_id == 0 {
            pass = true
        }
        if payload_class.class_id != 0 && payload_class.docking_allow_unclassed && host_class.class_id == 0 {
            pass = true
        }
        if !pass {
            return false
        }
    }

    /*
     * Prevent docking any window created above a popup
     * Technically we should support it (e.g. in the case of a long-lived modal window that had fancy docking
     * features), by e.g. adding a 'if (!ImGui::IsWindowWithinBeginStackOf(host_window, popup_window))' test. But it
     * would require more work on our end because the dock host window is technically created in NewFrame() and our
     * ->ParentXXX and ->RootXXX pointers inside windows are currently misleading or lacking.
     */
    for i in 0..<g.open_popup_stack.count #reverse {
        popup_window :: g.open_popup_stack[i].window or_continue
        // Payload is created from within a popup begin stack.
        if is_window_within_begin_stack_of(payload, popup_window) {
            return false
        }
    }

    return true
}

/** DockNodeIsDropAllowed: whether a payload (a window, or a host window of a node) may be docked into a host window. */
dock_node_is_drop_allowed :: fn(
    g : ptr[mut ImGuiContext],
    host_window #escaping : ptr[mut ImGuiWindow],
    root_payload #escaping : ptr[mut ImGuiWindow]
) -> bool {
    match root_payload.dock_node_as_host {
        case Some(payload_node) => {
            // FIXME-DOCK: Missing filtering
            if dock_node_is_split_node(payload_node) {
                return true
            }
            for payload in payload_node.windows {
                if dock_node_is_drop_allowed_one(g, payload, host_window) {
                    return true
                }
            }
            return false
        }
        case None => return dock_node_is_drop_allowed_one(g, root_payload, host_window)
    }
}

/*
 * window menu button == collapse button when not in a dock node.
 * FIXME: This is similar to RenderWindowTitleBarContents(), may want to share code.
 */
dock_node_calc_tab_bar_layout :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[ImGuiDockNode],
    out_title_rect : ptr[mut ImRect]?,
    out_tab_bar_rect : ptr[mut ImRect]?,
    out_window_menu_button_pos : ptr[mut ImVec2]?,
    out_close_button_pos : ptr[mut ImVec2]?
) {
    style :: &g.style

    r := ImRect.{node.pos, f32.[node.pos.x + node.size.x, node.pos.y + g.font_size + g.style.frame_padding.y * 2.0]}
    match out_title_rect {
        case Some(it) => it^ = r
        case None => {}
    }

    r.min.x += style.window_border_size
    r.max.x -= style.window_border_size

    button_sz :: g.font_size
    r.min.x += style.frame_padding.x
    r.max.x -= style.frame_padding.x
    window_menu_button_pos := f32.[r.min.x, r.min.y + style.frame_padding.y]
    if node.has_close_button {
        match out_close_button_pos {
            case Some(it) => it^ = f32.[r.max.x - button_sz, r.min.y + style.frame_padding.y]
            case None => {}
        }
        r.max.x -= button_sz + style.item_inner_spacing.x
    }
    if node.has_window_menu_button && style.window_menu_button_position == .Left {
        r.min.x += button_sz + style.item_inner_spacing.x
    }
    else if node.has_window_menu_button && style.window_menu_button_position == .Right {
        window_menu_button_pos = f32.[r.max.x - button_sz, r.min.y + style.frame_padding.y]
        r.max.x -= button_sz + style.item_inner_spacing.x
    }
    match out_tab_bar_rect {
        case Some(it) => it^ = r
        case None => {}
    }
    match out_window_menu_button_pos {
        case Some(it) => it^ = window_menu_button_pos
        case None => {}
    }
}

/**
 * DockNodeCalcSplitRects: where the old and the new node go when a node is split.
 *
 * @param pos_old The node's position, updated to the old part's.
 * @param size_old The node's size, updated to the old part's.
 * @param pos_new Set to the new part's position.
 * @param size_new Set to the new part's size.
 * @param dir The side the new part goes to; not ImGuiDir.None.
 * @param size_new_desired The size the new part would have, used when it fits in half the node.
 */
dock_node_calc_split_rects :: fn(
    g : ptr[mut ImGuiContext],
    pos_old : ptr[mut ImVec2],
    size_old : ptr[mut ImVec2],
    pos_new : ptr[mut ImVec2],
    size_new : ptr[mut ImVec2],
    dir : ImGuiDir,
    size_new_desired : ImVec2
) {
    dock_spacing :: g.style.item_inner_spacing.x
    // ImGuiAxis: X (0) for Left and Right, Y (1) for Up and Down
    a : usize = if dir == .Left || dir == .Right { 0 } else { 1 }
    other : usize = if a == 0 { 1 } else { 0 }
    pos_new^[other] = pos_old^[other]
    size_new^[other] = size_old^[other]

    // Distribute size on given axis (with a desired size or equally)
    w_avail :: size_old^[a] - dock_spacing
    if size_new_desired[a] > 0.0 && size_new_desired[a] <= w_avail * 0.5 {
        size_new^[a] = size_new_desired[a]
        size_old^[a] = im_trunc(w_avail - size_new^[a])
    }
    else {
        size_new^[a] = im_trunc(w_avail * 0.5)
        size_old^[a] = im_trunc(w_avail - size_new^[a])
    }

    // Position each node
    if dir == .Right || dir == .Down {
        pos_new^[a] = pos_old^[a] + size_old^[a] + dock_spacing
    }
    else if dir == .Left || dir == .Up {
        pos_new^[a] = pos_old^[a]
        pos_old^[a] = pos_new^[a] + size_new^[a] + dock_spacing
    }
}

// Retrieve the drop rectangles for a given direction or for the center + perform hit testing.
dock_node_calc_drop_rects_and_test_mouse_pos :: fn(
    g : ptr[mut ImGuiContext],
    parent : ImRect,
    dir : ImGuiDir,
    out_r : ptr[mut ImRect],
    outer_docking : bool,
    test_mouse_pos : ptr[ImVec2]?
) -> bool {
    parent_smaller_axis :: min(rect_get_width(&parent), rect_get_height(&parent))
    hs_for_central_nodes :: min(g.font_size * 1.5, max(g.font_size * 0.5, parent_smaller_axis / 8.0))
    // Half-size, longer axis
    hs_w : f32 = 0
    // Half-size, smaller axis
    hs_h : f32 = 0
    // Distance from edge or center
    off := f32.[0, 0]
    if outer_docking {
        /*
         * hs_w = ImTrunc(ImClamp(parent_smaller_axis - hs_for_central_nodes * 4.0f, g.FontSize * 0.5f, g.FontSize *
         * 8.0f)); hs_h = ImTrunc(hs_w * 0.15f);
         * off = ImVec2(ImTrunc(parent.GetWidth() * 0.5f - GetFrameHeightWithSpacing() * 1.4f - hs_h),
         * ImTrunc(parent.GetHeight() * 0.5f - GetFrameHeightWithSpacing() * 1.4f - hs_h));
         */
        hs_w = im_trunc(hs_for_central_nodes * 1.50)
        hs_h = im_trunc(hs_for_central_nodes * 0.80)
        off = im_trunc_vec2(f32.[rect_get_width(&parent) * 0.5 - hs_h, rect_get_height(&parent) * 0.5 - hs_h])
    }
    else {
        hs_w = im_trunc(hs_for_central_nodes)
        hs_h = im_trunc(hs_for_central_nodes * 0.90)
        off = im_trunc_vec2(f32.[hs_w * 2.40, hs_w * 2.40])
    }

    c :: im_trunc_vec2(rect_get_center(&parent))
    if dir == .None {
        out_r^ = ImRect.{f32.[c.x - hs_w, c.y - hs_w], f32.[c.x + hs_w, c.y + hs_w]}
    }
    else if dir == .Up {
        out_r^ = ImRect.{f32.[c.x - hs_w, c.y - off.y - hs_h], f32.[c.x + hs_w, c.y - off.y + hs_h]}
    }
    else if dir == .Down {
        out_r^ = ImRect.{f32.[c.x - hs_w, c.y + off.y - hs_h], f32.[c.x + hs_w, c.y + off.y + hs_h]}
    }
    else if dir == .Left {
        out_r^ = ImRect.{f32.[c.x - off.x - hs_h, c.y - hs_w], f32.[c.x - off.x + hs_h, c.y + hs_w]}
    }
    else if dir == .Right {
        out_r^ = ImRect.{f32.[c.x + off.x - hs_h, c.y - hs_w], f32.[c.x + off.x + hs_h, c.y + hs_w]}
    }

    mouse_pos :: test_mouse_pos or_return false

    hit_r := out_r^
    if !outer_docking {
        /*
         * Custom hit testing for the 5-way selection, designed to reduce flickering when moving diagonally between
         * sides
         */
        rect_expand(&hit_r, im_trunc(hs_w * 0.30))
        mouse_delta :: mouse_pos^ - c
        mouse_delta_len2 :: im_length_sqr(mouse_delta)
        r_threshold_center :: hs_w * 1.4
        r_threshold_sides :: hs_w * (1.4 + 1.2)
        if mouse_delta_len2 < r_threshold_center * r_threshold_center {
            return dir == .None
        }
        if mouse_delta_len2 < r_threshold_sides * r_threshold_sides {
            return dir == im_get_dir_quadrant_from_delta(mouse_delta.x, mouse_delta.y)
        }
    }
    return rect_contains(hit_r, mouse_pos^)
}

/*
 * host_node may be NULL if the window doesn't have a DockNode already.
 * FIXME-DOCK: This is misnamed since it's also doing the filtering.
 */
dock_node_preview_dock_setup :: fn(
    g : ptr[mut ImGuiContext],
    host_window #escaping : ptr[mut ImGuiWindow],
    host_node #escaping : ptr[mut ImGuiDockNode]?,
    payload_window #escaping : ptr[mut ImGuiWindow],
    payload_node_arg #escaping : ptr[mut ImGuiDockNode]?,
    data : ptr[mut ImGuiDockPreviewData],
    is_explicit_target : bool,
    is_outer_docking : bool
) {
    /*
     * There is an edge case when docking into a dockspace which only has inactive nodes.
     * In this case DockNodeTreeFindNodeByPos() will have selected a leaf node which is inactive.
     * Because the inactive leaf node doesn't have proper pos/size yet, we'll use the root node as reference.
     */
    payload_node := payload_node_arg
    if payload_node == null {
        payload_node = payload_window.dock_node_as_host
    }
    ref_node_for_rect : ptr[mut ImGuiDockNode]? = match host_node {
        case Some(it) => if !it.is_visible {
            dock_node_get_root_node(it)
        }
        else {
            it
        }
        case None => null
    }
    match ref_node_for_rect {
        case Some(it) => assert(it.is_visible == true, "DockNodePreviewDockSetup: an invisible reference node")
        case None => {}
    }

    // Filter, figure out where we are allowed to dock
    src_node_flags :: match payload_node {
        case Some(it) => it.merged_flags
        case None => payload_window.window_class.dock_node_flags_override_set
    }
    dst_node_flags :: match host_node {
        case Some(it) => it.merged_flags
        case None => host_window.window_class.dock_node_flags_override_set
    }
    host_node_is_empty :: match host_node {
        case Some(it) => dock_node_is_empty(it)
        case None => false
    }
    payload_is_visibly_split :: match payload_node {
        case Some(it) => dock_node_is_split_node(it) && it.only_node_with_windows == null
        case None => false
    }
    data.is_center_available = true
    if is_outer_docking {
        data.is_center_available = false
    }
    else if g.io.config_docking_no_docking_over {
        data.is_center_available = false
    }
    else if (dst_node_flags & ImGuiDockNodeFlags_NoDockingOverMe) != 0 {
        data.is_center_available = false
    }
    else if host_node != null
        && (dst_node_flags & ImGuiDockNodeFlags_NoDockingOverCentralNode) != 0
        && dock_node_is_central_node(dock_node_must(host_node)) {
        data.is_center_available = false
    }
    else if !host_node_is_empty && payload_is_visibly_split {
        // Is _visibly_ split?
        data.is_center_available = false
    }
    else if (src_node_flags & ImGuiDockNodeFlags_NoDockingOverOther) != 0 && !host_node_is_empty {
        data.is_center_available = false
    }
    else if (src_node_flags & ImGuiDockNodeFlags_NoDockingOverEmpty) != 0 && host_node_is_empty {
        data.is_center_available = false
    }

    data.is_sides_available = true
    if (dst_node_flags & ImGuiDockNodeFlags_NoDockingSplit) != 0 || g.io.config_docking_no_split {
        data.is_sides_available = false
    }
    else if !is_outer_docking
        && host_node != null
        && dock_node_must(host_node).parent_node == null
        && dock_node_is_central_node(dock_node_must(host_node)) {
        data.is_sides_available = false
    }
    else if (src_node_flags & ImGuiDockNodeFlags_NoDockingSplitOther) != 0 {
        data.is_sides_available = false
    }

    /*
     * Build a tentative future node (reuse same structure because it is practical. Shape will be readjusted when
     * previewing a split)
     */
    match host_node {
        case Some(it) => {
            data.future_node.has_close_button = it.has_close_button || payload_window.has_close_button
            data.future_node.has_window_menu_button = true
        }
        case None => {
            data.future_node.has_close_button = host_window.has_close_button || payload_window.has_close_button
            data.future_node.has_window_menu_button = (host_window.flags & ImGuiWindowFlags_NoCollapse) == 0
        }
    }
    match ref_node_for_rect {
        case Some(it) => {
            data.future_node.pos = it.pos
            data.future_node.size = it.size
        }
        case None => {
            data.future_node.pos = host_window.pos
            data.future_node.size = host_window.size
        }
    }

    // Calculate drop shapes geometry for allowed splitting directions
    data.split_node = host_node
    data.split_dir = .None
    data.is_split_dir_explicit = false
    if !host_window.collapsed {
        // Upstream goes from ImGuiDir_None (-1) to ImGuiDir_COUNT; the port's None is last, so it goes first by hand
        for dir_n in 0..=ImGuiDir_COUNT {
            dir :: if dir_n == 0 { ImGuiDir.None } else { cast[ImGuiDir](dir_n - 1) }
            if dir == .None && !data.is_center_available {
                continue
            }
            if dir != .None && !data.is_sides_available {
                continue
            }
            if dock_node_calc_drop_rects_and_test_mouse_pos(
                g,
                dock_node_rect(&data.future_node),
                dir,
                &data.drop_rects_draw[dock_dir_index(dir)],
                is_outer_docking,
                &g.io.mouse_pos
            ) {
                data.split_dir = dir
                data.is_split_dir_explicit = true
            }
        }
    }

    /*
     * When docking without holding Shift, we only allow and preview docking when hovering over a drop rect or over the
     * title bar
     */
    data.is_drop_allowed = data.split_dir != .None || data.is_center_available
    if !is_explicit_target && !data.is_split_dir_explicit && !g.io.config_docking_with_shift {
        data.is_drop_allowed = false
    }

    // Calculate split area
    data.split_ratio = 0.0
    if data.split_dir != .None {
        split_dir :: data.split_dir
        split_axis :: if split_dir == .Left || split_dir == .Right { ImGuiAxis.X } else { ImGuiAxis.Y }
        pos_new := f32.[0, 0]
        pos_old := data.future_node.pos
        size_new := f32.[0, 0]
        size_old := data.future_node.size
        dock_node_calc_split_rects(g, &pos_old, &size_old, &pos_new, &size_new, split_dir, payload_window.size)

        // Calculate split ratio so we can pass it down the docking request
        a : usize = if split_axis == .X { 0 } else { 1 }
        split_ratio :: im_saturate(size_new[a] / data.future_node.size[a])
        data.future_node.pos = pos_new
        data.future_node.size = size_new
        data.split_ratio = if split_dir == .Right || split_dir == .Down { 1.0 - split_ratio } else { split_ratio }
    }
}

/** DockNodePreviewDockRender: the drop preview over a host window, and its drop boxes; in the host's Begin. */
dock_node_preview_dock_render :: fn(
    g : ptr[mut ImGuiContext],
    host_window #escaping : ptr[mut ImGuiWindow],
    host_node #escaping : ptr[mut ImGuiDockNode]?,
    root_payload #escaping : ptr[mut ImGuiWindow],
    data : ptr[ImGuiDockPreviewData]
) {
    // Because we rely on font size to calculate tab sizes
    assert(g.current_window == host_window, "DockNodePreviewDockRender: the host window isn't the current window")

    /*
     * With this option, we only display the preview on the target viewport, and the payload viewport is made
     * transparent. To compensate for the single layer obstructed by the payload, we'll increase the alpha of the
     * preview nodes.
     */
    is_transparent_payload :: g.io.config_docking_transparent_payload

    // In case the two windows involved are on different viewports, we will draw the overlay on each of them.
    overlay_draw_lists_count : usize = 0
    overlay_draw_list_0 :: dock_viewport_foreground_draw_list(g, host_window)
    overlay_draw_lists_count += 1
    overlay_draw_list_1 := overlay_draw_list_0
    if host_window.viewport != root_payload.viewport && !is_transparent_payload {
        overlay_draw_list_1 = dock_viewport_foreground_draw_list(g, root_payload)
        overlay_draw_lists_count += 1
    }

    // Draw main preview rectangle
    overlay_col_main :: get_color_u32(g, .DockingPreview, if is_transparent_payload { 0.60 } else { 0.40 })
    overlay_col_drop :: get_color_u32(g, .DockingPreview, if is_transparent_payload { 0.90 } else { 0.70 })
    overlay_col_drop_hovered :: get_color_u32(g, .DockingPreview, if is_transparent_payload { 1.20 } else { 1.00 })
    overlay_col_lines :: get_color_u32(g, .NavWindowingHighlight, if is_transparent_payload { 0.80 } else { 0.60 })

    // Display area preview
    can_preview_tabs :: match root_payload.dock_node_as_host {
        case Some(it) => it.windows.count > 0
        case None => true
    }
    if data.is_drop_allowed {
        overlay_rect := dock_node_rect(&data.future_node)
        if data.split_dir == .None && can_preview_tabs {
            overlay_rect.min.y += get_frame_height(g)
        }
        if data.split_dir != .None || data.is_center_available {
            for overlay_n in 0..<overlay_draw_lists_count {
                overlay_draw_list :: if overlay_n == 0 { overlay_draw_list_0 } else { overlay_draw_list_1 }
                draw_list_add_rect_filled(
                    overlay_draw_list,
                    overlay_rect.min,
                    overlay_rect.max,
                    overlay_col_main,
                    host_window.window_rounding,
                    calc_rounding_flags_for_rect_in_rect(
                        overlay_rect,
                        window_rect(host_window),
                        g.style.docking_separator_size
                    )
                )
            }
        }
    }

    // Display tab shape/label preview unless we are splitting node (it generally makes the situation harder to read)
    if data.is_drop_allowed && can_preview_tabs && data.split_dir == .None && data.is_center_available {
        // Compute target tab bar geometry so we can locate our preview tabs
        tab_bar_rect := ImRect.{}
        dock_node_calc_tab_bar_layout(g, &data.future_node, null, &tab_bar_rect, null, null)
        tab_pos := tab_bar_rect.min
        host_node_tab_bar : ptr[mut ImGuiTabBar]? = match host_node {
            case Some(it) => it.tab_bar
            case None => null
        }
        match host_node_tab_bar {
            case Some(host_tab_bar) => {
                it :: dock_node_must(host_node)
                if !dock_node_is_hidden_tab_bar(it) && !dock_node_is_no_tab_bar(it) {
                    /*
                     * We don't use OffsetNewTab because when using non-persistent-order tab bar it is incremented
                     * with each Tab submission.
                     */
                    tab_pos.x += host_tab_bar.width_all_tabs + g.style.item_inner_spacing.x
                }
                else {
                    // Bounds: a node with a tab bar has a window, which the checks can't see
                    if it.windows.count == 0 {
                        intrinsics.trap()
                    }
                    tab_pos.x += g.style.item_inner_spacing.x + tab_item_calc_size_window(g, it.windows[0]).x
                }
            }
            case None => {
                if (host_window.flags & ImGuiWindowFlags_DockNodeHost) == 0 {
                    // Account for slight offset which will be added when changing from title bar to tab bar
                    tab_pos.x += g.style.item_inner_spacing.x + tab_item_calc_size_window(g, host_window).x
                }
            }
        }

        /*
         * Draw tab shape/label preview (payload may be a loose window or a host window carrying multiple tabbed
         * windows)
         */
        tab_bar_with_payload : ptr[mut ImGuiTabBar]? = null
        match root_payload.dock_node_as_host {
            case Some(payload_host_node) => {
                tab_bar_with_payload = payload_host_node.tab_bar
                assert(
                    payload_host_node.windows.count <= dock_node_must_tab_bar(payload_host_node).tabs.count,
                    "DockNodePreviewDockRender: more windows than tabs"
                )
            }
            case None => {}
        }
        payload_count :: match tab_bar_with_payload {
            case Some(it) => it.tabs.count
            case None => 1
        }
        for payload_n in 0..<payload_count {
            // DockNode's TabBar may have non-window Tabs manually appended by user
            payload_window_opt : ptr[mut ImGuiWindow]? = match tab_bar_with_payload {
                case Some(it) => if payload_n < it.tabs.count {
                    it.tabs[payload_n].window
                }
                else {
                    null
                }
                case None => root_payload
            }
            payload_window :: payload_window_opt or_continue
            if !dock_node_is_drop_allowed_one(g, payload_window, host_window) {
                continue
            }

            // Calculate the tab bounding box for each payload window
            tab_size :: tab_item_calc_size_window(g, payload_window)
            tab_bb :: ImRect.{tab_pos, tab_pos + tab_size}
            tab_pos.x += tab_size.x + g.style.item_inner_spacing.x
            overlay_col_text :: get_color_u32_u32(
                g,
                payload_window.dock_style.colors[cast[usize](ImGuiWindowDockStyleCol.Text)]
            )
            overlay_col_tabs :: get_color_u32_u32(
                g,
                payload_window.dock_style.colors[cast[usize](ImGuiWindowDockStyleCol.TabSelected)]
            )
            overlay_col_unsaved_marker :: get_color_u32_u32(
                g,
                payload_window.dock_style.colors[cast[usize](ImGuiWindowDockStyleCol.UnsavedMarker)]
            )
            push_style_color_u32(g, .Text, overlay_col_text)
            push_style_color_u32(g, .UnsavedMarker, overlay_col_unsaved_marker)
            for overlay_n in 0..<overlay_draw_lists_count {
                overlay_draw_list :: if overlay_n == 0 { overlay_draw_list_0 } else { overlay_draw_list_1 }
                tab_flags :: if (payload_window.flags & ImGuiWindowFlags_UnsavedDocument) != 0 {
                    ImGuiTabItemFlags_UnsavedDocument
                }
                else {
                    ImGuiTabItemFlags_None
                }
                if !rect_contains_rect(&tab_bar_rect, tab_bb) {
                    draw_list_push_clip_rect(overlay_draw_list, tab_bar_rect.min, tab_bar_rect.max)
                }
                tab_item_background(g, overlay_draw_list, tab_bb, tab_flags, overlay_col_tabs)
                tab_item_label_and_close_button(
                    g,
                    overlay_draw_list,
                    tab_bb,
                    tab_flags,
                    g.style.frame_padding,
                    window_name(payload_window),
                    0,
                    0,
                    false,
                    null,
                    null
                )
                if !rect_contains_rect(&tab_bar_rect, tab_bb) {
                    draw_list_pop_clip_rect(overlay_draw_list)
                }
            }
            pop_style_color(g, 2)
        }
    }

    /*
     * Display drop boxes
     * FIXME-DPI
     */
    scale :: g.style.main_scale
    overlay_rounding :: max(cast[f32](cast[i32](3.0 * scale)), g.style.frame_rounding)
    // Upstream goes from ImGuiDir_None (-1) to ImGuiDir_COUNT; the port's None is last, so it goes first by hand
    for dir_n in 0..=ImGuiDir_COUNT {
        dir :: if dir_n == 0 { ImGuiDir.None } else { cast[ImGuiDir](dir_n - 1) }
        draw_r :: data.drop_rects_draw[dock_dir_index(dir)]
        if !rect_is_inverted(&draw_r) {
            draw_r_in := draw_r
            rect_expand(&draw_r_in, cast[f32](cast[i32](-2.0 * scale)))
            overlay_col :: if data.split_dir == dir && data.is_split_dir_explicit {
                overlay_col_drop_hovered
            }
            else {
                overlay_col_drop
            }
            thickness :: cast[f32](cast[i32](1.0 * scale))
            for overlay_n in 0..<overlay_draw_lists_count {
                overlay_draw_list :: if overlay_n == 0 { overlay_draw_list_0 } else { overlay_draw_list_1 }
                center :: im_floor_vec2(rect_get_center(&draw_r_in))
                draw_list_add_rect_filled(overlay_draw_list, draw_r.min, draw_r.max, overlay_col, overlay_rounding)
                draw_list_add_rect(
                    overlay_draw_list,
                    draw_r_in.min,
                    draw_r_in.max,
                    overlay_col_lines,
                    overlay_rounding,
                    thickness
                )
                if dir == .Left || dir == .Right {
                    draw_list_add_line_v(
                        overlay_draw_list,
                        center.x,
                        draw_r_in.min.y,
                        draw_r_in.max.y,
                        overlay_col_lines,
                        thickness
                    )
                }
                if dir == .Up || dir == .Down {
                    draw_list_add_line_h(
                        overlay_draw_list,
                        draw_r_in.min.x,
                        draw_r_in.max.x,
                        center.y,
                        overlay_col_lines,
                        thickness
                    )
                }
            }
        }

        // Stop after ImGuiDir_None
        no_split := match host_node {
            case Some(it) => (it.merged_flags & ImGuiDockNodeFlags_NoDockingSplit) != 0
            case None => false
        }
        if no_split || g.io.config_docking_no_split {
            return void
        }
    }
}

/** GetForegroundDrawList(window->Viewport): the foreground draw list of a window's viewport. The port's own. */
dock_viewport_foreground_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow]
) -> ptr[mut ImDrawList] {
    viewport :: cast[ptr[mut ImGuiViewport]](window_must_viewport(window))
    return get_foreground_draw_list(g, viewport) or_else compute[ptr[mut ImDrawList]] {
            assert(false, "ImGui: a viewport without a foreground draw list")
            intrinsics.trap()
        }
}
