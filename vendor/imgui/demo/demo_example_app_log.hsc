package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Debug Log / ShowExampleAppLog().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_LOG_PORTED :: false

// [SECTION] Example App: Debug Log / ShowExampleAppLog()

show_example_app_log :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppLog isn't ported")
}
