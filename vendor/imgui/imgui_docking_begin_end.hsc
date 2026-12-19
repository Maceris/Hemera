package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING, its part Docking: Begin/End Support Functions (called from Begin/End). The section's
 * constant, IMGUI_DOCKING_PORTED, is in imgui_docking.hsc.
 */

// Docking: Begin/End Support Functions (called from Begin/End)

/*
 * - GetWindowAlwaysWantOwnTabBar()
 * - DockContextBindNodeToWindow()
 * - BeginDocked()
 * - BeginDockableDragDropSource()
 * - BeginDockableDragDropTarget()
 */

/**
 * GetWindowAlwaysWantOwnTabBar: whether a window gets a dock node and tab bar of its own even when undocked
 * (io.config_docking_always_tab_bar or its class's docking_always_tab_bar), which child windows, windows without a
 * title bar or docking, and the fallback window never do.
 */
get_window_always_want_own_tab_bar :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) -> bool {
    if g.io.config_docking_always_tab_bar || window.window_class.docking_always_tab_bar {
        if (window.flags & (ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoDocking))
            == 0 {
            // We don't support AlwaysTabBar on the fallback/implicit window to avoid unused dock-node overhead/noise
            if !window.is_fallback_window {
                return true
            }
        }
    }
    return false
}

/**
 * DockContextBindNodeToWindow: a window added to the node of its dock ID, the node made when missing.
 *
 * @return The node; null when the ID names a split node, which undocks the window instead.
 */
dock_context_bind_node_to_window :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow]
) -> ptr[mut ImGuiDockNode]? {
    found :: dock_context_find_node_by_id(g, window.dock_id)
    assert(window.dock_node == null, "DockContextBindNodeToWindow: a window already in a node")

    // We should not be docking into a split node (SetWindowDock should avoid this)
    match found {
        case Some(it) => {
            if dock_node_is_split_node(it) {
                dock_context_process_undock_window(g, window)
                return null
            }
        }
        case None => {}
    }

    // Create node
    node :: found or_else compute[ptr[mut ImGuiDockNode]] {
            created :: dock_context_add_node(g, window.dock_id)
            created.authority_for_pos = cast[u8](ImGuiDataAuthority.Window)
            created.authority_for_size = cast[u8](ImGuiDataAuthority.Window)
            created.authority_for_viewport = cast[u8](ImGuiDataAuthority.Window)
            created.last_frame_alive = g.frame_count
            give created
        }

    /*
     * If the node just turned visible and is part of a hierarchy, it doesn't have a Size assigned by
     * DockNodeTreeUpdatePosSize() yet, so we're forcing a Pos/Size update from the first ancestor that is already
     * visible (often it will be the root node). If we don't do this, the window will be assigned a zero-size on its
     * first frame, which won't ideally warm up the layout. This is a little wonky because we don't normally update the
     * Pos/Size of visible node mid-frame.
     */
    if !node.is_visible {
        ancestor_node := node
        loop {
            if ancestor_node.is_visible {
                break
            }
            ancestor_node = ancestor_node.parent_node or_break
        }
        assert(
            ancestor_node.size.x > 0.0 && ancestor_node.size.y > 0.0,
            "DockContextBindNodeToWindow: an ancestor node without a size"
        )
        dock_node_update_has_central_node_child(dock_node_get_root_node(ancestor_node))
        dock_node_tree_update_pos_size(g, ancestor_node, ancestor_node.pos, ancestor_node.size, node)
    }

    // Add window to node
    node_was_visible :: node.is_visible
    dock_node_add_window(g, node, window, true)
    // Don't mark visible right away (so DockContextEndFrame() doesn't render it, maybe other side effects? will see)
    node.is_visible = node_was_visible
    assert(window.dock_node == node, "DockContextBindNodeToWindow: a window not in its node")
    return node
}

/** StoreDockStyleForWindow: the style colours a window's tab keeps, from the current style. */
store_dock_style_for_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    for color_n in 0..<ImGuiWindowDockStyleCol_COUNT {
        window.dock_style.colors[color_n] = color_convert_float4_to_u32(
            g.style.colors[cast[usize](GWindowDockStyleColors[color_n])]
        )
    }
}

/**
 * BeginDocked: Begin's docking of a window: binds it to its node, undocks it when it can't stay, and when the node is
 * hosted sets the window up as a child of the host window, at the node's position and size.
 *
 * @param p_open Begin's; set to false when the node's tab bar closed the window.
 */
begin_docked :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow], p_open : ptr[mut bool]?) {
    // Specific extra processing for fallback window (#9151), could be in Begin() as well.
    if window.is_fallback_window && !window.was_active {
        dock_node_hide_window_during_host_window_creation(window)
        return void
    }

    auto_dock_node :: get_window_always_want_own_tab_bar(g, window)
    if auto_dock_node {
        if window.dock_id == 0 {
            assert(window.dock_node == null, "BeginDocked: a window in a node without a dock ID")
            window.dock_id = dock_context_gen_node_id(g)
        }
    }
    else {
        // Calling SetNextWindowPos() undocks windows by default (by setting PosUndock)
        want_undock := false
        want_undock |= (window.flags & ImGuiWindowFlags_NoDocking) != 0
        want_undock |= (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasPos) != 0
            && (window.set_window_pos_allow_flags & g.next_window_data.pos_cond) != .None
            && g.next_window_data.pos_undock
        if want_undock {
            dock_context_process_undock_window(g, window)
            return void
        }
    }

    // Bind to our dock node
    node_opt : ptr[mut ImGuiDockNode]? = window.dock_node
    match node_opt {
        case Some(it) => assert(window.dock_id == it.id, "BeginDocked: a window in a node of another ID")
        case None => {}
    }
    if window.dock_id != 0 && node_opt == null {
        node_opt = dock_context_bind_node_to_window(g, window)
        if node_opt == null {
            return void
        }
    }
    /*
     * Hemera: upstream dereferences the node from here on; a window with neither a node nor a dock ID can't get here
     * from Begin, which only calls this for windows with one or the other.
     */
    node :: dock_node_must(node_opt)

    /*
     * #if 0
     * // Undock if the ImGuiDockNodeFlags_NoDockingInCentralNode got set
     * if (node->IsCentralNode && (node->Flags & ImGuiDockNodeFlags_NoDockingInCentralNode))
     * {
     *     DockContextProcessUndockWindow(ctx, window);
     *     return;
     * }
     * #endif
     */

    /*
     * Undock if our dockspace node disappeared
     * Note how we are testing for LastFrameAlive and NOT LastFrameActive. A DockSpace node can be maintained alive
     * while being inactive with ImGuiDockNodeFlags_KeepAliveOnly.
     */
    if node.last_frame_alive < g.frame_count {
        /*
         * If the window has been orphaned, transition the docknode to an implicit node processed in
         * DockContextNewFrameUpdateDocking()
         */
        root_node :: dock_node_get_root_node(node)
        if root_node.last_frame_alive < g.frame_count {
            dock_context_process_undock_window(g, window)
        }
        else {
            window.dock_is_active = true
        }
        return void
    }

    // Store style overrides
    store_dock_style_for_window(g, window)

    /*
     * Fast path return. It is common for windows to hold on a persistent DockId but be the only visible window, and
     * never create either a host window or a tab bar. FIXME-DOCK: replace ->HostWindow NULL compare with something
     * more explicit (~was initially intended as a first frame test)
     */
    host_window :: node.host_window or_else compute[ptr[mut ImGuiWindow]] {
            if node.state == .HostWindowHiddenBecauseWindowsAreResizing {
                window.dock_is_active = true
            }
            // Only hide appearing window
            if node.windows.count > 1 && window.appearing {
                dock_node_hide_window_during_host_window_creation(window)
            }
            return void
        }

    // We can have zero-sized nodes (e.g. children of a small-size dockspace)
    assert(dock_node_is_leaf_node(node), "BeginDocked: a window in a split node")
    assert(node.size.x >= 0.0 && node.size.y >= 0.0, "BeginDocked: a node with a negative size")
    node.state = .HostWindowVisible

    // Undock if we are submitted earlier than the host window
    if (node.merged_flags & ImGuiDockNodeFlags_KeepAliveOnly) == 0
        && window.begin_order_within_context < host_window.begin_order_within_context {
        dock_context_process_undock_window(g, window)
        return void
    }

    // Position/Size window
    set_next_window_pos(g, node.pos)
    set_next_window_size(g, node.size)
    // Cancel implicit undocking of SetNextWindowPos()
    g.next_window_data.pos_undock = false
    window.dock_is_active = true
    window.dock_node_is_visible = true
    window.dock_tab_is_visible = false
    if (node.merged_flags & ImGuiDockNodeFlags_KeepAliveOnly) != 0 {
        return void
    }

    // When the window is selected we mark it as visible.
    if node.visible_window == window {
        window.dock_tab_is_visible = true
    }

    // Update window flag
    assert((window.flags & ImGuiWindowFlags_ChildWindow) == 0, "BeginDocked: a docked child window")
    window.flags |= ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_NoResize
    window.child_flags |= ImGuiChildFlags_AlwaysUseWindowPadding
    if dock_node_is_hidden_tab_bar(node) || dock_node_is_no_tab_bar(node) {
        window.flags |= ImGuiWindowFlags_NoTitleBar
    }
    else {
        /*
         * Clear the NoTitleBar flag in case the user set it: confusingly enough we need a title bar height so we are
         * correctly offset, but it won't be displayed!
         */
        window.flags &= ~ImGuiWindowFlags_NoTitleBar
    }

    /*
     * Save new dock order only if the window has been visible once already
     * This allows multiple windows to be created in the same frame and have their respective dock orders preserved.
     */
    if node.tab_bar != null && window.was_active {
        window.dock_order = cast[i16](dock_node_get_tab_order(window))
    }

    if node.want_close_all || node.want_close_tab_id == window.tab_id {
        match p_open {
            case Some(it) => it^ = false
            case None => {}
        }
    }

    // Update ChildId to allow returning from Child to Parent with Escape
    parent_window :: window_must(window_must_dock_node(window).host_window)
    window.child_id = window_get_id(g, parent_window, window_name(window))
}

/**
 * BeginDockableDragDropSource: a moving window made a drag and drop source of its dock tree's root window, to dock it
 * by dropping it on a target; while io.config_docking_with_shift and io.key_shift disagree, a tooltip instead.
 */
begin_dockable_drag_drop_source :: fn(g : ptr[mut ImGuiContext], window_arg #escaping : ptr[mut ImGuiWindow]) {
    assert(g.active_id == window_arg.move_id, "BeginDockableDragDropSource: a window not being moved")
    assert(g.moving_window == window_arg, "BeginDockableDragDropSource: a window not being moved")
    assert(g.current_window == window_arg, "BeginDockableDragDropSource: a window not current")

    // 0: Hold SHIFT to disable docking, 1: Hold SHIFT to enable docking.
    if g.io.config_docking_with_shift != g.io.key_shift {
        /*
         * When ConfigDockingWithShift is set, display a tooltip to increase UI affordance.
         * We cannot set for HoveredWindowUnderMovingWindow != NULL here, as it is only valid/useful when drag and drop
         * is already active (because of the 'is_mouse_dragging_with_an_expected_destination' logic in
         * UpdateViewportsNewFrame() function)
         */
        assert(g.next_window_data.has_flags == 0, "BeginDockableDragDropSource: next-window data set")
        // Hemera: upstream compares the ID with 1.0f too, which only says it isn't 0
        if g.io.config_docking_with_shift && g.mouse_stationary_timer >= 1.0 && g.active_id != 0 {
            set_tooltip(g, "%", localize_get_msg(g, .DockingHoldShiftToDock))
        }
        return void
    }

    g.last_item_data.id = window_arg.move_id
    window := window_must(window_arg.root_window_dock_tree)
    assert((window.flags & ImGuiWindowFlags_NoDocking) == 0, "BeginDockableDragDropSource: a window without docking")
    // FIXME-DOCKING: Need to make this stateful and explicit
    is_drag_docking :: g.io.config_docking_with_shift
        || rect_contains(ImRect.{f32.[0, 0], f32.[window.size_full.x, get_frame_height(g)]}, g.active_id_click_offset)
    drag_drop_flags :: ImGuiDragDropFlags_SourceNoPreviewTooltip
        | ImGuiDragDropFlags_SourceNoHoldToOpenOthers
        | ImGuiDragDropFlags_PayloadAutoExpire
        | ImGuiDragDropFlags_PayloadNoCrossContext
        | ImGuiDragDropFlags_PayloadNoCrossProcess
    if is_drag_docking && begin_drag_drop_source(g, drag_drop_flags) {
        _ = set_drag_drop_payload(g, IMGUI_PAYLOAD_TYPE_WINDOW, &window, size_of(ptr[mut ImGuiWindow]))
        end_drag_drop_source(g)
        // Store style overrides while dragging (even when not docked) because docking preview may need it.
        store_dock_style_for_window(g, window)
    }
}

/**
 * BeginDockableDragDropTarget: a window (or dockspace host) made a drop target for windows dragged to dock: previews
 * where they'd go and queues the docking on delivery.
 */
begin_dockable_drag_drop_target :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    // IM_ASSERT(window->RootWindowDockTree == window); // May also be a DockSpace
    assert((window.flags & ImGuiWindowFlags_NoDocking) == 0, "BeginDockableDragDropTarget: a window without docking")
    if !g.drag_drop_active {
        return void
    }
    // GetForegroundDrawList(window)->AddRect(window->Pos, window->Pos + window->Size, IM_COL32(255, 255, 0, 255));
    if !begin_drag_drop_target_custom(g, window_rect(window), window.id) {
        return void
    }

    /*
     * Peek into the payload before calling AcceptDragDropPayload() so we can handle overlapping dock nodes with
     * filtering (this is a little unusual pattern, normally most code would call AcceptDragDropPayload directly)
     */
    payload :: &g.drag_drop_payload
    if !payload_is_data_type(payload, IMGUI_PAYLOAD_TYPE_WINDOW) {
        end_drag_drop_target(g)
        return void
    }
    payload_window :: cast[ptr[ptr[mut ImGuiWindow]]](payload.data)^
    if !dock_node_is_drop_allowed(g, window, payload_window) {
        end_drag_drop_target(g)
        return void
    }

    accept_flags :: ImGuiDragDropFlags_AcceptBeforeDelivery | ImGuiDragDropFlags_AcceptNoDrawDefaultRect
    if accept_drag_drop_payload(g, IMGUI_PAYLOAD_TYPE_WINDOW, accept_flags) != null {
        /*
         * Select target node
         * (Important: we cannot use g.HoveredDockNode here! Because each of our target nodes has filters based on
         * payload, each candidate drop target will do its own evaluation)
         */
        dock_into_floating_window := false
        node : ptr[mut ImGuiDockNode]? = null
        match window.dock_node_as_host {
            case Some(dock_node_as_host) => {
                /*
                 * Cannot assume that node will != NULL even though we passed the rectangle test: it depends on
                 * padding/spacing handled by DockNodeTreeFindVisibleNodeByPos().
                 */
                node = dock_node_tree_find_visible_node_by_pos(dock_node_as_host, g.io.mouse_pos)

                /*
                 * There is an edge case when docking into a dockspace which only has _inactive_ nodes (because none of
                 * the windows are active) In this case we need to fall back to any leaf node, possibly the central
                 * node. FIXME-20181220: We should not have to test for IsLeafNode() here but we have another bug to
                 * fix first.
                 */
                match node {
                    case Some(it) => {
                        if dock_node_is_dock_space(it) && dock_node_is_root_node(it) {
                            if it.central_node != null && dock_node_is_leaf_node(it) {
                                node = it.central_node
                            }
                            else {
                                node = dock_node_tree_find_fallback_leaf_node(it)
                            }
                        }
                    }
                    case None => {}
                }
            }
            case None => {
                match window.dock_node {
                    case Some(it) => node = it
                    // Dock into a regular window
                    case None => dock_into_floating_window = true
                }
            }
        }

        explicit_target_rect := ImRect.{window.pos, window.pos + f32.[window.size.x, get_frame_height(g)]}
        match node {
            case Some(it) => {
                match it.tab_bar {
                    case Some(tab_bar) => {
                        if !dock_node_is_hidden_tab_bar(it) && !dock_node_is_no_tab_bar(it) {
                            explicit_target_rect = tab_bar.bar_rect
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
        is_explicit_target :: g.io.config_docking_with_shift
            || is_mouse_hovering_rect(g, explicit_target_rect.min, explicit_target_rect.max)

        /*
         * Preview docking request and find out split direction/ratio
         * const bool do_preview = true;     // Ignore testing for payload->IsPreview() which removes one frame of
         * delay, but breaks overlapping drop targets within the same window.
         */
        do_preview :: payload_is_preview(payload) || payload_is_delivery(payload)
        if do_preview && (node != null || dock_into_floating_window) {
            /*
             * If we have a non-leaf node it means we are hovering the border of a parent node, in which case only
             * outer markers will appear.
             */
            split_inner := make_dock_preview_data()
            split_outer := make_dock_preview_data()
            defer free_dock_preview_data(&split_inner)
            defer free_dock_preview_data(&split_outer)
            use_split_outer := false
            match node {
                case Some(it) => {
                    if it.parent_node != null || dock_node_is_central_node(it) || !dock_node_is_leaf_node(it) {
                        root_node :: dock_node_get_root_node(it)
                        dock_node_preview_dock_setup(
                            g,
                            window,
                            root_node,
                            payload_window,
                            null,
                            &split_outer,
                            is_explicit_target,
                            true
                        )
                        if split_outer.is_split_dir_explicit {
                            use_split_outer = true
                        }
                    }
                    if dock_node_is_leaf_node(it) {
                        dock_node_preview_dock_setup(
                            g,
                            window,
                            it,
                            payload_window,
                            null,
                            &split_inner,
                            is_explicit_target,
                            false
                        )
                    }
                }
                case None => {
                    dock_node_preview_dock_setup(
                        g,
                        window,
                        null,
                        payload_window,
                        null,
                        &split_inner,
                        is_explicit_target,
                        false
                    )
                }
            }
            if use_split_outer {
                split_inner.is_drop_allowed = false
            }

            // Draw inner then outer, so that previewed tab (in inner data) will be behind the outer drop boxes
            dock_node_preview_dock_render(g, window, node, payload_window, &split_inner)
            dock_node_preview_dock_render(g, window, node, payload_window, &split_outer)

            // Queue docking request
            split_data :: if use_split_outer { &split_outer } else { &split_inner }
            if split_data.is_drop_allowed && payload_is_delivery(payload) {
                dock_context_queue_dock(
                    g,
                    window,
                    split_data.split_node,
                    payload_window,
                    split_data.split_dir,
                    split_data.split_ratio,
                    use_split_outer
                )
            }
        }
    }
    end_drag_drop_target(g)
}
