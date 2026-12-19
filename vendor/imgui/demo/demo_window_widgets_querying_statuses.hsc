package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsQueryingStatuses().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_QUERYING_STATUSES_PORTED :: true

// [SECTION] DemoWindowWidgetsQueryingStatuses()

/** DemoWindowWidgetsQueryingStatuses's statics. */
DemoWindowWidgetsQueryingStatusesState :: struct {
    item_type               : i32                  = 4,
    item_disabled           : bool,
    item_mixedvalue         : bool,
    liveedit_flags_override : bool,
    liveedit_flags          : imgui.ImGuiItemFlags = 0,
    b                       : bool,
    col4f                   : f32[4]               = f32.[1.0, 0.5, 0.0, 1.0],
    str                     : u8[16],
    /** Upstream: `current`, the static of item type 14's block (Combo). */
    combo_current : i32 = 1,
    /** Upstream: `current`, the static of item type 15's block (ListBox). */
    list_box_current : i32 = 1,
    embed_all_inside_a_child_window : bool,
    test_window : bool,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_querying_statuses_state :: fn(state : ptr[mut DemoWindowWidgetsQueryingStatusesState]) {}

/** The port's own: a bool as upstream's %d shows it, 0 or 1. */
querying_statuses_int :: fn(b : bool) -> i32 {
    return if b { 1 } else { 0 }
}

demo_window_widgets_querying_statuses :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsQueryingStatusesState]
) {
    if imgui.tree_node(g, "Querying Item Status (Edited/Active/Hovered etc.)") {
        imgui_demo_marker(g, 2367, "Widgets/Querying Item Status (Edited,Active,Hovered etc.)")
        // Select an item type
        item_names := string.[
            "Text",
            "Button",
            "Button (w/ repeat)",
            "Checkbox",
            "SliderFloat",
            "InputText",
            "InputTextMultiline",
            "InputFloat",
            "InputFloat3",
            "ColorEdit4",
            "Selectable",
            "MenuItem",
            "TreeNode",
            "TreeNode (w/ double-click)",
            "Combo",
            "ListBox"
        ]
        _ = imgui.combo_str_array(g, "Item Type", &state.item_type, item_names[..], cast[i32](item_names.count))
        imgui.same_line(g)
        help_marker(
            g,
            "Testing how various types of items are interacting with the IsItemXXX functions. Note that the bool return value of most ImGui function is generally equivalent to calling ImGui::IsItemHovered()."
        )
        _ = imgui.checkbox(g, "Item Disabled", &state.item_disabled)
        _ = imgui.checkbox(g, "Item MixedValue", &state.item_mixedvalue)
        _ = imgui.checkbox(g, "Override LiveEdit:", &state.liveedit_flags_override)
        imgui.same_line(g)
        if !state.liveedit_flags_override {
            state.liveedit_flags = imgui.get_item_flags(g)
        }
        imgui.begin_disabled(g, state.liveedit_flags_override == false)
        _ = imgui.checkbox_flags(g, "_LiveEditOnInput", &state.liveedit_flags, imgui.ImGuiItemFlags_LiveEditOnInput)
        imgui.same_line(g)
        _ = imgui.checkbox_flags(
            g,
            "_LiveEditOnInputText",
            &state.liveedit_flags,
            imgui.ImGuiItemFlags_LiveEditOnInputText
        )
        imgui.same_line(g)
        _ = imgui.checkbox_flags(
            g,
            "_LiveEditOnInputScalar",
            &state.liveedit_flags,
            imgui.ImGuiItemFlags_LiveEditOnInputScalar
        )
        imgui.end_disabled(g)
        if state.liveedit_flags_override {
            imgui.push_item_flag(
                g,
                imgui.ImGuiItemFlags_LiveEditOnInputText,
                (state.liveedit_flags & imgui.ImGuiItemFlags_LiveEditOnInputText) != 0
            )
            imgui.push_item_flag(
                g,
                imgui.ImGuiItemFlags_LiveEditOnInputScalar,
                (state.liveedit_flags & imgui.ImGuiItemFlags_LiveEditOnInputScalar) != 0
            )
        }

        // Submit selected items so we can query their status in the code following it.
        ret := false
        item_type :: state.item_type
        if state.item_disabled {
            imgui.begin_disabled(g, true)
        }
        if state.item_mixedvalue {
            imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, true)
        }
        // Testing text items with no identifier/interaction
        if item_type == 0 {
            imgui.text(g, "ITEM: Text")
        }
        // Testing button
        if item_type == 1 {
            ret = imgui.button(g, "ITEM: Button")
        }
        // Testing button (with repeater)
        if item_type == 2 {
            imgui.push_item_flag(g, imgui.ImGuiItemFlags_ButtonRepeat, true)
            ret = imgui.button(g, "ITEM: Button")
            imgui.pop_item_flag(g)
        }
        // Testing checkbox
        if item_type == 3 {
            ret = imgui.checkbox(g, "ITEM: Checkbox", &state.b)
        }
        // Testing basic item
        if item_type == 4 {
            ret = imgui.slider_float(g, "ITEM: SliderFloat", &state.col4f[0], 0.0, 1.0)
        }
        // Until Widgets: InputText is ported
        if imgui.WIDGETS_INPUT_TEXT_PORTED {
            // Testing input text (which handles tabbing)
            if item_type == 5 {
                ret = imgui.input_text(g, "ITEM: InputText", state.str[..])
            }
            // Testing input text (which uses a child window)
            if item_type == 6 {
                ret = imgui.input_text_multiline(g, "ITEM: InputTextMultiline", state.str[..], f32.[0, 0])
            }
        }
        else if item_type == 5 || item_type == 6 {
            imgui.text_disabled(g, "(InputText isn't ported yet)")
        }
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            // Testing +/- buttons on scalar input
            if item_type == 7 {
                ret = imgui.input_float(g, "ITEM: InputFloat", &state.col4f[0], 1.0, 0.0, "%{.3}", 0)
            }
            // Testing multi-component items (IsItemXXX flags are reported merged)
            if item_type == 8 {
                ret = imgui.input_float3(g, "ITEM: InputFloat3", cast[ptr[mut f32[3]]](&state.col4f), "%{.3}", 0)
            }
        }
        else if item_type == 7 || item_type == 8 {
            imgui.text_disabled(g, "(InputFloat isn't ported yet)")
        }
        // Testing multi-component items (IsItemXXX flags are reported merged)
        if item_type == 9 {
            ret = imgui.color_edit4(g, "ITEM: ColorEdit4", &state.col4f)
        }
        // Testing selectable item
        if item_type == 10 {
            ret = imgui.selectable(g, "ITEM: Selectable")
        }
        // Testing menu item (they use ImGuiButtonFlags_PressedOnRelease button policy)
        if item_type == 11 {
            // Until Widgets: Menus is ported
            if imgui.WIDGETS_MENU_PORTED {
                ret = imgui.menu_item(g, "ITEM: MenuItem", "", false, true)
            }
            else {
                imgui.text_disabled(g, "(MenuItem isn't ported yet)")
            }
        }
        // Testing tree node
        if item_type == 12 {
            ret = imgui.tree_node(g, "ITEM: TreeNode")
            if ret {
                imgui.tree_pop(g)
            }
        }
        // Testing tree node with ImGuiButtonFlags_PressedOnDoubleClick button policy.
        if item_type == 13 {
            ret = imgui.tree_node_ex(
                g,
                "ITEM: TreeNode w/ ImGuiTreeNodeFlags_OpenOnDoubleClick",
                imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick | imgui.ImGuiTreeNodeFlags_NoTreePushOnOpen
            )
        }
        if item_type == 14 {
            items := string.["Apple", "Banana", "Cherry", "Kiwi"]
            ret = imgui.combo_str_array(g, "ITEM: Combo", &state.combo_current, items[..])
        }
        if item_type == 15 {
            items := string.["Apple", "Banana", "Cherry", "Kiwi"]
            ret = imgui.list_box(g, "ITEM: ListBox", &state.list_box_current, items[..], cast[i32](items.count))
        }

        hovered_delay_none :: imgui.is_item_hovered(g)
        hovered_delay_stationary :: imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_Stationary)
        hovered_delay_short :: imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_DelayShort)
        hovered_delay_normal :: imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_DelayNormal)
        // = Normal + Stationary
        hovered_delay_tooltip :: imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_ForTooltip)

        /*
         * Display the values of IsItemHovered() and other common item state functions.
         * Note that the ImGuiHoveredFlags_XXX flags can be combined.
         * Because BulletText is an item itself and that would affect the output of IsItemXXX functions,
         * we query every state in a single call to avoid storing them and to simplify the code.
         */
        b :: querying_statuses_int
        imgui.bullet_text(
            g,
            "Return value = %\n"
                + "IsItemFocused() = %\n"
                + "IsItemHovered() = %\n"
                + "IsItemHovered(_AllowWhenBlockedByPopup) = %\n"
                + "IsItemHovered(_AllowWhenBlockedByActiveItem) = %\n"
                + "IsItemHovered(_AllowWhenOverlappedByItem) = %\n"
                + "IsItemHovered(_AllowWhenOverlappedByWindow) = %\n"
                + "IsItemHovered(_AllowWhenDisabled) = %\n"
                + "IsItemHovered(_RectOnly) = %\n"
                + "IsItemActive() = %\n"
                + "IsItemEdited() = %\n"
                + "IsItemActivated() = %\n"
                + "IsItemDeactivated() = %\n"
                + "IsItemDeactivatedAfterEdit() = %\n"
                + "IsItemVisible() = %\n"
                + "IsItemClicked() = %\n"
                + "IsItemToggledOpen() = %\n"
                + "GetItemRectMin() = (%{.1}, %{.1})\n"
                + "GetItemRectMax() = (%{.1}, %{.1})\n"
                + "GetItemRectSize() = (%{.1}, %{.1})",
            b(ret),
            b(imgui.is_item_focused(g)),
            b(imgui.is_item_hovered(g)),
            b(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenBlockedByPopup)),
            b(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenBlockedByActiveItem)),
            b(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenOverlappedByItem)),
            b(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenOverlappedByWindow)),
            b(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenDisabled)),
            b(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_RectOnly)),
            b(imgui.is_item_active(g)),
            b(imgui.is_item_edited(g)),
            b(imgui.is_item_activated(g)),
            b(imgui.is_item_deactivated(g)),
            b(imgui.is_item_deactivated_after_edit(g)),
            b(imgui.is_item_visible(g)),
            b(imgui.is_item_clicked(g)),
            b(imgui.is_item_toggled_open(g)),
            imgui.get_item_rect_min(g).x,
            imgui.get_item_rect_min(g).y,
            imgui.get_item_rect_max(g).x,
            imgui.get_item_rect_max(g).y,
            imgui.get_item_rect_size(g).x,
            imgui.get_item_rect_size(g).y
        )
        imgui.bullet_text(
            g,
            "with Hovering Delay or Stationary test:\n"
                + "IsItemHovered() = %\n"
                + "IsItemHovered(_Stationary) = %\n"
                + "IsItemHovered(_DelayShort) = %\n"
                + "IsItemHovered(_DelayNormal) = %\n"
                + "IsItemHovered(_Tooltip) = %",
            b(hovered_delay_none),
            b(hovered_delay_stationary),
            b(hovered_delay_short),
            b(hovered_delay_normal),
            b(hovered_delay_tooltip)
        )

        if state.liveedit_flags_override {
            imgui.pop_item_flag(g)
            imgui.pop_item_flag(g)
        }
        if state.item_mixedvalue {
            imgui.pop_item_flag(g)
        }
        if state.item_disabled {
            imgui.end_disabled(g)
        }

        // Until Widgets: InputText is ported
        if imgui.WIDGETS_INPUT_TEXT_PORTED {
            buf : u8[1]
            _ = imgui.input_text(g, "unused", buf[..], imgui.ImGuiInputTextFlags_ReadOnly)
        }
        else {
            imgui.text_disabled(g, "(InputText isn't ported yet)")
        }
        imgui.same_line(g)
        help_marker(
            g,
            "This widget is only here to be able to tab-out of the widgets above and see e.g. Deactivated() status."
        )

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Querying Window Status (Focused/Hovered etc.)") {
        imgui_demo_marker(g, 2508, "Widgets/Querying Window Status (Focused,Hovered etc.)")
        _ = imgui.checkbox(
            g,
            "Embed everything inside a child window for testing _RootWindow flag.",
            &state.embed_all_inside_a_child_window
        )
        if state.embed_all_inside_a_child_window {
            _ = imgui.begin_child(
                g,
                "outer_child",
                f32.[0, imgui.get_font_size(g) * 20.0],
                imgui.ImGuiChildFlags_Borders
            )
        }

        // Testing IsWindowFocused() function with its various flags.
        b :: querying_statuses_int
        imgui.bullet_text(
            g,
            "IsWindowFocused() = %\n"
                + "IsWindowFocused(_ChildWindows) = %\n"
                + "IsWindowFocused(_ChildWindows|_NoPopupHierarchy) = %\n"
                + "IsWindowFocused(_ChildWindows|_DockHierarchy) = %\n"
                + "IsWindowFocused(_ChildWindows|_RootWindow) = %\n"
                + "IsWindowFocused(_ChildWindows|_RootWindow|_NoPopupHierarchy) = %\n"
                + "IsWindowFocused(_ChildWindows|_RootWindow|_DockHierarchy) = %\n"
                + "IsWindowFocused(_RootWindow) = %\n"
                + "IsWindowFocused(_RootWindow|_NoPopupHierarchy) = %\n"
                + "IsWindowFocused(_RootWindow|_DockHierarchy) = %\n"
                + "IsWindowFocused(_AnyWindow) = %\n",
            b(imgui.is_window_focused(g)),
            b(imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_ChildWindows)),
            b(
                imgui.is_window_focused(
                    g,
                    imgui.ImGuiFocusedFlags_ChildWindows | imgui.ImGuiFocusedFlags_NoPopupHierarchy
                )
            ),
            b(imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_ChildWindows | imgui.ImGuiFocusedFlags_DockHierarchy)),
            b(imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_ChildWindows | imgui.ImGuiFocusedFlags_RootWindow)),
            b(
                imgui.is_window_focused(
                    g,
                    imgui.ImGuiFocusedFlags_ChildWindows
                        | imgui.ImGuiFocusedFlags_RootWindow
                        | imgui.ImGuiFocusedFlags_NoPopupHierarchy
                )
            ),
            b(
                imgui.is_window_focused(
                    g,
                    imgui.ImGuiFocusedFlags_ChildWindows
                        | imgui.ImGuiFocusedFlags_RootWindow
                        | imgui.ImGuiFocusedFlags_DockHierarchy
                )
            ),
            b(imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_RootWindow)),
            b(
                imgui.is_window_focused(
                    g,
                    imgui.ImGuiFocusedFlags_RootWindow | imgui.ImGuiFocusedFlags_NoPopupHierarchy
                )
            ),
            b(imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_RootWindow | imgui.ImGuiFocusedFlags_DockHierarchy)),
            b(imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_AnyWindow))
        )

        // Testing IsWindowHovered() function with its various flags.
        imgui.bullet_text(
            g,
            "IsWindowHovered() = %\n"
                + "IsWindowHovered(_AllowWhenBlockedByPopup) = %\n"
                + "IsWindowHovered(_AllowWhenBlockedByActiveItem) = %\n"
                + "IsWindowHovered(_ChildWindows) = %\n"
                + "IsWindowHovered(_ChildWindows|_NoPopupHierarchy) = %\n"
                + "IsWindowHovered(_ChildWindows|_DockHierarchy) = %\n"
                + "IsWindowHovered(_ChildWindows|_RootWindow) = %\n"
                + "IsWindowHovered(_ChildWindows|_RootWindow|_NoPopupHierarchy) = %\n"
                + "IsWindowHovered(_ChildWindows|_RootWindow|_DockHierarchy) = %\n"
                + "IsWindowHovered(_RootWindow) = %\n"
                + "IsWindowHovered(_RootWindow|_NoPopupHierarchy) = %\n"
                + "IsWindowHovered(_RootWindow|_DockHierarchy) = %\n"
                + "IsWindowHovered(_ChildWindows|_AllowWhenBlockedByPopup) = %\n"
                + "IsWindowHovered(_AnyWindow) = %\n"
                + "IsWindowHovered(_Stationary) = %\n",
            b(imgui.is_window_hovered(g)),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenBlockedByPopup)),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenBlockedByActiveItem)),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_ChildWindows)),
            b(
                imgui.is_window_hovered(
                    g,
                    imgui.ImGuiHoveredFlags_ChildWindows | imgui.ImGuiHoveredFlags_NoPopupHierarchy
                )
            ),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_ChildWindows | imgui.ImGuiHoveredFlags_DockHierarchy)),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_ChildWindows | imgui.ImGuiHoveredFlags_RootWindow)),
            b(
                imgui.is_window_hovered(
                    g,
                    imgui.ImGuiHoveredFlags_ChildWindows
                        | imgui.ImGuiHoveredFlags_RootWindow
                        | imgui.ImGuiHoveredFlags_NoPopupHierarchy
                )
            ),
            b(
                imgui.is_window_hovered(
                    g,
                    imgui.ImGuiHoveredFlags_ChildWindows
                        | imgui.ImGuiHoveredFlags_RootWindow
                        | imgui.ImGuiHoveredFlags_DockHierarchy
                )
            ),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_RootWindow)),
            b(
                imgui.is_window_hovered(
                    g,
                    imgui.ImGuiHoveredFlags_RootWindow | imgui.ImGuiHoveredFlags_NoPopupHierarchy
                )
            ),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_RootWindow | imgui.ImGuiHoveredFlags_DockHierarchy)),
            b(
                imgui.is_window_hovered(
                    g,
                    imgui.ImGuiHoveredFlags_ChildWindows | imgui.ImGuiHoveredFlags_AllowWhenBlockedByPopup
                )
            ),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_AnyWindow)),
            b(imgui.is_window_hovered(g, imgui.ImGuiHoveredFlags_Stationary))
        )

        _ = imgui.begin_child(g, "child", f32.[0, 50], imgui.ImGuiChildFlags_Borders)
        imgui.text(g, "This is another child window for testing the _ChildWindows flag.")
        imgui.end_child(g)
        if state.embed_all_inside_a_child_window {
            imgui.end_child(g)
        }

        /*
         * Calling IsItemHovered() after begin returns the hovered status of the title bar.
         * This is useful in particular if you want to create a context menu associated to the title bar of a window.
         * This will also work when docked into a Tab (the Tab replaces the Title Bar and guarantees the same
         * properties).
         */
        _ = imgui.checkbox(g, "Hovered/Active tests after Begin() for title bar testing", &state.test_window)
        if state.test_window {
            /*
             * FIXME-DOCK: This window cannot be docked within the ImGui Demo window, this will cause a feedback loop
             * and get them stuck. Could we fix this through a ImGuiWindowClass feature? Or an API call to tag our
             * parent as "don't skip items"?
             */
            _ = imgui.begin(g, "Title bar Hovered/Active tests", &state.test_window)
            // <-- This is using IsItemHovered()
            if imgui.begin_popup_context_item(g) {
                // Until Widgets: Menus is ported
                if imgui.WIDGETS_MENU_PORTED {
                    if imgui.menu_item(g, "Close", "", false, true) {
                        state.test_window = false
                    }
                }
                else {
                    imgui.text_disabled(g, "(MenuItem isn't ported yet)")
                }
                imgui.end_popup(g)
            }
            imgui.text(
                g,
                "IsItemHovered() after begin = % (== is title bar hovered)\n"
                    + "IsItemActive() after begin = % (== is window being clicked/moved)\n",
                b(imgui.is_item_hovered(g)),
                b(imgui.is_item_active(g))
            )
            imgui.end(g)
        }

        imgui.tree_pop(g)
    }
}
