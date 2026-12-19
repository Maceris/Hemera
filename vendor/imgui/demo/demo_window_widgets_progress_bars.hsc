package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsProgressBars().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_PROGRESS_BARS_PORTED :: true

// [SECTION] DemoWindowWidgetsProgressBars()

/** DemoWindowWidgetsProgressBars's statics. */
DemoWindowWidgetsProgressBarsState :: struct {
    progress_accum : f32 = 0.0,
    progress_dir : f32 = 1.0,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_progress_bars_state :: fn(state : ptr[mut DemoWindowWidgetsProgressBarsState]) {}

demo_window_widgets_progress_bars :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsProgressBarsState]
) {
    if imgui.tree_node(g, "Progress Bars") {
        imgui_demo_marker(g, 2330, "Widgets/Progress Bars")
        // Animate a simple progress bar
        state.progress_accum += state.progress_dir * 0.4 * imgui.get_io(g).delta_time
        if state.progress_accum >= +1.1 {
            state.progress_accum = +1.1
            state.progress_dir *= -1.0
        }
        if state.progress_accum <= -0.1 {
            state.progress_accum = -0.1
            state.progress_dir *= -1.0
        }

        progress :: clamp(state.progress_accum, 0.0, 1.0)

        /*
         * Typically we would use ImVec2(-1.0f,0.0f) or ImVec2(-FLT_MIN,0.0f) to use all available width,
         * or ImVec2(width,0.0f) for a specified width. ImVec2(0.0f,0.0f) uses ItemWidth.
         */
        imgui.progress_bar(g, progress, f32.[0.0, 0.0])
        imgui.same_line(g, 0.0, imgui.get_style(g).item_inner_spacing.x)
        imgui.text(g, "Progress Bar")

        buf : u8[32]
        overlay :: format_to_buffer(buf[..], "%/%", cast[i32](progress * 1753), 1753)
        imgui.progress_bar(g, progress, f32.[0.0, 0.0], overlay)

        /*
         * Pass an animated negative value, e.g. -1.0f * (float)ImGui::GetTime() is the recommended value.
         * Adjust the factor if you want to adjust the animation speed.
         */
        imgui.progress_bar(g, -1.0 * cast[f32](imgui.get_time(g)), f32.[0.0, 0.0], "Searching..")
        imgui.same_line(g, 0.0, imgui.get_style(g).item_inner_spacing.x)
        imgui.text(g, "Indeterminate")

        imgui.tree_pop(g)
    }
}
