package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsDataTypes().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_DATA_TYPES_PORTED :: true

// [SECTION] DemoWindowWidgetsDataTypes()

/** DemoWindowWidgetsDataTypes's statics. */
DemoWindowWidgetsDataTypesState :: struct {
    // State
    s8_v  : i8  = 127,
    u8_v  : u8  = 255,
    s16_v : i16 = 32767,
    u16_v : u16 = 65535,
    s32_v : i32 = -1,
    /** (ImU32)-1 */
    u32_v : u32 = 0xFFFFFFFF,
    s64_v : i64 = -1,
    /** (ImU64)-1 */
    u64_v : u64 = 0xFFFFFFFFFFFFFFFF,
    f32_v : f32 = 0.123,
    f64_v : f64 = 90000.01234567890123456789,

    drag_clamp : bool = false,
    inputs_step : bool = true,
    flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_None,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_data_types_state :: fn(state : ptr[mut DemoWindowWidgetsDataTypesState]) {}

demo_window_widgets_data_types :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsDataTypesState]
) {
    if imgui.tree_node(g, "Data Types") {
        imgui_demo_marker(g, 1575, "Widgets/Data Types")
        /*
         * DragScalar/InputScalar/SliderScalar functions allow various data types
         * - signed/unsigned
         * - 8/16/32/64-bits
         * - integer/float/double
         * To avoid polluting the public API with all possible combinations, we use the ImGuiDataType enum
         * to pass the type, and pass all arguments by pointer.
         * This is the reason the test code below creates local variables to hold "zero" "one" etc. for each type.
         * In practice, if you frequently use a given type that is not covered by the normal API entry points,
         * you can wrap it yourself inside a 1 line function which can take typed arguments by value instead of void*,
         * and then pass their address to the generic function. For example:
         *   bool MySliderU64(const char *label, u64* value, u64 min = 0, u64 max = 0, const char* format = "%lld")
         *   {
         *      return SliderScalar(label, ImGuiDataType_U64, value, &min, &max, format);
         *   }
         */

        /*
         * Setup limits (as helper variables so we can take their address, as explained above)
         * Note: SliderScalar() functions have a maximum usable range of half the natural type maximum, hence the /2.
         * Upstream's INT_MIN/2, UINT_MAX/2, LLONG_MIN/2 and the rest are written out.
         */
        s8_zero : i8 = 0
        s8_one : i8 = 1
        s8_fifty : i8 = 50
        s8_min : i8 = -128
        s8_max : i8 = 127
        u8_zero : u8 = 0
        u8_one : u8 = 1
        u8_fifty : u8 = 50
        u8_min : u8 = 0
        u8_max : u8 = 255
        s16_zero : i16 = 0
        s16_one : i16 = 1
        s16_fifty : i16 = 50
        s16_min : i16 = -32768
        s16_max : i16 = 32767
        u16_zero : u16 = 0
        u16_one : u16 = 1
        u16_fifty : u16 = 50
        u16_min : u16 = 0
        u16_max : u16 = 65535
        s32_zero : i32 = 0
        s32_one : i32 = 1
        s32_fifty : i32 = 50
        s32_min : i32 = -1073741824
        s32_max : i32 = 1073741823
        s32_hi_a : i32 = 1073741823 - 100
        s32_hi_b : i32 = 1073741823
        u32_zero : u32 = 0
        u32_one : u32 = 1
        u32_fifty : u32 = 50
        u32_min : u32 = 0
        u32_max : u32 = 2147483647
        u32_hi_a : u32 = 2147483647 - 100
        u32_hi_b : u32 = 2147483647
        s64_zero : i64 = 0
        s64_one : i64 = 1
        s64_fifty : i64 = 50
        s64_min : i64 = -4611686018427387904
        s64_max : i64 = 4611686018427387903
        s64_hi_a : i64 = 4611686018427387903 - 100
        s64_hi_b : i64 = 4611686018427387903
        u64_zero : u64 = 0
        u64_one : u64 = 1
        u64_fifty : u64 = 50
        u64_min : u64 = 0
        u64_max : u64 = 9223372036854775807
        u64_hi_a : u64 = 9223372036854775807 - 100
        u64_hi_b : u64 = 9223372036854775807
        f32_zero : f32 = 0.0
        f32_one : f32 = 1.0
        f32_lo_a : f32 = -10000000000.0
        f32_hi_a : f32 = +10000000000.0
        f64_zero : f64 = 0.0
        f64_one : f64 = 1.0
        f64_lo_a : f64 = -1000000000000000.0
        f64_hi_a : f64 = +1000000000000000.0

        drag_speed :: 0.2
        imgui_demo_marker(g, 1623, "Widgets/Data Types/Drags")
        imgui.separator_text(g, "Drags")
        _ = imgui.checkbox(g, "Clamp integers to 0..50", &state.drag_clamp)
        imgui.same_line(g)
        help_marker(
            g,
            "As with every widget in dear imgui, we never modify values unless there is a user interaction.\n"
                + "You can override the clamping limits by using Ctrl+Click to input a value."
        )
        clamp_ :: state.drag_clamp
        _ = imgui.drag_scalar(
            g,
            "drag s8",
            .S8,
            &state.s8_v,
            drag_speed,
            if clamp_ { &s8_zero } else { null },
            if clamp_ { &s8_fifty } else { null }
        )
        _ = imgui.drag_scalar(
            g,
            "drag u8",
            .U8,
            &state.u8_v,
            drag_speed,
            if clamp_ { &u8_zero } else { null },
            if clamp_ { &u8_fifty } else { null },
            "% ms"
        )
        _ = imgui.drag_scalar(
            g,
            "drag s16",
            .S16,
            &state.s16_v,
            drag_speed,
            if clamp_ { &s16_zero } else { null },
            if clamp_ { &s16_fifty } else { null }
        )
        _ = imgui.drag_scalar(
            g,
            "drag u16",
            .U16,
            &state.u16_v,
            drag_speed,
            if clamp_ { &u16_zero } else { null },
            if clamp_ { &u16_fifty } else { null },
            "% ms"
        )
        _ = imgui.drag_scalar(
            g,
            "drag s32",
            .S32,
            &state.s32_v,
            drag_speed,
            if clamp_ { &s32_zero } else { null },
            if clamp_ { &s32_fifty } else { null }
        )
        _ = imgui.drag_scalar(
            g,
            "drag s32 hex",
            .S32,
            &state.s32_v,
            drag_speed,
            if clamp_ { &s32_zero } else { null },
            if clamp_ { &s32_fifty } else { null },
            "0x%{08X}"
        )
        _ = imgui.drag_scalar(
            g,
            "drag u32",
            .U32,
            &state.u32_v,
            drag_speed,
            if clamp_ { &u32_zero } else { null },
            if clamp_ { &u32_fifty } else { null },
            "% ms"
        )
        _ = imgui.drag_scalar(
            g,
            "drag s64",
            .S64,
            &state.s64_v,
            drag_speed,
            if clamp_ { &s64_zero } else { null },
            if clamp_ { &s64_fifty } else { null }
        )
        _ = imgui.drag_scalar(
            g,
            "drag u64",
            .U64,
            &state.u64_v,
            drag_speed,
            if clamp_ { &u64_zero } else { null },
            if clamp_ { &u64_fifty } else { null }
        )
        _ = imgui.drag_scalar(g, "drag float", .Float, &state.f32_v, 0.005, &f32_zero, &f32_one, "%{.6}")
        _ = imgui.drag_scalar(
            g,
            "drag float log",
            .Float,
            &state.f32_v,
            0.005,
            &f32_zero,
            &f32_one,
            "%{.6}",
            imgui.ImGuiSliderFlags_Logarithmic
        )
        _ = imgui.drag_scalar(g, "drag double", .Double, &state.f64_v, 0.0005, &f64_zero, null, "%{.10} grams")
        _ = imgui.drag_scalar(
            g,
            "drag double log",
            .Double,
            &state.f64_v,
            0.0005,
            &f64_zero,
            &f64_one,
            "0 < %{.10} < 1",
            imgui.ImGuiSliderFlags_Logarithmic
        )

        imgui_demo_marker(g, 1643, "Widgets/Data Types/Sliders")
        imgui.separator_text(g, "Sliders")
        _ = imgui.slider_scalar(g, "slider s8 full", .S8, &state.s8_v, &s8_min, &s8_max, "%")
        _ = imgui.slider_scalar(g, "slider u8 full", .U8, &state.u8_v, &u8_min, &u8_max, "%")
        _ = imgui.slider_scalar(g, "slider s16 full", .S16, &state.s16_v, &s16_min, &s16_max, "%")
        _ = imgui.slider_scalar(g, "slider u16 full", .U16, &state.u16_v, &u16_min, &u16_max, "%")
        _ = imgui.slider_scalar(g, "slider s32 low", .S32, &state.s32_v, &s32_zero, &s32_fifty, "%")
        _ = imgui.slider_scalar(g, "slider s32 high", .S32, &state.s32_v, &s32_hi_a, &s32_hi_b, "%")
        _ = imgui.slider_scalar(g, "slider s32 full", .S32, &state.s32_v, &s32_min, &s32_max, "%")
        _ = imgui.slider_scalar(g, "slider s32 hex", .S32, &state.s32_v, &s32_zero, &s32_fifty, "0x%{04X}")
        _ = imgui.slider_scalar(g, "slider u32 low", .U32, &state.u32_v, &u32_zero, &u32_fifty, "%")
        _ = imgui.slider_scalar(g, "slider u32 high", .U32, &state.u32_v, &u32_hi_a, &u32_hi_b, "%")
        _ = imgui.slider_scalar(g, "slider u32 full", .U32, &state.u32_v, &u32_min, &u32_max, "%")
        _ = imgui.slider_scalar(g, "slider s64 low", .S64, &state.s64_v, &s64_zero, &s64_fifty, "%")
        _ = imgui.slider_scalar(g, "slider s64 high", .S64, &state.s64_v, &s64_hi_a, &s64_hi_b, "%")
        _ = imgui.slider_scalar(g, "slider s64 full", .S64, &state.s64_v, &s64_min, &s64_max, "%")
        _ = imgui.slider_scalar(g, "slider u64 low", .U64, &state.u64_v, &u64_zero, &u64_fifty, "% ms")
        _ = imgui.slider_scalar(g, "slider u64 high", .U64, &state.u64_v, &u64_hi_a, &u64_hi_b, "% ms")
        _ = imgui.slider_scalar(g, "slider u64 full", .U64, &state.u64_v, &u64_min, &u64_max, "% ms")
        _ = imgui.slider_scalar(g, "slider float low", .Float, &state.f32_v, &f32_zero, &f32_one)
        _ = imgui.slider_scalar(
            g,
            "slider float low log",
            .Float,
            &state.f32_v,
            &f32_zero,
            &f32_one,
            "%{.10}",
            imgui.ImGuiSliderFlags_Logarithmic
        )
        _ = imgui.slider_scalar(g, "slider float high", .Float, &state.f32_v, &f32_lo_a, &f32_hi_a, "%{e}")
        _ = imgui.slider_scalar(g, "slider double low", .Double, &state.f64_v, &f64_zero, &f64_one, "%{.10} grams")
        _ = imgui.slider_scalar(
            g,
            "slider double low log",
            .Double,
            &state.f64_v,
            &f64_zero,
            &f64_one,
            "%{.10}",
            imgui.ImGuiSliderFlags_Logarithmic
        )
        _ = imgui.slider_scalar(g, "slider double high", .Double, &state.f64_v, &f64_lo_a, &f64_hi_a, "%{e} grams")

        imgui.separator_text(g, "Sliders (reverse)")
        _ = imgui.slider_scalar(g, "slider s8 reverse", .S8, &state.s8_v, &s8_max, &s8_min, "%")
        _ = imgui.slider_scalar(g, "slider u8 reverse", .U8, &state.u8_v, &u8_max, &u8_min, "%")
        _ = imgui.slider_scalar(g, "slider s32 reverse", .S32, &state.s32_v, &s32_fifty, &s32_zero, "%")
        _ = imgui.slider_scalar(g, "slider u32 reverse", .U32, &state.u32_v, &u32_fifty, &u32_zero, "%")
        _ = imgui.slider_scalar(g, "slider s64 reverse", .S64, &state.s64_v, &s64_fifty, &s64_zero, "%")
        _ = imgui.slider_scalar(g, "slider u64 reverse", .U64, &state.u64_v, &u64_fifty, &u64_zero, "% ms")

        imgui_demo_marker(g, 1677, "Widgets/Data Types/Inputs")
        imgui.separator_text(g, "Inputs")
        _ = imgui.checkbox(g, "Show step buttons", &state.inputs_step)
        _ = imgui.checkbox_flags(g, "ImGuiInputTextFlags_ReadOnly", &state.flags, imgui.ImGuiInputTextFlags_ReadOnly)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiInputTextFlags_ParseEmptyRefVal",
            &state.flags,
            imgui.ImGuiInputTextFlags_ParseEmptyRefVal
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiInputTextFlags_DisplayEmptyRefVal",
            &state.flags,
            imgui.ImGuiInputTextFlags_DisplayEmptyRefVal
        )
        // Until Widgets: InputScalar, InputFloat, InputInt, etc. is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            step :: state.inputs_step
            flags :: state.flags
            /*
             * Upstream passes a NULL format for the type's default to the last four; input_scalar's format is a
             * string, not string?, so they pass "" (see the report).
             */
            _ = imgui.input_scalar(g, "input s8", .S8, &state.s8_v, if step { &s8_one } else { null }, null, "%", flags)
            _ = imgui.input_scalar(g, "input u8", .U8, &state.u8_v, if step { &u8_one } else { null }, null, "%", flags)
            _ = imgui.input_scalar(
                g,
                "input s16",
                .S16,
                &state.s16_v,
                if step { &s16_one } else { null },
                null,
                "%",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input u16",
                .U16,
                &state.u16_v,
                if step { &u16_one } else { null },
                null,
                "%",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input s32",
                .S32,
                &state.s32_v,
                if step { &s32_one } else { null },
                null,
                "%",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input s32 hex",
                .S32,
                &state.s32_v,
                if step { &s32_one } else { null },
                null,
                "%{04X}",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input u32",
                .U32,
                &state.u32_v,
                if step { &u32_one } else { null },
                null,
                "%",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input u32 hex",
                .U32,
                &state.u32_v,
                if step { &u32_one } else { null },
                null,
                "%{08X}",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input s64",
                .S64,
                &state.s64_v,
                if step { &s64_one } else { null },
                null,
                "",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input u64",
                .U64,
                &state.u64_v,
                if step { &u64_one } else { null },
                null,
                "",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input float",
                .Float,
                &state.f32_v,
                if step { &f32_one } else { null },
                null,
                "",
                flags
            )
            _ = imgui.input_scalar(
                g,
                "input double",
                .Double,
                &state.f64_v,
                if step { &f64_one } else { null },
                null,
                "",
                flags
            )
        }
        else {
            imgui.text_disabled(g, "(InputScalar isn't ported yet)")
        }

        imgui.tree_pop(g)
    }
}
