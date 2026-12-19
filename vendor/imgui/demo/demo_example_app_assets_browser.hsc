package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Assets Browser / ShowExampleAppAssetsBrowser().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_ASSETS_BROWSER_PORTED :: false

// [SECTION] Example App: Assets Browser / ShowExampleAppAssetsBrowser()

show_example_app_assets_browser :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    imgui.not_ported("ShowExampleAppAssetsBrowser isn't ported")
}
