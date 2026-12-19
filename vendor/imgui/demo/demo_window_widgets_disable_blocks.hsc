package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsDisableBlocks().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_DISABLE_BLOCKS_PORTED :: true

// [SECTION] DemoWindowWidgetsDisableBlocks()

demo_window_widgets_disable_blocks :: fn(g : ptr[mut imgui.ImGuiContext], demo_data : ptr[mut ImGuiDemoWindowData]) {
    if imgui.tree_node(g, "Disable Blocks") {
        imgui_demo_marker(g, 1710, "Widgets/Disable Blocks")
        _ = imgui.checkbox(g, "Disable entire section above", &demo_data.disable_sections)
        imgui.same_line(g)
        help_marker(g, "Demonstrate using BeginDisabled()/EndDisabled() across other sections.")
        imgui.tree_pop(g)
    }
}
