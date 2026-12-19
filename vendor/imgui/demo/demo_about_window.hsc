package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section About Window / ShowAboutWindow().
 */

/** Whether all of this section is ported. */
DEMO_ABOUT_WINDOW_PORTED :: false

// [SECTION] About Window / ShowAboutWindow()

show_about_window :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ImGui::ShowAboutWindow isn't ported")
}
