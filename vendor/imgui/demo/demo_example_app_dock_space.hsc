package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Docking, DockSpace / ShowExampleAppDockSpace().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_DOCK_SPACE_PORTED :: false

// [SECTION] Example App: Docking, DockSpace / ShowExampleAppDockSpace()

show_example_app_dock_space :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppDockSpace isn't ported")
}
