package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: BeginTabBar, EndTabBar, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TAB_BAR_PORTED :: true

// [SECTION] Widgets: BeginTabBar, EndTabBar, etc.

/*
 * - BeginTabBar()
 * - BeginTabBarEx() [Internal]
 * - EndTabBar()
 * - TabBarLayout() [Internal]
 * - TabBarCalcTabID() [Internal]
 * - TabBarCalcMaxTabWidth() [Internal]
 * - TabBarFindTabById() [Internal]
 * - TabBarFindTabByOrder() [Internal]
 * - TabBarFindMostRecentlySelectedTabForActiveWindow() [Internal]
 * - TabBarGetCurrentTab() [Internal]
 * - TabBarGetTabName() [Internal]
 * - TabBarAddTab() [Internal]
 * - TabBarRemoveTab() [Internal]
 * - TabBarCloseTab() [Internal]
 * - TabBarScrollClamp() [Internal]
 * - TabBarScrollToTab() [Internal]
 * - TabBarQueueFocus() [Internal]
 * - TabBarQueueReorder() [Internal]
 * - TabBarProcessReorderFromMousePos() [Internal]
 * - TabBarProcessReorder() [Internal]
 * - TabBarScrollingButtons() [Internal]
 * - TabBarTabListPopupButton() [Internal]
 */

/** One of a tab bar's three sections, Leading, Central and Trailing, as tab_bar_layout lays them out. */
ImGuiTabBarSection :: struct {
    /** Number of tabs in this section. */
    tab_count : i32,
    /** Sum of width of tabs in this section (after shrinking down) */
    width : f32,
    width_after_shrink_min_width : f32,
    /** Horizontal spacing at the end of the section. */
    spacing : f32,
}

/*
 * Upstream's ImGuiTabBar() constructor sets CurrFrameVisible, PrevFrameVisible and LastTabItemIdx to -1: the struct's
 * field defaults.
 */

/** The section a tab is in: 0 Leading, 1 Central, 2 Trailing. */
tab_item_get_section_idx :: fn(tab : ptr[ImGuiTabItem]) -> i32 {
    return if (tab.flags & ImGuiTabItemFlags_Leading) != 0 {
        0
    }
    else if (tab.flags & ImGuiTabItemFlags_Trailing) != 0 {
        2
    }
    else {
        1
    }
}

/** For im_qsort: tabs by section, then by index_during_layout. lhs and rhs point at ImGuiTabItem. */
tab_item_comparer_by_section :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[ImGuiTabItem]](lhs)
    b :: cast[ptr[ImGuiTabItem]](rhs)
    a_section :: tab_item_get_section_idx(a)
    b_section :: tab_item_get_section_idx(b)
    if a_section != b_section {
        return a_section - b_section
    }
    return cast[i32](a.index_during_layout) - cast[i32](b.index_during_layout)
}

/** For im_qsort: tabs by begin_order. lhs and rhs point at ImGuiTabItem. */
tab_item_comparer_by_begin_order :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[ImGuiTabItem]](lhs)
    b :: cast[ptr[ImGuiTabItem]](rhs)
    return cast[i32](a.begin_order) - cast[i32](b.begin_order)
}

/** The tab bar a reference names: the one it points at, or the one at its index in g.tab_bars. */
get_tab_bar_from_tab_bar_ref :: fn(g : ptr[mut ImGuiContext], ref : ImGuiPtrOrIndex) -> ptr[mut ImGuiTabBar] {
    if cast[usize](ref.ptr) != 0 {
        return cast[ptr[mut ImGuiTabBar]](cast[mut rawptr](ref.ptr))
    }
    return pool_get_by_index(&g.tab_bars, ref.index)
}

/**
 * A reference to a tab bar that lasts while g.tab_bars grows: its index there when it's one of the pool's, which
 * moves as the pool grows; otherwise its address.
 */
get_tab_bar_ref_from_tab_bar :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar #escaping : ptr[mut ImGuiTabBar]
) -> ImGuiPtrOrIndex {
    if pool_contains(&g.tab_bars, tab_bar) {
        return ImGuiPtrOrIndex.{index = pool_get_index(&g.tab_bars, tab_bar)}
    }
    return ImGuiPtrOrIndex.{ptr = cast[rawptr](tab_bar), index = -1}
}

/**
 * TabBarFindByID: a tab bar begin_tab_bar made, by its ID.
 *
 * @return The tab bar, good until another tab bar is made or removed; null if there's none of that ID.
 */
tab_bar_find_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiTabBar]? {
    return pool_get_by_key(&g.tab_bars, id)
}

/**
 * Remove TabBar data (currently only used by TestEngine)
 *
 * @param tab_bar One of g.tab_bars, as tab_bar_find_by_id gives it; freed, so not used after.
 */
tab_bar_remove :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) {
    // Upstream's pool runs ~ImGuiTabBar here, which frees what the tab bar holds
    free_tab_bar(tab_bar)
    pool_remove(&g.tab_bars, tab_bar.id, tab_bar)
}

/**
 * ~ImGuiTabBar: frees the memory a tab bar holds, its tabs and their names, leaving it empty. The port's own, for
 * whoever removes a tab bar from g.tab_bars or clears the pool.
 */
free_tab_bar :: fn(tab_bar : ptr[mut ImGuiTabBar]) {
    runtime.array_free(&tab_bar.tabs)
    runtime.array_free(&tab_bar.tabs_names.buf)
}

/**
 * BeginTabBar: a tab bar, as wide as the window's work rect, at the cursor; submit its tabs with begin_tab_item and
 * tab_item_button. A second call with the same ID in a frame appends to it.
 *
 * @param str_id Its ID within the window.
 * @param flags_arg ImGuiTabBarFlags_: at most one fitting policy (Mixed when none).
 * @return Whether it's visible: then submit its tabs and call end_tab_bar.
 */
begin_tab_bar :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    flags_arg : ImGuiTabBarFlags = ImGuiTabBarFlags_None
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }

    flags := flags_arg
    id :: window_get_id(g, window, str_id)
    tab_bar :: pool_get_or_add_by_key(&g.tab_bars, id)
    tab_bar_bb :: ImRect.{
        window.dc.cursor_pos,
        f32.[window.work_rect.max.x, window.dc.cursor_pos.y + g.font_size + g.style.frame_padding.y * 2]
    }
    tab_bar.id = id
    tab_bar.separator_min_x = tab_bar_bb.min.x - im_trunc(window.window_padding.x * 0.5)
    tab_bar.separator_max_x = tab_bar_bb.max.x + im_trunc(window.window_padding.x * 0.5)
    // if (g.NavWindow && IsWindowChildOf(g.NavWindow, window, false, false))
    flags |= ImGuiTabBarFlags_IsFocused
    return begin_tab_bar_ex(g, tab_bar, tab_bar_bb, flags)
}

/**
 * BeginTabBarEx: begin a tab bar in a rectangle; begin_tab_bar's, and docking's.
 *
 * @param tab_bar The tab bar, its ID set (not 0): one of g.tab_bars, or one that outlives its use.
 * @param tab_bar_bb Where its tabs go, in screen pixels.
 * @param flags_arg ImGuiTabBarFlags_; with ImGuiTabBarFlags_DockNode, the caller has pushed its ID.
 * @return Whether it's visible: then submit its tabs and call end_tab_bar.
 */
begin_tab_bar_ex :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar #escaping : ptr[mut ImGuiTabBar],
    tab_bar_bb : ImRect,
    flags_arg : ImGuiTabBarFlags
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }

    flags := flags_arg
    assert(tab_bar.id != 0, "ImGui: begin_tab_bar_ex with a tab bar of ID 0")
    if (flags & ImGuiTabBarFlags_DockNode) == 0 {
        // Already done
        push_override_id(g, tab_bar.id)
    }

    // Add to stack
    runtime.array_add(&g.current_tab_bar_stack, get_tab_bar_ref_from_tab_bar(g, tab_bar))
    g.current_tab_bar = tab_bar
    tab_bar.window = window

    // Append with multiple BeginTabBar()/EndTabBar() pairs.
    tab_bar.backup_cursor_pos = window.dc.cursor_pos
    if tab_bar.curr_frame_visible == g.frame_count {
        window.dc.cursor_pos = f32.[tab_bar.bar_rect.min.x, tab_bar.bar_rect.max.y + tab_bar.item_spacing_y]
        tab_bar.begin_count += 1
        return true
    }

    /*
     * Ensure correct ordering when toggling ImGuiTabBarFlags_Reorderable flag, or when a new tab was added while being
     * not reorderable
     */
    if (flags & ImGuiTabBarFlags_Reorderable) != (tab_bar.flags & ImGuiTabBarFlags_Reorderable)
        || (tab_bar.tabs_added_new && (flags & ImGuiTabBarFlags_Reorderable) == 0) {
        if (flags & ImGuiTabBarFlags_DockNode) == 0 {
            // FIXME: TabBar with DockNode can now be hybrid
            im_qsort(
                cast[mut rawptr](runtime.resizable(&tab_bar.tabs).data),
                tab_bar.tabs.count,
                size_of(ImGuiTabItem),
                tab_item_comparer_by_begin_order
            )
        }
    }
    tab_bar.tabs_added_new = false

    // Flags
    if (flags & ImGuiTabBarFlags_FittingPolicyMask_) == 0 {
        flags |= ImGuiTabBarFlags_FittingPolicyDefault_
    }

    tab_bar.flags = flags
    tab_bar.bar_rect = tab_bar_bb
    tab_bar.want_layout = true // Layout will be done on the first call to ItemTab()
    tab_bar.prev_frame_visible = tab_bar.curr_frame_visible
    tab_bar.curr_frame_visible = g.frame_count
    tab_bar.prev_tabs_contents_height = tab_bar.curr_tabs_contents_height
    tab_bar.curr_tabs_contents_height = 0
    tab_bar.item_spacing_y = g.style.item_spacing.y
    tab_bar.frame_padding = g.style.frame_padding
    tab_bar.tabs_active_count = 0
    tab_bar.last_tab_item_idx = -1
    tab_bar.begin_count = 1

    /*
     * Set cursor pos in a way which only be used in the off-chance the user erroneously submits item before
     * BeginTabItem(): items will overlap
     */
    window.dc.cursor_pos = f32.[tab_bar.bar_rect.min.x, tab_bar.bar_rect.max.y + tab_bar.item_spacing_y]

    /*
     * Draw separator
     * (it would be misleading to draw this in EndTabBar() suggesting that it may be drawn over tabs, as tab bar are
     * appendable)
     */
    col :: get_color_u32(
        g,
        if (flags & ImGuiTabBarFlags_IsFocused) != 0 { ImGuiCol.TabSelected } else { ImGuiCol.TabDimmedSelected }
    )
    if g.style.tab_bar_border_size > 0 {
        y :: tab_bar.bar_rect.max.y
        draw_list_add_rect_filled(
            window.draw_list,
            f32.[tab_bar.separator_min_x, y - g.style.tab_bar_border_size],
            f32.[tab_bar.separator_max_x, y],
            col
        )
    }
    return true
}

/** EndTabBar: end what begin_tab_bar began, when it returned true. */
end_tab_bar :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if window.skip_items {
        return void
    }

    tab_bar :: match g.current_tab_bar {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Mismatched BeginTabBar()/EndTabBar()!")
            return void
        }
    }

    // Fallback in case no TabItem have been submitted
    if tab_bar.want_layout {
        tab_bar_layout(g, tab_bar)
    }

    /*
     * Restore the last visible height if no tab is visible, this reduce vertical flicker/movement when a tabs gets
     * removed without calling SetTabItemClosed().
     */
    tab_bar_appearing :: tab_bar.prev_frame_visible + 1 < g.frame_count
    if tab_bar.visible_tab_was_submitted || tab_bar.visible_tab_contents_id == 0 || tab_bar_appearing {
        tab_bar.curr_tabs_contents_height = max(
            window.dc.cursor_pos.y - tab_bar.bar_rect.max.y,
            tab_bar.curr_tabs_contents_height
        )
        window.dc.cursor_pos.y = tab_bar.bar_rect.max.y + tab_bar.curr_tabs_contents_height
    }
    else {
        window.dc.cursor_pos.y = tab_bar.bar_rect.max.y + tab_bar.prev_tabs_contents_height
    }
    if tab_bar.begin_count > 1 {
        window.dc.cursor_pos = tab_bar.backup_cursor_pos
    }

    tab_bar.last_tab_item_idx = -1
    if (tab_bar.flags & ImGuiTabBarFlags_DockNode) == 0 {
        // Already done
        pop_id(g)
    }

    _ = runtime.pop(&g.current_tab_bar_stack)
    g.current_tab_bar = if g.current_tab_bar_stack.count == 0 {
        null
    }
    else {
        get_tab_bar_from_tab_bar_ref(g, runtime.peek(g.current_tab_bar_stack))
    }
}

/** Scrolling happens only in the central section (leading/trailing sections are not scrolling) */
tab_bar_calc_scrollable_width :: fn(tab_bar : ptr[mut ImGuiTabBar], sections : ptr[ImGuiTabBarSection[3]]) -> f32 {
    return rect_get_width(&tab_bar.bar_rect) - sections[0].width - sections[2].width - sections[1].spacing
}

/*
 * This is called only once a frame before by the first call to ItemTab()
 * The reason we're not calling it in BeginTabBar() is to leave a chance to the user to call the SetTabItemClosed()
 * functions.
 */
/**
 * TabBarLayout: drops the tabs not submitted last frame, picks the selected tab, works out each tab's width and
 * offset by the fitting policy, scrolls, and lays out the bar in its window.
 */
tab_bar_layout :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) {
    tab_bar.want_layout = false

    // Track selected tab when resizing our parent down
    scroll_to_selected_tab :: tab_bar.bar_rect_prev_width > rect_get_width(&tab_bar.bar_rect)
    tab_bar.bar_rect_prev_width = rect_get_width(&tab_bar.bar_rect)

    /*
     * Garbage collect by compacting list
     * Detect if we need to sort out tab list (e.g. in rare case where a tab changed section)
     */
    tab_dst_n : usize = 0
    need_sort_by_section := false
    sections : ImGuiTabBarSection[3] // Layout sections: Leading, Central, Trailing
    for tab_src_n in 0..<tab_bar.tabs.count {
        src :: &tab_bar.tabs[tab_src_n]
        if src.last_frame_visible < tab_bar.prev_frame_visible || src.want_close {
            // Remove tab
            if tab_bar.visible_tab_contents_id == src.id {
                tab_bar.visible_tab_contents_id = 0
            }
            if tab_bar.selected_tab_id == src.id {
                tab_bar.selected_tab_id = 0
            }
            if tab_bar.next_selected_tab_id == src.id {
                tab_bar.next_selected_tab_id = 0
            }
            continue
        }
        // Bounds: tab_dst_n is at most tab_src_n
        if tab_dst_n >= tab_bar.tabs.count {
            break
        }
        if tab_dst_n != tab_src_n {
            tab_bar.tabs[tab_dst_n] = tab_bar.tabs[tab_src_n]
        }

        tab :: &tab_bar.tabs[tab_dst_n]
        tab.index_during_layout = cast[i16](tab_dst_n)

        /*
         * We will need sorting if tabs have changed section (e.g. moved from one of Leading/Central/Trailing to
         * another)
         */
        curr_tab_section_n :: tab_item_get_section_idx(tab)
        if tab_dst_n > 0 {
            prev_tab :: &tab_bar.tabs[tab_dst_n - 1]
            prev_tab_section_n :: tab_item_get_section_idx(prev_tab)
            if curr_tab_section_n == 0 && prev_tab_section_n != 0 {
                need_sort_by_section = true
            }
            if prev_tab_section_n == 2 && curr_tab_section_n != 2 {
                need_sort_by_section = true
            }
        }

        // Bounds: a section is 0 to 2
        sections[min(cast[usize](curr_tab_section_n), 2)].tab_count += 1
        tab_dst_n += 1
    }
    if tab_bar.tabs.count != tab_dst_n {
        runtime.array_resize(&tab_bar.tabs, tab_dst_n)
    }

    if need_sort_by_section {
        im_qsort(
            cast[mut rawptr](runtime.resizable(&tab_bar.tabs).data),
            tab_bar.tabs.count,
            size_of(ImGuiTabItem),
            tab_item_comparer_by_section
        )
    }

    // Calculate spacing between sections
    tab_spacing :: g.style.item_inner_spacing.x
    sections[0].spacing = if sections[0].tab_count > 0 && (sections[1].tab_count + sections[2].tab_count) > 0 {
        tab_spacing
    }
    else {
        0
    }
    sections[1].spacing = if sections[1].tab_count > 0 && sections[2].tab_count > 0 { tab_spacing } else { 0 }

    // Setup next selected tab
    scroll_to_tab_id : ImGuiID = 0
    if tab_bar.next_scroll_to_tab_id != 0 {
        scroll_to_tab_id = tab_bar.next_scroll_to_tab_id
        tab_bar.next_scroll_to_tab_id = 0
    }
    if tab_bar.next_selected_tab_id != 0 {
        tab_bar.selected_tab_id = tab_bar.next_selected_tab_id
        tab_bar.next_selected_tab_id = 0
        scroll_to_tab_id = tab_bar.selected_tab_id
    }

    /*
     * Process order change request (we could probably process it when requested but it's just saner to do it in a
     * single spot).
     */
    if tab_bar.reorder_request_tab_id != 0 {
        if tab_bar_process_reorder(g, tab_bar) {
            if tab_bar.reorder_request_tab_id == tab_bar.selected_tab_id {
                scroll_to_tab_id = tab_bar.reorder_request_tab_id
            }
        }
        tab_bar.reorder_request_tab_id = 0
    }

    // Tab List Popup (will alter tab_bar->BarRect and therefore the available width!)
    tab_list_popup_button :: (tab_bar.flags & ImGuiTabBarFlags_TabListPopupButton) != 0
    if tab_list_popup_button {
        // NB: Will alter BarRect.Min.x!
        match tab_bar_tab_list_popup_button(g, tab_bar) {
            case Some(tab_to_select) => {
                tab_bar.selected_tab_id = tab_to_select.id
                scroll_to_tab_id = tab_to_select.id
            }
            case None => {}
        }
    }

    /*
     * Leading/Trailing tabs will be shrink only if central one aren't visible anymore, so layout the shrink data as:
     * leading, trailing, central
     * (whereas our tabs are stored as: leading, central, trailing)
     */
    shrink_buffer_indexes := i32.[0, sections[0].tab_count + sections[2].tab_count, sections[0].tab_count]
    runtime.array_resize(&g.shrink_width_buffer, tab_bar.tabs.count)

    // Minimum shrink width
    shrink_min_width :: if (tab_bar.flags & ImGuiTabBarFlags_FittingPolicyMixed) != 0 {
        g.style.tab_min_width_shrink
    }
    else {
        1
    }

    // Compute ideal tabs widths + store them into shrink buffer
    most_recently_selected_tab : ptr[mut ImGuiTabItem]? = null
    curr_section_n : i32 = -1
    found_selected_tab_id := false
    for tab_n in 0..<tab_bar.tabs.count {
        // Bounds: what the calls below forget of the count, which they don't change
        if tab_n >= tab_bar.tabs.count {
            break
        }
        tab :: &tab_bar.tabs[tab_n]
        assert(tab.last_frame_visible >= tab_bar.prev_frame_visible, "ImGui: tab_bar_layout kept a tab not submitted")

        more_recent :: match most_recently_selected_tab {
            case Some(it) => it.last_frame_selected < tab.last_frame_selected
            case None => true
        }
        if more_recent && (tab.flags & ImGuiTabItemFlags_Button) == 0 {
            most_recently_selected_tab = tab
        }
        if tab.id == tab_bar.selected_tab_id {
            found_selected_tab_id = true
        }
        if scroll_to_tab_id == 0 && g.nav_just_moved_to_id == tab.id {
            scroll_to_tab_id = tab.id
        }

        /*
         * Refresh tab width immediately, otherwise changes of style e.g. style.FramePadding.x would noticeably lag in
         * the tab bar.
         * Additionally, when using TabBarAddTab() to manipulate tab bar order we occasionally insert new tabs that
         * don't have a width yet, and we cannot wait for the next BeginTabItem() call. We cannot compute this width
         * within TabBarAddTab() because font size depends on the active window.
         */
        tab_name :: tab_bar_get_tab_name(tab_bar, tab)
        has_close_button_or_unsaved_marker :: (tab.flags & ImGuiTabItemFlags_NoCloseButton) == 0
            || (tab.flags & ImGuiTabItemFlags_UnsavedDocument) != 0
        tab.content_width = if tab.requested_width >= 0 {
            tab.requested_width
        }
        else {
            tab_item_calc_size(g, tab_name, has_close_button_or_unsaved_marker).x
        }
        if (tab.flags & ImGuiTabItemFlags_Button) == 0 {
            tab.content_width = max(tab.content_width, g.style.tab_min_width_base)
        }

        section_n :: tab_item_get_section_idx(tab)
        section :: &sections[min(cast[usize](section_n), 2)] // Bounds: a section is 0 to 2
        section.width += tab.content_width + (if section_n == curr_section_n { tab_spacing } else { 0 })
        section.width_after_shrink_min_width += min(tab.content_width, shrink_min_width)
            + (if section_n == curr_section_n { tab_spacing } else { 0 })
        curr_section_n = section_n

        // Store data so we can build an array sorted by width if we need to shrink tabs down
        at :: cast[usize](shrink_buffer_indexes[cast[usize](section_n)])
        shrink_buffer_indexes[cast[usize](section_n)] += 1
        // Bounds: each section's indexes stay within its count of the buffer, which has a place for each tab
        if at < g.shrink_width_buffer.count {
            shrink_width_item :: &g.shrink_width_buffer[at]
            shrink_width_item.index = cast[i32](tab_n)
            shrink_width_item.width = tab.content_width
            shrink_width_item.initial_width = tab.content_width
        }
        tab.width = max(tab.content_width, 1)
    }

    // Compute total ideal width (used for e.g. auto-resizing a window)
    width_all_tabs_after_min_width_shrink : f32 = 0
    tab_bar.width_all_tabs_ideal = 0
    for section_n in 0..<3 {
        tab_bar.width_all_tabs_ideal += sections[section_n].width + sections[section_n].spacing
        width_all_tabs_after_min_width_shrink += sections[section_n].width_after_shrink_min_width
            + sections[section_n].spacing
    }

    /*
     * Horizontal scrolling buttons
     * - Important: note that TabBarScrollButtons() will alter BarRect.Max.x.
     * - Selection skips buttons and might cross through sections if there are Tabs in Leading/Trailing sections.
     */
    can_scroll :: (tab_bar.flags & ImGuiTabBarFlags_FittingPolicyScroll) != 0
        || (tab_bar.flags & ImGuiTabBarFlags_FittingPolicyMixed) != 0
    width_all_tabs_to_use_for_scroll :: if (tab_bar.flags & ImGuiTabBarFlags_FittingPolicyScroll) != 0 {
        tab_bar.width_all_tabs
    }
    else {
        width_all_tabs_after_min_width_shrink
    }
    tab_bar.scroll_button_enabled = width_all_tabs_to_use_for_scroll > rect_get_width(&tab_bar.bar_rect)
        && tab_bar.tabs.count > 1
        && (tab_bar.flags & ImGuiTabBarFlags_NoTabListScrollingButtons) == 0
        && can_scroll
    if tab_bar.scroll_button_enabled {
        match tab_bar_scrolling_buttons(g, tab_bar) {
            case Some(scroll_and_select_tab) => {
                if (scroll_and_select_tab.flags & ImGuiTabItemFlags_Button) == 0 {
                    tab_bar.selected_tab_id = scroll_and_select_tab.id
                }
                scroll_to_tab_id = scroll_and_select_tab.id
            }
            case None => {}
        }
    }
    if scroll_to_tab_id == 0 && scroll_to_selected_tab {
        scroll_to_tab_id = tab_bar.selected_tab_id
    }

    // Shrink widths if full tabs don't fit in their allocated space
    section_0_w :: sections[0].width + sections[0].spacing
    section_1_w :: sections[1].width + sections[1].spacing
    section_2_w :: sections[2].width + sections[2].spacing
    central_section_is_visible :: (section_0_w + section_2_w) < rect_get_width(&tab_bar.bar_rect)
    width_excess :: if central_section_is_visible {
        // Excess used to shrink central section
        max(section_1_w - (rect_get_width(&tab_bar.bar_rect) - section_0_w - section_2_w), 0)
    }
    else {
        // Excess used to shrink leading/trailing section
        (section_0_w + section_2_w) - rect_get_width(&tab_bar.bar_rect)
    }

    /*
     * With ImGuiTabBarFlags_FittingPolicyScroll policy, we will only shrink leading/trailing if the central section is
     * not visible anymore
     */
    can_shrink :: (tab_bar.flags & ImGuiTabBarFlags_FittingPolicyShrink) != 0
        || (tab_bar.flags & ImGuiTabBarFlags_FittingPolicyMixed) != 0
    if width_excess >= 1 && (can_shrink || !central_section_is_visible) {
        shrink_data_count :: cast[usize](if central_section_is_visible {
            sections[1].tab_count
        }
        else {
            sections[0].tab_count + sections[2].tab_count
        })
        shrink_data_offset :: cast[usize](if central_section_is_visible {
            sections[0].tab_count + sections[2].tab_count
        }
        else {
            0
        })
        // Bounds: the sections' counts sum to the buffer's count
        shrink_data_end :: min(shrink_data_offset + shrink_data_count, g.shrink_width_buffer.count)
        shrink_widths(
            g.shrink_width_buffer[min(shrink_data_offset, shrink_data_end)..<shrink_data_end],
            width_excess,
            shrink_min_width
        )

        // Apply shrunk values into tabs and sections
        for tab_n in shrink_data_offset..<shrink_data_end {
            // Bounds: shrink_widths kept the buffer's count, which the checks forget across it
            if tab_n >= g.shrink_width_buffer.count {
                break
            }
            item :: g.shrink_width_buffer[tab_n]
            // Bounds: the items' indexes are the tabs'
            tab_at :: cast[usize](item.index)
            if tab_at >= tab_bar.tabs.count {
                continue
            }
            tab :: &tab_bar.tabs[tab_at]
            shrinked_width := im_trunc(item.width)
            if shrinked_width < 0 {
                continue
            }

            shrinked_width = max(shrinked_width, 1)
            section_n :: tab_item_get_section_idx(tab)
            sections[min(cast[usize](section_n), 2)].width -= tab.width - shrinked_width // Bounds: a section is 0 to 2
            tab.width = shrinked_width
        }
    }

    // Layout all active tabs
    section_tab_index : usize = 0
    tab_offset : f32 = 0
    tab_bar.width_all_tabs = 0
    for section_n in 0..<3 {
        section :: &sections[section_n]
        if section_n == 2 {
            tab_offset = min(max(rect_get_width(&tab_bar.bar_rect) - section.width, 0), tab_offset)
        }

        for tab_n in 0..<cast[usize](section.tab_count) {
            // Bounds: the sections' counts sum to the tabs' count
            if section_tab_index + tab_n >= tab_bar.tabs.count {
                break
            }
            tab :: &tab_bar.tabs[section_tab_index + tab_n]
            tab.offset = tab_offset
            tab.name_offset = -1
            tab_offset += tab.width
                + (if tab_n + 1 < cast[usize](section.tab_count) { g.style.item_inner_spacing.x } else { 0 })
        }
        tab_bar.width_all_tabs += max(section.width + section.spacing, 0)
        tab_offset += section.spacing
        section_tab_index += cast[usize](section.tab_count)
    }

    // Clear name buffers
    text_buffer_resize(g, &tab_bar.tabs_names, 0)

    // If we have lost the selected tab, select the next most recently active one
    tab_bar_appearing :: tab_bar.prev_frame_visible + 1 < g.frame_count
    if found_selected_tab_id == false && !tab_bar_appearing {
        tab_bar.selected_tab_id = 0
    }
    if tab_bar.selected_tab_id == 0 && tab_bar.next_selected_tab_id == 0 {
        match most_recently_selected_tab {
            case Some(it) => {
                tab_bar.selected_tab_id = it.id
                scroll_to_tab_id = it.id
            }
            case None => {}
        }
    }

    // Lock in visible tab
    tab_bar.visible_tab_contents_id = tab_bar.selected_tab_id
    tab_bar.visible_tab_was_submitted = false
    tab_bar.last_tab_item_contents_appearing = false

    // CTRL+TAB can override visible tab temporarily
    match g.nav_windowing_target {
        case Some(target) => {
            match target.dock_node {
                case Some(node) => {
                    if is_tab_bar(node.tab_bar, tab_bar) {
                        tab_bar.visible_tab_contents_id = target.tab_id
                        scroll_to_tab_id = target.tab_id
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }

    // Apply request requests
    if scroll_to_tab_id != 0 {
        tab_bar_scroll_to_tab(g, tab_bar, scroll_to_tab_id, &sections)
    }
    else if tab_bar.scroll_button_enabled
        && is_mouse_hovering_rect(g, tab_bar.bar_rect.min, tab_bar.bar_rect.max, true)
        && is_window_content_hoverable(g, current_window_must(g)) {
        wheel :: if g.io.mouse_wheel_request_axis_swap { g.io.mouse_wheel } else { g.io.mouse_wheel_h }
        wheel_key :: if g.io.mouse_wheel_request_axis_swap { ImGuiKey.MouseWheelY } else { ImGuiKey.MouseWheelX }
        if test_key_owner(g, wheel_key, tab_bar.id) && wheel != 0 {
            scroll_step :: wheel * tab_bar_calc_scrollable_width(tab_bar, &sections) / 3
            tab_bar.scrolling_target_dist_to_visibility = 0
            tab_bar.scrolling_target = tab_bar_scroll_clamp(tab_bar, tab_bar.scrolling_target - scroll_step)
        }
        set_key_owner(g, wheel_key, tab_bar.id)
    }

    // Update scrolling
    tab_bar.scrolling_anim = tab_bar_scroll_clamp(tab_bar, tab_bar.scrolling_anim)
    tab_bar.scrolling_target = tab_bar_scroll_clamp(tab_bar, tab_bar.scrolling_target)
    if tab_bar.scrolling_anim != tab_bar.scrolling_target {
        /*
         * Scrolling speed adjust itself so we can always reach our target in 1/3 seconds.
         * Teleport if we are aiming far off the visible line
         */
        tab_bar.scrolling_speed = max(tab_bar.scrolling_speed, 70 * g.font_size)
        tab_bar.scrolling_speed = max(
            tab_bar.scrolling_speed,
            abs(tab_bar.scrolling_target - tab_bar.scrolling_anim) / 0.3
        )
        teleport :: tab_bar.prev_frame_visible + 1 < g.frame_count
            || tab_bar.scrolling_target_dist_to_visibility > 10 * g.font_size
        tab_bar.scrolling_anim = if teleport {
            tab_bar.scrolling_target
        }
        else {
            im_linear_sweep(tab_bar.scrolling_anim, tab_bar.scrolling_target, g.io.delta_time * tab_bar.scrolling_speed)
        }
    }
    else {
        tab_bar.scrolling_speed = 0
    }
    tab_bar.scrolling_rect_min_x = tab_bar.bar_rect.min.x + sections[0].width + sections[0].spacing
    tab_bar.scrolling_rect_max_x = tab_bar.bar_rect.max.x - sections[2].width - sections[1].spacing

    // Actual layout in host window (we don't do it in BeginTabBar() so as not to waste an extra frame)
    window :: current_window_must(g)
    window.dc.cursor_pos = tab_bar.bar_rect.min
    item_size(g, f32.[tab_bar.width_all_tabs, rect_get_height(&tab_bar.bar_rect)], tab_bar.frame_padding.y)
    window.dc.ideal_max_pos.x = max(window.dc.ideal_max_pos.x, tab_bar.bar_rect.min.x + tab_bar.width_all_tabs_ideal)
}

/** Whether an optional tab bar is a tab bar. The port's own, as is_window is for windows. */
is_tab_bar :: fn(maybe : ptr[mut ImGuiTabBar]?, tab_bar : ptr[mut ImGuiTabBar]) -> bool {
    return match maybe {
        case Some(it) => it == tab_bar
        case None => false
    }
}

/**
 * Dockable windows uses Name/ID in the global namespace. Non-dockable items use the ID stack.
 *
 * @param docked_window The tab's docked window, its tab_id the ID (the tab bar is a dock node's); null for a tab of
 *     the ID stack, label hashed into the current window's.
 */
tab_bar_calc_tab_id :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    label : string,
    docked_window : ptr[mut ImGuiWindow]?
) -> u32 {
    match docked_window {
        case Some(it) => {
            assert(
                (tab_bar.flags & ImGuiTabBarFlags_DockNode) != 0,
                "ImGui: a docked window's tab in a tab bar of no dock node"
            )
            id :: it.tab_id
            keep_alive_id(g, id)
            return id
        }
        case None => {
            window :: current_window_must(g)
            return window_get_id(g, window, label)
        }
    }
}

/** TabBarCalcMaxTabWidth: the widest a tab is, in pixels, 20 times the font's size. */
tab_bar_calc_max_tab_width :: fn(g : ptr[ImGuiContext]) -> f32 {
    return g.font_size * 20
}

/**
 * TabBarFindTabByID: a tab of a tab bar, by its ID.
 *
 * @return The tab, good until the tab bar's tabs next change; null for an ID of 0 or none of the tab bar's.
 */
tab_bar_find_tab_by_id :: fn(tab_bar : ptr[mut ImGuiTabBar], tab_id : ImGuiID) -> ptr[mut ImGuiTabItem]? {
    if tab_id != 0 {
        for n in 0..<tab_bar.tabs.count {
            if tab_bar.tabs[n].id == tab_id {
                return &tab_bar.tabs[n]
            }
        }
    }
    return null
}

/**
 * Order = visible order, not submission order! (which is tab->BeginOrder)
 *
 * @return The tab at that place, counted from 0; null past either end.
 */
tab_bar_find_tab_by_order :: fn(tab_bar : ptr[mut ImGuiTabBar], order : i32) -> ptr[mut ImGuiTabItem]? {
    if order < 0 || cast[usize](order) >= tab_bar.tabs.count {
        return null
    }
    return &tab_bar.tabs[cast[usize](order)]
}

/**
 * FIXME: See references to #2304 in TODO.txt
 *
 * @return The most recently selected tab whose docked window was active last frame; null for none.
 */
tab_bar_find_most_recently_selected_tab_for_active_window :: fn(
    tab_bar : ptr[mut ImGuiTabBar]
) -> ptr[mut ImGuiTabItem]? {
    most_recently_selected_tab : ptr[mut ImGuiTabItem]? = null
    for tab_n in 0..<tab_bar.tabs.count {
        tab :: &tab_bar.tabs[tab_n]
        more_recent :: match most_recently_selected_tab {
            case Some(it) => it.last_frame_selected < tab.last_frame_selected
            case None => true
        }
        if more_recent {
            match tab.window {
                case Some(window) => {
                    if window.was_active {
                        most_recently_selected_tab = tab
                    }
                }
                case None => {}
            }
        }
    }
    return most_recently_selected_tab
}

/** TabBarGetCurrentTab: the tab the last begin_tab_item submitted; null outside one. */
tab_bar_get_current_tab :: fn(tab_bar : ptr[mut ImGuiTabBar]) -> ptr[mut ImGuiTabItem]? {
    if tab_bar.last_tab_item_idx < 0 || cast[usize](tab_bar.last_tab_item_idx) >= tab_bar.tabs.count {
        return null
    }
    return &tab_bar.tabs[cast[usize](tab_bar.last_tab_item_idx)]
}

/**
 * TabBarGetTabName: a tab's label, as begin_tab_item last had it (the whole label, "##" and all), or its docked
 * window's name.
 *
 * @return The name, good until the tab bar is next laid out; "N/A" for a tab with neither.
 */
tab_bar_get_tab_name :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) -> string {
    match tab.window {
        case Some(window) => return string_of_bytes(window.name)
        case None => {}
    }
    if tab.name_offset == -1 {
        return "N/A"
    }
    names :: tab_bar.tabs_names.buf
    start :: cast[usize](tab.name_offset)
    assert(start < names.count, "ImGui: a tab's name past the tab bar's names")
    // Upstream hands out the name's zero-terminated start; here it's cut at the zero
    end := start
    loop {
        if end >= names.count || names[end] == 0 {
            break
        }
        end += 1
    }
    return string_of_bytes(names[min(start, end)..<end])
}

/** TabBarGetTabPos: where a tab goes, in screen pixels: its offset in the bar, scrolled if it's a central one. */
tab_bar_get_tab_pos :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) -> ImVec2 {
    if (tab.flags & ImGuiTabItemFlags_SectionMask_) == 0 {
        return tab_bar.bar_rect.min + f32.[im_trunc(tab.offset - tab_bar.scrolling_anim), 0]
    }
    else {
        return tab_bar.bar_rect.min + f32.[tab.offset, 0]
    }
}

/*
 * The purpose of this call is to register tabs in advance so we can control their order at the time they appear.
 * Otherwise calling this is unnecessary as tabs are appended as needed by the BeginTabItem() function.
 */
/**
 * TabBarAddTab: a docked window's tab added at the end of a tab bar, ahead of its submission.
 *
 * @param tab_bar A dock node's tab bar, not the current one, with no tab of the window's tab_id yet.
 * @param tab_flags_arg ImGuiTabItemFlags_.
 * @param window The docked window.
 */
tab_bar_add_tab :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    tab_flags_arg : ImGuiTabItemFlags,
    window #escaping : ptr[mut ImGuiWindow]
) {
    tab_flags := tab_flags_arg
    assert(tab_bar_find_tab_by_id(tab_bar, window.tab_id) == null, "ImGui: tab_bar_add_tab of a tab already there")
    /*
     * Can't work while the tab bar is active as our tab doesn't have an X offset yet, in theory we could/should test
     * something like (tab_bar->CurrFrameVisible < g.FrameCount) but we'd need to solve why this triggers the commented
     * early-out assert in BeginTabBarEx() (probably dock node going from implicit to explicit in same frame)
     */
    assert(!is_tab_bar(g.current_tab_bar, tab_bar), "ImGui: tab_bar_add_tab to the current tab bar")

    if !window.has_close_button {
        // Set _NoCloseButton immediately because it will be used for first-frame width calculation.
        tab_flags |= ImGuiTabItemFlags_NoCloseButton
    }

    new_tab := ImGuiTabItem.{}
    new_tab.id = window.tab_id
    new_tab.flags = tab_flags
    new_tab.last_frame_visible = tab_bar.curr_frame_visible // Required so BeginTabBar() doesn't ditch the tab
    if new_tab.last_frame_visible == -1 {
        new_tab.last_frame_visible = g.frame_count - 1
    }
    new_tab.window = window // Required so tab bar layout can compute the tab width before tab submission
    runtime.array_add(&tab_bar.tabs, new_tab)
}

/*
 * The *TabId fields are already set by the docking system _before_ the actual TabItem was created, so we clear them
 * regardless.
 */
/** TabBarRemoveTab: a tab taken out of a tab bar, and no longer selected or visible; nothing if it isn't there. */
tab_bar_remove_tab :: fn(tab_bar : ptr[mut ImGuiTabBar], tab_id : ImGuiID) {
    match tab_bar_find_tab_by_id(tab_bar, tab_id) {
        case Some(tab) => runtime.array_remove(&tab_bar.tabs, cast[usize](tab_bar_get_tab_order(tab_bar, tab)))
        case None => {}
    }
    if tab_bar.visible_tab_contents_id == tab_id {
        tab_bar.visible_tab_contents_id = 0
    }
    if tab_bar.selected_tab_id == tab_id {
        tab_bar.selected_tab_id = 0
    }
    if tab_bar.next_selected_tab_id == tab_id {
        tab_bar.next_selected_tab_id = 0
    }
}

/**
 * Called on manual closure attempt
 *
 * A tab closes at the next layout, unless it's an unsaved document or doesn't assume closure: then it's only selected.
 */
tab_bar_close_tab :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) {
    if (tab.flags & ImGuiTabItemFlags_Button) != 0 {
        return void // A button appended with TabItemButton().
    }

    if (tab.flags & (ImGuiTabItemFlags_UnsavedDocument | ImGuiTabItemFlags_NoAssumedClosure)) == 0 {
        /*
         * This will remove a frame of lag for selecting another tab on closure.
         * However we don't run it in the case where the 'Unsaved' flag is set, so user gets a chance to fully undo the
         * closure
         */
        tab.want_close = true
        if tab_bar.visible_tab_contents_id == tab.id {
            tab.last_frame_visible = -1
            tab_bar.selected_tab_id = 0
            tab_bar.next_selected_tab_id = 0
        }
    }
    else {
        /*
         * Actually select before expecting closure attempt (on an UnsavedDocument tab user is expect to e.g. show a
         * popup)
         */
        if tab_bar.visible_tab_contents_id != tab.id {
            tab_bar_queue_focus(tab_bar, tab)
        }
    }
}

/** TabBarScrollClamp: a scroll offset kept from 0 to as far as the tabs go past the bar, in pixels. */
tab_bar_scroll_clamp :: fn(tab_bar : ptr[mut ImGuiTabBar], scrolling_arg : f32) -> f32 {
    scrolling :: min(scrolling_arg, tab_bar.width_all_tabs - rect_get_width(&tab_bar.bar_rect))
    return max(scrolling, 0)
}

/**
 * Note: we may scroll to tab that are not selected! e.g. using keyboard arrow keys
 *
 * @param sections The sections as tab_bar_layout laid them out.
 */
tab_bar_scroll_to_tab :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    tab_id : ImGuiID,
    sections : ptr[ImGuiTabBarSection[3]]
) {
    found :: tab_bar_find_tab_by_id(tab_bar, tab_id) or_else compute[ptr[mut ImGuiTabItem]] {
            return void
        }
    tab := found

    /*
     * Clamp attempt to scroll to leading/trailing sections items.
     * This could be done at the TabBarScrollingButtons() call site as well, but here works.
     */
    clamp_to :: if (tab.flags & ImGuiTabItemFlags_Leading) != 0 {
        cast[usize](sections[0].tab_count)
    }
    else if (tab.flags & ImGuiTabItemFlags_Trailing) != 0 {
        cast[usize](sections[0].tab_count + sections[1].tab_count)
    }
    else {
        tab_bar.tabs.count
    }
    if (tab.flags & ImGuiTabItemFlags_SectionMask_) != 0 {
        // Upstream indexes past the tabs (and asserts) when there's no tab there; there's nothing to scroll to then
        if clamp_to >= tab_bar.tabs.count {
            return void
        }
        tab = &tab_bar.tabs[clamp_to]
    }
    if (tab.flags & ImGuiTabItemFlags_SectionMask_) != 0 {
        return void
    }

    /*
     * When scrolling to make Tab N+1 visible always make a bit of N visible to suggest more scrolling area (since we
     * don't have a scrollbar)
     * Disable the margin if the scrolling section is too small for the target tab: prefer displaying a maximum of the
     * label.
     */
    margin :: clamp(
        tab_bar.scrolling_rect_max_x - tab_bar.scrolling_rect_min_x - tab.width,
        g.style.item_inner_spacing.x,
        g.font_size * 1
    )
    order :: tab_bar_get_tab_order(tab_bar, tab)

    // Scrolling happens only in the central section (leading/trailing sections are not scrolling)
    scrollable_width :: tab_bar_calc_scrollable_width(tab_bar, sections)

    // We make all tabs positions all relative Sections[0].Width to make code simpler
    tab_x1 :: tab.offset - sections[0].width + (if order > sections[0].tab_count - 1 { -margin } else { 0 })
    tab_x2 :: tab.offset
        - sections[0].width
        + tab.width
        + (if order + 1 < cast[i32](tab_bar.tabs.count) - sections[2].tab_count { margin } else { 1 })
    tab_bar.scrolling_target_dist_to_visibility = 0
    if tab_bar.scrolling_target > tab_x1 || (tab_x2 - tab_x1 >= scrollable_width) {
        // Scroll to the left
        tab_bar.scrolling_target_dist_to_visibility = max(tab_bar.scrolling_anim - tab_x2, 0)
        tab_bar.scrolling_target = tab_x1
    }
    else if tab_bar.scrolling_target < tab_x2 - scrollable_width {
        // Scroll to the right
        tab_bar.scrolling_target_dist_to_visibility = max((tab_x1 - scrollable_width) - tab_bar.scrolling_anim, 0)
        tab_bar.scrolling_target = tab_x2 - scrollable_width
    }
}

/** TabBarQueueFocus: a tab selected at the tab bar's next layout. */
tab_bar_queue_focus :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) {
    tab_bar.next_selected_tab_id = tab.id
}

/**
 * TabBarQueueFocus by name: the tab of a label selected at the tab bar's next layout.
 *
 * @param tab_bar A tab bar of begin_tab_bar's (not a dock node's), its ID on the ID stack as between begin_tab_bar
 *     and end_tab_bar.
 * @param tab_name The tab's label, as begin_tab_item is given it.
 */
tab_bar_queue_focus_str :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar], tab_name : string) {
    // Only supported for manual/explicit tab bars
    assert((tab_bar.flags & ImGuiTabBarFlags_DockNode) == 0, "ImGui: tab_bar_queue_focus_str on a dock node's tab bar")
    tab_id :: tab_bar_calc_tab_id(g, tab_bar, tab_name, null)
    tab_bar.next_selected_tab_id = tab_id
}

/**
 * TabBarQueueReorder: a tab moved at the tab bar's next layout.
 *
 * @param offset How many places, right when positive: not 0. No other move may be queued.
 */
tab_bar_queue_reorder :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem], offset : i32) {
    assert(offset != 0, "ImGui: tab_bar_queue_reorder by 0")
    assert(tab_bar.reorder_request_tab_id == 0, "ImGui: tab_bar_queue_reorder with a move already queued")
    tab_bar.reorder_request_tab_id = tab.id
    tab_bar.reorder_request_offset = cast[i16](offset)
}

/**
 * TabBarQueueReorderFromMousePos: a dragged tab moved, at the next layout, past the tabs of its section the mouse has
 * crossed; nothing unless the tab bar is reorderable.
 *
 * @param src_tab The dragged tab, one of the tab bar's. No other move may be queued.
 * @param mouse_pos The mouse, in screen pixels.
 */
tab_bar_queue_reorder_from_mouse_pos :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    src_tab : ptr[mut ImGuiTabItem],
    mouse_pos : ImVec2
) {
    assert(tab_bar.reorder_request_tab_id == 0, "ImGui: a tab reordered with a move already queued")
    if (tab_bar.flags & ImGuiTabBarFlags_Reorderable) == 0 {
        return void
    }

    tab_spacing :: g.style.item_inner_spacing.x
    is_central_section :: (src_tab.flags & ImGuiTabItemFlags_SectionMask_) == 0
    bar_offset :: tab_bar.bar_rect.min.x - (if is_central_section { tab_bar.scrolling_target } else { 0 })

    // Count number of contiguous tabs we are crossing over
    dir : i32 = if (bar_offset + src_tab.offset) > mouse_pos.x { -1 } else { 1 }
    src_idx :: tab_bar_get_tab_order(tab_bar, src_tab)
    dst_idx := src_idx
    i := src_idx
    loop {
        if i < 0 || cast[usize](i) >= tab_bar.tabs.count {
            break
        }
        // Reordered tabs must share the same section
        dst_tab :: &tab_bar.tabs[cast[usize](i)]
        if (dst_tab.flags & ImGuiTabItemFlags_NoReorder) != 0 {
            break
        }
        if (dst_tab.flags & ImGuiTabItemFlags_SectionMask_) != (src_tab.flags & ImGuiTabItemFlags_SectionMask_) {
            break
        }
        dst_idx = i

        /*
         * Include spacing after tab, so when mouse cursor is between tabs we would not continue checking further tabs
         * that are not hovered.
         */
        x1 :: bar_offset + dst_tab.offset - tab_spacing
        x2 :: bar_offset + dst_tab.offset + dst_tab.width + tab_spacing
        /*
         * GetForegroundDrawList()->AddRect(ImVec2(x1, tab_bar->BarRect.Min.y), ImVec2(x2, tab_bar->BarRect.Max.y),
         * IM_COL32(255, 0, 0, 255));
         */
        if (dir < 0 && mouse_pos.x > x1) || (dir > 0 && mouse_pos.x < x2) {
            break
        }
        i += dir
    }

    if dst_idx != src_idx {
        tab_bar_queue_reorder(tab_bar, src_tab, dst_idx - src_idx)
    }
}

/**
 * TabBarProcessReorder: the queued move done, if the tab and its place are in one section and neither is
 * ImGuiTabItemFlags_NoReorder.
 *
 * @return Whether the tab moved.
 */
tab_bar_process_reorder :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) -> bool {
    tab1 :: tab_bar_find_tab_by_id(tab_bar, tab_bar.reorder_request_tab_id) or_else compute[ptr[mut ImGuiTabItem]] {
            return false
        }
    if (tab1.flags & ImGuiTabItemFlags_NoReorder) != 0 {
        return false
    }

    // IM_ASSERT(tab_bar->Flags & ImGuiTabBarFlags_Reorderable); // <- this may happen when using debug tools
    tab1_order :: tab_bar_get_tab_order(tab_bar, tab1)
    tab2_order :: tab1_order + cast[i32](tab_bar.reorder_request_offset)
    if tab2_order < 0 || cast[usize](tab2_order) >= tab_bar.tabs.count {
        return false
    }

    /*
     * Reordered tabs must share the same section
     * (Note: TabBarQueueReorderFromMousePos() also has a similar test but since we allow direct calls to
     * TabBarQueueReorder() we do it here too)
     */
    tab2 :: &tab_bar.tabs[cast[usize](tab2_order)]
    if (tab2.flags & ImGuiTabItemFlags_NoReorder) != 0 {
        return false
    }
    if (tab1.flags & ImGuiTabItemFlags_SectionMask_) != (tab2.flags & ImGuiTabItemFlags_SectionMask_) {
        return false
    }

    // Upstream memmoves the tabs between; here they're moved one at a time, toward tab1's place
    item_tmp :: tab1^
    from :: cast[usize](tab1_order)
    to :: cast[usize](tab2_order)
    // Bounds: tab1 is one of the tabs, as tab_bar_get_tab_order asserts
    if from >= tab_bar.tabs.count {
        return false
    }
    if to > from {
        for n in from..<to {
            tab_bar.tabs[n] = tab_bar.tabs[n + 1]
        }
    }
    else {
        for n in to + 1..<from + 1 #reverse {
            tab_bar.tabs[n] = tab_bar.tabs[n - 1]
        }
    }
    tab_bar.tabs[to] = item_tmp

    if (tab_bar.flags & ImGuiTabBarFlags_SaveSettings) != 0 {
        // Until Settings is ported
        if IMGUI_SETTINGS_PORTED {
            mark_ini_settings_dirty_none(g)
        }
    }
    return true
}

/**
 * TabBarScrollingButtons: the arrow buttons at the bar's right end, which take their room off its rect.
 *
 * @return The tab to select and scroll to, when a button was pressed; null otherwise.
 */
tab_bar_scrolling_buttons :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) -> ptr[mut ImGuiTabItem]? {
    window :: current_window_must(g)

    arrow_button_size :: f32.[g.font_size - 2, g.font_size + g.style.frame_padding.y * 2]
    scrolling_buttons_width :: arrow_button_size.x * 2

    backup_cursor_pos :: window.dc.cursor_pos
    /*
     * window->DrawList->AddRect(ImVec2(tab_bar->BarRect.Max.x - scrolling_buttons_width, tab_bar->BarRect.Min.y),
     * ImVec2(tab_bar->BarRect.Max.x, tab_bar->BarRect.Max.y), IM_COL32(255,0,0,255));
     */

    select_dir : i32 = 0
    arrow_col := g.style.colors[cast[usize](ImGuiCol.Text)]
    arrow_col.w *= 0.5

    push_style_color(g, .Text, arrow_col)
    push_style_color(g, .Button, f32.[0, 0, 0, 0])
    push_item_flag(g, ImGuiItemFlags_ButtonRepeat | ImGuiItemFlags_NoNav, true)
    backup_repeat_delay :: g.io.key_repeat_delay
    backup_repeat_rate :: g.io.key_repeat_rate
    g.io.key_repeat_delay = 0.250
    g.io.key_repeat_rate = 0.200
    x :: max(tab_bar.bar_rect.min.x, tab_bar.bar_rect.max.x - scrolling_buttons_width)
    window.dc.cursor_pos = f32.[x, tab_bar.bar_rect.min.y]
    if arrow_button_ex(g, "##<", .Left, arrow_button_size, ImGuiButtonFlags_PressedOnClick) {
        select_dir = -1
    }
    window.dc.cursor_pos = f32.[x + arrow_button_size.x, tab_bar.bar_rect.min.y]
    if arrow_button_ex(g, "##>", .Right, arrow_button_size, ImGuiButtonFlags_PressedOnClick) {
        select_dir = 1
    }
    pop_item_flag(g)
    pop_style_color(g, 2)
    g.io.key_repeat_rate = backup_repeat_rate
    g.io.key_repeat_delay = backup_repeat_delay

    tab_to_scroll_to : ptr[mut ImGuiTabItem]? = null
    if select_dir != 0 {
        match tab_bar_find_tab_by_id(tab_bar, tab_bar.selected_tab_id) {
            case Some(tab_item) => {
                selected_order := tab_bar_get_tab_order(tab_bar, tab_item)
                target_order := selected_order + select_dir
                count :: cast[i32](tab_bar.tabs.count)

                // Skip tab item buttons until another tab item is found or end is reached
                loop {
                    // If we are at the end of the list, still scroll to make our tab visible
                    at :: if target_order >= 0 && target_order < count { target_order } else { selected_order }
                    // Bounds: target_order is in range, or this is the first pass, where selected_order is the tab's
                    if at < 0 || at >= count {
                        break
                    }
                    candidate :: &tab_bar.tabs[cast[usize](at)]
                    tab_to_scroll_to = candidate

                    /*
                     * Cross through buttons
                     * (even if first/last item is a button, return it so we can update the scroll)
                     */
                    if (candidate.flags & ImGuiTabItemFlags_Button) != 0 {
                        target_order += select_dir
                        selected_order += select_dir
                        if !(target_order < 0 || target_order >= count) {
                            tab_to_scroll_to = null
                            continue
                        }
                    }
                    break
                }
            }
            case None => {}
        }
    }
    window.dc.cursor_pos = backup_cursor_pos
    tab_bar.bar_rect.max.x -= scrolling_buttons_width + 1

    return tab_to_scroll_to
}

/**
 * TabBarTabListPopupButton: the combo at the bar's left end listing its tabs, which takes its room off the bar's rect.
 *
 * @return The tab chosen from the list this frame; null otherwise.
 */
tab_bar_tab_list_popup_button :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar]
) -> ptr[mut ImGuiTabItem]? {
    window :: current_window_must(g)

    // We use g.Style.FramePadding.y to match the square ArrowButton size
    tab_list_popup_button_width :: g.font_size + g.style.frame_padding.y
    backup_cursor_pos :: window.dc.cursor_pos
    window.dc.cursor_pos = f32.[tab_bar.bar_rect.min.x - g.style.frame_padding.y, tab_bar.bar_rect.min.y]
    tab_bar.bar_rect.min.x += tab_list_popup_button_width

    arrow_col := g.style.colors[cast[usize](ImGuiCol.Text)]
    arrow_col.w *= 0.5
    push_style_color(g, .Text, arrow_col)
    push_style_color(g, .Button, f32.[0, 0, 0, 0])
    open :: begin_combo(g, "##v", null, ImGuiComboFlags_NoPreview | ImGuiComboFlags_HeightLargest)
    pop_style_color(g, 2)

    tab_to_select : ptr[mut ImGuiTabItem]? = null
    if open {
        for tab_n in 0..<tab_bar.tabs.count {
            // Bounds: the calls below forget the count, which they don't change
            tab :: tab_bar_find_tab_by_order(tab_bar, cast[i32](tab_n)) or_else compute[ptr[mut ImGuiTabItem]] {
                    break
                }
            if (tab.flags & ImGuiTabItemFlags_Button) != 0 {
                continue
            }

            tab_name :: tab_bar_get_tab_name(tab_bar, tab)
            if selectable(g, tab_name, tab_bar.selected_tab_id == tab.id) {
                tab_to_select = tab
            }
        }
        end_combo(g)
    }

    window.dc.cursor_pos = backup_cursor_pos
    return tab_to_select
}
