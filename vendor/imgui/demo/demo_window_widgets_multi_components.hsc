package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsMultiComponents().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_MULTI_COMPONENTS_PORTED :: true

// [SECTION] DemoWindowWidgetsMultiComponents()

/** DemoWindowWidgetsMultiComponents's statics. */
DemoWindowWidgetsMultiComponentsState :: struct {
    vec4f   : f32[4] = f32.[0.10, 0.20, 0.30, 0.44],
    vec4i   : i32[4] = i32.[1, 5, 100, 255],
    flags   : imgui.ImGuiSliderFlags,
    begin   : f32    = 10,
    end     : f32    = 90,
    begin_i : i32    = 100,
    end_i   : i32    = 1000,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_multi_components_state :: fn(state : ptr[mut DemoWindowWidgetsMultiComponentsState]) {}

/*
 * The port's own: a pointer to the first count values of a 4-wide vector, as upstream passes its float[4] to
 * InputFloat2 and the like.
 */
demo_window_widgets_multi_components_f32s :: fn[count](v : ptr[mut f32[4]], count : usize) -> ptr[mut f32[count]] {
    return cast[ptr[mut f32[count]]](v)
}

/** The port's own: as demo_window_widgets_multi_components_f32s, for ints. */
demo_window_widgets_multi_components_i32s :: fn[count](v : ptr[mut i32[4]], count : usize) -> ptr[mut i32[count]] {
    return cast[ptr[mut i32[count]]](v)
}

demo_window_widgets_multi_components :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsMultiComponentsState]
) {
    if imgui.tree_node(g, "Multi-component Widgets") {
        imgui_demo_marker(g, 2202, "Widgets/Multi-component Widgets")
        vec4f :: &state.vec4f
        vec4i :: &state.vec4i
        vec2f :: demo_window_widgets_multi_components_f32s(vec4f, 2)
        vec3f :: demo_window_widgets_multi_components_f32s(vec4f, 3)
        vec2i :: demo_window_widgets_multi_components_i32s(vec4i, 2)
        vec3i :: demo_window_widgets_multi_components_i32s(vec4i, 3)

        flags :: &state.flags
        // Only passing this to Drag/Sliders
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_ColorMarkers", flags, imgui.ImGuiSliderFlags_ColorMarkers)

        // Upstream passes a NULL format to the drags and sliders: their data type's default, "%.3f" or "%d"
        imgui.separator_text(g, "2-wide")
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            _ = imgui.input_float2(g, "input float2", vec2f, "%{.3}", 0)
            _ = imgui.input_int2(g, "input int2", vec2i, 0)
        }
        else {
            imgui.text_disabled(g, "(InputFloat2 and InputInt2 aren't ported yet)")
        }
        _ = imgui.drag_float2(g, "drag float2", vec2f, 0.01, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.drag_int2(g, "drag int2", vec2i, 1, 0, 255, "%", flags^)
        _ = imgui.slider_float2(g, "slider float2", vec2f, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.slider_int2(g, "slider int2", vec2i, 0, 255, "%", flags^)

        imgui.separator_text(g, "3-wide")
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            _ = imgui.input_float3(g, "input float3", vec3f, "%{.3}", 0)
            _ = imgui.input_int3(g, "input int3", vec3i, 0)
        }
        else {
            imgui.text_disabled(g, "(InputFloat3 and InputInt3 aren't ported yet)")
        }
        _ = imgui.drag_float3(g, "drag float3", vec3f, 0.01, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.drag_int3(g, "drag int3", vec3i, 1, 0, 255, "%", flags^)
        _ = imgui.slider_float3(g, "slider float3", vec3f, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.slider_int3(g, "slider int3", vec3i, 0, 255, "%", flags^)

        imgui.separator_text(g, "4-wide")
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            _ = imgui.input_float4(g, "input float4", vec4f, "%{.3}", 0)
            _ = imgui.input_int4(g, "input int4", vec4i, 0)
        }
        else {
            imgui.text_disabled(g, "(InputFloat4 and InputInt4 aren't ported yet)")
        }
        _ = imgui.drag_float4(g, "drag float4", vec4f, 0.01, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.drag_int4(g, "drag int4", vec4i, 1, 0, 255, "%", flags^)
        _ = imgui.slider_float4(g, "slider float4", vec4f, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.slider_int4(g, "slider int4", vec4i, 0, 255, "%", flags^)

        imgui.separator_text(g, "Ranges")
        _ = imgui.drag_float_range2(
            g,
            "range float",
            &state.begin,
            &state.end,
            0.25,
            0.0,
            100.0,
            "Min: %{.1} %%",
            "Max: %{.1} %%",
            imgui.ImGuiSliderFlags_AlwaysClamp
        )
        _ = imgui.drag_int_range2(
            g,
            "range int",
            &state.begin_i,
            &state.end_i,
            5,
            0,
            1000,
            "Min: % units",
            "Max: % units"
        )
        _ = imgui.drag_int_range2(
            g,
            "range int (no bounds)",
            &state.begin_i,
            &state.end_i,
            5,
            0,
            0,
            "Min: % units",
            "Max: % units"
        )

        imgui.tree_pop(g)
    }
}
