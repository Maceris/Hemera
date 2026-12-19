package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsComboBoxes().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_COMBO_BOXES_PORTED :: true

// [SECTION] DemoWindowWidgetsComboBoxes()

/** DemoWindowWidgetsComboBoxes's statics. */
DemoWindowWidgetsComboBoxesState :: struct {
    flags : imgui.ImGuiComboFlags = 0,
    /** Here we store our selection data as an index. */
    item_selected_idx : i32 = 0,
    /** The filter in "combo 2 (w/ filter)"; its items are on the heap. */
    filter : imgui.ImGuiTextFilter,
    item_current_2 : i32 = 0,
    /** If the selection isn't within 0..count, Combo won't display a preview */
    item_current_3 : i32 = -1,
    item_current_4 : i32 = 0,
}

/** Frees what the state holds on the heap: its filter's items. */
free_demo_window_widgets_combo_boxes_state :: fn(state : ptr[mut DemoWindowWidgetsComboBoxesState]) {
    array_free(&state.filter.items)
}

DEMO_WINDOW_WIDGETS_COMBO_BOXES_ITEMS :: string.[
    "AAAA",
    "BBBB",
    "CCCC",
    "DDDD",
    "EEEE",
    "FFFF",
    "GGGG",
    "HHHH",
    "IIII",
    "JJJJ",
    "KKKK",
    "LLLLLLL",
    "MMMM",
    "OOOOOOO"
]

/*
 * Upstream's lambda for "combo 5 (function)": `[](void* data, int n) { return ((const char**)data)[n]; }`, over the
 * items the user data points at.
 */
demo_window_widgets_combo_boxes_item_getter :: fn(data : rawptr, n : i32) -> string? {
    items :: cast[ptr[string[DEMO_WINDOW_WIDGETS_COMBO_BOXES_ITEMS.count]]](data)
    if n < 0 || cast[usize](n) >= items.count {
        return null
    }
    return items[cast[usize](n)]
}

demo_window_widgets_combo_boxes :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsComboBoxesState]
) {
    if imgui.tree_node(g, "Combo") {
        imgui_demo_marker(g, 1477, "Widgets/Combo")
        /*
         * Combo Boxes are also called "Dropdown" in other systems
         * Expose flags as checkbox for the demo
         */
        _ = imgui.checkbox_flags(
            g,
            "ImGuiComboFlags_PopupAlignLeft",
            &state.flags,
            imgui.ImGuiComboFlags_PopupAlignLeft
        )
        imgui.same_line(g)
        help_marker(g, "Only makes a difference if the popup is larger than the combo")
        if imgui.checkbox_flags(g, "ImGuiComboFlags_NoArrowButton", &state.flags, imgui.ImGuiComboFlags_NoArrowButton) {
            // Clear incompatible flags
            state.flags &= ~imgui.ImGuiComboFlags_NoPreview
        }
        if imgui.checkbox_flags(g, "ImGuiComboFlags_NoPreview", &state.flags, imgui.ImGuiComboFlags_NoPreview) {
            // Clear incompatible flags
            state.flags &= ~(imgui.ImGuiComboFlags_NoArrowButton | imgui.ImGuiComboFlags_WidthFitPreview)
        }
        if imgui.checkbox_flags(
            g,
            "ImGuiComboFlags_WidthFitPreview",
            &state.flags,
            imgui.ImGuiComboFlags_WidthFitPreview
        ) {
            state.flags &= ~imgui.ImGuiComboFlags_NoPreview
        }

        // Override default popup height
        if imgui.checkbox_flags(g, "ImGuiComboFlags_HeightSmall", &state.flags, imgui.ImGuiComboFlags_HeightSmall) {
            state.flags &= ~(imgui.ImGuiComboFlags_HeightMask_ & ~imgui.ImGuiComboFlags_HeightSmall)
        }
        if imgui.checkbox_flags(g, "ImGuiComboFlags_HeightRegular", &state.flags, imgui.ImGuiComboFlags_HeightRegular) {
            state.flags &= ~(imgui.ImGuiComboFlags_HeightMask_ & ~imgui.ImGuiComboFlags_HeightRegular)
        }
        if imgui.checkbox_flags(g, "ImGuiComboFlags_HeightLargest", &state.flags, imgui.ImGuiComboFlags_HeightLargest) {
            state.flags &= ~(imgui.ImGuiComboFlags_HeightMask_ & ~imgui.ImGuiComboFlags_HeightLargest)
        }

        /*
         * Using the generic BeginCombo() API, you have full control over how to display the combo contents.
         * (your selection data could be an index, a pointer to the object, an id for the object, a flag intrusively
         * stored in the object itself, etc.)
         */
        items := DEMO_WINDOW_WIDGETS_COMBO_BOXES_ITEMS

        /*
         * Pass in the preview value visible before opening the combo (it could technically be different contents or not
         * pulled from items[]) Bounds: the selection is only ever set to one of the items
         */
        combo_preview_value :: items[cast[usize](clamp(state.item_selected_idx, 0, cast[i32](items.count) - 1))]
        if imgui.begin_combo(g, "combo 1", combo_preview_value, state.flags) {
            for n in 0..<items.count {
                is_selected :: state.item_selected_idx == cast[i32](n)
                if imgui.selectable(g, items[n], is_selected) {
                    state.item_selected_idx = cast[i32](n)
                }

                // Set the initial focus when opening the combo (scrolling + keyboard navigation focus)
                if is_selected {
                    imgui.set_item_default_focus(g)
                }
            }
            imgui.end_combo(g)
        }

        /*
         * Show case embedding a filter using a simple trick: displaying the filter inside combo contents.
         * See https://github.com/ocornut/imgui/issues/718 for advanced/esoteric alternatives.
         */
        if imgui.begin_combo(g, "combo 2 (w/ filter)", combo_preview_value, state.flags) {
            if imgui.is_window_appearing(g) {
                imgui.set_keyboard_focus_here(g)
                imgui.text_filter_clear(g, &state.filter)
            }
            imgui.set_next_item_shortcut(g, imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.F))
            imgui.set_next_item_width(g, -imgui.FLT_MIN)
            // Until Widgets: InputText is ported (ImGuiTextFilter::Draw is an InputText)
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.text_filter_draw_with_hint(g, &state.filter, "##Filter", "Filter (incl -excl)")
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }

            for n in 0..<items.count {
                is_selected :: state.item_selected_idx == cast[i32](n)
                if imgui.text_filter_pass_filter(&state.filter, items[n]) {
                    if imgui.selectable(g, items[n], is_selected) {
                        state.item_selected_idx = cast[i32](n)
                    }
                }
            }
            imgui.end_combo(g)
        }

        imgui.spacing(g)
        imgui.separator_text(g, "One-liner variants")
        help_marker(
            g,
            "The Combo() function is not greatly useful apart from cases were you want to embed all options in a single strings.\nFlags above don't apply to this section."
        )

        /*
         * Simplified one-liner Combo() API, using values packed in a single constant string
         * This is a convenience for when the selection set is small and known at compile-time.
         */
        _ = imgui.combo(g, "combo 3 (one-liner)", &state.item_current_2, "aaaa\0bbbb\0cccc\0dddd\0eeee\0\0")

        /*
         * Simplified one-liner Combo() using an array of const char*
         * This is not very useful (may obsolete): prefer using BeginCombo()/EndCombo() for full control.
         */
        _ = imgui.combo_str_array(g, "combo 4 (array)", &state.item_current_3, items[..])

        // Simplified one-liner Combo() using an accessor function
        _ = imgui.combo_fn(
            g,
            "combo 5 (function)",
            &state.item_current_4,
            demo_window_widgets_combo_boxes_item_getter,
            &items,
            cast[i32](items.count)
        )

        imgui.tree_pop(g)
    }
}
