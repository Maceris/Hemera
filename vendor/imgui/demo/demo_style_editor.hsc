package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Style Editor / ShowStyleEditor().
 */

/** Whether all of this section is ported. */
DEMO_STYLE_EDITOR_PORTED :: false

// [SECTION] Style Editor / ShowStyleEditor()

show_style_editor :: fn(g : ptr[mut imgui.ImGuiContext], ref : ptr[mut imgui.ImGuiStyle]? = null) {
    imgui.not_ported("ImGui::ShowStyleEditor isn't ported")
}
