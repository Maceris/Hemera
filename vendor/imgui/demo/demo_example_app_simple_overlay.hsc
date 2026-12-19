package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Simple overlay / ShowExampleAppSimpleOverlay().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_SIMPLE_OVERLAY_PORTED :: true

// [SECTION] Example App: Simple overlay / ShowExampleAppSimpleOverlay()

/** ShowExampleAppSimpleOverlay's statics. */
ShowExampleAppSimpleOverlayState :: struct {
    location : i32,
}

/*
 * Demonstrate creating a simple static window with no decoration
 * + a context-menu to choose which corner of the screen to use.
 *
 * @param p_open Set false by its Close item; null for none.
 */
show_example_app_simple_overlay :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppSimpleOverlayState],
    p_open : ptr[mut bool]?
) {
    io :: imgui.get_io(g)
    window_flags := imgui.ImGuiWindowFlags_NoDecoration
        | imgui.ImGuiWindowFlags_NoDocking
        | imgui.ImGuiWindowFlags_AlwaysAutoResize
        | imgui.ImGuiWindowFlags_NoSavedSettings
        | imgui.ImGuiWindowFlags_NoFocusOnAppearing
        | imgui.ImGuiWindowFlags_NoNav
    if state.location >= 0 {
        PAD :: 10.0
        viewport :: imgui.main_viewport_p(g)
        // Use work area to avoid menu-bar/task-bar, if any!
        work_pos :: viewport.work_pos
        work_size :: viewport.work_size
        window_pos, window_pos_pivot : imgui.ImVec2
        window_pos.x = if (state.location & 1) != 0 { work_pos.x + work_size.x - PAD } else { work_pos.x + PAD }
        window_pos.y = if (state.location & 2) != 0 { work_pos.y + work_size.y - PAD } else { work_pos.y + PAD }
        window_pos_pivot.x = if (state.location & 1) != 0 { 1.0 } else { 0.0 }
        window_pos_pivot.y = if (state.location & 2) != 0 { 1.0 } else { 0.0 }
        imgui.set_next_window_pos(g, window_pos, imgui.ImGuiCond.Always, window_pos_pivot)
        imgui.set_next_window_viewport(g, viewport.id)
        window_flags |= imgui.ImGuiWindowFlags_NoMove
    }
    else if state.location == -2 {
        // Center window
        imgui.set_next_window_pos(
            g,
            imgui.viewport_get_center(cast[ptr[imgui.ImGuiViewport]](imgui.main_viewport_p(g))),
            imgui.ImGuiCond.Always,
            f32.[0.5, 0.5]
        )
        window_flags |= imgui.ImGuiWindowFlags_NoMove
    }
    // Transparent background
    imgui.set_next_window_bg_alpha(g, 0.35)
    if imgui.begin(g, "Example: Simple overlay", p_open, window_flags) {
        // Scroll up to the beginning of this function to see overlay flags
        imgui_demo_marker(g, 10425, "Examples/Simple overlay")
        imgui.text(g, "Simple overlay\n" + "(right-click to change position)")
        imgui.separator(g)
        if imgui.is_mouse_pos_valid(g) {
            imgui.text(g, "Mouse Position: (%{.1},%{.1})", io.mouse_pos.x, io.mouse_pos.y)
        }
        else {
            imgui.text(g, "Mouse Position: <invalid>")
        }
        if imgui.begin_popup_context_window(g) {
            if imgui.menu_item(g, "Custom", "", state.location == -1) {
                state.location = -1
            }
            if imgui.menu_item(g, "Center", "", state.location == -2) {
                state.location = -2
            }
            if imgui.menu_item(g, "Top-left", "", state.location == 0) {
                state.location = 0
            }
            if imgui.menu_item(g, "Top-right", "", state.location == 1) {
                state.location = 1
            }
            if imgui.menu_item(g, "Bottom-left", "", state.location == 2) {
                state.location = 2
            }
            if imgui.menu_item(g, "Bottom-right", "", state.location == 3) {
                state.location = 3
            }
            match p_open {
                case Some(open) => if imgui.menu_item(g, "Close") {
                    open^ = false
                }
                case None => {}
            }
            imgui.end_popup(g)
        }
    }
    imgui.end(g)
}
