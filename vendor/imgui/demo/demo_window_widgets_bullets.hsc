package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsBullets().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_BULLETS_PORTED :: true

// [SECTION] DemoWindowWidgetsBullets()

demo_window_widgets_bullets :: fn(g : ptr[mut imgui.ImGuiContext]) {
    if imgui.tree_node(g, "Bullets") {
        imgui_demo_marker(g, 1219, "Widgets/Bullets")
        imgui.bullet_text(g, "Bullet point 1")
        imgui.bullet_text(g, "Bullet point 2\nOn multiple lines")
        if imgui.tree_node(g, "Tree node") {
            imgui.bullet_text(g, "Another bullet point")
            imgui.tree_pop(g)
        }
        imgui.bullet(g)
        imgui.text(g, "Bullet point 3 (two calls)")
        imgui.bullet(g)
        _ = imgui.small_button(g, "Button")
        imgui.tree_pop(g)
    }
}
