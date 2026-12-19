package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section User Guide / ShowUserGuide().
 */

/** Whether all of this section is ported. */
DEMO_USER_GUIDE_PORTED :: false

// [SECTION] User Guide / ShowUserGuide()

show_user_guide :: fn(g : ptr[mut imgui.ImGuiContext]) {
    imgui.not_ported("ImGui::ShowUserGuide isn't ported")
}
