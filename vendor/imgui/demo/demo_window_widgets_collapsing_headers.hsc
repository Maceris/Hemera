package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsCollapsingHeaders().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_COLLAPSING_HEADERS_PORTED :: true

// [SECTION] DemoWindowWidgetsCollapsingHeaders()

/** DemoWindowWidgetsCollapsingHeaders's statics. */
DemoWindowWidgetsCollapsingHeadersState :: struct {
    closable_group : bool = true,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_collapsing_headers_state :: fn(state : ptr[mut DemoWindowWidgetsCollapsingHeadersState]) {}

demo_window_widgets_collapsing_headers :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsCollapsingHeadersState]
) {
    if imgui.tree_node(g, "Collapsing Headers") {
        imgui_demo_marker(g, 1241, "Widgets/Collapsing Headers")
        _ = imgui.checkbox(g, "Show 2nd header", &state.closable_group)
        if imgui.collapsing_header(g, "Header", imgui.ImGuiTreeNodeFlags_None) {
            // Upstream prints the bool with %d
            imgui.text(g, "IsItemHovered: %", if imgui.is_item_hovered(g) { 1 } else { 0 })
            for i in 0..<5 {
                imgui.text(g, "Some content %", i)
            }
        }
        if imgui.collapsing_header_bool_ptr(g, "Header with a close button", &state.closable_group) {
            imgui.text(g, "IsItemHovered: %", if imgui.is_item_hovered(g) { 1 } else { 0 })
            for i in 0..<5 {
                imgui.text(g, "More content %", i)
            }
        }
        /*
         * if (ImGui::CollapsingHeader("Header with a bullet", ImGuiTreeNodeFlags_Bullet))
         *  ImGui::Text("IsItemHovered: %d", ImGui::IsItemHovered());
         */
        imgui.tree_pop(g)
    }
}
