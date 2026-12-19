package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsListBoxes().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_LIST_BOXES_PORTED :: true

// [SECTION] DemoWindowWidgetsListBoxes()

/** DemoWindowWidgetsListBoxes's statics. */
DemoWindowWidgetsListBoxesState :: struct {
    /** Here we store our selected data as an index. */
    item_selected_idx : i32,
    item_highlight : bool,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_list_boxes_state :: fn(state : ptr[mut DemoWindowWidgetsListBoxesState]) {}

demo_window_widgets_list_boxes :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsListBoxesState]
) {
    if imgui.tree_node(g, "List Boxes") {
        imgui_demo_marker(g, 2039, "Widgets/List Boxes")
        /*
         * BeginListBox() is essentially a thin wrapper around BeginChild()/EndChild()
         * using the ImGuiChildFlags_FrameStyle flag for stylistic changes + displaying a label.
         * You may be tempted to simply use BeginChild() directly. However note that BeginChild() requires EndChild()
         * to always be called (inconsistent with BeginListBox()/EndListBox()).
         */

        /*
         * Using the generic BeginListBox() API, you have full control over how to display the combo contents.
         * (your selection data could be an index, a pointer to the object, an id for the object, a flag intrusively
         * stored in the object itself, etc.)
         */
        items :: string.[
            "AAAA",
            "BBBB",
            "CCCC",
            "DDDD",
            "EEEE",
            "FFFF",
            "GGGG",
            "HHHH",
            "IIII",
            "JJJJ",
            "KKKK",
            "LLLLLLL",
            "MMMM",
            "OOOOOOO"
        ]

        // Here we store our highlighted data as an index.
        item_highlighted_idx : i32 = -1
        _ = imgui.checkbox(g, "Highlight hovered item in second listbox", &state.item_highlight)

        if imgui.begin_list_box(g, "listbox 1") {
            for n in 0..<items.count {
                is_selected :: state.item_selected_idx == cast[i32](n)
                if imgui.selectable(g, items[n], is_selected) {
                    state.item_selected_idx = cast[i32](n)
                }

                if state.item_highlight && imgui.is_item_hovered(g) {
                    item_highlighted_idx = cast[i32](n)
                }

                // Set the initial focus when opening the combo (scrolling + keyboard navigation focus)
                if is_selected {
                    imgui.set_item_default_focus(g)
                }
            }
            imgui.end_list_box(g)
        }
        imgui.same_line(g)
        help_marker(g, "Here we are sharing selection state between both boxes.")

        // Custom size: use all width, 5 items tall
        imgui.text(g, "Full-width:")
        if imgui.begin_list_box(
            g,
            "##listbox 2",
            f32.[-imgui.FLT_MIN, 5 * imgui.get_text_line_height_with_spacing(g)]
        ) {
            for n in 0..<items.count {
                is_selected :: state.item_selected_idx == cast[i32](n)
                flags : imgui.ImGuiSelectableFlags = if item_highlighted_idx == cast[i32](n) {
                    imgui.ImGuiSelectableFlags_Highlight
                }
                else {
                    0
                }
                if imgui.selectable(g, items[n], is_selected, flags) {
                    state.item_selected_idx = cast[i32](n)
                }

                // Set the initial focus when opening the combo (scrolling + keyboard navigation focus)
                if is_selected {
                    imgui.set_item_default_focus(g)
                }
            }
            imgui.end_list_box(g)
        }

        imgui.tree_pop(g)
    }
}
