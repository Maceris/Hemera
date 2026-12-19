package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: PlotLines, PlotHistogram
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_PLOT_PORTED :: false

// [SECTION] Widgets: PlotLines, PlotHistogram

plot_ex :: fn(
    g : ptr[mut ImGuiContext],
    plot_type : ImGuiPlotType,
    label : string,
    values_getter : (fn(a0 : rawptr, a1 : i32) -> f32),
    data : rawptr,
    values_count : i32,
    values_offset : i32,
    overlay_text : string,
    scale_min : f32,
    scale_max : f32,
    size_arg : ImVec2
) -> i32 {
    not_ported("PlotEx isn't ported")
}

ImGuiPlotArrayGetterData :: struct {
    values : ptr[f32]?,
    stride : i32,
}

plot_array_getter :: fn(data : rawptr, idx : i32) -> f32 {
    not_ported("Plot_ArrayGetter isn't ported")
}

plot_lines :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values : ptr[f32],
    values_count : i32,
    values_offset : i32,
    overlay_text : string,
    scale_min : f32,
    scale_max : f32,
    graph_size : ImVec2,
    stride : i32
) {
    not_ported("PlotLines isn't ported")
}

plot_lines_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values_getter : (fn(a0 : rawptr, a1 : i32) -> f32),
    data : rawptr,
    values_count : i32,
    values_offset : i32,
    overlay_text : string,
    scale_min : f32,
    scale_max : f32,
    graph_size : ImVec2
) {
    not_ported("PlotLines isn't ported")
}

// Plot Histogram (the data provided _is_ histogram data. it doesn't compute the histogram of your data)
plot_histogram :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values : ptr[f32],
    values_count : i32,
    values_offset : i32,
    overlay_text : string,
    scale_min : f32,
    scale_max : f32,
    graph_size : ImVec2,
    stride : i32
) {
    not_ported("PlotHistogram isn't ported")
}

plot_histogram_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values_getter : (fn(a0 : rawptr, a1 : i32) -> f32),
    data : rawptr,
    values_count : i32,
    values_offset : i32,
    overlay_text : string,
    scale_min : f32,
    scale_max : f32,
    graph_size : ImVec2
) {
    not_ported("PlotHistogram isn't ported")
}
