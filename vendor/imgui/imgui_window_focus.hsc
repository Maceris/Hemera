package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section WINDOW FOCUS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_WINDOW_FOCUS_PORTED :: true

// [SECTION] WINDOW FOCUS

/*
 * - SetWindowFocus()
 * - SetNextWindowFocus()
 * - IsWindowFocused()
 * - UpdateWindowInFocusOrderList() [Internal]
 * - BringWindowToFocusFront() [Internal]
 * - BringWindowToDisplayFront() [Internal]
 * - BringWindowToDisplayBack() [Internal]
 * - BringWindowToDisplayBehind() [Internal]
 * - FindWindowDisplayIndex() [Internal]
 * - FocusWindow() [Internal]
 * - FocusTopMostWindowUnderOne() [Internal]
 */

/** SetWindowFocus: the current window to the front, and the one keyboard input goes to. */
set_window_focus :: fn(g : ptr[mut ImGuiContext]) {
    focus_window(g, g.current_window)
}

/**
 * SetWindowFocus: a window by name to the front, and the one keyboard input goes to.
 *
 * @param name The window's name; when there's no window by the name, nothing changes. Upstream's NULL, for no window to
 *     have focus, is set_window_focus_none.
 */
set_window_focus_str :: fn(g : ptr[mut ImGuiContext], name : string) {
    match find_window_by_name(g, name) {
        case Some(window) => focus_window(g, window)
        case None => {}
    }
}

/** SetWindowFocus(NULL): no window has focus, so keyboard input goes to none. */
set_window_focus_none :: fn(g : ptr[mut ImGuiContext]) {
    focus_window(g, null)
}

/** SetNextWindowFocus: the next window begun comes to the front, with focus. */
set_next_window_focus :: fn(g : ptr[mut ImGuiContext]) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasFocus
}

// Similar to IsWindowHovered()
/** IsWindowFocused: whether the current window (or, by the flags, its root, its children or any window) has focus. */
is_window_focused :: fn(g : ptr[mut ImGuiContext], flags : ImGuiFocusedFlags = ImGuiFocusedFlags_None) -> bool {
    ref_window :: match g.nav_window {
        case Some(it) => it
        case None => return false
    }
    if (flags & ImGuiFocusedFlags_AnyWindow) != 0 {
        return true
    }

    // Not inside a Begin()/End()
    cur_window_or_none := g.current_window
    cur_window := match cur_window_or_none {
        case Some(it) => it
        case None => {
            assert(false, "ImGui: is_window_focused outside begin and end")
            return false
        }
    }
    popup_hierarchy :: (flags & ImGuiFocusedFlags_NoPopupHierarchy) == 0
    dock_hierarchy :: (flags & ImGuiFocusedFlags_DockHierarchy) != 0
    if (flags & ImGuiFocusedFlags_RootWindow) != 0 {
        cur_window = get_combined_root_window(cur_window, popup_hierarchy, dock_hierarchy) or_else cur_window
    }

    if (flags & ImGuiFocusedFlags_ChildWindows) != 0 {
        return is_window_child_of(ref_window, cur_window, popup_hierarchy, dock_hierarchy)
    }
    else {
        return ref_window == cur_window
    }
}

find_window_focus_index :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> i32 {
    order :: cast[i32](window.focus_order)
    // No child window (not testing _ChildWindow because of docking)
    assert(is_window_own_root(window), "ImGui: a child window has no focus order")
    // Bounds: a root window's focus_order is its index in windows_focus_order, which the checks can't see
    assert(
        order >= 0 && cast[usize](order) < g.windows_focus_order.count && g.windows_focus_order[order] == window,
        "ImGui: a window's focus_order isn't its place in windows_focus_order"
    )
    return order
}

/*
 * Upstream's root_window is set by begin, never NULL after it; a window that's been through none, or a spike begin
 * that doesn't set it, is taken as its own root.
 */
/** Whether a window is its own root window: not a child. The port's own. */
is_window_own_root :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    return (window.root_window or_else window) == window
}

update_window_in_focus_order_list :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow],
    just_created : bool,
    new_flags : ImGuiWindowFlags
) {
    new_is_explicit_child :: (new_flags & ImGuiWindowFlags_ChildWindow) != 0
        && ((new_flags & ImGuiWindowFlags_Popup) == 0 || (new_flags & ImGuiWindowFlags_ChildMenu) != 0)
    child_flag_changed :: new_is_explicit_child != window.is_explicit_child
    if (just_created || child_flag_changed) && !new_is_explicit_child {
        for n in 0..<g.windows_focus_order.count {
            assert(g.windows_focus_order[n] != window, "ImGui: a window already in windows_focus_order")
        }
        array_add(&g.windows_focus_order, window)
        window.focus_order = cast[i16](g.windows_focus_order.count - 1)
    }
    else if !just_created && child_flag_changed && new_is_explicit_child {
        order :: cast[usize](window.focus_order)
        // Bounds: as in find_window_focus_index
        assert(
            window.focus_order >= 0 && order < g.windows_focus_order.count && g.windows_focus_order[order] == window,
            "ImGui: a window's focus_order isn't its place in windows_focus_order"
        )
        for n in order + 1..<g.windows_focus_order.count {
            g.windows_focus_order[n].focus_order -= 1
        }
        array_remove_range(&g.windows_focus_order, order, order + 1)
        window.focus_order = -1
    }
    window.is_explicit_child = new_is_explicit_child
}

bring_window_to_focus_front :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    assert(is_window_own_root(window), "ImGui: bring_window_to_focus_front of a child window")

    cur_order :: cast[i32](window.focus_order)
    // Bounds: as in find_window_focus_index
    assert(
        cur_order >= 0
            && cast[usize](cur_order) < g.windows_focus_order.count
            && g.windows_focus_order[cur_order] == window,
        "ImGui: a window's focus_order isn't its place in windows_focus_order"
    )
    if g.windows_focus_order[g.windows_focus_order.count - 1] == window {
        return void
    }

    new_order :: g.windows_focus_order.count - 1
    for n in cast[usize](cur_order)..<new_order {
        g.windows_focus_order[n] = g.windows_focus_order[n + 1]
        g.windows_focus_order[n].focus_order -= 1
        assert(cast[usize](g.windows_focus_order[n].focus_order) == n, "ImGui: windows_focus_order out of order")
    }
    g.windows_focus_order[new_order] = window
    window.focus_order = cast[i16](new_order)
}

/*
 * Note technically focus related but rather adjacent and close to BringWindowToFocusFront()
 * FIXME-FOCUS: Could opt-in/opt-out enable modal check like in FocusWindow().
 */
bring_window_to_display_front :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    if g.windows.count == 0 {
        return void
    }
    current_front_window :: g.windows[g.windows.count - 1]
    // Cheap early out (could be better)
    if current_front_window == window || is_window(current_front_window.root_window_dock_tree, window) {
        return void
    }
    // We can ignore the top-most window
    for i in 0..<g.windows.count - 1 #reverse {
        if g.windows[i] == window {
            for n in i..<g.windows.count - 1 {
                g.windows[n] = g.windows[n + 1]
            }
            g.windows[g.windows.count - 1] = window
            break
        }
    }
}

bring_window_to_display_back :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    if g.windows.count == 0 || g.windows[0] == window {
        return void
    }
    for i in 0..<g.windows.count {
        if g.windows[i] == window {
            for n in 0..<i #reverse {
                g.windows[n + 1] = g.windows[n]
            }
            g.windows[0] = window
            break
        }
    }
}

bring_window_to_display_behind :: fn(
    g : ptr[mut ImGuiContext],
    window_in #escaping : ptr[mut ImGuiWindow],
    behind_window_in : ptr[mut ImGuiWindow]
) {
    window :: window_in.root_window or_else window_in
    behind_window :: behind_window_in.root_window or_else behind_window_in
    pos_wnd :: find_window_display_index(g, window)
    pos_beh :: find_window_display_index(g, behind_window)
    // Bounds: both windows are in g.windows
    if pos_wnd < 0
        || pos_beh < 0
        || cast[usize](pos_wnd) >= g.windows.count
        || cast[usize](pos_beh) >= g.windows.count {
        assert(false, "ImGui: bring_window_to_display_behind of a window not in g.windows")
        return void
    }
    if pos_wnd < pos_beh {
        for n in cast[usize](pos_wnd)..<cast[usize](pos_beh - 1) {
            g.windows[n] = g.windows[n + 1]
        }
        g.windows[pos_beh - 1] = window
    }
    else {
        for n in cast[usize](pos_beh)..<cast[usize](pos_wnd) #reverse {
            g.windows[n + 1] = g.windows[n]
        }
        g.windows[pos_beh] = window
    }
}

/** FindWindowDisplayIndex: a window's index in g.windows, the display order; -1 when it isn't there. */
find_window_display_index :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> i32 {
    for n in 0..<g.windows.count {
        if g.windows[n] == window {
            return cast[i32](n)
        }
    }
    return -1
}

// Moving window to front of display and set focus (which happens to be back of our sorted list)
/**
 * FocusWindow: a window to the front, and the one keyboard input goes to.
 *
 * @param window_in The window; none for no window to have focus.
 */
focus_window :: fn(
    g : ptr[mut ImGuiContext],
    window_in #escaping : ptr[mut ImGuiWindow]?,
    flags : ImGuiFocusRequestFlags = ImGuiFocusRequestFlags_None
) {
    window := window_in

    /*
     * Modal check?
     * Early out in common case.
     */
    if (flags & ImGuiFocusRequestFlags_UnlessBelowModal) != 0 && g.nav_window != window {
        // Until POPUPS/MODALS is ported
        if IMGUI_POPUPS_PORTED {
            match find_blocking_modal(g, window) {
                case Some(blocking_modal) => {
                    /*
                     * This block would typically be reached in two situations:
                     * - API call to focus_window() with a window under a modal and
                     *   ImGuiFocusRequestFlags_UnlessBelowModal flag.
                     * - User clicking on void or anything behind a modal while a modal is open (window == NULL)
                     */
                    imgui_debug_log_focus(
                        g,
                        "[focus] FocusWindow(\"%\", UnlessBelowModal): prevented by \"%\".\n",
                        match window {
                            case Some(it) => string_of_bytes(it.name)
                            case None => "<NULL>"
                        },
                        string_of_bytes(blocking_modal.name)
                    )
                    match window {
                        case Some(it) => {
                            if is_window_own_root(it) && (it.flags & ImGuiWindowFlags_NoBringToFrontOnFocus) == 0 {
                                // Still bring right under modal. (FIXME: Could move in focus list too?)
                                bring_window_to_display_behind(g, it, blocking_modal)
                            }
                        }
                        case None => {}
                    }
                    /*
                     * Note how we need to use get_top_most_popup_modal() aad NOT blocking_modal, to handle nested
                     * modals
                     */
                    close_popups_over_window(g, get_top_most_popup_modal(g), false)
                    return void
                }
                case None => {}
            }
        }
    }

    // Find last focused child (if any) and focus it instead.
    if (flags & ImGuiFocusRequestFlags_RestoreFocusedChild) != 0 {
        match window {
            case Some(it) => {
                window = nav_restore_last_child_nav_window(it)
            }
            case None => {}
        }
    }

    // Apply focus
    if g.nav_window != window {
        set_nav_window(g, window)
        if window != null && g.nav_highlight_item_under_nav {
            g.nav_mouse_pos_dirty = true
        }
        match window {
            case Some(it) => {
                // Restore NavId
                g.nav_id = it.nav_last_ids[0]
            }
            case None => {
                g.nav_id = 0
            }
        }
        g.nav_layer = .Main
        set_nav_focus_scope(g, match window {
            case Some(it) => it.nav_root_focus_scope_id
            case None => 0
        })
        g.nav_id_is_alive = false
        g.nav_last_valid_selection_user_data = ImGuiSelectionUserData_Invalid

        /*
         * Close popups if any
         * Until POPUPS/MODALS is ported
         */
        if IMGUI_POPUPS_PORTED {
            close_popups_over_window(g, window, false)
        }
    }

    // Move the root window to the top of the pile
    focus_front_window : ptr[mut ImGuiWindow]? = null
    display_front_window : ptr[mut ImGuiWindow]? = null
    dock_node : ptr[mut ImGuiDockNode]? = null
    match window {
        case Some(it) => {
            // Upstream asserts root_window_dock_tree is set: as with root_window, a window that has none is its own
            focus_front_window = it.root_window or_else it
            display_front_window = it.root_window_dock_tree or_else it
            dock_node = it.dock_node
        }
        case None => {}
    }
    active_id_window_is_dock_node_host := false
    match dock_node {
        case Some(node) => {
            active_id_window_is_dock_node_host = g.active_id_window != null && node.host_window == g.active_id_window
        }
        case None => {}
    }

    /*
     * Steal active widgets. Some of the cases it triggers includes:
     * - Focus a window while an InputText in another window is active, if focus happens before the old InputText can
     *   run.
     * - When using Nav to activate menu items (due to timing of activating on press->new window appears->losing
     *   ActiveId)
     * - Using dock host items (tab, collapse button) can trigger this before we redirect the ActiveIdWindow toward the
     *   child window.
     */
    if g.active_id != 0 {
        match g.active_id_window {
            case Some(active_id_window) => {
                if (active_id_window.root_window or_else active_id_window) != focus_front_window {
                    if !g.active_id_no_clear_on_focus_loss && !active_id_window_is_dock_node_host {
                        clear_active_id(g)
                    }
                }
            }
            case None => {}
        }
    }

    // Passing NULL allow to disable keyboard focus
    focused :: match window {
        case Some(it) => it
        case None => return void
    }
    focused.last_frame_just_focused = g.frame_count

    /*
     * Select in dock node
     * For #2304 we avoid applying focus immediately before the tabbar is visible.
     */
    /*
     * if (dock_node && dock_node->TabBar)
     *    dock_node->TabBar->SelectedTabId = dock_node->TabBar->NextSelectedTabId = window->TabId;
     */

    // Bring to front
    focus_front :: focus_front_window or_else focused
    display_front :: display_front_window or_else focused
    bring_window_to_focus_front(g, focus_front)
    if ((focused.flags | focus_front.flags | display_front.flags) & ImGuiWindowFlags_NoBringToFrontOnFocus) == 0 {
        bring_window_to_display_front(g, display_front)
    }
}

focus_top_most_window_under_one :: fn(
    g : ptr[mut ImGuiContext],
    under_this_window_in : ptr[mut ImGuiWindow]?,
    ignore_window : ptr[mut ImGuiWindow]?,
    filter_viewport : ptr[mut ImGuiViewport]?,
    flags : ImGuiFocusRequestFlags
) {
    start_idx := cast[i32](g.windows_focus_order.count) - 1
    match under_this_window_in {
        case Some(it) => {
            // Aim at root window behind us, if we are in a child window that's our own root (see #4640)
            under_this_window := it
            offset : i32 = -1
            loop {
                if (under_this_window.flags & ImGuiWindowFlags_ChildWindow) == 0 {
                    break
                }
                match under_this_window.parent_window {
                    case Some(parent) => {
                        under_this_window = parent
                    }
                    case None => break
                }
                offset = 0
            }
            start_idx = find_window_focus_index(g, under_this_window) + offset
        }
        case None => {}
    }
    for i in 0..<start_idx + 1 #reverse {
        /*
         * We may later decide to test for different NoXXXInputs based on the active navigation input (mouse vs nav)
         * but that may feel more confusing to the user.
         */
        // Bounds: start_idx is at most the focus order's last index
        if cast[usize](i) >= g.windows_focus_order.count {
            continue
        }
        window :: g.windows_focus_order[i]
        if is_window(ignore_window, window) || !window.was_active {
            continue
        }
        match filter_viewport {
            case Some(filter) => {
                // Upstream compares the pointers: an ImGuiViewportP starts with its ImGuiViewport
                window_viewport :: match window.viewport {
                    case Some(vp) => cast[rawptr](vp)
                    case None => cast[rawptr](null)
                }
                if window_viewport != cast[rawptr](filter) {
                    continue
                }
            }
            case None => {}
        }
        if (window.flags & (ImGuiWindowFlags_NoMouseInputs | ImGuiWindowFlags_NoNavInputs))
            != (ImGuiWindowFlags_NoMouseInputs | ImGuiWindowFlags_NoNavInputs) {
            /*
             * FIXME-DOCK: When ImGuiFocusRequestFlags_RestoreFocusedChild is set...
             * This is failing (lagging by one frame) for docked windows.
             * If A and B are docked into window and B disappears, at the NewFrame() call site
             * window->NavLastChildNavWindow will still point to B. We might leverage the tab order implicitly stored
             * in window->DockNodeAsHost->TabBar (essentially the 'most_recently_selected_tab' code in tab bar will do
             * that but on next update) to tell which is the "previous" window. Or we may leverage
             * 'LastFrameFocused/LastFrameJustFocused' and have this function handle child window itself?
             */
            focus_window(g, window, flags)
            return void
        }
    }
    focus_window(g, null, flags)
}
