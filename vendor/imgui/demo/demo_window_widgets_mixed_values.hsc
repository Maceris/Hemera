package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsMixedValues().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_MIXED_VALUES_PORTED :: true

// [SECTION] DemoWindowWidgetsMixedValues()

/** DemoWindowWidgetsMixedValues's statics. */
DemoWindowWidgetsMixedValuesState :: struct {
    use_liveedit : bool,
    items : f32[3] = f32.[12.0, 0.0, 0.0],
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_mixed_values_state :: fn(state : ptr[mut DemoWindowWidgetsMixedValuesState]) {}

demo_window_widgets_mixed_values :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsMixedValuesState]
) {
    if imgui.tree_node(g, "Mixed Values") {
        imgui_demo_marker(g, 2142, "Widgets/Mixed Values")
        // This is designed for advanced property editors which are generally reusable and data-driven.
        help_marker(g, "Using ImGuiItemFlags_MixedValue.")

        items :: &state.items
        item_ref :: &items[0]
        _ = imgui.checkbox(g, "ImGuiItemFlags_LiveEditOnInput", &state.use_liveedit)

        imgui.separator_text(g, "Scalar/Text Widgets")
        // Upstream compares the floats' bytes with memcmp
        is_mixed :: bit_cast[u32](items[0]) != bit_cast[u32](items[1])
            || bit_cast[u32](items[0]) != bit_cast[u32](items[2])

        // Demonstrate Drags, Sliders, Inputs
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInput, state.use_liveedit)
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, is_mixed)
        edited := false
        edited |= imgui.drag_float(g, "DragFloat", item_ref)
        edited |= imgui.slider_float(g, "SliderFloat", item_ref, 0.0, 100.0)
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            edited |= imgui.input_float(g, "InputFloat", item_ref, 1.0, 0.0, "%{.3}", 0)
        }
        else {
            imgui.text_disabled(g, "(InputFloat isn't ported yet)")
        }
        if edited {
            // Every item but the reference, item 0
            for i in 1..<items.count {
                items[i] = items[0]
            }
        }
        imgui.pop_item_flag(g)

        imgui.text(g, "Underlying data:")
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            _ = imgui.input_float(g, "item 0 (ref)", &items[0], 0.0, 0.0, "%{.3}", 0)
            _ = imgui.input_float(g, "item 1", &items[1], 0.0, 0.0, "%{.3}", 0)
            _ = imgui.input_float(g, "item 2", &items[2], 0.0, 0.0, "%{.3}", 0)
        }
        else {
            imgui.text_disabled(g, "(InputFloat isn't ported yet)")
        }
        imgui.pop_item_flag(g)

        // Demonstrate Checkbox(), RadioButton(), Combo(), ColorEdit4()
        imgui.separator_text(g, "Others Widgets")
        // <-- Would need more state tracking.
        imgui.text(g, "(note: edits are not applied in this demo)")
        b_on := true
        b_off := false
        _ = imgui.checkbox(g, "Checkbox On", &b_on)
        _ = imgui.checkbox(g, "Checkbox Off", &b_off)
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, true)
        _ = imgui.checkbox(g, "Checkbox Mixed", &b_off)
        _ = imgui.radio_button_bool(g, "RadioButton Mixed", true)
        imgui.same_line(g)
        // Showing 2 radio buttons makes the example more clear
        _ = imgui.radio_button_bool(g, "RadioButton Mixed##2", true)
        combo_idx : i32 = 0
        _ = imgui.combo(g, "Combo", &combo_idx, "One\0Two\0Three\0")
        color := f32.[0.5, 0.5, 0.5, 0.5]
        _ = imgui.color_edit4(g, "ColorEdit4", &color)
        imgui.pop_item_flag(g)

        imgui.tree_pop(g)
    }
}
