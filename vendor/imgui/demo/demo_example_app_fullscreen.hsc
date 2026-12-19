package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Fullscreen window / ShowExampleAppFullscreen().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_FULLSCREEN_PORTED :: true

// [SECTION] Example App: Fullscreen window / ShowExampleAppFullscreen()

/** ShowExampleAppFullscreen's statics. */
ShowExampleAppFullscreenState :: struct {
    use_work_area : bool = true,
    flags : imgui.ImGuiWindowFlags = imgui.ImGuiWindowFlags_NoDecoration
        | imgui.ImGuiWindowFlags_NoMove
        | imgui.ImGuiWindowFlags_NoSavedSettings,
}

/*
 * Demonstrate creating a window covering the entire screen/viewport
 *
 * @param p_open Set false by its Close button; null for none.
 */
show_example_app_fullscreen :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppFullscreenState],
    p_open : ptr[mut bool]?
) {
    /*
     * We demonstrate using the full viewport area or the work area (without menu-bars, task-bars etc.)
     * Based on your use case you may want one or the other.
     */
    viewport :: imgui.main_viewport_p(g)
    imgui.set_next_window_pos(g, if state.use_work_area { viewport.work_pos } else { viewport.pos })
    imgui.set_next_window_size(g, if state.use_work_area { viewport.work_size } else { viewport.size })

    if imgui.begin(g, "Example: Fullscreen window", p_open, state.flags) {
        imgui_demo_marker(g, 10465, "Examples/Fullscreen window")
        _ = imgui.checkbox(g, "Use work area instead of main area", &state.use_work_area)
        imgui.same_line(g)
        help_marker(
            g,
            "Main Area = entire viewport,\nWork Area = entire viewport minus sections used by the main menu bars, task bars etc.\n\nEnable the main-menu bar in Examples menu to see the difference."
        )

        _ = imgui.checkbox_flags(g, "ImGuiWindowFlags_NoBackground", &state.flags, imgui.ImGuiWindowFlags_NoBackground)
        _ = imgui.checkbox_flags(g, "ImGuiWindowFlags_NoDecoration", &state.flags, imgui.ImGuiWindowFlags_NoDecoration)
        imgui.indent(g)
        _ = imgui.checkbox_flags(g, "ImGuiWindowFlags_NoTitleBar", &state.flags, imgui.ImGuiWindowFlags_NoTitleBar)
        _ = imgui.checkbox_flags(g, "ImGuiWindowFlags_NoCollapse", &state.flags, imgui.ImGuiWindowFlags_NoCollapse)
        _ = imgui.checkbox_flags(g, "ImGuiWindowFlags_NoScrollbar", &state.flags, imgui.ImGuiWindowFlags_NoScrollbar)
        imgui.unindent(g)

        match p_open {
            case Some(open) => if imgui.button(g, "Close this window") {
                open^ = false
            }
            case None => {}
        }
    }
    imgui.end(g)
}
