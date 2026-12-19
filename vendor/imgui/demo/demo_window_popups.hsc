package imgui_demo

import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowPopups(), and the helpers after it that the Tables demo uses (MyItem,
 * PushStyleCompact, EditTableSizingFlags and the rest), which upstream keeps under this section.
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_POPUPS_PORTED :: true

// [SECTION] DemoWindowPopups()

/** Upstream's `static char name[32] = "Label1"` in Context menus' Example 3. */
DEMO_WINDOW_POPUPS_NAME_DEFAULT :: #run text_buffer_of(32, "Label1")

/** DemoWindowPopups's statics. */
DemoWindowPopupsState :: struct {
    // Popups
    selected_fish : i32 = -1,
    toggles : bool[5] = bool.[true, false, false, false, false],

    // Context menus
    /** Upstream: selected, in Example 1 */
    selected : i32 = -1,
    /** Upstream: value, in Example 2 */
    value : f32 = 0.5,
    /** Upstream: name, in Example 3: a C string */
    name : u8[32] = DEMO_WINDOW_POPUPS_NAME_DEFAULT,

    // Modals
    dont_ask_me_next_time : bool,
    item : i32 = 1,
    color : f32[4] = f32.[0.4, 0.7, 0.0, 0.5],
}

/** Frees what the state holds on the heap: nothing. */
free_demo_window_popups_state :: fn(state : ptr[mut DemoWindowPopupsState]) {}

demo_window_popups :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowPopupsState]) {
    if !imgui.collapsing_header(g, "Popups & Modal windows") {
        return void
    }

    /*
     * The properties of popup windows are:
     * - They block normal mouse hovering detection outside them. (*)
     * - Unless modal, they can be closed by clicking anywhere outside them, or by pressing ESCAPE.
     * - Their visibility state (~bool) is held internally by Dear ImGui instead of being held by the programmer as
     *   we are used to with regular Begin() calls. User can manipulate the visibility state by calling OpenPopup().
     * (*) One can use IsItemHovered(ImGuiHoveredFlags_AllowWhenBlockedByPopup) to bypass it and detect hovering even
     *     when normally blocked by a popup.
     * Those three properties are connected. The library needs to hold their visibility state BECAUSE it can close
     * popups at any time.
     */

    /*
     * Typical use for regular windows:
     *   bool my_tool_is_active = false; if (ImGui::Button("Open")) my_tool_is_active = true; [...] if
     *   (my_tool_is_active) Begin("My Tool", &my_tool_is_active) { [...] } End();
     * Typical use for popups:
     *   if (ImGui::Button("Open")) ImGui::OpenPopup("MyPopup"); if (ImGui::BeginPopup("MyPopup")) { [...] EndPopup(); }
     */

    /*
     * With popups we have to go through a library call (here OpenPopup) to manipulate the visibility state.
     * This may be a bit confusing at first but it should quickly make sense. Follow the examples below.
     */

    if imgui.tree_node(g, "Popups") {
        imgui_demo_marker(g, 5651, "Popups/Popups")
        imgui.text_wrapped(
            g,
            "When a popup is active, it inhibits interacting with windows that are behind the popup. "
                + "Clicking outside the popup closes it."
        )

        names :: string.["Bream", "Haddock", "Mackerel", "Pollock", "Tilefish"]

        /*
         * Simple selection popup (if you want to show the current selection inside the Button itself,
         * you may want to build a string using the "###" operator to preserve a constant ID with a variable label)
         */
        if imgui.button(g, "Select..") {
            _ = imgui.open_popup(g, "my_select_popup")
        }
        imgui.same_line(g)
        selected_fish_name := "<None>"
        // Bounds: selected_fish is only ever -1 or one of the names' indices
        if state.selected_fish >= 0 && cast[usize](state.selected_fish) < names.count {
            selected_fish_name = names[cast[usize](state.selected_fish)]
        }
        imgui.text_unformatted(g, selected_fish_name)
        if imgui.begin_popup(g, "my_select_popup") {
            imgui.separator_text(g, "Aquarium")
            for i in 0..<names.count {
                if imgui.selectable(g, names[i]) {
                    state.selected_fish = cast[i32](i)
                }
            }
            imgui.end_popup(g)
        }

        // Showing a menu with toggles
        if imgui.button(g, "Toggle..") {
            _ = imgui.open_popup(g, "my_toggle_popup")
        }
        if imgui.begin_popup(g, "my_toggle_popup") {
            // Until Widgets: Menus is ported
            if imgui.WIDGETS_MENU_PORTED {
                for i in 0..<names.count {
                    _ = imgui.menu_item_bool_ptr(g, names[i], "", &state.toggles[i], true)
                }
                if imgui.begin_menu(g, "Sub-menu", true) {
                    _ = imgui.menu_item(g, "Click me", "", false, true)
                    imgui.end_menu(g)
                }
            }
            else {
                imgui.text_disabled(g, "(MenuItem and BeginMenu aren't ported yet)")
            }

            imgui.separator(g)
            imgui.text(g, "Tooltip here")
            imgui.set_item_tooltip(g, "I am a tooltip over a popup")

            if imgui.button(g, "Stacked Popup") {
                _ = imgui.open_popup(g, "another popup")
            }
            if imgui.begin_popup(g, "another popup") {
                // Until Widgets: Menus is ported
                if imgui.WIDGETS_MENU_PORTED {
                    for i in 0..<names.count {
                        _ = imgui.menu_item_bool_ptr(g, names[i], "", &state.toggles[i], true)
                    }
                    if imgui.begin_menu(g, "Sub-menu", true) {
                        _ = imgui.menu_item(g, "Click me", "", false, true)
                        if imgui.button(g, "Stacked Popup") {
                            _ = imgui.open_popup(g, "another popup")
                        }
                        if imgui.begin_popup(g, "another popup") {
                            imgui.text(g, "I am the last one here.")
                            imgui.end_popup(g)
                        }
                        imgui.end_menu(g)
                    }
                }
                else {
                    imgui.text_disabled(g, "(MenuItem and BeginMenu aren't ported yet)")
                }
                imgui.end_popup(g)
            }
            imgui.end_popup(g)
        }

        // Call the more complete ShowExampleMenuFile which we use in various places of this demo
        if imgui.button(g, "With a menu..") {
            _ = imgui.open_popup(g, "my_file_popup")
        }
        if imgui.begin_popup(g, "my_file_popup", imgui.ImGuiWindowFlags_MenuBar) {
            // Until Widgets: Menus is ported
            if imgui.WIDGETS_MENU_PORTED {
                if imgui.begin_menu_bar(g) {
                    if imgui.begin_menu(g, "File", true) {
                        // Until Example App: Main Menu Bar is ported
                        if DEMO_EXAMPLE_APP_MAIN_MENU_BAR_PORTED {
                            show_example_menu_file(g)
                        }
                        else {
                            imgui.text_disabled(g, "(ShowExampleMenuFile isn't ported yet)")
                        }
                        imgui.end_menu(g)
                    }
                    if imgui.begin_menu(g, "Edit", true) {
                        _ = imgui.menu_item(g, "Dummy", "", false, true)
                        imgui.end_menu(g)
                    }
                    imgui.end_menu_bar(g)
                }
            }
            imgui.text(g, "Hello from popup!")
            _ = imgui.button(g, "This is a dummy button..")
            imgui.end_popup(g)
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Context menus") {
        imgui_demo_marker(g, 5744, "Popups/Context menus")
        help_marker(
            g,
            "\"Context\" functions are simple helpers to associate a Popup to a given Item or Window identifier."
        )

        /*
         * BeginPopupContextItem() is a helper to provide common/simple popup behavior of essentially doing:
         *     if (id == 0)
         *         id = GetItemID(); // Use last item id
         *     if (IsItemHovered() && IsMouseReleased(ImGuiMouseButton_Right))
         *         OpenPopup(id);
         *     return BeginPopup(id);
         * For advanced uses you may want to replicate and customize this code.
         * See more details in BeginPopupContextItem().
         */

        /*
         * Example 1
         * When used after an item that has an ID (e.g. Button), we can skip providing an ID to BeginPopupContextItem(),
         * and BeginPopupContextItem() will use the last item ID as the popup ID.
         */
        {
            names :: string.["Label1", "Label2", "Label3", "Label4", "Label5"]
            for n in 0..<names.count {
                if imgui.selectable(g, names[n], state.selected == cast[i32](n)) {
                    state.selected = cast[i32](n)
                }
                // <-- use last item id as popup id
                if imgui.begin_popup_context_item(g) {
                    state.selected = cast[i32](n)
                    imgui.text(g, "This is a popup for \"%\"!", names[n])
                    if imgui.button(g, "Close") {
                        imgui.close_current_popup(g)
                    }
                    imgui.end_popup(g)
                }
                imgui.set_item_tooltip(g, "Right-click to open popup")
            }
        }

        /*
         * Example 2
         * Popup on a Text() element which doesn't have an identifier: we need to provide an identifier to
         * BeginPopupContextItem(). Using an explicit identifier is also convenient if you want to activate the popups
         * from different locations.
         */
        {
            help_marker(g, "Text() elements don't have stable identifiers so we need to provide one.")
            imgui.text(g, "Value = %{.3} <-- (1) right-click this text", state.value)
            if imgui.begin_popup_context_item(g, "my popup") {
                if imgui.selectable(g, "Set to zero") {
                    state.value = 0.0
                }
                if imgui.selectable(g, "Set to PI") {
                    state.value = 3.1415
                }
                imgui.set_next_item_width(g, -imgui.FLT_MIN)
                _ = imgui.drag_float(g, "##Value", &state.value, 0.1, 0.0, 0.0)
                imgui.end_popup(g)
            }

            /*
             * We can also use OpenPopupOnItemClick() to toggle the visibility of a given popup.
             * Here we make it that right-clicking this other text element opens the same popup as above.
             * The popup itself will be submitted by the code above.
             */
            imgui.text(g, "(2) Or right-click this text")
            _ = imgui.open_popup_on_item_click(g, "my popup", imgui.ImGuiPopupFlags_MouseButtonRight)

            // Back to square one: manually open the same popup.
            if imgui.button(g, "(3) Or click this button") {
                _ = imgui.open_popup(g, "my popup")
            }
        }

        /*
         * Example 3
         * When using BeginPopupContextItem() with an implicit identifier (NULL == use last item ID),
         * we need to make sure your item identifier is stable.
         * In this example we showcase altering the item label while preserving its identifier, using the ### operator
         * (see FAQ).
         */
        {
            help_marker(
                g,
                "Showcase using a popup ID linked to item ID, with the item having a changing label + stable ID using the ### operator."
            )
            buf : u8[64]
            // ### operator override ID ignoring the preceding label
            label :: format_to_buffer(buf[..], "Button: %###Button", text_of_buffer(state.name[..]))
            _ = imgui.button(g, label)
            if imgui.begin_popup_context_item(g) {
                imgui.text(g, "Edit name:")
                // Until Widgets: InputText is ported
                if imgui.WIDGETS_INPUT_TEXT_PORTED {
                    _ = imgui.input_text(g, "##edit", state.name[..])
                }
                else {
                    imgui.text_disabled(g, "(InputText isn't ported yet)")
                }
                if imgui.button(g, "Close") {
                    imgui.close_current_popup(g)
                }
                imgui.end_popup(g)
            }
            imgui.same_line(g)
            imgui.text(g, "(<-- right-click here)")
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Modals") {
        imgui_demo_marker(g, 5831, "Popups/Modals")
        imgui.text_wrapped(g, "Modal windows are like popups but the user cannot close them by clicking outside.")

        if imgui.button(g, "Delete..") {
            _ = imgui.open_popup(g, "Delete?")
        }

        // Always center this window when appearing
        center :: imgui.viewport_get_center(cast[ptr[imgui.ImGuiViewport]](imgui.main_viewport_p(g)))
        imgui.set_next_window_pos(g, center, imgui.ImGuiCond.Appearing, f32.[0.5, 0.5])

        if imgui.begin_popup_modal(g, "Delete?", null, imgui.ImGuiWindowFlags_AlwaysAutoResize) {
            imgui.text(g, "All those beautiful files will be deleted.\nThis operation cannot be undone!")
            imgui.separator(g)

            /*
             * static int unused_i = 0;
             * ImGui::Combo("Combo", &unused_i, "Delete\0Delete harder\0");
             */

            imgui.push_style_var(g, imgui.ImGuiStyleVar.FramePadding, f32.[0, 0])
            _ = imgui.checkbox(g, "Don't ask me next time", &state.dont_ask_me_next_time)
            imgui.pop_style_var(g)

            if imgui.button(g, "OK", f32.[120, 0]) {
                imgui.close_current_popup(g)
            }
            imgui.set_item_default_focus(g)
            imgui.same_line(g)
            if imgui.button(g, "Cancel", f32.[120, 0]) {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }

        if imgui.button(g, "Stacked modals..") {
            _ = imgui.open_popup(g, "Stacked 1")
        }
        if imgui.begin_popup_modal(g, "Stacked 1", null, imgui.ImGuiWindowFlags_MenuBar) {
            // Until Widgets: Menus is ported
            if imgui.WIDGETS_MENU_PORTED {
                if imgui.begin_menu_bar(g) {
                    if imgui.begin_menu(g, "File", true) {
                        if imgui.menu_item(g, "Some menu item", "", false, true) {}
                        imgui.end_menu(g)
                    }
                    imgui.end_menu_bar(g)
                }
            }
            imgui.text(g, "Hello from Stacked The First\nUsing style.Colors[ImGuiCol_ModalWindowDimBg] behind it.")

            // Testing behavior of widgets stacking their own regular popups over the modal.
            _ = imgui.combo(g, "Combo", &state.item, "aaaa\0bbbb\0cccc\0dddd\0eeee\0\0")
            _ = imgui.color_edit4(g, "Color", &state.color)

            if imgui.button(g, "Add another modal..") {
                _ = imgui.open_popup(g, "Stacked 2")
            }

            /*
             * Also demonstrate passing a bool* to BeginPopupModal(), this will create a regular close button which
             * will close the popup. Note that the visibility state of popups is owned by imgui, so the input value
             * of the bool actually doesn't matter here.
             */
            unused_open := true
            if imgui.begin_popup_modal(g, "Stacked 2", &unused_open) {
                imgui.text(g, "Hello from Stacked The Second!")
                // Allow opening another nested popup
                _ = imgui.color_edit4(g, "Color", &state.color)
                if imgui.button(g, "Close") {
                    imgui.close_current_popup(g)
                }
                imgui.end_popup(g)
            }

            if imgui.button(g, "Close") {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Menus inside a regular window") {
        imgui_demo_marker(g, 5908, "Popups/Menus inside a regular window")
        imgui.text_wrapped(
            g,
            "Below we are testing adding menu items to a regular window. It's rather unusual but should work!"
        )
        imgui.separator(g)

        // Until Widgets: Menus is ported
        if imgui.WIDGETS_MENU_PORTED {
            _ = imgui.menu_item(g, "Menu item", "Ctrl+M", false, true)
            if imgui.begin_menu(g, "Menu inside a regular window", true) {
                // Until Example App: Main Menu Bar is ported
                if DEMO_EXAMPLE_APP_MAIN_MENU_BAR_PORTED {
                    show_example_menu_file(g)
                }
                else {
                    imgui.text_disabled(g, "(ShowExampleMenuFile isn't ported yet)")
                }
                imgui.end_menu(g)
            }
        }
        else {
            imgui.text_disabled(g, "(MenuItem and BeginMenu aren't ported yet)")
        }
        imgui.separator(g)
        imgui.tree_pop(g)
    }
}

/*
 * Dummy data structure that we use for the Table demo.
 * (pre-C++11 doesn't allow us to instantiate ImVector<MyItem> template if this structure is defined inside the demo
 * function)
 */

/*
 * We are passing our own identifier to TableSetupColumn() to facilitate identifying columns in the sorting code.
 * This identifier will be passed down into ImGuiTableSortSpec::ColumnUserID.
 * But it is possible to omit the user id parameter of TableSetupColumn() and just use the column index instead!
 * (ImGuiTableSortSpec::ColumnIndex) If you don't use sorting, you will generally never care about giving a column an
 * ID!
 */
MyItemColumnID :: enum #backed_by(u32) {
    ID,
    Name,
    Action,
    Quantity,
    Description,
}

MyItem :: struct {
    id : i32,
    name : string,
    quantity : i32,
}

/*
 * Upstream stores the sort specs in a static (MyItem::s_current_sort_specs) for qsort()'s comparison function, which
 * takes no user data. Hemera has no mutable globals, and std's sort_by takes no user data either, so the port sorts
 * with an insertion sort of its own that passes the specs to the comparison. The comparison falls back on the IDs, so
 * the order is the same.
 */
my_item_sort_with_sort_specs :: fn(sort_specs : ptr[imgui.ImGuiTableSortSpecs], items : mut MyItem[]) {
    if items.count <= 1 {
        return void
    }
    for i in 1..<items.count {
        j := i
        loop {
            if my_item_compare_with_sort_specs(sort_specs, &items[j - 1], &items[j]) <= 0 {
                break
            }
            swapped :: items[j - 1]
            items[j - 1] = items[j]
            items[j] = swapped
            j -= 1
        }
        while j > 0
    }
}

/** Compare function to be used by the sort: negative when a goes first, positive when b does. */
my_item_compare_with_sort_specs :: fn(
    sort_specs : ptr[imgui.ImGuiTableSortSpecs],
    a : ptr[MyItem],
    b : ptr[MyItem]
) -> i32 {
    specs : imgui.ImGuiTableColumnSortSpecs[]
    match sort_specs.specs {
        case Some(first) => specs = view_of(first, cast[usize](max(sort_specs.specs_count, 0)))
        case None => {}
    }
    for n in 0..<specs.count {
        /*
         * Here we identify columns using the ColumnUserID value that we ourselves passed to TableSetupColumn()
         * We could also choose to identify columns based on their index (sort_spec->ColumnIndex), which is simpler!
         */
        sort_spec :: &specs[n]
        delta := 0
        column :: sort_spec.column_user_id
        if column == cast[imgui.ImGuiID](MyItemColumnID.ID) {
            delta = a.id - b.id
        }
        else if column == cast[imgui.ImGuiID](MyItemColumnID.Name) {
            delta = cast[i32](strings.compare(a.name, b.name))
        }
        else if column == cast[imgui.ImGuiID](MyItemColumnID.Quantity) {
            delta = a.quantity - b.quantity
        }
        else if column == cast[imgui.ImGuiID](MyItemColumnID.Description) {
            delta = cast[i32](strings.compare(a.name, b.name))
        }
        else {
            assert(false, "a column the demo's items don't have")
        }
        if delta > 0 {
            return if sort_spec.sort_direction == .Ascending { 1 } else { -1 }
        }
        if delta < 0 {
            return if sort_spec.sort_direction == .Ascending { -1 } else { 1 }
        }
    }

    /*
     * qsort() is instable so always return a way to differentiate items.
     * Your own compare function may want to avoid fallback on implicit sort specs.
     * e.g. a Name compare if it wasn't already part of the sort specs.
     */
    return a.id - b.id
}

/** Make the UI compact because there are so many fields */
push_style_compact :: fn(g : ptr[mut imgui.ImGuiContext]) {
    style :: imgui.get_style(g)
    imgui.push_style_var_y(g, imgui.ImGuiStyleVar.FramePadding, cast[f32](cast[i32](style.frame_padding.y * 0.60)))
    imgui.push_style_var_y(g, imgui.ImGuiStyleVar.ItemSpacing, cast[f32](cast[i32](style.item_spacing.y * 0.60)))
}

pop_style_compact :: fn(g : ptr[mut imgui.ImGuiContext]) {
    imgui.pop_style_var(g, 2)
}

/** EditTableSizingFlags's EnumDesc. */
EditTableSizingFlagsEnumDesc :: struct {
    value : imgui.ImGuiTableFlags,
    name : string,
    tooltip : string,
}

/** EditTableSizingFlags's static policies. */
EDIT_TABLE_SIZING_FLAGS_POLICIES :: EditTableSizingFlagsEnumDesc.[
    EditTableSizingFlagsEnumDesc.{
        imgui.ImGuiTableFlags_None,
        "Default",
        "Use default sizing policy:\n- ImGuiTableFlags_SizingFixedFit if ScrollX is on or if host window has ImGuiWindowFlags_AlwaysAutoResize.\n- ImGuiTableFlags_SizingStretchSame otherwise."
    },
    EditTableSizingFlagsEnumDesc.{
        imgui.ImGuiTableFlags_SizingFixedFit,
        "ImGuiTableFlags_SizingFixedFit",
        "Columns default to _WidthFixed (if resizable) or _WidthAuto (if not resizable), matching contents width."
    },
    EditTableSizingFlagsEnumDesc.{
        imgui.ImGuiTableFlags_SizingFixedSame,
        "ImGuiTableFlags_SizingFixedSame",
        "Columns are all the same width, matching the maximum contents width.\nImplicitly disable ImGuiTableFlags_Resizable and enable ImGuiTableFlags_NoKeepColumnsVisible."
    },
    EditTableSizingFlagsEnumDesc.{
        imgui.ImGuiTableFlags_SizingStretchProp,
        "ImGuiTableFlags_SizingStretchProp",
        "Columns default to _WidthStretch with weights proportional to their widths."
    },
    EditTableSizingFlagsEnumDesc.{
        imgui.ImGuiTableFlags_SizingStretchSame,
        "ImGuiTableFlags_SizingStretchSame",
        "Columns default to _WidthStretch with same weights."
    }
]

/** Show a combo box with a choice of sizing policies */
edit_table_sizing_flags :: fn(g : ptr[mut imgui.ImGuiContext], p_flags : ptr[mut imgui.ImGuiTableFlags]) {
    policies :: EDIT_TABLE_SIZING_FLAGS_POLICIES
    idx : usize = 0
    loop {
        if policies[idx].value == (p_flags^ & imgui.ImGuiTableFlags_SizingMask_) {
            break
        }
        idx += 1
    }
    while idx < policies.count
    preview_text := ""
    if idx < policies.count {
        preview_text = policies[idx].name
        if idx > 0 {
            preview_text = strings.slice(preview_text, "ImGuiTableFlags".count, preview_text.count)
        }
    }
    if imgui.begin_combo(g, "Sizing Policy", preview_text) {
        for n in 0..<policies.count {
            if imgui.selectable(g, policies[n].name, idx == n) {
                p_flags^ = (p_flags^ & ~imgui.ImGuiTableFlags_SizingMask_) | policies[n].value
            }
        }
        imgui.end_combo(g)
    }
    imgui.same_line(g)
    imgui.text_disabled(g, "(?)")
    if imgui.begin_item_tooltip(g) {
        imgui.push_text_wrap_pos(g, imgui.get_font_size(g) * 50.0)
        for m in 0..<policies.count {
            imgui.separator(g)
            imgui.text(g, "%:", policies[m].name)
            imgui.separator(g)
            imgui.set_cursor_pos_x(g, imgui.get_cursor_pos_x(g) + imgui.get_style(g).indent_spacing * 0.5)
            imgui.text_unformatted(g, policies[m].tooltip)
        }
        imgui.pop_text_wrap_pos(g)
        imgui.end_tooltip(g)
    }
}

edit_table_columns_flags :: fn(g : ptr[mut imgui.ImGuiContext], p_flags : ptr[mut imgui.ImGuiTableColumnFlags]) {
    _ = imgui.checkbox_flags(g, "_Disabled", p_flags, imgui.ImGuiTableColumnFlags_Disabled)
    imgui.same_line(g)
    help_marker(g, "Master disable flag (also hide from context menu)")
    _ = imgui.checkbox_flags(g, "_DefaultHide", p_flags, imgui.ImGuiTableColumnFlags_DefaultHide)
    _ = imgui.checkbox_flags(g, "_DefaultSort", p_flags, imgui.ImGuiTableColumnFlags_DefaultSort)
    if imgui.checkbox_flags(g, "_WidthStretch", p_flags, imgui.ImGuiTableColumnFlags_WidthStretch) {
        p_flags^ &= ~(imgui.ImGuiTableColumnFlags_WidthMask_ ~ imgui.ImGuiTableColumnFlags_WidthStretch)
    }
    if imgui.checkbox_flags(g, "_WidthFixed", p_flags, imgui.ImGuiTableColumnFlags_WidthFixed) {
        p_flags^ &= ~(imgui.ImGuiTableColumnFlags_WidthMask_ ~ imgui.ImGuiTableColumnFlags_WidthFixed)
    }
    _ = imgui.checkbox_flags(g, "_NoResize", p_flags, imgui.ImGuiTableColumnFlags_NoResize)
    _ = imgui.checkbox_flags(g, "_NoReorder", p_flags, imgui.ImGuiTableColumnFlags_NoReorder)
    _ = imgui.checkbox_flags(g, "_NoHide", p_flags, imgui.ImGuiTableColumnFlags_NoHide)
    _ = imgui.checkbox_flags(g, "_NoClip", p_flags, imgui.ImGuiTableColumnFlags_NoClip)
    _ = imgui.checkbox_flags(g, "_NoSort", p_flags, imgui.ImGuiTableColumnFlags_NoSort)
    _ = imgui.checkbox_flags(g, "_NoSortAscending", p_flags, imgui.ImGuiTableColumnFlags_NoSortAscending)
    _ = imgui.checkbox_flags(g, "_NoSortDescending", p_flags, imgui.ImGuiTableColumnFlags_NoSortDescending)
    _ = imgui.checkbox_flags(g, "_NoHeaderLabel", p_flags, imgui.ImGuiTableColumnFlags_NoHeaderLabel)
    _ = imgui.checkbox_flags(g, "_NoHeaderWidth", p_flags, imgui.ImGuiTableColumnFlags_NoHeaderWidth)
    _ = imgui.checkbox_flags(g, "_PreferSortAscending", p_flags, imgui.ImGuiTableColumnFlags_PreferSortAscending)
    _ = imgui.checkbox_flags(g, "_PreferSortDescending", p_flags, imgui.ImGuiTableColumnFlags_PreferSortDescending)
    _ = imgui.checkbox_flags(g, "_IndentEnable", p_flags, imgui.ImGuiTableColumnFlags_IndentEnable)
    imgui.same_line(g)
    help_marker(g, "Default for column 0")
    _ = imgui.checkbox_flags(g, "_IndentDisable", p_flags, imgui.ImGuiTableColumnFlags_IndentDisable)
    imgui.same_line(g)
    help_marker(g, "Default for column >0")
    _ = imgui.checkbox_flags(g, "_AngledHeader", p_flags, imgui.ImGuiTableColumnFlags_AngledHeader)
}

show_table_columns_status_flags :: fn(g : ptr[mut imgui.ImGuiContext], flags_in : imgui.ImGuiTableColumnFlags) {
    flags := flags_in
    _ = imgui.checkbox_flags(g, "_IsEnabled", &flags, imgui.ImGuiTableColumnFlags_IsEnabled)
    _ = imgui.checkbox_flags(g, "_IsVisible", &flags, imgui.ImGuiTableColumnFlags_IsVisible)
    _ = imgui.checkbox_flags(g, "_IsSorted", &flags, imgui.ImGuiTableColumnFlags_IsSorted)
    _ = imgui.checkbox_flags(g, "_IsHovered", &flags, imgui.ImGuiTableColumnFlags_IsHovered)
}
