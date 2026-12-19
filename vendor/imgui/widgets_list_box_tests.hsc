package imgui

import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: ListBox and Widgets: Value helpers, upstream's behavior as the expectation.
 * Each runs frames of test_fixtures.hsc's UiFixture.
 */

LIST_BOX_ITEMS :: string.["Apple", "Banana", "Cherry"]

/** A frame of a window "W" at (20, 20), 300 by 200, holding a list box of LIST_BOX_ITEMS over current. */
run_list_box_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, current : ptr[mut i32]) -> bool {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "W")
    items := LIST_BOX_ITEMS
    changed :: list_box(g, "Fruit", current, items[..])
    end(g)
    render(g)
    return changed
}

list_box_selects_the_item_clicked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // ListBox reaches the list clipper, AlignTextToFramePadding and Items_ArrayGetter
    if !IMGUI_LIST_CLIPPER_PORTED || !WIDGETS_LAYOUT_PORTED || !WIDGETS_COMBO_PORTED {
        return testing.skip(t, "needs ImGuiListClipper, Widgets: Low-level Layout helpers and Widgets: ComboBox")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    current : i32 = 0
    _ = run_list_box_frame(g, NOWHERE, false, &current)
    testing.expect(t, !run_list_box_frame(g, NOWHERE, false, &current), "unchanged with no click")

    // The list box sits at the window's first cursor; its items start a frame padding in, a line with spacing apart
    window :: find_window_by_name(g, "W") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window was begun")
        }
    first_y :: window.dc.cursor_start_pos.y + g.style.frame_padding.y
    second :: f32.[window.dc.cursor_start_pos.x + 20, first_y + get_text_line_height_with_spacing(g) * 1.5]
    _ = run_list_box_frame(g, second, true, &current)
    changed :: run_list_box_frame(g, second, false, &current)
    testing.expect(t, changed, "a click changes it")
    testing.expect_eq(t, current, 1, "to the item clicked")
    return .Ok
}

value_writes_a_prefixed_value #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !WIDGETS_TEXT_PORTED {
        return testing.skip(t, "needs Widgets: Text")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame in 0..<2 {
        g.io.mouse_pos = NOWHERE
        new_frame(g)
        _ = begin(g, "W")
        value(g, "b", true)
        testing.expect_eq(t, rect_get_width(&g.last_item_data.rect), calc_text_size(g, "b: true").x, "b: true")
        value_int(g, "i", cast[i32](-42))
        testing.expect_eq(t, rect_get_width(&g.last_item_data.rect), calc_text_size(g, "i: -42").x, "i: -42")
        value_int(g, "u", cast[u32](7))
        testing.expect_eq(t, rect_get_width(&g.last_item_data.rect), calc_text_size(g, "u: 7").x, "u: 7")
        value_float(g, "f", 1.5)
        testing.expect_eq(t, rect_get_width(&g.last_item_data.rect), calc_text_size(g, "f: 1.500").x, "3 decimals")
        value_float(g, "f", 1.5, "%{.1}")
        testing.expect_eq(t, rect_get_width(&g.last_item_data.rect), calc_text_size(g, "f: 1.5").x, "its format")
        end(g)
        render(g)
    }
    return .Ok
}
