package imgui

import testing from "std:testing"

/*
 * Tests of the Widgets: ComboBox section, upstream's behavior as the expectation. The ones that open a combo drive
 * frames of test_fixtures.hsc's UiFixture, and wait for the sections a combo reaches: popups, Selectable and the list
 * clipper.
 */

FRUITS :: string.["Apple", "Banana", "Cherry", "Date"]

/** An item a getter gave, or "<none>". */
item_or_none :: fn(item : string?) -> string {
    return item or_else "<none>"
}

combo_getters_find_each_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    items := ComboItemsText.{"Apple\0Banana\0\0Hidden\0"}
    testing.expect(t, item_or_none(items_single_string_getter(cast[rawptr](&items), 0)) == "Apple", "the first item")
    testing.expect(
        t,
        item_or_none(items_single_string_getter(cast[rawptr](&items), 1)) == "Banana",
        "the second, after the first's 0"
    )
    testing.expect(
        t,
        item_or_none(items_single_string_getter(cast[rawptr](&items), 2)) == "<none>",
        "an empty item ends them"
    )
    testing.expect(
        t,
        item_or_none(items_single_string_getter(cast[rawptr](&items), 5)) == "<none>",
        "none past the last"
    )

    unterminated := ComboItemsText.{"One\0Two"}
    testing.expect(
        t,
        item_or_none(items_single_string_getter(cast[rawptr](&unterminated), 1)) == "Two",
        "the string's end ends the last"
    )
    testing.expect(
        t,
        item_or_none(items_single_string_getter(cast[rawptr](&unterminated), 2)) == "<none>",
        "and there are no more"
    )

    array := ComboItemsArray.{FRUITS}
    testing.expect(t, item_or_none(items_array_getter(cast[rawptr](&array), 2)) == "Cherry", "an array's item by index")
    testing.expect(t, item_or_none(items_array_getter(cast[rawptr](&array), 4)) == "<none>", "none past its count")
    return .Ok
}

combo_popup_heights_count_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = begin_layout_frame(g)
    style :: &g.style
    testing.expect_eq(t, calc_max_popup_height_from_item_count(g, 0), FLT_MAX, "no items: no limit")
    testing.expect_eq(t, calc_max_popup_height_from_item_count(g, -1), FLT_MAX, "below 0: no limit")
    testing.expect_eq(
        t,
        calc_max_popup_height_from_item_count(g, 8),
        (g.font_size + style.item_spacing.y) * 8 - style.item_spacing.y + style.window_padding.y * 2,
        "8 lines, the spacing between them, and the window's padding"
    )
    end_layout_frame(g)
    return .Ok
}

/** A combo's state across frames, and what the last frame did. */
ComboState :: struct {
    current : i32 = 1,
    changed : bool,
    /** The combo's item, its frame and label */
    total : ImRect,
}

/** A frame of a window "Combos" holding a combo of FRUITS, the mouse where asked. */
run_combo_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut ComboState], mouse : ImVec2, down : bool) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "Combos")
    state.changed = combo_str_array(g, "Fruit", &state.current, FRUITS)
    state.total = g.last_item_data.rect
    end(g)
    render(g)
}

/** Whether the combo's popup window is open: begun this frame. */
combo_popup_window :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    match find_window_by_name(g, "##Combo_00") {
        case Some(window) => {
            if window.active {
                return window
            }
        }
        case None => {}
    }
    return null
}

/** A click at a place: the mouse moved there, pressed in a frame, let go in the next. */
click_combo_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut ComboState], at : ImVec2) {
    run_combo_frame(g, state, at, false)
    run_combo_frame(g, state, at, true)
    run_combo_frame(g, state, at, false)
}

combo_opens_and_chooses_an_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_POPUPS_PORTED || !WIDGETS_SELECTABLE_PORTED || !IMGUI_LIST_CLIPPER_PORTED {
        return testing.skip(t, "needs popups, Selectable and the list clipper")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := ComboState.{}
    run_combo_frame(g, &state, NOWHERE, false)
    run_combo_frame(g, &state, NOWHERE, false)
    style :: &g.style

    // Closed: a frame as wide as an item is, the label after it
    frame_height :: get_frame_height(g)
    label_size :: calc_text_size(g, "Fruit", false)
    window :: find_window_by_name(g, "Combos") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    item_width :: im_trunc(window.dc.item_width)
    testing.expect_eq(
        t,
        rect_get_size(&state.total),
        f32.[item_width + style.item_inner_spacing.x + label_size.x, frame_height],
        "the frame, the inner spacing, then the label"
    )
    testing.expect(t, combo_popup_window(g) == null, "closed until clicked")
    testing.expect_eq(
        t,
        g.combo_preview_data.preview_rect,
        ImRect.{state.total.min, state.total.min + f32.[item_width - frame_height, frame_height]},
        "its preview left of the arrow button"
    )

    // Clicked: open, the popup below it, at least as wide as its frame
    click_combo_frame(g, &state, state.total.min + f32.[5, 5])
    run_combo_frame(g, &state, state.total.min + f32.[5, 5], false)
    popup :: combo_popup_window(g) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the popup's open")
        }
    testing.expect(t, popup.size.x >= item_width, "as wide as the frame at least")
    testing.expect_eq(t, popup.pos.y, state.total.max.y, "just below it")
    testing.expect(t, !state.changed, "nothing chosen yet")

    // Choosing the third item, Cherry
    line :: get_text_line_height_with_spacing(g)
    cherry :: popup.dc.cursor_start_pos + f32.[5, line * 2 + g.font_size * 0.5]
    click_combo_frame(g, &state, cherry)
    testing.expect_eq(t, state.current, 2, "Cherry chosen")
    run_combo_frame(g, &state, NOWHERE, false)
    testing.expect(t, combo_popup_window(g) == null, "and the popup closed")
    return .Ok
}

combo_of_zero_separated_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_POPUPS_PORTED {
        return testing.skip(t, "needs popups")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = begin_layout_frame(g)
    current : i32 = 1
    testing.expect(t, !combo(g, "Pick", &current, "Zero\0One\0Two\0"), "closed, nothing changes")
    total :: g.last_item_data.rect
    testing.expect_eq(t, g.combo_preview_data.preview_rect.min, total.min, "the preview where the frame starts")
    current = 7
    testing.expect(t, !combo(g, "Out", &current, "Zero\0One\0"), "an index out of range shows no preview")
    testing.expect_eq(t, current, 7, "and is left as it is")
    end_layout_frame(g)
    return .Ok
}
