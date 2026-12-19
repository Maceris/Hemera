package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Manipulating window titles / ShowExampleAppWindowTitles().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_WINDOW_TITLES_PORTED :: false

// [SECTION] Example App: Manipulating window titles / ShowExampleAppWindowTitles()

show_example_app_window_titles :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppWindowTitles isn't ported")
}
