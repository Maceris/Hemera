package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsDragsAndSliders().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_DRAGS_AND_SLIDERS_PORTED :: true

// [SECTION] DemoWindowWidgetsDragsAndSliders()

/** DemoWindowWidgetsDragsAndSliders's statics. */
DemoWindowWidgetsDragsAndSlidersState :: struct {
    flags : imgui.ImGuiSliderFlags = imgui.ImGuiSliderFlags_None,
    // Drags
    drag_f : f32 = 0.5,
    drag_f4 : f32[4],
    drag_i : i32 = 50,
    // Sliders
    slider_f : f32 = 0.5,
    slider_f4 : f32[4],
    slider_i : i32 = 50,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_drags_and_sliders_state :: fn(state : ptr[mut DemoWindowWidgetsDragsAndSlidersState]) {}

demo_window_widgets_drags_and_sliders :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsDragsAndSlidersState]
) {
    if imgui.tree_node(g, "Drag/Slider Flags") {
        imgui_demo_marker(g, 1884, "Widgets/Drag and Slider Flags")
        // Demonstrate using advanced flags for DragXXX and SliderXXX functions. Note that the flags are the same!
        flags :: &state.flags
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_AlwaysClamp", flags, imgui.ImGuiSliderFlags_AlwaysClamp)
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_ClampOnInput", flags, imgui.ImGuiSliderFlags_ClampOnInput)
        imgui.same_line(g)
        help_marker(
            g,
            "Clamp value to min/max bounds when input manually with Ctrl+Click. By default Ctrl+Click allows going out of bounds."
        )
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_ClampZeroRange", flags, imgui.ImGuiSliderFlags_ClampZeroRange)
        imgui.same_line(g)
        help_marker(g, "Clamp even if min==max==0.0f. Otherwise DragXXX functions don't clamp.")
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_Logarithmic", flags, imgui.ImGuiSliderFlags_Logarithmic)
        imgui.same_line(g)
        help_marker(g, "Enable logarithmic editing (more precision for small values).")
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_NoRoundToFormat", flags, imgui.ImGuiSliderFlags_NoRoundToFormat)
        imgui.same_line(g)
        help_marker(
            g,
            "Disable rounding underlying value to match precision of the format string (e.g. %.3f values are rounded to those 3 digits)."
        )
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_NoInput", flags, imgui.ImGuiSliderFlags_NoInput)
        imgui.same_line(g)
        help_marker(g, "Disable Ctrl+Click or Enter key allowing to input text directly into the widget.")
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_NoSpeedTweaks", flags, imgui.ImGuiSliderFlags_NoSpeedTweaks)
        imgui.same_line(g)
        help_marker(
            g,
            "Disable keyboard modifiers altering tweak speed. Useful if you want to alter tweak speed yourself based on your own logic."
        )
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_WrapAround", flags, imgui.ImGuiSliderFlags_WrapAround)
        imgui.same_line(g)
        help_marker(
            g,
            "Enable wrapping around from max to min and from min to max (only supported by DragXXX() functions)"
        )
        _ = imgui.checkbox_flags(g, "ImGuiSliderFlags_ColorMarkers", flags, imgui.ImGuiSliderFlags_ColorMarkers)

        // Drags
        imgui.text(g, "Underlying float value: %{.6}", state.drag_f)
        _ = imgui.drag_float(g, "DragFloat (0 -> 1)", &state.drag_f, 0.005, 0.0, 1.0, "%{.3}", flags^)
        _ = imgui.drag_float(g, "DragFloat (0 -> +inf)", &state.drag_f, 0.005, 0.0, imgui.FLT_MAX, "%{.3}", flags^)
        _ = imgui.drag_float(g, "DragFloat (-inf -> 1)", &state.drag_f, 0.005, -imgui.FLT_MAX, 1.0, "%{.3}", flags^)
        _ = imgui.drag_float(
            g,
            "DragFloat (-inf -> +inf)",
            &state.drag_f,
            0.005,
            -imgui.FLT_MAX,
            +imgui.FLT_MAX,
            "%{.3}",
            flags^
        )
        /*
         * ImGui::DragFloat("DragFloat (0 -> 0)", &drag_f, 0.005f, 0.0f, 0.0f, "%.3f", flags);           // To test
         * ClampZeroRange ImGui::DragFloat("DragFloat (100 -> 100)", &drag_f, 0.005f, 100.0f, 100.0f, "%.3f", flags);
         */
        _ = imgui.drag_int(g, "DragInt (0 -> 100)", &state.drag_i, 0.5, 0, 100, "%", flags^)
        _ = imgui.drag_float(g, "DragFloat (0 -> 100)", &state.drag_f, 0.2, 0, 100, "%{.2}", flags^)
        // Multi-component item, mostly here to document the effect of ImGuiSliderFlags_ColorMarkers.
        _ = imgui.drag_float4(g, "DragFloat4 (0 -> 1)", &state.drag_f4, 0.005, 0.0, 1.0, "%{.3}", flags^)

        // Sliders
        flags_for_sliders :: (flags^ & ~imgui.ImGuiSliderFlags_WrapAround)
        imgui.text(g, "Underlying float value: %{.6}", state.slider_f)
        _ = imgui.slider_float(g, "SliderFloat (0 -> 1)", &state.slider_f, 0.0, 1.0, "%{.3}", flags_for_sliders)
        _ = imgui.slider_int(g, "SliderInt (0 -> 100)", &state.slider_i, 0, 100, "%", flags_for_sliders)
        // Multi-component item, mostly here to document the effect of ImGuiSliderFlags_ColorMarkers.
        _ = imgui.slider_float4(g, "SliderFloat4 (0 -> 1)", &state.slider_f4, 0.0, 1.0, "%{.3}", flags_for_sliders)

        imgui.tree_pop(g)
    }
}
