package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Custom Rendering using ImDrawList API / ShowExampleAppCustomRendering().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_CUSTOM_RENDERING_PORTED :: false

// [SECTION] Example App: Custom Rendering using ImDrawList API / ShowExampleAppCustomRendering()

show_example_app_custom_rendering :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppCustomRendering isn't ported")
}
