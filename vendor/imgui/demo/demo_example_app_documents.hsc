package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Documents Handling / ShowExampleAppDocuments().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_DOCUMENTS_PORTED :: false

// [SECTION] Example App: Documents Handling / ShowExampleAppDocuments()

show_example_app_documents :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppDocuments isn't ported")
}
