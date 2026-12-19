package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsTabs().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_TABS_PORTED :: true

// [SECTION] DemoWindowWidgetsTabs()

/** DemoWindowWidgetsTabs's statics. */
DemoWindowWidgetsTabsState :: struct {
    /** Upstream: `tab_bar_flags`, in "Advanced & Close Button". */
    tab_bar_flags : imgui.ImGuiTabBarFlags = imgui.ImGuiTabBarFlags_Reorderable,
    /** Persistent user state */
    opened : bool[4] = bool.[true, true, true, true],
    /** The tabs' IDs, from the heap; freed with the state. */
    active_tabs                : i32[..],
    next_tab_id                : i32  = 0,
    show_leading_button        : bool = true,
    show_trailing_button       : bool = true,
    show_leading_trailing_tabs : bool = false,
    /** Upstream: `tab_bar_flags`, in "TabItemButton & Leading/Trailing flags". */
    leading_trailing_tab_bar_flags : imgui.ImGuiTabBarFlags = imgui.ImGuiTabBarFlags_AutoSelectNewTabs
        | imgui.ImGuiTabBarFlags_Reorderable
        | imgui.ImGuiTabBarFlags_FittingPolicyMixed,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_tabs_state :: fn(state : ptr[mut DemoWindowWidgetsTabsState]) {
    array_free(&state.active_tabs)
}

/*
 * The port's own: BeginTabItem(label, NULL, flags), a tab with no close button, as upstream calls it.
 * Upstream passes NULL for p_open; BeginTabItem's stub takes a p_open that can't be null, so until it's
 * `ptr[mut bool]?` this passes one that stays true, which shows a close button. Call begin_tab_item with null then.
 */
tabs_begin_tab_item_no_p_open :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    flags : imgui.ImGuiTabItemFlags
) -> bool {
    open := true
    return imgui.begin_tab_item(g, label, &open, flags)
}

edit_tab_bar_fitting_policy_flags :: fn(g : ptr[mut imgui.ImGuiContext], p_flags : ptr[mut imgui.ImGuiTabBarFlags]) {
    if (p_flags^ & imgui.ImGuiTabBarFlags_FittingPolicyMask_) == 0 {
        p_flags^ |= imgui.ImGuiTabBarFlags_FittingPolicyDefault_
    }
    if imgui.checkbox_flags(
        g,
        "ImGuiTabBarFlags_FittingPolicyMixed",
        p_flags,
        imgui.ImGuiTabBarFlags_FittingPolicyMixed
    ) {
        p_flags^ &= ~(imgui.ImGuiTabBarFlags_FittingPolicyMask_ ~ imgui.ImGuiTabBarFlags_FittingPolicyMixed)
    }
    if imgui.checkbox_flags(
        g,
        "ImGuiTabBarFlags_FittingPolicyShrink",
        p_flags,
        imgui.ImGuiTabBarFlags_FittingPolicyShrink
    ) {
        p_flags^ &= ~(imgui.ImGuiTabBarFlags_FittingPolicyMask_ ~ imgui.ImGuiTabBarFlags_FittingPolicyShrink)
    }
    if imgui.checkbox_flags(
        g,
        "ImGuiTabBarFlags_FittingPolicyScroll",
        p_flags,
        imgui.ImGuiTabBarFlags_FittingPolicyScroll
    ) {
        p_flags^ &= ~(imgui.ImGuiTabBarFlags_FittingPolicyMask_ ~ imgui.ImGuiTabBarFlags_FittingPolicyScroll)
    }
}

demo_window_widgets_tabs :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowWidgetsTabsState]) {
    if imgui.tree_node(g, "Tabs") {
        imgui_demo_marker(g, 3762, "Widgets/Tabs")
        if imgui.tree_node(g, "Basic") {
            imgui_demo_marker(g, 3765, "Widgets/Tabs/Basic")
            tab_bar_flags : imgui.ImGuiTabBarFlags = imgui.ImGuiTabBarFlags_None
            // Until Widgets: tab bars are ported
            if imgui.WIDGETS_TAB_BAR_PORTED && imgui.WIDGETS_TAB_ITEM_PORTED {
                if imgui.begin_tab_bar(g, "MyTabBar", tab_bar_flags) {
                    if tabs_begin_tab_item_no_p_open(g, "Avocado", imgui.ImGuiTabItemFlags_None) {
                        imgui.text(g, "This is the Avocado tab!\nblah blah blah blah blah")
                        imgui.end_tab_item(g)
                    }
                    if tabs_begin_tab_item_no_p_open(g, "Broccoli", imgui.ImGuiTabItemFlags_None) {
                        imgui.text(g, "This is the Broccoli tab!\nblah blah blah blah blah")
                        imgui.end_tab_item(g)
                    }
                    if tabs_begin_tab_item_no_p_open(g, "Cucumber", imgui.ImGuiTabItemFlags_None) {
                        imgui.text(g, "This is the Cucumber tab!\nblah blah blah blah blah")
                        imgui.end_tab_item(g)
                    }
                    imgui.end_tab_bar(g)
                }
            }
            else {
                imgui.text_disabled(g, "(BeginTabBar isn't ported yet)")
            }
            imgui.separator(g)
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Advanced & Close Button") {
            imgui_demo_marker(g, 3792, "Widgets/Tabs/Advanced & Close Button")
            // Expose a couple of the available flags. In most cases you may just call BeginTabBar() with no flags (0).
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTabBarFlags_Reorderable",
                &state.tab_bar_flags,
                imgui.ImGuiTabBarFlags_Reorderable
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTabBarFlags_AutoSelectNewTabs",
                &state.tab_bar_flags,
                imgui.ImGuiTabBarFlags_AutoSelectNewTabs
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTabBarFlags_TabListPopupButton",
                &state.tab_bar_flags,
                imgui.ImGuiTabBarFlags_TabListPopupButton
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTabBarFlags_NoCloseWithMiddleMouseButton",
                &state.tab_bar_flags,
                imgui.ImGuiTabBarFlags_NoCloseWithMiddleMouseButton
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTabBarFlags_DrawSelectedOverline",
                &state.tab_bar_flags,
                imgui.ImGuiTabBarFlags_DrawSelectedOverline
            )
            edit_tab_bar_fitting_policy_flags(g, &state.tab_bar_flags)

            // Tab Bar
            imgui.align_text_to_frame_padding(g)
            imgui.text(g, "Opened:")
            names :: string.["Artichoke", "Beetroot", "Celery", "Daikon"]
            opened :: &state.opened
            for n in 0..<opened.count {
                imgui.same_line(g)
                _ = imgui.checkbox(g, names[n], &opened[n])
            }

            /*
             * Passing a bool* to BeginTabItem() is similar to passing one to Begin():
             * the underlying bool will be set to false when the tab is closed.
             */
            // Until Widgets: tab bars are ported
            if imgui.WIDGETS_TAB_BAR_PORTED && imgui.WIDGETS_TAB_ITEM_PORTED {
                if imgui.begin_tab_bar(g, "MyTabBar", state.tab_bar_flags) {
                    for n in 0..<opened.count {
                        if opened[n] && imgui.begin_tab_item(g, names[n], &opened[n], imgui.ImGuiTabItemFlags_None) {
                            imgui.text(g, "This is the % tab!", names[n])
                            if (n & 1) != 0 {
                                imgui.text(g, "I am an odd tab.")
                            }
                            imgui.end_tab_item(g)
                        }
                    }
                    imgui.end_tab_bar(g)
                }
            }
            else {
                imgui.text_disabled(g, "(BeginTabBar isn't ported yet)")
            }
            imgui.separator(g)
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "TabItemButton & Leading/Trailing flags") {
            imgui_demo_marker(g, 3833, "Widgets/Tabs/TabItemButton & Leading-Trailing flags")
            // Initialize with some default tabs
            if state.next_tab_id == 0 {
                for i in 0..<3 {
                    array_add(&state.active_tabs, state.next_tab_id)
                    state.next_tab_id += 1
                }
            }

            /*
             * TabItemButton() and Leading/Trailing flags are distinct features which we will demo together.
             * (It is possible to submit regular tabs with Leading/Trailing flags, or TabItemButton tabs without
             * Leading/Trailing flags... but they tend to make more sense together)
             */
            _ = imgui.checkbox(g, "Show Leading TabItemButton()", &state.show_leading_button)
            _ = imgui.checkbox(g, "Show Trailing TabItemButton()", &state.show_trailing_button)
            _ = imgui.checkbox(g, "Show Leading+Trailing TabItem()", &state.show_leading_trailing_tabs)

            // Expose some other flags which are useful to showcase how they interact with Leading/Trailing tabs
            edit_tab_bar_fitting_policy_flags(g, &state.leading_trailing_tab_bar_flags)

            // Until Widgets: tab bars are ported
            if imgui.WIDGETS_TAB_BAR_PORTED && imgui.WIDGETS_TAB_ITEM_PORTED {
                if imgui.begin_tab_bar(g, "MyTabBar", state.leading_trailing_tab_bar_flags) {
                    // Demo a Leading TabItemButton(): click the "?" button to open a menu
                    if state.show_leading_button {
                        if imgui.tab_item_button(
                            g,
                            "?",
                            imgui.ImGuiTabItemFlags_Leading | imgui.ImGuiTabItemFlags_NoTooltip
                        ) {
                            _ = imgui.open_popup(g, "MyHelpMenu")
                        }
                    }
                    if imgui.begin_popup(g, "MyHelpMenu") {
                        _ = imgui.selectable(g, "Hello!")
                        imgui.end_popup(g)
                    }

                    // Demo Leading/Trailing Tabs
                    if state.show_leading_trailing_tabs {
                        if tabs_begin_tab_item_no_p_open(g, "Leading", imgui.ImGuiTabItemFlags_Leading) {
                            imgui.end_tab_item(g)
                        }
                        if tabs_begin_tab_item_no_p_open(g, "Trailing", imgui.ImGuiTabItemFlags_Trailing) {
                            imgui.end_tab_item(g)
                        }
                    }

                    /*
                     * Demo Trailing Tabs: click the "+" button to add a new tab.
                     * (In your app you may want to use a font icon instead of the "+")
                     * We submit it before the regular tabs, but thanks to the ImGuiTabItemFlags_Trailing flag it will
                     * always appear at the end.
                     */
                    if state.show_trailing_button {
                        if imgui.tab_item_button(
                            g,
                            "+",
                            imgui.ImGuiTabItemFlags_Trailing | imgui.ImGuiTabItemFlags_NoTooltip
                        ) {
                            // Add new tab
                            array_add(&state.active_tabs, state.next_tab_id)
                            state.next_tab_id += 1
                        }
                    }

                    // Submit our regular tabs
                    n : usize = 0
                    loop {
                        open := true
                        name_buf : u8[16]
                        name :: format_to_buffer(name_buf[..], "%{04}", state.active_tabs[n])
                        if imgui.begin_tab_item(g, name, &open, imgui.ImGuiTabItemFlags_None) {
                            imgui.text(g, "This is the % tab!", name)
                            imgui.end_tab_item(g)
                        }

                        if !open {
                            array_remove(&state.active_tabs, n)
                        }
                        else {
                            n += 1
                        }
                    }
                    while n < state.active_tabs.count

                    imgui.end_tab_bar(g)
                }
            }
            else {
                imgui.text_disabled(g, "(BeginTabBar isn't ported yet)")
            }
            imgui.separator(g)
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }
}
