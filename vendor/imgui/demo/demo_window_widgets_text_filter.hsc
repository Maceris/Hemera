package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsTextFilter().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_TEXT_FILTER_PORTED :: true

// [SECTION] DemoWindowWidgetsTextFilter()

/** DemoWindowWidgetsTextFilter's statics. */
DemoWindowWidgetsTextFilterState :: struct {
    /** Its items are on the heap, freed with the state. */
    filter : imgui.ImGuiTextFilter,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_text_filter_state :: fn(state : ptr[mut DemoWindowWidgetsTextFilterState]) {
    array_free(&state.filter.items)
}

demo_window_widgets_text_filter :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsTextFilterState]
) {
    if imgui.tree_node(g, "Text Filter") {
        imgui_demo_marker(g, 4036, "Widgets/Text Filter")
        /*
         * Helper class to easy setup a text filter.
         * You may want to implement a more feature-full filtering scheme in your own application.
         */
        help_marker(
            g,
            "Not a widget per-se, but ImGuiTextFilter is a helper to perform simple filtering on text strings."
        )
        filter :: &state.filter
        imgui.text(
            g,
            "Filter usage:\n"
                + "  \"\"         display all lines\n"
                + "  xxx        display lines containing \"xxx\"\n"
                + "  xxx yyy    display lines containing \"xxx\" and \"yyy\"\n"
                + "  \"xxx yyy\"  display lines containing \"xxx yyy\"\n"
                + "  xxx,yyy    display lines containing \"xxx\" or \"yyy\"\n"
                + "  -xxx       hide lines containing \"xxx\""
        )
        imgui.set_next_item_width(g, -imgui.FLT_MIN)
        // Until Widgets: InputText is ported
        if imgui.WIDGETS_INPUT_TEXT_PORTED {
            _ = imgui.text_filter_draw_with_hint(g, filter, "##Filter", "Filter (incl -excl)")
        }
        else {
            imgui.text_disabled(g, "(InputTextWithHint isn't ported yet)")
        }
        if imgui.begin_child(
            g,
            "##items",
            f32.[-imgui.FLT_MIN, imgui.get_text_line_height_with_spacing(g) * 15],
            imgui.ImGuiChildFlags_FrameStyle
        ) {
            lines :: string.["aaa1.c", "bbb1.c", "ccc1.c", "aaa2.cpp", "bbb2.cpp", "ccc2.cpp", "abc.h", "hello, world"]
            for item in lines {
                if imgui.text_filter_pass_filter(filter, item) {
                    imgui.text_unformatted(g, item)
                }
            }
            for item in ExampleNames {
                if imgui.text_filter_pass_filter(filter, item) {
                    imgui.text_unformatted(g, item)
                }
            }
        }
        imgui.end_child(g)
        imgui.tree_pop(g)
    }
}
