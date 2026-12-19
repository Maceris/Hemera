package imgui

import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: DragScalar, DragFloat, DragInt, etc., upstream's behavior as the expectation.
 * Each runs frames of test_fixtures.hsc's UiFixture, the mouse set directly as run_window_frame sets it.
 */

/** Starts a frame with the mouse where asked, in a window "W" at (20, 20), 300 by 200. */
begin_widget_test_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, right_down : bool = false) {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    g.io.mouse_down[1] = right_down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200], ImGuiCond.FirstUseEver)
    _ = begin(g, "W")
}

/** Ends the frame begin_widget_test_frame started. */
end_widget_test_frame :: fn(g : ptr[mut ImGuiContext]) {
    end(g)
    render(g)
}

/** What a frame of one widget gives: whether its value changed, and its frame (the item's nav rectangle). */
WidgetTestFrame :: struct {
    changed : bool,
    frame : ImRect,
    id : ImGuiID,
}

/** A frame of drag_float "##drag" over v, at speed 0.5. */
drag_float_frame :: fn(
    g : ptr[mut ImGuiContext],
    mouse : ImVec2,
    down : bool,
    v : ptr[mut f32],
    right_down : bool = false
) -> WidgetTestFrame {
    begin_widget_test_frame(g, mouse, down, right_down)
    changed :: drag_float(g, "##drag", v, 0.5)
    result :: WidgetTestFrame.{changed, g.last_item_data.nav_rect, g.last_item_data.id}
    end_widget_test_frame(g)
    return result
}

/** A frame of drag_int "##drag" over v, at speed 1, from 0 to 10. */
drag_int_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, v : ptr[mut i32]) -> WidgetTestFrame {
    begin_widget_test_frame(g, mouse, down)
    changed :: drag_int(g, "##drag", v, 1, 0, 10)
    result :: WidgetTestFrame.{changed, g.last_item_data.nav_rect, g.last_item_data.id}
    end_widget_test_frame(g)
    return result
}

/** The middle of a rectangle. */
rect_middle :: fn(r : ImRect) -> ImVec2 {
    return (r.min + r.max) * 0.5
}

dragging_a_drag_float_moves_it_by_speed_times_the_mouse_delta #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    v : f32 = 0
    _ = drag_float_frame(g, NOWHERE, false, &v)
    shown :: drag_float_frame(g, NOWHERE, false, &v)
    testing.expect(t, shown.frame.max.x > shown.frame.min.x, "drawn the second frame")
    at :: rect_middle(shown.frame)

    pressed :: drag_float_frame(g, at, true, &v)
    testing.expect_eq(t, g.active_id, pressed.id, "a click makes it active")
    testing.expect(t, !pressed.changed && v == 0, "without changing it")

    moved :: drag_float_frame(g, at + f32.[20, 0], true, &v)
    testing.expect(t, moved.changed, "20 pixels right changes it")
    testing.expect_eq(t, v, 10, "by 20 times the speed, 0.5")
    _ = drag_float_frame(g, at + f32.[30, 0], true, &v)
    testing.expect_eq(t, v, 15, "10 more pixels, 5 more")
    _ = drag_float_frame(g, at + f32.[26, 3], true, &v)
    testing.expect_eq(t, v, 13, "4 back, 2 less; up and down don't count")

    released :: drag_float_frame(g, at + f32.[26, 3], false, &v)
    testing.expect(t, !released.changed && v == 13, "let go, it stays")
    testing.expect(t, g.active_id != released.id, "and isn't active")
    return .Ok
}

a_right_click_cancels_a_drag_back_to_where_it_started #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    v : f32 = 2
    _ = drag_float_frame(g, NOWHERE, false, &v)
    at :: rect_middle(drag_float_frame(g, NOWHERE, false, &v).frame)
    _ = drag_float_frame(g, at, true, &v)
    _ = drag_float_frame(g, at + f32.[20, 0], true, &v)
    testing.expect_eq(t, v, 12, "dragged to 12")
    _ = drag_float_frame(g, at + f32.[20, 0], true, &v, true)
    cancelled :: drag_float_frame(g, at + f32.[20, 0], true, &v, false)
    testing.expect(t, cancelled.changed, "the right button let go cancels")
    testing.expect_eq(t, v, 2, "back to the value it had when clicked")
    testing.expect(t, g.active_id != cancelled.id, "and lets go of it")
    return .Ok
}

a_drag_int_stops_at_its_bounds #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    v : i32 = 5
    _ = drag_int_frame(g, NOWHERE, false, &v)
    at :: rect_middle(drag_int_frame(g, NOWHERE, false, &v).frame)
    _ = drag_int_frame(g, at, true, &v)
    _ = drag_int_frame(g, at + f32.[2, 0], true, &v)
    testing.expect_eq(t, v, 5, "2 pixels isn't past the threshold, half of io.mouse_drag_threshold")
    _ = drag_int_frame(g, at + f32.[5, 0], true, &v)
    testing.expect_eq(t, v, 8, "past it, the frame's 3 pixels at speed 1")
    _ = drag_int_frame(g, at + f32.[60, 0], true, &v)
    testing.expect_eq(t, v, 10, "stopped at the most")
    _ = drag_int_frame(g, at + f32.[-60, 0], true, &v)
    testing.expect_eq(t, v, 0, "and at the least")
    _ = drag_int_frame(g, at + f32.[-60, 0], false, &v)
    return .Ok
}

drag_behavior_wraps_and_tells_clamping_on_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    low : i32 = 0
    high : i32 = 10
    testing.expect(t, temp_input_is_clamp_enabled(g, ImGuiSliderFlags_AlwaysClamp, .S32, &low, &high), "clamped")
    testing.expect(t, !temp_input_is_clamp_enabled(g, ImGuiSliderFlags_None, .S32, &low, &high), "only when asked")
    testing.expect(
        t,
        !temp_input_is_clamp_enabled(g, ImGuiSliderFlags_ClampOnInput, .S32, &low, &low),
        "not a 0..0 range, without ImGuiSliderFlags_ClampZeroRange"
    )
    testing.expect(
        t,
        temp_input_is_clamp_enabled(g, ImGuiSliderFlags_AlwaysClamp, .S32, &high, &high),
        "a 10..10 range is clamped"
    )
    testing.expect(t, temp_input_is_clamp_enabled(g, ImGuiSliderFlags_ClampOnInput, .S32, null, &high), "one side")
    testing.expect(
        t,
        !temp_input_is_clamp_enabled(g, ImGuiSliderFlags_ClampOnInput, .S32, &high, &low),
        "a backwards range isn't"
    )

    // A drag past a wrapping range's end comes around from its start, as the mouse would make it
    g.active_id_source = .Mouse
    g.drag_current_accum_dirty = true
    g.drag_current_accum = 4
    v : i32 = 8
    testing.expect(t, drag_behavior_t(g, .S32, &v, 1, 0, 9, "%", ImGuiSliderFlags_WrapAround), "changed")
    testing.expect_eq(t, v, 2, "8 + 4 is 12, 2 past 9 in 0..9")
    return .Ok
}
