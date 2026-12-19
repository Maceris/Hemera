package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsFonts().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_FONTS_PORTED :: true

// [SECTION] DemoWindowWidgetsFonts()

demo_window_widgets_fonts :: fn(g : ptr[mut imgui.ImGuiContext]) {
    if imgui.tree_node(g, "Fonts") {
        imgui_demo_marker(g, 1941, "Widgets/Fonts")
        // Until Metrics/Debugger is ported
        if imgui.IMGUI_METRICS_PORTED {
            match imgui.get_io(g).fonts {
                case Some(atlas) => imgui.show_font_atlas(g, atlas)
                case None => {}
            }
        }
        else {
            imgui.text_disabled(g, "(ShowFontAtlas isn't ported yet)")
        }
        // FIXME-NEWATLAS: Provide a demo to add/create a procedural font?
        imgui.tree_pop(g)
    }
}
