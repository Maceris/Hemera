package imgui_demo

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowLayout().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_LAYOUT_PORTED :: true

// [SECTION] DemoWindowLayout()

/** DemoWindowLayout's statics. */
DemoWindowLayoutState :: struct {
    // Child windows
    disable_mouse_wheel : bool,
    disable_menu        : bool,
    draw_lines          : i32                   = 3,
    max_height_in_lines : i32                   = 10,
    offset_x            : i32,
    override_bg_color   : bool                  = true,
    child_flags         : imgui.ImGuiChildFlags = imgui.ImGuiChildFlags_Borders
        | imgui.ImGuiChildFlags_ResizeX
        | imgui.ImGuiChildFlags_ResizeY,

    // Widgets Width
    f : f32,
    show_indented_items : bool = true,

    // Basic Horizontal Layout
    c1        : bool,
    c2        : bool,
    c3        : bool,
    c4        : bool,
    f0        : f32    = 1.0,
    f1        : f32    = 2.0,
    f2        : f32    = 3.0,
    item      : i32    = -1,
    selection : i32[4] = i32.[0, 1, 2, 3],

    // Scrolling
    track_item               : i32  = 50,
    enable_track             : bool = true,
    enable_extra_decorations : bool,
    scroll_to_off_px         : f32,
    scroll_to_pos_px         : f32  = 200.0,
    lines                    : i32  = 7,
    show_horizontal_contents_size_demo_window : bool,
    show_h_scrollbar                          : bool = true,
    show_button                               : bool = true,
    show_tree_nodes                           : bool = true,
    show_text_wrapped                         : bool,
    show_columns                              : bool = true,
    show_tab_bar                              : bool = true,
    show_child : bool,
    explicit_content_size : bool,
    contents_size_x : f32 = 300.0,

    // Text Clipping
    size : imgui.ImVec2 = f32.[100.0, 100.0],
    offset : imgui.ImVec2 = f32.[30.0, 30.0],

    // Overlap Mode
    enable_allow_overlap : bool = true,
}

/** Frees what the state holds on the heap: nothing. */
free_demo_window_layout_state :: fn(state : ptr[mut DemoWindowLayoutState]) {}

/** The items of the Basic Horizontal Layout's combo and list boxes. */
DEMO_WINDOW_LAYOUT_ITEMS :: string.["AAAA", "BBBB", "CCCC", "DDDD"]

/** The vertical scrolling children's names. */
DEMO_WINDOW_LAYOUT_VERTICAL_NAMES :: string.["Top", "25%", "Center", "75%", "Bottom"]

/** The horizontal scrolling children's names. */
DEMO_WINDOW_LAYOUT_HORIZONTAL_NAMES :: string.["Left", "25%", "Center", "75%", "Right"]

demo_window_layout :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowLayoutState]) {
    if !imgui.collapsing_header(g, "Layout & Scrolling") {
        return void
    }

    if imgui.tree_node(g, "Child windows") {
        imgui_demo_marker(g, 4742, "Layout/Child windows")
        imgui.separator_text(g, "Child windows")

        ref_sz :: imgui.get_text_line_height_with_spacing(g)

        help_marker(
            g,
            "Use child windows to begin into a self-contained independent scrolling/clipping regions within a host window."
        )
        _ = imgui.checkbox(g, "Disable Mouse Wheel", &state.disable_mouse_wheel)
        _ = imgui.checkbox(g, "Disable Menu", &state.disable_menu)

        // Child 1: no border, enable horizontal scrollbar
        {
            window_flags := imgui.ImGuiWindowFlags_HorizontalScrollbar
            if state.disable_mouse_wheel {
                window_flags |= imgui.ImGuiWindowFlags_NoScrollWithMouse
            }
            _ = imgui.begin_child(
                g,
                "ChildL",
                f32.[imgui.get_content_region_avail(g).x * 0.5, 15 * ref_sz],
                imgui.ImGuiChildFlags_None,
                window_flags
            )
            for i in 0..<100 {
                imgui.text(g, "%{04}: scrollable region", i)
            }
            imgui.end_child(g)
        }

        imgui.same_line(g)

        // Child 2: rounded border
        {
            window_flags := imgui.ImGuiWindowFlags_None
            if state.disable_mouse_wheel {
                window_flags |= imgui.ImGuiWindowFlags_NoScrollWithMouse
            }
            if !state.disable_menu {
                window_flags |= imgui.ImGuiWindowFlags_MenuBar
            }
            imgui.push_style_var_float(g, imgui.ImGuiStyleVar.ChildRounding, 5.0)
            _ = imgui.begin_child(g, "ChildR", f32.[0, 15 * ref_sz], imgui.ImGuiChildFlags_Borders, window_flags)
            // Until Widgets: Menus is ported
            if imgui.WIDGETS_MENU_PORTED {
                if !state.disable_menu && imgui.begin_menu_bar(g) {
                    if imgui.begin_menu(g, "Menu", true) {
                        // Until Example App: Main Menu Bar is ported
                        if DEMO_EXAMPLE_APP_MAIN_MENU_BAR_PORTED {
                            show_example_menu_file(g)
                        }
                        imgui.end_menu(g)
                    }
                    imgui.end_menu_bar(g)
                }
            }
            // Until Tables are ported
            if imgui.TABLES_MAIN_PORTED {
                if imgui.begin_table(
                    g,
                    "split",
                    2,
                    imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_NoSavedSettings,
                    f32.[0, 0],
                    0.0
                ) {
                    buf : u8[32]
                    for i in 0..<100 {
                        label :: format_to_buffer(buf[..], "%{03}", i)
                        _ = imgui.table_next_column(g)
                        _ = imgui.button(g, label, f32.[-imgui.FLT_MIN, 0.0])
                    }
                    imgui.end_table(g)
                }
            }
            else {
                imgui.text_disabled(g, "(BeginTable isn't ported yet)")
            }
            imgui.end_child(g)
            imgui.pop_style_var(g)
        }

        // Child 3: manual-resize
        imgui.separator_text(g, "Manual-resize")
        {
            help_marker(g, "Drag bottom border to resize. Double-click bottom border to auto-fit to vertical contents.")
            /*
             * if (ImGui::Button("Set Height to 300"))
             *     ImGui::SetNextWindowSize(ImVec2(-FLT_MIN, 300.0f));
             */

            imgui.push_style_color(g, imgui.ImGuiCol.ChildBg, imgui.get_style_color_vec4(g, imgui.ImGuiCol.FrameBg))
            if imgui.begin_child(
                g,
                "ResizableChild",
                f32.[-imgui.FLT_MIN, ref_sz * 8],
                imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_ResizeY
            ) {
                for n in 0..<10 {
                    imgui.text(g, "Line %{04}", n)
                }
            }
            imgui.pop_style_color(g)
            imgui.end_child(g)
        }

        // Child 4: auto-resizing height with a limit
        imgui.separator_text(g, "Auto-resize with constraints")
        {
            imgui.set_next_item_width(g, ref_sz * 7)
            _ = imgui.drag_int(g, "Lines Count", &state.draw_lines, 0.2)
            imgui.set_next_item_width(g, ref_sz * 7)
            _ = imgui.drag_int(g, "Max Height (in Lines)", &state.max_height_in_lines, 0.2)

            imgui.set_next_window_size_constraints(
                g,
                f32.[0.0, ref_sz * 1],
                f32.[imgui.FLT_MAX, ref_sz * cast[f32](state.max_height_in_lines)]
            )
            if imgui.begin_child(
                g,
                "ConstrainedChild",
                f32.[-imgui.FLT_MIN, 0.0],
                imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_AutoResizeY
            ) {
                n : i32 = 0
                loop {
                    imgui.text(g, "Line %{04}", n)
                    n += 1
                }
                while n < state.draw_lines
            }
            imgui.end_child(g)
        }

        imgui.separator_text(g, "Misc/Advanced")

        /*
         * Demonstrate a few extra things
         * - Changing ImGuiCol_ChildBg (which is transparent black in default styles)
         * - Using SetCursorPos() to position child window (the child window is an item from the POV of parent window)
         *   You can also call SetNextWindowPos() to position the child window. The parent window will effectively
         *   layout from this position.
         * - Using ImGui::GetItemRectMin/Max() to query the "item" state (because the child window is an item from
         *   the POV of the parent window). See 'Demo->Querying Status (Edited/Active/Hovered etc.)' for details.
         */
        {
            imgui.set_next_item_width(g, ref_sz * 7)
            _ = imgui.drag_int(g, "Offset X", &state.offset_x, 1.0, -1000, 1000)
            _ = imgui.checkbox(g, "Override ChildBg color", &state.override_bg_color)
            _ = imgui.checkbox_flags(g, "ImGuiChildFlags_Borders", &state.child_flags, imgui.ImGuiChildFlags_Borders)
            _ = imgui.checkbox_flags(
                g,
                "ImGuiChildFlags_AlwaysUseWindowPadding",
                &state.child_flags,
                imgui.ImGuiChildFlags_AlwaysUseWindowPadding
            )
            _ = imgui.checkbox_flags(g, "ImGuiChildFlags_ResizeX", &state.child_flags, imgui.ImGuiChildFlags_ResizeX)
            _ = imgui.checkbox_flags(g, "ImGuiChildFlags_ResizeY", &state.child_flags, imgui.ImGuiChildFlags_ResizeY)
            _ = imgui.checkbox_flags(
                g,
                "ImGuiChildFlags_FrameStyle",
                &state.child_flags,
                imgui.ImGuiChildFlags_FrameStyle
            )
            imgui.same_line(g)
            help_marker(
                g,
                "Style the child window like a framed item: use FrameBg, FrameRounding, FrameBorderSize, FramePadding instead of ChildBg, ChildRounding, ChildBorderSize, WindowPadding."
            )
            if (state.child_flags & imgui.ImGuiChildFlags_FrameStyle) != 0 {
                state.override_bg_color = false
            }

            imgui.set_cursor_pos_x(g, imgui.get_cursor_pos_x(g) + cast[f32](state.offset_x))
            if state.override_bg_color {
                imgui.push_style_color_u32(g, imgui.ImGuiCol.ChildBg, imgui.im_col32(255, 0, 0, 100))
            }
            _ = imgui.begin_child(
                g,
                "Red",
                f32.[ref_sz * 12.0, ref_sz * 6.0],
                state.child_flags,
                imgui.ImGuiWindowFlags_None
            )
            if state.override_bg_color {
                imgui.pop_style_color(g)
            }

            for n in 0..<50 {
                imgui.text(g, "Some test %", n)
            }
            imgui.end_child(g)
            child_is_hovered :: imgui.is_item_hovered(g)
            child_rect_min :: imgui.get_item_rect_min(g)
            child_rect_max :: imgui.get_item_rect_max(g)
            imgui.text(g, "Hovered: %", if child_is_hovered { 1 } else { 0 })
            imgui.text(
                g,
                "Rect of child window is: (%{.0},%{.0}) (%{.0},%{.0})",
                child_rect_min.x,
                child_rect_min.y,
                child_rect_max.x,
                child_rect_max.y
            )
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Widgets Width") {
        imgui_demo_marker(g, 4878, "Layout/Widgets Width")
        _ = imgui.checkbox(g, "Show indented items", &state.show_indented_items)

        /*
         * Use SetNextItemWidth() to set the width of a single upcoming item.
         * Use PushItemWidth()/PopItemWidth() to set the width of a group of items.
         * In real code use you'll probably want to choose width values that are proportional to your font size
         * e.g. Using '20.0f * GetFontSize()' as width instead of '200.0f', etc.
         */

        imgui.text(g, "SetNextItemWidth/PushItemWidth(100)")
        imgui.same_line(g)
        help_marker(g, "Fixed width.")
        imgui.push_item_width(g, 100)
        _ = imgui.drag_float(g, "float##1b", &state.f)
        if state.show_indented_items {
            imgui.indent(g)
            _ = imgui.drag_float(g, "float (indented)##1b", &state.f)
            imgui.unindent(g)
        }
        imgui.pop_item_width(g)

        imgui.text(g, "SetNextItemWidth/PushItemWidth(-100)")
        imgui.same_line(g)
        help_marker(g, "Align to right edge minus 100")
        imgui.push_item_width(g, -100)
        _ = imgui.drag_float(g, "float##2a", &state.f)
        if state.show_indented_items {
            imgui.indent(g)
            _ = imgui.drag_float(g, "float (indented)##2b", &state.f)
            imgui.unindent(g)
        }
        imgui.pop_item_width(g)

        imgui.text(g, "SetNextItemWidth/PushItemWidth(GetContentRegionAvail().x * 0.5f)")
        imgui.same_line(g)
        help_marker(g, "Half of available width.\n(~ right-cursor_pos)\n(works within a column set)")
        imgui.push_item_width(g, imgui.get_content_region_avail(g).x * 0.5)
        _ = imgui.drag_float(g, "float##3a", &state.f)
        if state.show_indented_items {
            imgui.indent(g)
            _ = imgui.drag_float(g, "float (indented)##3b", &state.f)
            imgui.unindent(g)
        }
        imgui.pop_item_width(g)

        imgui.text(g, "SetNextItemWidth/PushItemWidth(-GetContentRegionAvail().x * 0.5f)")
        imgui.same_line(g)
        help_marker(g, "Align to right edge minus half")
        imgui.push_item_width(g, -imgui.get_content_region_avail(g).x * 0.5)
        _ = imgui.drag_float(g, "float##4a", &state.f)
        if state.show_indented_items {
            imgui.indent(g)
            _ = imgui.drag_float(g, "float (indented)##4b", &state.f)
            imgui.unindent(g)
        }
        imgui.pop_item_width(g)

        imgui.text(g, "SetNextItemWidth/PushItemWidth(-Min(GetContentRegionAvail().x * 0.40f, GetFontSize() * 12))")
        imgui.push_item_width(g, -min(imgui.get_font_size(g) * 12, imgui.get_content_region_avail(g).x * 0.40))
        _ = imgui.drag_float(g, "float##5a", &state.f)
        if state.show_indented_items {
            imgui.indent(g)
            _ = imgui.drag_float(g, "float (indented)##5b", &state.f)
            imgui.unindent(g)
        }
        imgui.pop_item_width(g)

        /*
         * Demonstrate using PushItemWidth to surround three items.
         * Calling SetNextItemWidth() before each of them would have the same effect.
         */
        imgui.text(g, "SetNextItemWidth/PushItemWidth(-FLT_MIN)")
        imgui.same_line(g)
        help_marker(g, "Align to right edge")
        imgui.push_item_width(g, -imgui.FLT_MIN)
        _ = imgui.drag_float(g, "##float6a", &state.f)
        if state.show_indented_items {
            imgui.indent(g)
            _ = imgui.drag_float(g, "##float6b (indented)", &state.f)
            imgui.unindent(g)
        }
        imgui.pop_item_width(g)

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Basic Horizontal Layout") {
        imgui_demo_marker(g, 4966, "Layout/Basic Horizontal Layout")
        imgui.text_wrapped(g, "(Use ImGui::SameLine() to keep adding items to the right of the preceding item)")

        // Text
        imgui_demo_marker(g, 4970, "Layout/Basic Horizontal Layout/SameLine")
        imgui.text(g, "Two items: Hello")
        imgui.same_line(g)
        imgui.text_colored(g, f32.[1, 1, 0, 1], "Sailor")

        // Adjust spacing
        imgui.text(g, "More spacing: Hello")
        imgui.same_line(g, 0, 20)
        imgui.text_colored(g, f32.[1, 1, 0, 1], "Sailor")

        // Button
        imgui.align_text_to_frame_padding(g)
        imgui.text(g, "Normal buttons")
        imgui.same_line(g)
        _ = imgui.button(g, "Banana")
        imgui.same_line(g)
        _ = imgui.button(g, "Apple")
        imgui.same_line(g)
        _ = imgui.button(g, "Corniflower")

        // Button
        imgui.text(g, "Small buttons")
        imgui.same_line(g)
        _ = imgui.small_button(g, "Like this one")
        imgui.same_line(g)
        imgui.text(g, "can fit within a text block.")

        // Aligned to arbitrary position. Easy/cheap column.
        imgui_demo_marker(g, 4991, "Layout/Basic Horizontal Layout/SameLine (with offset)")
        imgui.text(g, "Aligned")
        imgui.same_line(g, 150)
        imgui.text(g, "x=150")
        imgui.same_line(g, 300)
        imgui.text(g, "x=300")
        imgui.text(g, "Aligned")
        imgui.same_line(g, 150)
        _ = imgui.small_button(g, "x=150")
        imgui.same_line(g, 300)
        _ = imgui.small_button(g, "x=300")

        // Checkbox
        imgui_demo_marker(g, 5000, "Layout/Basic Horizontal Layout/SameLine (more)")
        _ = imgui.checkbox(g, "My", &state.c1)
        imgui.same_line(g)
        _ = imgui.checkbox(g, "Tailor", &state.c2)
        imgui.same_line(g)
        _ = imgui.checkbox(g, "Is", &state.c3)
        imgui.same_line(g)
        _ = imgui.checkbox(g, "Rich", &state.c4)

        // Various
        imgui.push_item_width(g, imgui.calc_text_size(g, "AAAAAAA").x)
        items :: DEMO_WINDOW_LAYOUT_ITEMS
        _ = imgui.combo_str_array(g, "Combo", &state.item, items[..])
        imgui.same_line(g)
        _ = imgui.slider_float(g, "X", &state.f0, 0.0, 5.0)
        imgui.same_line(g)
        _ = imgui.slider_float(g, "Y", &state.f1, 0.0, 5.0)
        imgui.same_line(g)
        _ = imgui.slider_float(g, "Z", &state.f2, 0.0, 5.0)

        imgui.text(g, "Lists:")
        for i in 0..<4 {
            if i > 0 {
                imgui.same_line(g)
            }
            imgui.push_id_int(g, cast[i32](i))
            _ = imgui.list_box(g, "", &state.selection[i], items[..])
            imgui.pop_id(g)
            // ImGui::SetItemTooltip("ListBox %d hovered", i);
        }
        imgui.pop_item_width(g)

        ref_sz :: imgui.get_text_line_height_with_spacing(g)

        // Dummy
        imgui_demo_marker(g, 5033, "Layout/Basic Horizontal Layout/Dummy")
        button_sz :: f32.[ref_sz * 3.0, ref_sz * 3.0]
        _ = imgui.button(g, "A", button_sz)
        imgui.same_line(g)
        imgui.dummy(g, button_sz)
        imgui.same_line(g)
        _ = imgui.button(g, "B", button_sz)

        /*
         * Manually wrapping
         * (we should eventually provide this as an automatic layout feature, but for now you can do it manually)
         */
        imgui_demo_marker(g, 5041, "Layout/Basic Horizontal Layout/Manual wrapping")
        imgui.text(g, "Manual wrapping:")
        style :: imgui.get_style(g)
        buttons_count :: 20
        window_visible_x2 :: imgui.get_cursor_screen_pos(g).x + imgui.get_content_region_avail(g).x
        for n in 0..<buttons_count {
            imgui.push_id_int(g, cast[i32](n))
            _ = imgui.button(g, "Box", button_sz)
            last_button_x2 :: imgui.get_item_rect_max(g).x
            // Expected position if next button was on same line
            next_button_x2 :: last_button_x2 + style.item_spacing.x + button_sz.x
            if n + 1 < buttons_count && next_button_x2 < window_visible_x2 {
                imgui.same_line(g)
            }
            imgui.pop_id(g)
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Groups") {
        imgui_demo_marker(g, 5062, "Layout/Groups")
        help_marker(
            g,
            "BeginGroup() basically locks the horizontal position for new line. "
                + "EndGroup() bundles the whole group so that you can use \"item\" functions such as "
                + "IsItemHovered()/IsItemActive() or SameLine() etc. on the whole group."
        )
        imgui.begin_group(g)
        {
            imgui.begin_group(g)
            _ = imgui.button(g, "AAA")
            imgui.same_line(g)
            _ = imgui.button(g, "BBB")
            imgui.same_line(g)
            imgui.begin_group(g)
            _ = imgui.button(g, "CCC")
            _ = imgui.button(g, "DDD")
            imgui.end_group(g)
            imgui.same_line(g)
            _ = imgui.button(g, "EEE")
            imgui.end_group(g)
            imgui.set_item_tooltip(g, "First group hovered")
        }
        // Capture the group size and create widgets using the same size
        size :: imgui.get_item_rect_size(g)
        values :: f32.[0.5, 0.20, 0.80, 0.60, 0.25]
        imgui.plot_histogram(g, "##values", &values[0], cast[i32](values.count), 0, "", 0.0, 1.0, size)

        _ = imgui.button(g, "ACTION", f32.[(size.x - imgui.get_style(g).item_spacing.x) * 0.5, size.y])
        imgui.same_line(g)
        _ = imgui.button(g, "REACTION", f32.[(size.x - imgui.get_style(g).item_spacing.x) * 0.5, size.y])
        imgui.end_group(g)
        imgui.same_line(g)

        _ = imgui.button(g, "LEVERAGE\nBUZZWORD", size)
        imgui.same_line(g)

        if imgui.begin_list_box(g, "List", size) {
            _ = imgui.selectable(g, "Selected", true)
            _ = imgui.selectable(g, "Not Selected", false)
            imgui.end_list_box(g)
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Text Baseline Alignment") {
        imgui_demo_marker(g, 5109, "Layout/Text Baseline Alignment")
        {
            imgui.bullet_text(g, "Text baseline:")
            imgui.same_line(g)
            help_marker(
                g,
                "This is testing the vertical alignment that gets applied on text to keep it aligned with widgets. "
                    + "Lines only composed of text or \"small\" widgets use less vertical space than lines with framed widgets."
            )
            imgui.indent(g)

            imgui.text(g, "KO Blahblah")
            imgui.same_line(g)
            _ = imgui.button(g, "Some framed item")
            imgui.same_line(g)
            help_marker(g, "Baseline of button will look misaligned with text..")

            /*
             * If your line starts with text, call AlignTextToFramePadding() to align text to upcoming widgets.
             * (because we don't know what's coming after the Text() statement, we need to move the text baseline
             * down by FramePadding.y ahead of time)
             */
            imgui.align_text_to_frame_padding(g)
            imgui.text(g, "OK Blahblah")
            imgui.same_line(g)
            _ = imgui.button(g, "Some framed item##2")
            imgui.same_line(g)
            help_marker(g, "We call AlignTextToFramePadding() to vertically align the text baseline by +FramePadding.y")

            // SmallButton() uses the same vertical padding as Text
            _ = imgui.button(g, "TEST##1")
            imgui.same_line(g)
            imgui.text(g, "TEST")
            imgui.same_line(g)
            _ = imgui.small_button(g, "TEST##2")

            // If your line starts with text, call AlignTextToFramePadding() to align text to upcoming widgets.
            imgui.align_text_to_frame_padding(g)
            imgui.text(g, "Text aligned to framed item")
            imgui.same_line(g)
            _ = imgui.button(g, "Item##1")
            imgui.same_line(g)
            imgui.text(g, "Item")
            imgui.same_line(g)
            _ = imgui.small_button(g, "Item##2")
            imgui.same_line(g)
            _ = imgui.button(g, "Item##3")

            imgui.unindent(g)
        }

        imgui.spacing(g)

        {
            imgui.bullet_text(g, "Multi-line text:")
            imgui.indent(g)
            imgui.text(g, "One\nTwo\nThree")
            imgui.same_line(g)
            imgui.text(g, "Hello\nWorld")
            imgui.same_line(g)
            imgui.text(g, "Banana")

            imgui.text(g, "Banana")
            imgui.same_line(g)
            imgui.text(g, "Hello\nWorld")
            imgui.same_line(g)
            imgui.text(g, "One\nTwo\nThree")

            _ = imgui.button(g, "HOP##1")
            imgui.same_line(g)
            imgui.text(g, "Banana")
            imgui.same_line(g)
            imgui.text(g, "Hello\nWorld")
            imgui.same_line(g)
            imgui.text(g, "Banana")

            _ = imgui.button(g, "HOP##2")
            imgui.same_line(g)
            imgui.text(g, "Hello\nWorld")
            imgui.same_line(g)
            imgui.text(g, "Banana")
            imgui.unindent(g)
        }

        imgui.spacing(g)

        {
            imgui.bullet_text(g, "Misc items:")
            imgui.indent(g)

            // SmallButton() sets FramePadding to zero. Text baseline is aligned to match baseline of previous Button.
            _ = imgui.button(g, "120x120", f32.[120, 120])
            imgui.same_line(g)
            _ = imgui.button(g, "80x80", f32.[80, 80])
            imgui.same_line(g)
            _ = imgui.button(g, "Button()")
            imgui.same_line(g)
            _ = imgui.small_button(g, "SmallButton()")

            /*
             * Tree
             * (here the node appears after a button and has odd intent, so we use ImGuiTreeNodeFlags_DrawLinesNone to
             * disable hierarchy outline)
             */
            spacing :: imgui.get_style(g).item_inner_spacing.x
            // Will make line higher
            _ = imgui.button(g, "Button##1")
            imgui.same_line(g, 0.0, spacing)
            if imgui.tree_node_ex(g, "Node##1", imgui.ImGuiTreeNodeFlags_DrawLinesNone) {
                // Placeholder tree data
                for i in 0..<6 {
                    imgui.bullet_text(g, "Item %..", i)
                }
                imgui.tree_pop(g)
            }

            // Large padding
            padding :: cast[f32](cast[i32](imgui.get_font_size(g) * 1.20))
            imgui.push_style_var_y(g, imgui.ImGuiStyleVar.FramePadding, padding)
            _ = imgui.button(g, "Button##2")
            imgui.pop_style_var(g)
            imgui.same_line(g, 0.0, spacing)
            if imgui.tree_node_ex(g, "Node##2", imgui.ImGuiTreeNodeFlags_DrawLinesNone) {
                imgui.tree_pop(g)
            }

            /*
             * Vertically align text node a bit lower so it'll be vertically centered with upcoming widget.
             * Otherwise you can use SmallButton() (smaller fit).
             */
            imgui.align_text_to_frame_padding(g)

            /*
             * Common mistake to avoid: if we want to SameLine after TreeNode we need to do it before we add
             * other contents "inside" the node.
             */
            node_open :: imgui.tree_node(g, "Node##3")
            imgui.same_line(g, 0.0, spacing)
            _ = imgui.button(g, "Button##3")
            if node_open {
                // Placeholder tree data
                for i in 0..<6 {
                    imgui.bullet_text(g, "Item %..", i)
                }
                imgui.tree_pop(g)
            }

            // Bullet
            _ = imgui.button(g, "Button##4")
            imgui.same_line(g, 0.0, spacing)
            imgui.bullet_text(g, "Bullet text")

            imgui.align_text_to_frame_padding(g)
            imgui.bullet_text(g, "Node")
            imgui.same_line(g, 0.0, spacing)
            _ = imgui.button(g, "Button##5")
            imgui.unindent(g)
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Scrolling") {
        imgui_demo_marker(g, 5237, "Layout/Scrolling/Vertical")
        // Vertical scroll functions
        help_marker(g, "Use SetScrollHereY() or SetScrollFromPosY() to scroll to a given vertical position.")

        _ = imgui.checkbox(g, "Decoration", &state.enable_extra_decorations)

        imgui.push_item_width(g, imgui.get_font_size(g) * 10)
        state.enable_track |= imgui.drag_int(g, "##item", &state.track_item, 0.25, 0, 99, "Item = %")
        imgui.same_line(g)
        _ = imgui.checkbox(g, "Track", &state.enable_track)

        scroll_to_off := imgui.drag_float(g, "##off", &state.scroll_to_off_px, 1.00, 0, imgui.FLT_MAX, "+%{.0} px")
        imgui.same_line(g)
        scroll_to_off |= imgui.button(g, "Scroll Offset")

        scroll_to_pos := imgui.drag_float(
            g,
            "##pos",
            &state.scroll_to_pos_px,
            1.00,
            -10,
            imgui.FLT_MAX,
            "X/Y = %{.0} px"
        )
        imgui.same_line(g)
        scroll_to_pos |= imgui.button(g, "Scroll To Pos")
        imgui.pop_item_width(g)

        if scroll_to_off || scroll_to_pos {
            state.enable_track = false
        }

        style :: imgui.get_style(g)
        child_w := (imgui.get_content_region_avail(g).x - 4 * style.item_spacing.x) / 5
        if child_w < 1.0 {
            child_w = 1.0
        }
        imgui.push_id(g, "##VerticalScrolling")
        for i in 0..<5 {
            if i > 0 {
                imgui.same_line(g)
            }
            imgui.begin_group(g)
            names :: DEMO_WINDOW_LAYOUT_VERTICAL_NAMES
            imgui.text_unformatted(g, names[i])

            child_flags : imgui.ImGuiWindowFlags : if state.enable_extra_decorations {
                imgui.ImGuiWindowFlags_MenuBar
            }
            else {
                0
            }
            child_id :: imgui.get_id_ptr(g, cast[rawptr](cast[uintptr](i)))
            child_is_visible :: imgui.begin_child_id(
                g,
                child_id,
                f32.[child_w, 200.0],
                imgui.ImGuiChildFlags_Borders,
                child_flags
            )
            // Until Widgets: Menus is ported
            if imgui.WIDGETS_MENU_PORTED {
                if imgui.begin_menu_bar(g) {
                    imgui.text_unformatted(g, "abc")
                    imgui.end_menu_bar(g)
                }
            }
            if scroll_to_off {
                imgui.set_scroll_y(g, state.scroll_to_off_px)
            }
            if scroll_to_pos {
                imgui.set_scroll_from_pos_y(
                    g,
                    imgui.get_cursor_start_pos(g).y + state.scroll_to_pos_px,
                    cast[f32](i) * 0.25
                )
            }
            // Avoid calling SetScrollHereY when running with culled items
            if child_is_visible {
                for item in 0..<100 {
                    if state.enable_track && item == state.track_item {
                        imgui.text_colored(g, f32.[1, 1, 0, 1], "Item %", item)
                        // 0.0f:top, 0.5f:center, 1.0f:bottom
                        imgui.set_scroll_here_y(g, cast[f32](i) * 0.25)
                    }
                    else {
                        imgui.text(g, "Item %", item)
                    }
                }
            }
            scroll_y :: imgui.get_scroll_y(g)
            scroll_max_y :: imgui.get_scroll_max_y(g)
            imgui.end_child(g)
            imgui.text(g, "%{.0}/%{.0}", scroll_y, scroll_max_y)
            imgui.end_group(g)
        }
        imgui.pop_id(g)

        // Horizontal scroll functions
        imgui_demo_marker(g, 5314, "Layout/Scrolling/Horizontal")
        imgui.spacing(g)
        help_marker(
            g,
            "Use SetScrollHereX() or SetScrollFromPosX() to scroll to a given horizontal position.\n\n"
                + "Because the clipping rectangle of most window hides half worth of WindowPadding on the "
                + "left/right, using SetScrollFromPosX(+1) will usually result in clipped text whereas the "
                + "equivalent SetScrollFromPosY(+1) wouldn't."
        )
        imgui.push_id(g, "##HorizontalScrolling")
        for i in 0..<5 {
            child_height :: imgui.get_text_line_height(g) + style.scrollbar_size + style.window_padding.y * 2.0
            child_flags :: imgui.ImGuiWindowFlags_HorizontalScrollbar
                | (if state.enable_extra_decorations { imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar } else { 0 })
            child_id :: imgui.get_id_ptr(g, cast[rawptr](cast[uintptr](i)))
            child_is_visible :: imgui.begin_child_id(
                g,
                child_id,
                f32.[-100, child_height],
                imgui.ImGuiChildFlags_Borders,
                child_flags
            )
            if scroll_to_off {
                imgui.set_scroll_x(g, state.scroll_to_off_px)
            }
            if scroll_to_pos {
                imgui.set_scroll_from_pos_x(
                    g,
                    imgui.get_cursor_start_pos(g).x + state.scroll_to_pos_px,
                    cast[f32](i) * 0.25
                )
            }
            // Avoid calling SetScrollHereY when running with culled items
            if child_is_visible {
                for item in 0..<100 {
                    if item > 0 {
                        imgui.same_line(g)
                    }
                    if state.enable_track && item == state.track_item {
                        imgui.text_colored(g, f32.[1, 1, 0, 1], "Item %", item)
                        // 0.0f:left, 0.5f:center, 1.0f:right
                        imgui.set_scroll_here_x(g, cast[f32](i) * 0.25)
                    }
                    else {
                        imgui.text(g, "Item %", item)
                    }
                }
            }
            scroll_x :: imgui.get_scroll_x(g)
            scroll_max_x :: imgui.get_scroll_max_x(g)
            imgui.end_child(g)
            imgui.same_line(g)
            names :: DEMO_WINDOW_LAYOUT_HORIZONTAL_NAMES
            imgui.text(g, "%\n%{.0}/%{.0}", names[i], scroll_x, scroll_max_x)
            imgui.spacing(g)
        }
        imgui.pop_id(g)

        // Miscellaneous Horizontal Scrolling Demo
        imgui_demo_marker(g, 5360, "Layout/Scrolling/Horizontal (more)")
        help_marker(
            g,
            "Horizontal scrolling for a window is enabled via the ImGuiWindowFlags_HorizontalScrollbar flag.\n\n"
                + "You may want to also explicitly specify content width by using SetNextWindowContentWidth() before Begin()."
        )
        _ = imgui.slider_int(g, "Lines", &state.lines, 1, 15)
        imgui.push_style_var_float(g, imgui.ImGuiStyleVar.FrameRounding, 3.0)
        imgui.push_style_var(g, imgui.ImGuiStyleVar.FramePadding, f32.[2.0, 1.0])
        scrolling_child_size :: f32.[0, imgui.get_frame_height_with_spacing(g) * 7 + 30]
        _ = imgui.begin_child(
            g,
            "scrolling",
            scrolling_child_size,
            imgui.ImGuiChildFlags_Borders,
            imgui.ImGuiWindowFlags_HorizontalScrollbar
        )
        line : i32 = 0
        loop {
            /*
             * Display random stuff. For the sake of this trivial demo we are using basic Button() + SameLine()
             * If you want to create your own time line for a real application you may be better off manipulating
             * the cursor position yourself, aka using SetCursorPos/SetCursorScreenPos to position the widgets
             * yourself. You may also want to use the lower-level ImDrawList API.
             */
            num_buttons :: 10 + (if (line & 1) != 0 { line * 9 } else { line * 3 })
            base_w :: imgui.get_font_size(g) * 3
            num_buf : u8[16]
            n : i32 = 0
            loop {
                if n > 0 {
                    imgui.same_line(g)
                }
                imgui.push_id_int(g, n + line * 1000)
                number :: format_to_buffer(num_buf[..], "%", n)
                label :: if n % 15 == 0 {
                    "FizzBuzz"
                }
                else if n % 3 == 0 {
                    "Fizz"
                }
                else if n % 5 == 0 {
                    "Buzz"
                }
                else {
                    number
                }
                hue :: cast[f32](n) * 0.05
                imgui.push_style_color(g, imgui.ImGuiCol.Button, imgui.color_hsv(hue, 0.6, 0.6).value)
                imgui.push_style_color(g, imgui.ImGuiCol.ButtonHovered, imgui.color_hsv(hue, 0.7, 0.7).value)
                imgui.push_style_color(g, imgui.ImGuiCol.ButtonActive, imgui.color_hsv(hue, 0.8, 0.8).value)
                _ = imgui.button(g, label, f32.[base_w + math.sin(cast[f32](line + n)) * base_w * 0.5, 0.0])
                imgui.pop_style_color(g, 3)
                imgui.pop_id(g)
                n += 1
            }
            while n < num_buttons
            line += 1
        }
        while line < state.lines
        scroll_x :: imgui.get_scroll_x(g)
        scroll_max_x :: imgui.get_scroll_max_x(g)
        imgui.end_child(g)
        imgui.pop_style_var(g, 2)
        scroll_x_delta : f32 = 0.0
        _ = imgui.small_button(g, "<<")
        if imgui.is_item_active(g) {
            scroll_x_delta = -imgui.get_io(g).delta_time * 1000.0
        }
        imgui.same_line(g)
        imgui.text(g, "Scroll from code")
        imgui.same_line(g)
        _ = imgui.small_button(g, ">>")
        if imgui.is_item_active(g) {
            scroll_x_delta = +imgui.get_io(g).delta_time * 1000.0
        }
        imgui.same_line(g)
        imgui.text(g, "%{.0}/%{.0}", scroll_x, scroll_max_x)
        if scroll_x_delta != 0.0 {
            /*
             * Demonstrate a trick: you can use Begin to set yourself in the context of another window
             * (here we are already out of your child window)
             */
            _ = imgui.begin_child(g, "scrolling")
            imgui.set_scroll_x(g, imgui.get_scroll_x(g) + scroll_x_delta)
            imgui.end_child(g)
        }
        imgui.spacing(g)

        _ = imgui.checkbox(
            g,
            "Show Horizontal contents size demo window",
            &state.show_horizontal_contents_size_demo_window
        )

        if state.show_horizontal_contents_size_demo_window {
            if state.explicit_content_size {
                imgui.set_next_window_content_size(g, f32.[state.contents_size_x, 0.0])
            }
            _ = imgui.begin(
                g,
                "Horizontal contents size demo window",
                &state.show_horizontal_contents_size_demo_window,
                if state.show_h_scrollbar { imgui.ImGuiWindowFlags_HorizontalScrollbar } else { 0 }
            )
            imgui_demo_marker(g, 5436, "Layout/Scrolling/Horizontal contents size demo window")
            imgui.push_style_var(g, imgui.ImGuiStyleVar.ItemSpacing, f32.[2, 0])
            imgui.push_style_var(g, imgui.ImGuiStyleVar.FramePadding, f32.[2, 0])
            help_marker(
                g,
                "Test how different widgets react and impact the work rectangle growing when horizontal scrolling is enabled.\n\n"
                    + "Use 'Metrics->Tools->Show windows rectangles' to visualize rectangles."
            )
            _ = imgui.checkbox(g, "H-scrollbar", &state.show_h_scrollbar)
            // Will grow contents size (unless explicitly overwritten)
            _ = imgui.checkbox(g, "Button", &state.show_button)
            // Will grow contents size and display highlight over full width
            _ = imgui.checkbox(g, "Tree nodes", &state.show_tree_nodes)
            // Will grow and use contents size
            _ = imgui.checkbox(g, "Text wrapped", &state.show_text_wrapped)
            // Will use contents size
            _ = imgui.checkbox(g, "Columns", &state.show_columns)
            // Will use contents size
            _ = imgui.checkbox(g, "Tab bar", &state.show_tab_bar)
            // Will grow and use contents size
            _ = imgui.checkbox(g, "Child", &state.show_child)
            _ = imgui.checkbox(g, "Explicit content size", &state.explicit_content_size)
            imgui.text(
                g,
                "Scroll %{.1}/%{.1} %{.1}/%{.1}",
                imgui.get_scroll_x(g),
                imgui.get_scroll_max_x(g),
                imgui.get_scroll_y(g),
                imgui.get_scroll_max_y(g)
            )
            if state.explicit_content_size {
                imgui.same_line(g)
                imgui.set_next_item_width(g, imgui.calc_text_size(g, "123456").x)
                _ = imgui.drag_float(g, "##csx", &state.contents_size_x)
                p :: imgui.get_cursor_screen_pos(g)
                imgui.draw_list_add_rect_filled(
                    imgui.get_window_draw_list(g),
                    p,
                    f32.[p.x + 10, p.y + 10],
                    imgui.IM_COL32_WHITE
                )
                imgui.draw_list_add_rect_filled(
                    imgui.get_window_draw_list(g),
                    f32.[p.x + state.contents_size_x - 10, p.y],
                    f32.[p.x + state.contents_size_x, p.y + 10],
                    imgui.IM_COL32_WHITE
                )
                imgui.dummy(g, f32.[0, 10])
            }
            imgui.pop_style_var(g, 2)
            imgui.separator(g)
            if state.show_button {
                _ = imgui.button(g, "this is a 300-wide button", f32.[300, 0])
            }
            if state.show_tree_nodes {
                open := true
                if imgui.tree_node(g, "this is a tree node") {
                    if imgui.tree_node(g, "another one of those tree node...") {
                        imgui.text(g, "Some tree contents")
                        imgui.tree_pop(g)
                    }
                    imgui.tree_pop(g)
                }
                _ = imgui.collapsing_header_bool_ptr(g, "CollapsingHeader", &open)
            }
            if state.show_text_wrapped {
                imgui.text_wrapped(g, "This text should automatically wrap on the edge of the work rectangle.")
            }
            if state.show_columns {
                imgui.text(g, "Tables:")
                // Until Tables are ported
                if imgui.TABLES_MAIN_PORTED {
                    if imgui.begin_table(g, "table", 4, imgui.ImGuiTableFlags_Borders, f32.[0, 0], 0.0) {
                        for n in 0..<4 {
                            _ = imgui.table_next_column(g)
                            imgui.text(g, "Width %{.2}", imgui.get_content_region_avail(g).x)
                        }
                        imgui.end_table(g)
                    }
                }
                else {
                    imgui.text_disabled(g, "(BeginTable isn't ported yet)")
                }
                imgui.text(g, "Columns:")
                // Until Tables: Legacy Columns is ported
                if imgui.TABLES_LEGACY_COLUMNS_PORTED {
                    imgui.columns(g, 4, "", true)
                    for n in 0..<4 {
                        imgui.text(g, "Width %{.2}", imgui.get_column_width(g, -1))
                        imgui.next_column(g)
                    }
                    imgui.columns(g, 1, "", true)
                }
                else {
                    imgui.text_disabled(g, "(Columns isn't ported yet)")
                }
            }
            // Until Widgets: Tab Bars and Tab Items are ported
            if imgui.WIDGETS_TAB_BAR_PORTED && imgui.WIDGETS_TAB_ITEM_PORTED {
                if state.show_tab_bar && imgui.begin_tab_bar(g, "Hello", 0) {
                    /*
                     * Upstream passes NULL for p_open, so the tabs have no close button; the stub's p_open isn't
                     * optional yet, so each gets a bool that stays true
                     */
                    tab_open := true
                    if imgui.begin_tab_item(g, "OneOneOne", &tab_open, 0) {
                        imgui.end_tab_item(g)
                    }
                    if imgui.begin_tab_item(g, "TwoTwoTwo", &tab_open, 0) {
                        imgui.end_tab_item(g)
                    }
                    if imgui.begin_tab_item(g, "ThreeThreeThree", &tab_open, 0) {
                        imgui.end_tab_item(g)
                    }
                    if imgui.begin_tab_item(g, "FourFourFour", &tab_open, 0) {
                        imgui.end_tab_item(g)
                    }
                    imgui.end_tab_bar(g)
                }
            }
            else if state.show_tab_bar {
                imgui.text_disabled(g, "(BeginTabBar isn't ported yet)")
            }
            if state.show_child {
                _ = imgui.begin_child(g, "child", f32.[0, 0], imgui.ImGuiChildFlags_Borders)
                imgui.end_child(g)
            }
            imgui.end(g)
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Text Clipping") {
        imgui_demo_marker(g, 5527, "Layout/Text Clipping")
        _ = imgui.drag_float2(g, "size", &state.size, 0.5, 1.0, 200.0, "%{.0}")
        imgui.text_wrapped(g, "(Click and drag to scroll)")

        help_marker(
            g,
            "(Left) Using ImGui::PushClipRect():\n"
                + "Will alter ImGui hit-testing logic + ImDrawList rendering.\n"
                + "(use this if you want your clipping rectangle to affect interactions)\n\n"
                + "(Center) Using ImDrawList::PushClipRect():\n"
                + "Will alter ImDrawList rendering only.\n"
                + "(use this as a shortcut if you are only using ImDrawList calls)\n\n"
                + "(Right) Using ImDrawList::AddText() with a fine ClipRect:\n"
                + "Will alter only this specific ImDrawList::AddText() rendering.\n"
                + "This is often used internally to avoid altering the clipping rectangle and minimize draw calls."
        )

        for n in 0..<3 {
            if n > 0 {
                imgui.same_line(g)
            }

            imgui.push_id_int(g, cast[i32](n))
            _ = imgui.invisible_button(g, "##canvas", state.size)
            if imgui.is_item_active(g) && imgui.is_mouse_dragging(g, .Left) {
                state.offset.x += imgui.get_io(g).mouse_delta.x
                state.offset.y += imgui.get_io(g).mouse_delta.y
            }
            imgui.pop_id(g)
            // Skip rendering as ImDrawList elements are not clipped.
            if !imgui.is_item_visible(g) {
                continue
            }

            p0 :: imgui.get_item_rect_min(g)
            p1 :: imgui.get_item_rect_max(g)
            text_str :: "Line 1 hello\nLine 2 clip me!"
            text_pos :: f32.[p0.x + state.offset.x, p0.y + state.offset.y]
            draw_list :: imgui.get_window_draw_list(g)
            if n == 0 {
                imgui.push_clip_rect(g, p0, p1, true)
                imgui.draw_list_add_rect_filled(draw_list, p0, p1, imgui.im_col32(90, 90, 120, 255))
                imgui.draw_list_add_text(draw_list, text_pos, imgui.IM_COL32_WHITE, text_str)
                imgui.pop_clip_rect(g)
            }
            else if n == 1 {
                imgui.draw_list_push_clip_rect(draw_list, p0, p1, true)
                imgui.draw_list_add_rect_filled(draw_list, p0, p1, imgui.im_col32(90, 90, 120, 255))
                imgui.draw_list_add_text(draw_list, text_pos, imgui.IM_COL32_WHITE, text_str)
                imgui.draw_list_pop_clip_rect(draw_list)
            }
            else if n == 2 {
                // AddText() takes a ImVec4* here so let's convert.
                clip_rect :: f32.[p0.x, p0.y, p1.x, p1.y]
                imgui.draw_list_add_rect_filled(draw_list, p0, p1, imgui.im_col32(90, 90, 120, 255))
                imgui.draw_list_add_text_font(
                    draw_list,
                    imgui.get_font(g),
                    imgui.get_font_size(g),
                    text_pos,
                    imgui.IM_COL32_WHITE,
                    text_str,
                    0.0,
                    &clip_rect
                )
            }
        }

        imgui.tree_pop(g)
    }

    if imgui.tree_node(g, "Overlap Mode") {
        imgui_demo_marker(g, 5592, "Layout/Overlap Mode")

        help_marker(
            g,
            "Hit-testing is by default performed in item submission order, which generally is perceived as 'back-to-front'.\n\n"
                + "By using SetNextItemAllowOverlap() you can notify that an item may be overlapped by another. "
                + "Doing so alters the hovering logic: items using AllowOverlap mode requires an extra frame to accept hovered state."
        )
        _ = imgui.checkbox(g, "Enable AllowOverlap", &state.enable_allow_overlap)

        button1_pos :: imgui.get_cursor_screen_pos(g)
        button2_pos :: f32.[button1_pos.x + 50.0, button1_pos.y + 50.0]
        if state.enable_allow_overlap {
            imgui.set_next_item_allow_overlap(g)
        }
        _ = imgui.button(g, "Button 1", f32.[80, 80])
        imgui.set_cursor_screen_pos(g, button2_pos)
        _ = imgui.button(g, "Button 2", f32.[80, 80])

        /*
         * This is typically used with width-spanning items.
         * (note that Selectable() has a dedicated flag ImGuiSelectableFlags_AllowOverlap, which is a shortcut
         * for using SetNextItemAllowOverlap(). For demo purpose we use SetNextItemAllowOverlap() here.)
         */
        if state.enable_allow_overlap {
            imgui.set_next_item_allow_overlap(g)
        }
        _ = imgui.selectable(g, "Some Selectable", false)
        imgui.same_line(g)
        _ = imgui.small_button(g, "++")

        imgui.tree_pop(g)
    }
}
