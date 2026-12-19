package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Simple Layout / ShowExampleAppLayout().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_LAYOUT_PORTED :: false

// [SECTION] Example App: Simple Layout / ShowExampleAppLayout()

show_example_app_layout :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppLayout isn't ported")
}
