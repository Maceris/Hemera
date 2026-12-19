package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsLiveEdit().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_LIVE_EDIT_PORTED :: true

// [SECTION] DemoWindowWidgetsLiveEdit()

/** DemoWindowWidgetsLiveEdit's statics. */
DemoWindowWidgetsLiveEditState :: struct {
    /** A C string: the text up to the first zero. */
    str : u8[32],
    i : i32,
    f : f32,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_live_edit_state :: fn(state : ptr[mut DemoWindowWidgetsLiveEditState]) {}

demo_window_widgets_live_edit :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsLiveEditState],
    demo_data : ptr[mut ImGuiDemoWindowData]
) {
    if imgui.tree_node(g, "Live Edit Flags") {
        imgui_demo_marker(g, 2104, "Widgets/Live Edit Flags")

        imgui.text_wrapped(g, "Select whether to apply keyboard edits to backing variables _while_ typing.")

        _ = imgui.checkbox(g, "Override Live Edit Flags in Demo Window", &demo_data.live_edit_override)
        if !demo_data.live_edit_override {
            demo_data.live_edit_flags = imgui.get_item_flags(g)
        }

        imgui.begin_disabled(g, demo_data.live_edit_override == false)
        imgui.indent(g)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiItemFlags_LiveEditOnInputText",
            &demo_data.live_edit_flags,
            imgui.ImGuiItemFlags_LiveEditOnInputText
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiItemFlags_LiveEditOnInputScalar",
            &demo_data.live_edit_flags,
            imgui.ImGuiItemFlags_LiveEditOnInputScalar
        )
        imgui.unindent(g)
        imgui.end_disabled(g)

        imgui.text(g, "Try typing '123' and seeing effect on backing value:")
        // Until Widgets: InputText is ported
        if imgui.WIDGETS_INPUT_TEXT_PORTED {
            _ = imgui.input_text(g, "str", state.str[..])
        }
        else {
            imgui.text_disabled(g, "(InputText isn't ported yet)")
        }
        imgui.text(g, "Backing value: \"%\"", text_of_buffer(state.str[..]))
        // Until Widgets: InputScalar is ported
        if imgui.WIDGETS_INPUT_SCALAR_PORTED {
            _ = imgui.input_int(g, "int", &state.i, 0, 0, 0)
        }
        else {
            imgui.text_disabled(g, "(InputInt isn't ported yet)")
        }
        imgui.text(g, "Backing value: %", state.i)
        _ = imgui.slider_float(g, "float", &state.f, 0.0, 100.0)
        imgui.text(g, "Backing value: %{.6}", state.f)

        imgui.tree_pop(g)
    }
}
