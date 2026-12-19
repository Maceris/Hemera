package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgets().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_PORTED :: true

// [SECTION] DemoWindowWidgets()

demo_window_widgets :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoState],
    demo_data : ptr[mut ImGuiDemoWindowData]
) {
    // ImGui::SetNextItemOpen(true, ImGuiCond_Once);
    if !imgui.collapsing_header(g, "Widgets") {
        return void
    }
    // IMGUI_DEMO_MARKER("Widgets");

    // The Checkbox for that is inside the "Disabled" section at the bottom
    disable_all :: demo_data.disable_sections
    override_liveedit :: demo_data.live_edit_override
    if disable_all {
        imgui.begin_disabled(g)
    }
    if override_liveedit {
        imgui.push_item_flag(
            g,
            imgui.ImGuiItemFlags_LiveEditOnInputText,
            (demo_data.live_edit_flags & imgui.ImGuiItemFlags_LiveEditOnInputText) != 0
        )
        imgui.push_item_flag(
            g,
            imgui.ImGuiItemFlags_LiveEditOnInputScalar,
            (demo_data.live_edit_flags & imgui.ImGuiItemFlags_LiveEditOnInputScalar) != 0
        )
    }

    demo_window_widgets_basic(g, &state.demo_window_widgets_basic)
    demo_window_widgets_bullets(g)
    demo_window_widgets_collapsing_headers(g, &state.demo_window_widgets_collapsing_headers)
    demo_window_widgets_combo_boxes(g, &state.demo_window_widgets_combo_boxes)
    demo_window_widgets_color_and_pickers(g, &state.demo_window_widgets_color_and_pickers)
    demo_window_widgets_data_types(g, &state.demo_window_widgets_data_types)

    if disable_all {
        imgui.end_disabled(g)
    }
    demo_window_widgets_disable_blocks(g, demo_data)
    if disable_all {
        imgui.begin_disabled(g)
    }

    demo_window_widgets_drag_and_drop(g, &state.demo_window_widgets_drag_and_drop)
    demo_window_widgets_drags_and_sliders(g, &state.demo_window_widgets_drags_and_sliders)
    demo_window_widgets_fonts(g)
    demo_window_widgets_images(g, &state.demo_window_widgets_images)
    demo_window_widgets_list_boxes(g, &state.demo_window_widgets_list_boxes)
    demo_window_widgets_live_edit(g, &state.demo_window_widgets_live_edit, demo_data)
    demo_window_widgets_mixed_values(g, &state.demo_window_widgets_mixed_values)
    demo_window_widgets_multi_components(g, &state.demo_window_widgets_multi_components)
    demo_window_widgets_plotting(g, &state.demo_window_widgets_plotting)
    demo_window_widgets_progress_bars(g, &state.demo_window_widgets_progress_bars)
    demo_window_widgets_querying_statuses(g, &state.demo_window_widgets_querying_statuses)
    demo_window_widgets_selectables(g, &state.demo_window_widgets_selectables)
    demo_window_widgets_selection_and_multi_select(g, &state.demo_window_widgets_selection_and_multi_select, demo_data)
    demo_window_widgets_tabs(g, &state.demo_window_widgets_tabs)
    demo_window_widgets_text(g, &state.demo_window_widgets_text)
    demo_window_widgets_text_filter(g, &state.demo_window_widgets_text_filter)
    demo_window_widgets_text_input(g, &state.demo_window_widgets_text_input)
    demo_window_widgets_tooltips(g, &state.demo_window_widgets_tooltips)
    demo_window_widgets_tree_nodes(g, &state.demo_window_widgets_tree_nodes)
    demo_window_widgets_vertical_sliders(g, &state.demo_window_widgets_vertical_sliders)

    if override_liveedit {
        imgui.pop_item_flag(g)
        imgui.pop_item_flag(g)
    }
    if disable_all {
        imgui.end_disabled(g)
    }
}

/*
 * The port's own: frees what each DemoWindowWidgets* section's statics hold on the heap, for free_demo_state.
 */
free_demo_window_widgets_state :: fn(state : ptr[mut DemoState]) {
    free_demo_window_widgets_basic_state(&state.demo_window_widgets_basic)
    free_demo_window_widgets_collapsing_headers_state(&state.demo_window_widgets_collapsing_headers)
    free_demo_window_widgets_color_and_pickers_state(&state.demo_window_widgets_color_and_pickers)
    free_demo_window_widgets_combo_boxes_state(&state.demo_window_widgets_combo_boxes)
    free_demo_window_widgets_data_types_state(&state.demo_window_widgets_data_types)
    free_demo_window_widgets_drag_and_drop_state(&state.demo_window_widgets_drag_and_drop)
    free_demo_window_widgets_drags_and_sliders_state(&state.demo_window_widgets_drags_and_sliders)
    free_demo_window_widgets_images_state(&state.demo_window_widgets_images)
    free_demo_window_widgets_list_boxes_state(&state.demo_window_widgets_list_boxes)
    free_demo_window_widgets_live_edit_state(&state.demo_window_widgets_live_edit)
    free_demo_window_widgets_mixed_values_state(&state.demo_window_widgets_mixed_values)
    free_demo_window_widgets_multi_components_state(&state.demo_window_widgets_multi_components)
    free_demo_window_widgets_plotting_state(&state.demo_window_widgets_plotting)
    free_demo_window_widgets_progress_bars_state(&state.demo_window_widgets_progress_bars)
    free_demo_window_widgets_querying_statuses_state(&state.demo_window_widgets_querying_statuses)
    free_demo_window_widgets_selectables_state(&state.demo_window_widgets_selectables)
    free_demo_window_widgets_selection_and_multi_select_state(&state.demo_window_widgets_selection_and_multi_select)
    free_demo_window_widgets_tabs_state(&state.demo_window_widgets_tabs)
    free_demo_window_widgets_text_state(&state.demo_window_widgets_text)
    free_demo_window_widgets_text_filter_state(&state.demo_window_widgets_text_filter)
    free_demo_window_widgets_text_input_state(&state.demo_window_widgets_text_input)
    free_demo_window_widgets_tooltips_state(&state.demo_window_widgets_tooltips)
    free_demo_window_widgets_tree_nodes_state(&state.demo_window_widgets_tree_nodes)
    free_demo_window_widgets_vertical_sliders_state(&state.demo_window_widgets_vertical_sliders)
}
