package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Simple Layout / ShowExampleAppLayout().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_LAYOUT_PORTED :: true

// [SECTION] Example App: Simple Layout / ShowExampleAppLayout()

/** ShowExampleAppLayout's statics. */
ShowExampleAppLayoutState :: struct {
    selected : i32,
}

// Demonstrate create a window with multiple child windows.
show_example_app_layout :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppLayoutState],
    p_open : ptr[mut bool]
) {
    imgui.set_next_window_size(g, f32.[500, 440], imgui.ImGuiCond.FirstUseEver)
    if imgui.begin(g, "Example: Simple layout", p_open, imgui.ImGuiWindowFlags_MenuBar) {
        imgui_demo_marker(g, 9886, "Examples/Simple layout")
        if imgui.begin_menu_bar(g) {
            if imgui.begin_menu(g, "File") {
                if imgui.menu_item(g, "Close", "Ctrl+W") {
                    p_open^ = false
                }
                imgui.end_menu(g)
            }
            imgui.end_menu_bar(g)
        }

        // Left
        {
            _ = imgui.begin_child(
                g,
                "left pane",
                f32.[150, 0],
                imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_ResizeX
            )
            for i in cast[i32](0)..<100 {
                label_buf : u8[128]
                label :: format_to_buffer(label_buf[..], "MyObject %", i)
                if imgui.selectable(g, label, state.selected == i, imgui.ImGuiSelectableFlags_SelectOnNav) {
                    state.selected = i
                }
            }
            imgui.end_child(g)
        }
        imgui.same_line(g)

        // Right
        {
            imgui.begin_group(g)
            // Leave room for 1 line below us
            _ = imgui.begin_child(g, "item view", f32.[0, -imgui.get_frame_height_with_spacing(g)])
            imgui.text(g, "MyObject: %", state.selected)
            imgui.separator(g)
            if imgui.begin_tab_bar(g, "##Tabs", imgui.ImGuiTabBarFlags_None) {
                if imgui.begin_tab_item(g, "Description") {
                    imgui.text_wrapped(
                        g,
                        "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. "
                    )
                    imgui.end_tab_item(g)
                }
                if imgui.begin_tab_item(g, "Details") {
                    imgui.text(g, "ID: 0123456789")
                    imgui.end_tab_item(g)
                }
                imgui.end_tab_bar(g)
            }
            imgui.end_child(g)
            if imgui.button(g, "Revert") {}
            imgui.same_line(g)
            if imgui.button(g, "Save") {}
            imgui.end_group(g)
        }
    }
    imgui.end(g)
}
