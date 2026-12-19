package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowTables().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_TABLES_PORTED :: false

// [SECTION] DemoWindowTables()

demo_window_tables :: fn(g : ptr[mut imgui.ImGuiContext]) {
    imgui.not_ported("DemoWindowTables isn't ported")
}
