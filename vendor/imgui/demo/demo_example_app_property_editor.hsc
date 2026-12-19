package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Property Editor / ShowExampleAppPropertyEditor().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_PROPERTY_EDITOR_PORTED :: false

// [SECTION] Example App: Property Editor / ShowExampleAppPropertyEditor()

show_example_app_property_editor :: fn(
    g : ptr[mut imgui.ImGuiContext],
    p_open : ptr[mut bool],
    demo_data : ptr[mut ImGuiDemoWindowData]
) {
    imgui.not_ported("ShowExampleAppPropertyEditor isn't ported")
}
