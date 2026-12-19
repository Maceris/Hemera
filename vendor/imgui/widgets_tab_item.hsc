package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: BeginTabItem, EndTabItem, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TAB_ITEM_PORTED :: true

// [SECTION] Widgets: BeginTabItem, EndTabItem, etc.

/*
 * - BeginTabItem()
 * - EndTabItem()
 * - TabItemButton()
 * - TabItemEx() [Internal]
 * - SetTabItemClosed()
 * - TabItemCalcSize() [Internal]
 * - TabItemBackground() [Internal]
 * - TabItemLabelAndCloseButton() [Internal]
 */

/**
 * BeginTabItem: a tab of the current tab bar, selected by a click.
 *
 * @param label Shown, up to any "##"; and its ID within the tab bar.
 * @param p_open Whether the tab is open, which its close button sets false; the tab isn't submitted while it's false.
 *     null for no close button.
 * @param flags ImGuiTabItemFlags_, not ImGuiTabItemFlags_Button (that's tab_item_button), and not both Leading and
 *     Trailing.
 * @return Whether the tab is selected, its contents visible: then submit them and call end_tab_item. Called between
 *     begin_tab_bar and end_tab_bar.
 */
begin_tab_item :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    p_open : ptr[mut bool]? = null,
    flags : ImGuiTabItemFlags = ImGuiTabItemFlags_None
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }

    tab_bar :: match g.current_tab_bar {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Needs to be called between BeginTabBar() and EndTabBar()!")
            return false
        }
    }
    // BeginTabItem() Can't be used with button flags, use TabItemButton() instead!
    assert((flags & ImGuiTabItemFlags_Button) == 0, "ImGui: begin_tab_item with ImGuiTabItemFlags_Button")

    ret :: tab_item_ex(g, tab_bar, label, p_open, flags, null)
    if ret && (flags & ImGuiTabItemFlags_NoPushId) == 0 {
        // Bounds: tab_item_ex set last_tab_item_idx to the tab's
        match tab_bar_get_current_tab(tab_bar) {
            case Some(tab) => {
                /*
                 * We already hashed 'label' so push into the ID stack directly instead of doing another hash through
                 * PushID(label)
                 */
                push_override_id(g, tab.id)
            }
            case None => {}
        }
    }
    return ret
}

/** EndTabItem: end what begin_tab_item began, when it returned true. */
end_tab_item :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if window.skip_items {
        return void
    }

    tab_bar :: match g.current_tab_bar {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Needs to be called between BeginTabBar() and EndTabBar()!")
            return void
        }
    }
    assert(tab_bar.last_tab_item_idx >= 0, "ImGui: end_tab_item without begin_tab_item")
    // Bounds: the assert's index, which tab_item_ex set to a tab's
    match tab_bar_get_current_tab(tab_bar) {
        case Some(tab) => {
            if (tab.flags & ImGuiTabItemFlags_NoPushId) == 0 {
                pop_id(g)
            }
        }
        case None => {}
    }
}

/** TabItemIsContentsAppearing: whether the last tab item's contents became visible this frame. In a tab bar only. */
tab_item_is_contents_appearing :: fn(g : ptr[mut ImGuiContext]) -> bool {
    tab_bar :: g.current_tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
            assert(false, "ImGui: tab_item_is_contents_appearing outside a tab bar")
            return false
        }
    return tab_bar.last_tab_item_contents_appearing
}

/**
 * TabItemButton: a button in the current tab bar, drawn as a tab, never selected.
 *
 * @param label Shown, up to any "##"; and its ID within the tab bar.
 * @param flags ImGuiTabItemFlags_ (Leading or Trailing, say).
 * @return Whether it was clicked this frame. Called between begin_tab_bar and end_tab_bar.
 */
tab_item_button :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    flags : ImGuiTabItemFlags = ImGuiTabItemFlags_None
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }

    tab_bar :: match g.current_tab_bar {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Needs to be called between BeginTabBar() and EndTabBar()!")
            return false
        }
    }
    return tab_item_ex(g, tab_bar, label, null, flags | ImGuiTabItemFlags_Button | ImGuiTabItemFlags_NoReorder, null)
}

/**
 * TabItemSpacing: an invisible tab of the current tab bar, taking room.
 *
 * @param str_id Its ID within the tab bar.
 * @param flags ImGuiTabItemFlags_ (Leading or Trailing, say).
 * @param width How wide, in pixels. Called between begin_tab_bar and end_tab_bar.
 */
tab_item_spacing :: fn(g : ptr[mut ImGuiContext], str_id : string, flags : ImGuiTabItemFlags, width : f32) {
    window :: current_window_must(g)
    if window.skip_items {
        return void
    }

    tab_bar :: match g.current_tab_bar {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Needs to be called between BeginTabBar() and EndTabBar()!")
            return void
        }
    }
    set_next_item_width(g, width)
    _ = tab_item_ex(
        g,
        tab_bar,
        str_id,
        null,
        flags | ImGuiTabItemFlags_Button | ImGuiTabItemFlags_NoReorder | ImGuiTabItemFlags_Invisible,
        null
    )
}

/**
 * TabItemEx: a tab of a tab bar, or a button drawn as one; the tab bar laid out first if it isn't yet this frame.
 *
 * @param tab_bar The tab bar, begun.
 * @param label Shown, up to any "##"; and its ID within the tab bar, unless docked_window is given.
 * @param p_open_arg Whether the tab is open, set false by its close button; null for no close button. Not with
 *     ImGuiTabItemFlags_Button.
 * @param flags_arg ImGuiTabItemFlags_, not both Leading and Trailing.
 * @param docked_window The docked window the tab is for, in a dock node's tab bar; null for none.
 * @return For a tab, whether its contents are visible; for a button, whether it was clicked.
 */
tab_item_ex :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    label : string,
    p_open_arg : ptr[mut bool]?,
    flags_arg : ImGuiTabItemFlags,
    docked_window #escaping : ptr[mut ImGuiWindow]?
) -> bool {
    // Layout whole tab bar if not already done
    if tab_bar.want_layout {
        backup_next_item_data :: g.next_item_data
        tab_bar_layout(g, tab_bar)
        g.next_item_data = backup_next_item_data
    }
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }

    p_open := p_open_arg
    flags := flags_arg
    style :: &g.style
    id :: tab_bar_calc_tab_id(g, tab_bar, label, docked_window)

    /*
     * If the user called us with *p_open == false, we early out and don't render.
     * We make a call to ItemAdd() so that attempts to use a contextual popup menu with an implicit ID won't use an
     * older ID.
     */
    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    open_false :: match p_open {
        case Some(it) => !it^
        case None => false
    }
    if open_false {
        _ = item_add(g, ImRect.{}, id, null, ImGuiItemFlags_NoNav)
        return false
    }

    assert(p_open == null || (flags & ImGuiTabItemFlags_Button) == 0, "ImGui: a tab item button with p_open")
    // Can't use both Leading and Trailing
    assert(
        (flags & (ImGuiTabItemFlags_Leading | ImGuiTabItemFlags_Trailing))
            != (ImGuiTabItemFlags_Leading | ImGuiTabItemFlags_Trailing),
        "ImGui: a tab item both Leading and Trailing"
    )

    /*
     * Store into ImGuiTabItemFlags_NoCloseButton, also honor ImGuiTabItemFlags_NoCloseButton passed by user (although
     * not documented)
     */
    if (flags & ImGuiTabItemFlags_NoCloseButton) != 0 {
        p_open = null
    }
    else if p_open == null {
        flags |= ImGuiTabItemFlags_NoCloseButton
    }

    // Acquire tab data
    tab_is_new := false
    if tab_bar_find_tab_by_id(tab_bar, id) == null {
        runtime.array_add(&tab_bar.tabs, ImGuiTabItem.{})
        tab_bar.tabs[tab_bar.tabs.count - 1].id = id
        tab_bar.tabs_added_new = true
        tab_is_new = true
    }
    tab :: tab_bar_find_tab_by_id(tab_bar, id) or_else compute[ptr[mut ImGuiTabItem]] {
            assert(false, "ImGui: the tab item was just added")
            return false
        }
    tab_bar.last_tab_item_idx = cast[i16](tab_bar_get_tab_order(tab_bar, tab))

    // Calculate tab contents size
    size := tab_item_calc_size(g, label, p_open != null || (flags & ImGuiTabItemFlags_UnsavedDocument) != 0)
    tab.requested_width = -1
    if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasWidth) != 0 {
        size.x = g.next_item_data.width
        tab.requested_width = g.next_item_data.width
    }
    if tab_is_new {
        tab.width = max(size.x, 1)
    }
    tab.content_width = size.x
    tab.begin_order = tab_bar.tabs_active_count
    tab_bar.tabs_active_count += 1

    tab_bar_appearing :: tab_bar.prev_frame_visible + 1 < g.frame_count
    tab_bar_focused :: (tab_bar.flags & ImGuiTabBarFlags_IsFocused) != 0
    tab_appearing :: tab.last_frame_visible + 1 < g.frame_count
    tab_just_unsaved :: (flags & ImGuiTabItemFlags_UnsavedDocument) != 0
        && (tab.flags & ImGuiTabItemFlags_UnsavedDocument) == 0
    is_tab_button :: (flags & ImGuiTabItemFlags_Button) != 0
    tab.last_frame_visible = g.frame_count
    tab.flags = flags
    tab.window = docked_window

    /*
     * Append name _WITH_ the zero-terminator
     * (regular tabs are permitted in a DockNode tab bar, but window tabs not permitted in a non-DockNode tab bar)
     */
    if docked_window != null {
        assert(
            (tab_bar.flags & ImGuiTabBarFlags_DockNode) != 0,
            "ImGui: a docked window's tab in a tab bar of no dock node"
        )
        tab.name_offset = -1
    }
    else {
        tab.name_offset = text_buffer_size(&tab_bar.tabs_names)
        text_buffer_append(&tab_bar.tabs_names, label)
        text_buffer_append(&tab_bar.tabs_names, "\0")
    }

    // Update selected tab
    if !is_tab_button {
        if tab_appearing
            && (tab_bar.flags & ImGuiTabBarFlags_AutoSelectNewTabs) != 0
            && tab_bar.next_selected_tab_id == 0 {
            if !tab_bar_appearing || tab_bar.selected_tab_id == 0 {
                tab_bar_queue_focus(tab_bar, tab) // New tabs gets activated
            }
        }
        if (flags & ImGuiTabItemFlags_SetSelected) != 0 && tab_bar.selected_tab_id != id {
            // _SetSelected can only be passed on explicit tab bar
            tab_bar_queue_focus(tab_bar, tab)
        }
    }

    // On the very first frame of a tab bar we let first tab contents be visible to minimize appearing glitches
    if tab_bar.visible_tab_contents_id == 0
        && tab_bar.selected_tab_id == 0
        && tab_bar_appearing
        && docked_window == null {
        if tab_bar.tabs.count == 1 && (tab_bar.flags & ImGuiTabBarFlags_AutoSelectNewTabs) == 0 {
            tab_bar.visible_tab_contents_id = id
        }
    }

    /*
     * Lock visibility
     * (Note: tab_contents_visible != tab_selected... because Ctrl+Tab operations may preview some tabs without
     * selecting them!)
     */
    tab_contents_visible :: tab_bar.visible_tab_contents_id == id
    if tab_contents_visible {
        tab_bar.visible_tab_was_submitted = true
    }
    tab_bar.last_tab_item_contents_appearing = tab_contents_visible && !tab.contents_is_visible
    tab.contents_is_visible = tab_contents_visible

    /*
     * Note that tab_is_new is not necessarily the same as tab_appearing! When a tab bar stops being submitted
     * and then gets submitted again, the tabs will have 'tab_appearing=true' but 'tab_is_new=false'.
     */
    if tab_appearing && (!tab_bar_appearing || tab_is_new) {
        // This path doesn't render the tab.
        _ = item_add(g, ImRect.{}, id, null, ImGuiItemFlags_NoNav)
        if is_tab_button {
            return false
        }
        return tab_contents_visible
    }

    if tab_bar.selected_tab_id == id {
        tab.last_frame_selected = g.frame_count
    }

    // Backup current layout position
    backup_main_cursor_pos :: window.dc.cursor_pos

    // Layout
    is_central_section :: (tab.flags & ImGuiTabItemFlags_SectionMask_) == 0
    size.x = tab.width
    window.dc.cursor_pos = tab_bar_get_tab_pos(tab_bar, tab)
    pos :: window.dc.cursor_pos
    bb :: ImRect.{pos, pos + size}

    /*
     * We don't have CPU clipping primitives to clip the CloseButton (until it becomes a texture), so need to add an
     * extra draw call (temporary in the case of vertical animation)
     */
    want_clip_rect :: is_central_section
        && (bb.min.x < tab_bar.scrolling_rect_min_x || bb.max.x > tab_bar.scrolling_rect_max_x)
    if want_clip_rect {
        push_clip_rect(
            g,
            f32.[clamp(bb.min.x, tab_bar.scrolling_rect_min_x, tab_bar.scrolling_rect_max_x), bb.min.y - 1],
            f32.[tab_bar.scrolling_rect_max_x, bb.max.y],
            true
        )
    }

    backup_cursor_max_pos :: window.dc.cursor_max_pos
    item_size(g, rect_get_size(&bb), style.frame_padding.y)
    window.dc.cursor_max_pos = backup_cursor_max_pos

    if !item_add(g, bb, id) {
        if want_clip_rect {
            pop_clip_rect(g)
        }
        window.dc.cursor_pos = backup_main_cursor_pos
        return tab_contents_visible
    }

    // Click to Select a tab
    button_flags := (if is_tab_button {
        ImGuiButtonFlags_PressedOnClickRelease
    }
    else {
        ImGuiButtonFlags_PressedOnClick
    })
        | ImGuiButtonFlags_AllowOverlap
    /*
     * FIXME: May be an opt-in property of the payload to disable this
     * Until Drag and Drop is ported
     */
    if g.drag_drop_active && IMGUI_DRAG_AND_DROP_PORTED {
        if !payload_is_data_type(&g.drag_drop_payload, IMGUI_PAYLOAD_TYPE_WINDOW) {
            button_flags |= ImGuiButtonFlags_PressedOnDragDropHold
        }
    }
    hovered := false
    held := false
    pressed := false
    if (flags & ImGuiTabItemFlags_Invisible) == 0 {
        pressed = button_behavior(g, bb, id, &hovered, &held, button_flags)
    }
    if pressed && !is_tab_button {
        tab_bar_queue_focus(tab_bar, tab)
    }

    /*
     * Transfer active id window so the active id is not owned by the dock host (as StartMouseMovingWindow()
     * will only do it on the drag). This allows FocusWindow() to be more conservative in how it clears active id.
     */
    if held && docked_window != null && g.active_id == id && g.active_id_is_just_activated {
        g.active_id_window = docked_window
    }

    // Drag and drop a single floating window node moves it
    node : ptr[mut ImGuiDockNode]? = match docked_window {
        case Some(it) => it.dock_node
        case None => null
    }
    single_floating_window_node :: match node {
        case Some(it) => dock_node_is_floating_node(it) && it.windows.count == 1
        case None => false
    }
    if held && single_floating_window_node && is_mouse_dragging(g, .Left, 0) {
        // Move
        match docked_window {
            case Some(it) => start_mouse_moving_window(g, it)
            case None => {}
        }
    }
    else if held && !tab_appearing && is_mouse_dragging(g, .Left) {
        // Drag and drop: re-order tabs
        drag_dir : i32 = 0
        drag_distance_from_edge_x : f32 = 0
        if !g.drag_drop_active && ((tab_bar.flags & ImGuiTabBarFlags_Reorderable) != 0 || docked_window != null) {
            // While moving a tab it will jump on the other side of the mouse, so we also test for MouseDelta.x
            if g.io.mouse_delta.x < 0 && g.io.mouse_pos.x < bb.min.x {
                drag_dir = -1
                drag_distance_from_edge_x = bb.min.x - g.io.mouse_pos.x
                tab_bar_queue_reorder_from_mouse_pos(g, tab_bar, tab, g.io.mouse_pos)
            }
            else if g.io.mouse_delta.x > 0 && g.io.mouse_pos.x > bb.max.x {
                drag_dir = 1
                drag_distance_from_edge_x = g.io.mouse_pos.x - bb.max.x
                tab_bar_queue_reorder_from_mouse_pos(g, tab_bar, tab, g.io.mouse_pos)
            }
        }

        /*
         * Extract a Dockable window out of its tab bar
         * Until Docking is ported
         */
        if IMGUI_DOCKING_PORTED {
            tab_item_undock(g, tab_bar, tab, id, bb, docked_window, node, drag_dir, drag_distance_from_edge_x)
        }
    }

    /*
     * #if 0
     * if (hovered && g.HoveredIdNotActiveTimer > TOOLTIP_DELAY && bb.GetWidth() < tab->ContentWidth)
     * {
     *     // Enlarge tab display when hovering
     *     bb.Max.x = bb.Min.x + IM_TRUNC(ImLerp(bb.GetWidth(), tab->ContentWidth, ImSaturate((g.HoveredIdNotActiveTimer - 0.40f) * 6.0f)));
     *     display_draw_list = GetForegroundDrawList(window);
     *     TabItemBackground(display_draw_list, bb, flags, GetColorU32(ImGuiCol_TitleBgActive));
     * }
     * #endif
     */

    // Render tab shape
    is_visible :: (g.last_item_data.status_flags & ImGuiItemStatusFlags_Visible) != 0
        && (flags & ImGuiTabItemFlags_Invisible) == 0
    if is_visible {
        display_draw_list :: window.draw_list
        tab_col :: get_color_u32(g, if held || hovered {
            ImGuiCol.TabHovered
        }
        else if tab_contents_visible {
            if tab_bar_focused {
                ImGuiCol.TabSelected
            }
            else {
                ImGuiCol.TabDimmedSelected
            }
        }
        else {
            if tab_bar_focused {
                ImGuiCol.Tab
            }
            else {
                ImGuiCol.TabDimmed
            }
        })
        tab_item_background(g, display_draw_list, bb, flags, tab_col)
        if tab_contents_visible
            && (tab_bar.flags & ImGuiTabBarFlags_DrawSelectedOverline) != 0
            && style.tab_bar_overline_size > 0 {
            // Might be moved to TabItemBackground() ?
            tl :: rect_get_tl(&bb) + f32.[0, style.tab_bar_overline_size * 0.5]
            tr :: rect_get_tr(&bb) + f32.[0, style.tab_bar_overline_size * 0.5]
            overline_col :: get_color_u32(
                g,
                if tab_bar_focused { ImGuiCol.TabSelectedOverline } else { ImGuiCol.TabDimmedSelectedOverline }
            )
            if style.tab_rounding > 0 {
                rounding :: style.tab_rounding
                draw_list_path_arc_to_fast(display_draw_list, tl + f32.[rounding, rounding], rounding, 7, 9)
                draw_list_path_arc_to_fast(display_draw_list, tr + f32.[-rounding, rounding], rounding, 9, 11)
                draw_list_path_stroke(display_draw_list, overline_col, style.tab_bar_overline_size)
            }
            else {
                draw_list_add_line(display_draw_list, tl, tr, overline_col, style.tab_bar_overline_size)
            }
        }
        render_nav_cursor(g, bb, id)

        /*
         * Select with right mouse button. This is so the common idiom for context menu automatically highlight the
         * current widget.
         */
        hovered_unblocked :: is_item_hovered(g, ImGuiHoveredFlags_AllowWhenBlockedByPopup)
        if tab_bar.selected_tab_id != tab.id
            && hovered_unblocked
            && (is_mouse_clicked(g, .Right) || is_mouse_released(g, .Right))
            && !is_tab_button {
            tab_bar_queue_focus(tab_bar, tab)
        }

        if (tab_bar.flags & ImGuiTabBarFlags_NoCloseWithMiddleMouseButton) != 0 {
            flags |= ImGuiTabItemFlags_NoCloseWithMiddleMouseButton
        }

        // Render tab label, process close button
        close_button_id :: if p_open != null { get_id_with_seed(g, "#CLOSE", match docked_window {
                case Some(it) => it.id
                case None => id
            }) } else { 0 }
        just_closed := false
        text_clipped := false
        tab_item_label_and_close_button(
            g,
            display_draw_list,
            bb,
            if tab_just_unsaved { flags & ~ImGuiTabItemFlags_UnsavedDocument } else { flags },
            tab_bar.frame_padding,
            label,
            id,
            close_button_id,
            tab_contents_visible,
            &just_closed,
            &text_clipped
        )
        if just_closed {
            match p_open {
                case Some(it) => {
                    it^ = false
                    tab_bar_close_tab(tab_bar, tab)
                }
                case None => {}
            }
        }

        /*
         * Forward Hovered state so IsItemHovered() after Begin() can work (even though we are technically hovering our
         * parent)
         * That state is copied to window->DockTabItemStatusFlags by our caller.
         */
        if docked_window != null && (hovered || g.hovered_id == close_button_id) {
            g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredWindow
        }

        /*
         * Tooltip
         * (Won't work over the close button because ItemOverlap systems messes up with HoveredIdTimer-> seems ok)
         * (We test IsItemHovered() to discard e.g. when another item is active or drag and drop over the tab bar,
         * which g.HoveredId ignores)
         * FIXME: This is a mess.
         * FIXME: We may want disabled tab to still display the tooltip?
         */
        if text_clipped && g.hovered_id == id && !held {
            if (tab_bar.flags & ImGuiTabBarFlags_NoTooltip) == 0 && (tab.flags & ImGuiTabItemFlags_NoTooltip) == 0 {
                label_bytes :: string_bytes(label)
                set_item_tooltip(g, "%", string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)]))
            }
        }
    }

    // Restore main window position so user can draw there
    if want_clip_rect {
        pop_clip_rect(g)
    }
    window.dc.cursor_pos = backup_main_cursor_pos

    // TabItemButton should not be selected
    assert(
        !is_tab_button || !(tab_bar.selected_tab_id == tab.id && is_tab_button),
        "ImGui: a tab item button is selected"
    )
    if is_tab_button {
        return pressed
    }
    return tab_contents_visible
}

/**
 * TabItemEx's undocking of a dragged tab of a docked window, upstream's "Extract a Dockable window out of its tab bar"
 * block. The port's own split, so it can be gated until docking is ported.
 */
tab_item_undock :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    tab : ptr[mut ImGuiTabItem],
    id : ImGuiID,
    bb : ImRect,
    docked_window_arg #escaping : ptr[mut ImGuiWindow]?,
    node_arg : ptr[mut ImGuiDockNode]?,
    drag_dir : i32,
    drag_distance_from_edge_x : f32
) {
    docked_window :: docked_window_arg or_else compute[ptr[mut ImGuiWindow]] {
            return void
        }
    node :: node_arg or_else compute[ptr[mut ImGuiDockNode]] {
            return void
        }
    can_undock :: (docked_window.flags & ImGuiWindowFlags_NoMove) == 0
        && (node.merged_flags & ImGuiDockNodeFlags_NoUndocking) == 0
    if can_undock {
        /*
         * We use a variable threshold to distinguish dragging tabs within a tab bar and extracting them out of the tab
         * bar
         */
        undocking_tab := g.drag_drop_active && g.drag_drop_payload.source_id == id
        if !undocking_tab {
            // && (!g.IO.ConfigDockingWithShift || g.IO.KeyShift)
            threshold_base :: g.font_size
            threshold_x :: threshold_base * 2.2
            threshold_y :: threshold_base * 1.5
                + clamp((abs(g.io.mouse_drag_max_distance_abs[0].x) - threshold_base * 2) * 0.20, 0, threshold_base * 4)
            /*
             * GetForegroundDrawList()->AddRect(ImVec2(bb.Min.x - threshold_x, bb.Min.y - threshold_y),
             * ImVec2(bb.Max.x + threshold_x, bb.Max.y + threshold_y), IM_COL32_WHITE); // [DEBUG]
             */

            distance_from_edge_y :: max(bb.min.y - g.io.mouse_pos.y, g.io.mouse_pos.y - bb.max.y)
            if distance_from_edge_y >= threshold_y {
                undocking_tab = true
            }
            if drag_distance_from_edge_x > threshold_x {
                order :: tab_bar_get_tab_order(tab_bar, tab)
                if (drag_dir < 0 && order == 0) || (drag_dir > 0 && order == cast[i32](tab_bar.tabs.count) - 1) {
                    undocking_tab = true
                }
            }
        }

        if undocking_tab {
            /*
             * Undock
             * FIXME: refactor to share more code with e.g. StartMouseMovingWindow
             */
            dock_context_queue_undock_window(g, docked_window)
            g.moving_window = docked_window
            set_active_id(g, docked_window.move_id, docked_window)
            g.active_id_click_offset -= docked_window.pos - bb.min
            g.active_id_no_clear_on_focus_loss = true
            set_active_id_using_all_keyboard_keys(g)
        }
    }
}

/*
 * [Public] This is call is 100% optional but it allows to remove some one-frame glitches when a tab has been
 * unexpectedly removed. To use it to need to call the function SetTabItemClosed() between BeginTabBar() and
 * EndTabBar(). Tabs closed by the close button will automatically be flagged to avoid this issue.
 */
/**
 * SetTabItemClosed: a tab of the current tab bar closed at its next layout; or, outside a tab bar, a docked window of
 * that name taken out of its dock node's tab bar.
 *
 * @param label The tab's label, as begin_tab_item is given it; or the window's name.
 */
set_tab_item_closed :: fn(g : ptr[mut ImGuiContext], label : string) {
    is_within_manual_tab_bar :: match g.current_tab_bar {
        case Some(it) => (it.flags & ImGuiTabBarFlags_DockNode) == 0
        case None => false
    }
    if is_within_manual_tab_bar {
        tab_bar :: g.current_tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
                return void
            }
        tab_id :: tab_bar_calc_tab_id(g, tab_bar, label, null)
        match tab_bar_find_tab_by_id(tab_bar, tab_id) {
            case Some(tab) => tab.want_close = true // Will be processed by next call to TabBarLayout()
            case None => {}
        }
    }
    else {
        match find_window_by_name(g, label) {
            case Some(window) => {
                if window.dock_is_active {
                    match window.dock_node {
                        case Some(node) => {
                            match node.tab_bar {
                                case Some(node_tab_bar) => {
                                    tab_id :: tab_bar_calc_tab_id(g, node_tab_bar, label, window)
                                    tab_bar_remove_tab(node_tab_bar, tab_id)
                                    window.dock_tab_want_close = true
                                }
                                // Upstream reads node->TabBar without checking it
                                case None => {}
                            }
                        }
                        case None => {}
                    }
                }
            }
            case None => {}
        }
    }
}

/**
 * TabItemCalcSize: how big a tab of a label is, in pixels, at most tab_bar_calc_max_tab_width wide.
 *
 * @param label Its label, shown up to any "##".
 * @param has_close_button_or_unsaved_marker Whether room is made for a close button or the unsaved marker.
 */
tab_item_calc_size :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    has_close_button_or_unsaved_marker : bool
) -> ImVec2 {
    label_size :: calc_text_size(g, label, true)
    size := f32.[label_size.x + g.style.frame_padding.x, label_size.y + g.style.frame_padding.y * 2]
    if has_close_button_or_unsaved_marker {
        // We use Y intentionally to fit the close button circle.
        size.x += g.style.frame_padding.x + (g.style.item_inner_spacing.x + g.font_size)
    }
    else {
        size.x += g.style.frame_padding.x + 1
    }
    return f32.[min(size.x, tab_bar_calc_max_tab_width(g)), size.y]
}

/** TabItemCalcSize for a docked window: its name, with room for its close button or unsaved marker if it has one. */
tab_item_calc_size_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    return tab_item_calc_size(
        g,
        string_of_bytes(window.name),
        window.has_close_button || (window.flags & ImGuiWindowFlags_UnsavedDocument) != 0
    )
}

/**
 * TabItemBackground: a tab's shape, rounded at the top, with its border if style.tab_border_size is set.
 *
 * @param bb The tab, in screen pixels: wider than 0.
 * @param flags ImGuiTabItemFlags_: a button is rounded as a frame.
 * @param col Its fill, ImU32 RGBA.
 */
tab_item_background :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    bb : ImRect,
    flags : ImGuiTabItemFlags,
    col : u32
) {
    /*
     * While rendering tabs, we trim 1 pixel off the top of our bounding box so they can fit within a regular frame
     * height while looking "detached" from it.
     */
    width :: rect_get_width(&bb)
    assert(width > 0, "ImGui: tab_item_background of a tab 0 wide")
    rounding :: max(
        cast[f32](0),
        min(
            if (flags & ImGuiTabItemFlags_Button) != 0 { g.style.frame_rounding } else { g.style.tab_rounding },
            width * 0.5 - 1
        )
    )
    y1 :: bb.min.y + 1 // Leave a bit of room in title bars.
    y2 :: bb.max.y - g.style.tab_bar_border_size
    draw_list_add_rect_filled(draw_list, f32.[bb.min.x, y1], f32.[bb.max.x, y2], col, rounding, ImDrawFlags_RoundTop)
    if g.style.tab_border_size > 0 {
        draw_list_path_line_to(draw_list, f32.[bb.min.x, y2])
        draw_list_path_arc_to_fast(draw_list, f32.[bb.min.x + rounding, y1 + rounding], rounding, 6, 9)
        draw_list_path_arc_to_fast(draw_list, f32.[bb.max.x - rounding, y1 + rounding], rounding, 9, 12)
        draw_list_path_line_to(draw_list, f32.[bb.max.x, y2])
        draw_list_path_stroke(
            draw_list,
            get_color_u32(g, .Border),
            g.style.tab_border_size,
            ImDrawFlags_StrokeCenterBiased
        ) // Use _StrokeInside?
    }
}

/*
 * Render text label (with custom clipping) + Unsaved Document marker + Close Button logic
 * We tend to lock style.FramePadding for a given tab-bar, hence the 'frame_padding' parameter.
 */
/**
 * TabItemLabelAndCloseButton: a tab's label, cut with an ellipsis, and its unsaved marker or close button.
 *
 * @param bb The tab, in screen pixels.
 * @param flags ImGuiTabItemFlags_: UnsavedDocument shows the marker; NoCloseWithMiddleMouseButton.
 * @param frame_padding The tab bar's frame padding, as begin_tab_bar locked it.
 * @param label Shown, up to any "##".
 * @param tab_id The tab's ID.
 * @param close_button_id The close button's ID; 0 for no close button.
 * @param is_contents_visible Whether the tab is the visible one.
 * @param out_just_closed Set whether the close button (or the middle mouse button) closed it this frame; null for
 *     none.
 * @param out_text_clipped Set whether the label didn't fit; null for none.
 */
tab_item_label_and_close_button :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    bb : ImRect,
    flags : ImGuiTabItemFlags,
    frame_padding : ImVec2,
    label : string,
    tab_id : ImGuiID,
    close_button_id : ImGuiID,
    is_contents_visible : bool,
    out_just_closed : ptr[mut bool]?,
    out_text_clipped : ptr[mut bool]?
) {
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

    match out_just_closed {
        case Some(it) => it^ = false
        case None => {}
    }
    match out_text_clipped {
        case Some(it) => it^ = false
        case None => {}
    }

    if rect_get_width(&bb) <= 1 {
        return void
    }

    /*
     * In Style V2 we'll have full override of all colors per state (e.g. focused, selected)
     * But right now if you want to alter text color of tabs this is what you need to do.
     * #if 0
     * const float backup_alpha = g.Style.Alpha;
     * if (!is_contents_visible)
     *     g.Style.Alpha *= 0.7f;
     * #endif
     */

    // Render text label (with clipping + alpha gradient) + unsaved marker
    text_ellipsis_clip_bb := ImRect.{
        f32.[bb.min.x + frame_padding.x, bb.min.y + frame_padding.y],
        f32.[bb.max.x - frame_padding.x, bb.max.y]
    }

    // Return clipped state ignoring the close button
    match out_text_clipped {
        case Some(it) => {
            it^ = (text_ellipsis_clip_bb.min.x + label_size.x) > text_ellipsis_clip_bb.max.x
            /*
             * draw_list->AddCircle(text_ellipsis_clip_bb.Min, 3.0f, *out_text_clipped ? IM_COL32(255, 0, 0, 255) :
             * IM_COL32(0, 255, 0, 255));
             */
        }
        case None => {}
    }

    button_sz :: g.font_size
    button_pos :: f32.[max(bb.min.x, bb.max.x - frame_padding.x - button_sz), bb.min.y + frame_padding.y]

    /*
     * Close Button & Unsaved Marker
     * We are relying on a subtle and confusing distinction between 'hovered' and 'g.HoveredId' which happens because
     * we are using ImGuiButtonFlags_AllowOverlapMode + SetItemAllowOverlap()
     *  'hovered' will be true when hovering the Tab but NOT when hovering the close button
     *  'g.HoveredId==id' will be true when hovering the Tab including when hovering the close button
     *  'g.ActiveId==close_button_id' will be true when we are holding on the close button, in which case both hovered
     *  booleans are false
     */
    close_button_pressed := false
    close_button_visible := false
    // Any interaction account for this too.
    is_hovered :: g.hovered_id == tab_id
        || g.hovered_id == close_button_id
        || g.active_id == tab_id
        || g.active_id == close_button_id

    if close_button_id != 0 {
        if is_contents_visible {
            close_button_visible = if g.style.tab_close_button_min_width_selected < 0 {
                true
            }
            else {
                is_hovered && rect_get_width(&bb) >= max(button_sz, g.style.tab_close_button_min_width_selected)
            }
        }
        else {
            close_button_visible = if g.style.tab_close_button_min_width_unselected < 0 {
                true
            }
            else {
                is_hovered && rect_get_width(&bb) >= max(button_sz, g.style.tab_close_button_min_width_unselected)
            }
        }
    }

    // When tabs/document is unsaved, the unsaved marker takes priority over the close button.
    unsaved_marker_visible :: (flags & ImGuiTabItemFlags_UnsavedDocument) != 0
        && (button_pos.x + button_sz <= bb.max.x)
        && (!close_button_visible || !is_hovered)
    if unsaved_marker_visible {
        bullet_pos :: button_pos + f32.[button_sz, button_sz] * 0.5
        render_bullet(draw_list, bullet_pos, get_color_u32(g, .UnsavedMarker))
    }
    else if close_button_visible {
        last_item_backup :: g.last_item_data
        if close_button(g, close_button_id, button_pos) {
            close_button_pressed = true
        }
        g.last_item_data = last_item_backup

        // Close with middle mouse button
        if is_hovered && (flags & ImGuiTabItemFlags_NoCloseWithMiddleMouseButton) == 0 && is_mouse_clicked(g, .Middle) {
            close_button_pressed = true
        }
    }

    /*
     * This is all rather complicated
     * (the main idea is that because the close button only appears on hover, we don't want it to alter the ellipsis
     * position)
     * FIXME: if FramePadding is noticeably large, ellipsis_max_x will be wrong here (e.g. #3497), maybe for
     * consistency that parameter of RenderTextEllipsis() shouldn't exist..
     */
    ellipsis_max_x := text_ellipsis_clip_bb.max.x
    if close_button_visible || unsaved_marker_visible {
        visible_without_hover :: unsaved_marker_visible
            || (if is_contents_visible {
                g.style.tab_close_button_min_width_selected
            }
            else {
                g.style.tab_close_button_min_width_unselected
            })
                < 0
        if visible_without_hover {
            text_ellipsis_clip_bb.max.x -= button_sz * 0.90
            ellipsis_max_x -= button_sz * 0.90
        }
        else {
            text_ellipsis_clip_bb.max.x -= button_sz * 1.00
        }
    }
    if g.log_enabled {
        log_set_next_text_decoration(g, "/", "\\")
    }
    render_text_ellipsis(
        g,
        draw_list,
        text_ellipsis_clip_bb.min,
        text_ellipsis_clip_bb.max,
        ellipsis_max_x,
        label_shown,
        &label_size
    )

    /*
     * #if 0
     * if (!is_contents_visible)
     *     g.Style.Alpha = backup_alpha;
     * #endif
     */

    match out_just_closed {
        case Some(it) => it^ = close_button_pressed
        case None => {}
    }
}
