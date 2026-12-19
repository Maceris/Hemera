package imgui

import testing from "std:testing"

/*
 * Tests of the section Widgets: InputScalar, InputFloat, InputInt, etc., upstream's behavior as the expectation. Each
 * runs frames of test_fixtures.hsc's UiFixture: a window with an InputInt and an InputFloat, clicked and typed into.
 */

/** What scalar_frame shows, and what it saw. */
ScalarFrame :: struct {
    int_value : i32 = 5,
    float_value : f32 = 1.0,
    /** What input_int and input_float returned */
    int_changed : bool,
    float_changed : bool,
    /** The groups the two widgets make, their field, buttons and label */
    int_rect : ImRect,
    float_rect : ImRect,
}

/** A frame with the mouse where asked: "Int" (step 1, fast 100) and "Float" (step 0.5, "%{.2}") in a window "W". */
scalar_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut ScalarFrame], mouse : ImVec2, down : bool) {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[400, 200], ImGuiCond.FirstUseEver)
    _ = begin(g, "W")
    frame.int_changed = input_int(g, "Int", &frame.int_value)
    frame.int_rect = g.last_item_data.rect
    frame.float_changed = input_float(g, "Float", &frame.float_value, 0.5, 0.0, "%{.2}")
    frame.float_rect = g.last_item_data.rect
    end(g)
    render(g)
}

/**
 * Where a widget's step button is: the "+" button is the last before the label, the "-" one before it.
 *
 * @param group The widget's group, from its field to its label.
 * @param label The label shown after the buttons.
 * @param plus The "+" button rather than the "-" one.
 */
scalar_button_center :: fn(g : ptr[mut ImGuiContext], group : ImRect, label : string, plus : bool) -> ImVec2 {
    button_size :: get_frame_height(g)
    spacing :: g.style.item_inner_spacing.x
    plus_max_x :: group.max.x - calc_text_size(g, label).x - spacing
    center_x :: plus_max_x - button_size * 0.5 - (if plus { 0.0 } else { button_size + spacing })
    return f32.[im_trunc(center_x), im_trunc((group.min.y + group.max.y) * 0.5)]
}

/** Clicks at a point: a frame over it, one pressed, one released. Gives back whether the Int changed when pressed. */
scalar_click :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut ScalarFrame], at : ImVec2) -> bool {
    scalar_frame(g, frame, at, false)
    scalar_frame(g, frame, at, true)
    changed :: frame.int_changed || frame.float_changed
    scalar_frame(g, frame, at, false)
    return changed
}

input_int_steps_by_its_buttons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := ScalarFrame.{}
    scalar_frame(g, &frame, NOWHERE, false)
    scalar_frame(g, &frame, NOWHERE, false)
    testing.expect(t, !frame.int_changed, "nothing changes untouched")

    plus :: scalar_button_center(g, frame.int_rect, "Int", true)
    minus :: scalar_button_center(g, frame.int_rect, "Int", false)
    testing.expect(t, scalar_click(g, &frame, plus), "clicking + changes it")
    testing.expect_eq(t, frame.int_value, 6, "by the step")
    testing.expect(t, scalar_click(g, &frame, minus), "clicking - changes it")
    testing.expect_eq(t, frame.int_value, 5, "back by the step")

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), true)
    _ = scalar_click(g, &frame, plus)
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), false)
    testing.expect_eq(t, frame.int_value, 105, "by the fast step with Ctrl held")

    float_plus :: scalar_button_center(g, frame.float_rect, "Float", true)
    _ = scalar_click(g, &frame, float_plus)
    testing.expect_eq(t, frame.float_value, 1.5, "InputFloat steps by its step")
    return .Ok
}

/** Clicks into a widget's text field, selects all of it, types text and presses Enter. */
scalar_type :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut ScalarFrame], group : ImRect, text : string) {
    field :: f32.[im_trunc(group.min.x + 10), im_trunc((group.min.y + group.max.y) * 0.5)]
    scalar_frame(g, frame, field, false)
    scalar_frame(g, frame, field, true)
    scalar_frame(g, frame, field, false)
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), true)
    io_add_key_event(&g.io, .A, true)
    scalar_frame(g, frame, field, false)
    io_add_key_event(&g.io, .A, false)
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), false)
    scalar_frame(g, frame, field, false)
    io_add_input_characters_utf8(&g.io, text)
    scalar_frame(g, frame, field, false)
    io_add_key_event(&g.io, .Enter, true)
    scalar_frame(g, frame, field, false)
    io_add_key_event(&g.io, .Enter, false)
    scalar_frame(g, frame, field, false)
}

input_int_reads_what_is_typed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := ScalarFrame.{}
    scalar_frame(g, &frame, NOWHERE, false)
    scalar_frame(g, &frame, NOWHERE, false)
    scalar_type(g, &frame, frame.int_rect, "-12")
    testing.expect_eq(t, frame.int_value, -12, "a negative number typed")
    scalar_type(g, &frame, frame.int_rect, "42")
    testing.expect_eq(t, frame.int_value, 42, "then another")
    scalar_type(g, &frame, frame.float_rect, "2.25")
    testing.expect_eq(t, frame.float_value, 2.25, "InputFloat reads a decimal")
    testing.expect_eq(t, frame.int_value, 42, "leaving the Int alone")
    return .Ok
}

set_next_item_ref_val_keeps_a_copy_for_the_next_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    value : i32 = 0x01020304
    set_next_item_ref_val(g, .S32, &value)
    value = 0
    testing.expect(t, (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasRefVal) != 0, "the flag set")
    data :: g.next_item_data.ref_val.data
    testing.expect(t, data[0] == 4 && data[1] == 3 && data[2] == 2 && data[3] == 1, "the value's bytes copied")
    return .Ok
}
