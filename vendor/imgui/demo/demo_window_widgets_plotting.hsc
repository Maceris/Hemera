package imgui_demo

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsPlotting().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_PLOTTING_PORTED :: true

// [SECTION] DemoWindowWidgetsPlotting()

/** DemoWindowWidgetsPlotting's statics. */
DemoWindowWidgetsPlottingState :: struct {
    animate       : bool   = true,
    arr           : f32[7] = f32.[0.6, 0.1, 1.0, 0.5, 0.92, 0.1, 0.2],
    values        : f32[90],
    values_offset : i32,
    refresh_time  : f64,
    phase         : f32,
    func_type     : i32,
    display_count : i32    = 70,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_plotting_state :: fn(state : ptr[mut DemoWindowWidgetsPlottingState]) {}

/*
 * Use functions to generate output
 * FIXME: This is actually VERY awkward because current plot API only pass in indices.
 * We probably want an API passing floats and user provide sample rate/count.
 *
 * Upstream's local struct Funcs, its Sin and Saw.
 */
demo_window_widgets_plotting_sin :: fn(data : rawptr, i : i32) -> f32 {
    return math.sin(cast[f32](i) * 0.1)
}

demo_window_widgets_plotting_saw :: fn(data : rawptr, i : i32) -> f32 {
    return if (i & 1) != 0 { 1.0 } else { -1.0 }
}

demo_window_widgets_plotting :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowWidgetsPlottingState]) {
    /*
     * Plot/Graph widgets are not very good.
     * Consider using a third-party library such as ImPlot: https://github.com/epezent/implot
     * (see others https://github.com/ocornut/imgui/wiki/Useful-Extensions)
     */
    if imgui.tree_node(g, "Plotting") {
        imgui_demo_marker(g, 2255, "Widgets/Plotting")
        imgui.text(g, "Need better plotting and graphing? Consider using ImPlot:")
        _ = imgui.text_link_open_url(g, "https://github.com/epezent/implot")
        imgui.separator(g)

        _ = imgui.checkbox(g, "Animate", &state.animate)

        plot_sz :: f32.[0.0, imgui.get_frame_height(g) * 4.0]

        // Plot as lines and plot as histogram
        arr :: &state.arr
        imgui.plot_lines(g, "Frame Times", &arr[0], cast[i32](arr.count))
        imgui.plot_histogram(g, "Histogram", &arr[0], cast[i32](arr.count), 0, "", 0.0, 1.0, plot_sz)
        // ImGui::SameLine(); HelpMarker("Consider using ImPlot instead!");

        /*
         * Fill an array of contiguous float values to plot
         * Tip: If your floats aren't contiguous but part of a structure, you can pass a pointer to your first float
         * and the sizeof() of your structure in the "stride" parameter.
         */
        values :: &state.values
        if !state.animate || state.refresh_time == 0.0 {
            state.refresh_time = imgui.get_time(g)
        }
        // Create data at fixed 60 Hz rate for the demo
        loop {
            // Bounds: values_offset stays below the count, as it's taken modulo it, which the checks can't see
            offset :: cast[usize](state.values_offset)
            if offset < values.count {
                values[offset] = math.cos(state.phase)
            }
            state.values_offset = (state.values_offset + 1) % cast[i32](values.count)
            state.phase += 0.10 * cast[f32](state.values_offset)
            state.refresh_time += cast[f64](1.0 / 60.0)
        }
        while state.refresh_time < imgui.get_time(g)

        /*
         * Plots can display overlay texts
         * (in this example, we will display an average value)
         */
        {
            average : f32 = 0.0
            for n in 0..<values.count {
                average += values[n]
            }
            average /= cast[f32](values.count)
            overlay : u8[32]
            overlay_text :: format_to_buffer(overlay[..], "avg %{.6}", average)
            imgui.plot_lines(
                g,
                "Lines",
                &values[0],
                cast[i32](values.count),
                state.values_offset,
                overlay_text,
                -1.0,
                1.0,
                plot_sz
            )
        }

        imgui.separator_text(g, "Functions")
        imgui.set_next_item_width(g, imgui.get_font_size(g) * 8)
        _ = imgui.combo(g, "func", &state.func_type, "Sin\0Saw\0")
        imgui.same_line(g)
        _ = imgui.slider_int(g, "Sample count", &state.display_count, 1, 400)
        func :: if state.func_type == 0 { demo_window_widgets_plotting_sin } else { demo_window_widgets_plotting_saw }
        imgui.plot_lines_fn(g, "Lines##2", func, null, state.display_count, 0, "", -1.0, 1.0, plot_sz)
        imgui.plot_histogram_fn(g, "Histogram##2", func, null, state.display_count, 0, "", -1.0, 1.0, plot_sz)

        imgui.tree_pop(g)
    }
}
