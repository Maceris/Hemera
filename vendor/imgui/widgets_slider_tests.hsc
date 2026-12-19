package imgui

import intrinsics from "base:intrinsics"
import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: SliderScalar, SliderFloat, SliderInt, etc., upstream's behavior as the
 * expectation: the ratio a value is at and back, linear and logarithmic, and a click setting the value. The frames are
 * widgets_drag_tests.hsc's.
 */

linear_ratios_and_values_go_both_ways #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](25), 0, 100, 0, 0), 0.25, "25 is a quarter of 0..100")
    expect_near(t, scale_value_from_ratio_t(.Float, 0.25, cast[f32](0), 100, 0, 0), 25, "and back")
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](25), 100, 0, 0, 0), 0.75, "three quarters of 100..0")
    expect_near(t, scale_value_from_ratio_t(.Float, 0.75, cast[f32](100), 0, 0, 0), 25, "and back")
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](150), 0, 100, 0, 0), 1, "clamped to the range")
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](5), 5, 5, 0, 0), 0, "0 for an empty range")
    testing.expect_eq(t, scale_value_from_ratio_t(.Float, -1, cast[f32](3), 7, 0, 0), 3, "the least at or below 0")
    testing.expect_eq(t, scale_value_from_ratio_t(.Float, 2, cast[f32](3), 7, 0, 0), 7, "the most at or above 1")

    // Integers round to the nearest, so a click lands on the grab drawn there
    testing.expect_eq(t, scale_value_from_ratio_t(.S32, 0.44, cast[i32](0), 10, 0, 0), 4, "4.4 to 4")
    testing.expect_eq(t, scale_value_from_ratio_t(.S32, 0.46, cast[i32](0), 10, 0, 0), 5, "4.6 to 5")
    testing.expect_eq(t, scale_value_from_ratio_t(.S32, 0.46, cast[i32](10), 0, 0, 0), 5, "backwards, 5.4 to 5")
    testing.expect_eq(t, scale_value_from_ratio_t(.U32, 0.5, cast[u32](0), 4_000_000, 0, 0), 2_000_000, "U32")
    testing.expect_eq(
        t,
        scale_value_from_ratio_t(.S64, 0.5, IM_S64_MIN / 2, IM_S64_MAX / 2, 0, 0),
        0,
        "the middle of half S64's range"
    )
    expect_near(t, scale_ratio_from_value_t(.S32, cast[i32](5), 0, 10, 0, 0), 0.5, "5 of 0..10")
    expect_near(t, scale_ratio_from_value_t(.U64, cast[u64](1), 0, 4, 0, 0), 0.25, "U64")
    return .Ok
}

logarithmic_ratios_and_values_go_both_ways #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    epsilon : f32 = 0.001
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](10), 1, 100, epsilon, 0), 0.5, "10 is half of 1..100")
    expect_near(t, scale_value_from_ratio_t(.Float, 0.5, cast[f32](1), 100, epsilon, 0), 10, "and back")
    expect_near(t, scale_ratio_from_value_t(.Double, cast[f64](10), 100, 1, epsilon, 0), 0.5, "backwards, a double")
    expect_near(
        t,
        cast[f32](scale_value_from_ratio_t(.Double, 0.25, cast[f64](1), 10000, epsilon, 0)),
        10,
        "a quarter of 1..10000"
    )
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](-10), -100, -1, epsilon, 0), 0.5, "entirely negative")
    expect_near(t, scale_value_from_ratio_t(.Float, 0.5, cast[f32](-100), -1, epsilon, 0), -10, "and back")

    // A range across 0: 0 is the middle of -10..10, and values snap to it within the deadzone
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](0), -10, 10, epsilon, 0.1), 0.5, "0 at the middle")
    testing.expect_eq(t, scale_value_from_ratio_t(.Float, 0.55, cast[f32](-10), 10, epsilon, 0.1), 0, "snapped")
    above :: scale_value_from_ratio_t(.Float, 0.8, cast[f32](-10), 10, epsilon, 0.1)
    testing.expect(t, above > 0 && above < 10, "above the deadzone, positive")
    expect_near(t, scale_ratio_from_value_t(.Float, above, -10, 10, epsilon, 0.1), 0.8, "and back")
    below :: scale_value_from_ratio_t(.Float, 0.2, cast[f32](-10), 10, epsilon, 0.1)
    testing.expect(t, below < 0 && below > -10, "below it, negative")
    expect_near(t, scale_ratio_from_value_t(.Float, below, -10, 10, epsilon, 0.1), 0.2, "and back")

    // 0 at an end is fudged to epsilon, but reached at the extents
    testing.expect_eq(t, scale_value_from_ratio_t(.Float, 0, cast[f32](0), 1, epsilon, 0), 0, "0 at ratio 0")
    expect_near(t, scale_ratio_from_value_t(.Float, cast[f32](0), 0, 1, epsilon, 0), 0, "and 0's ratio is 0")
    return .Ok
}

/** A frame of slider_float "##slider" over v, from 0 to 100. */
slider_float_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, v : ptr[mut f32]) -> WidgetTestFrame {
    begin_widget_test_frame(g, mouse, down)
    changed :: slider_float(g, "##slider", v, 0, 100)
    result :: WidgetTestFrame.{changed, g.last_item_data.nav_rect, g.last_item_data.id}
    end_widget_test_frame(g)
    return result
}

/** A frame of slider_int "##slider" over v, from 0 to 10. */
slider_int_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, v : ptr[mut i32]) -> WidgetTestFrame {
    begin_widget_test_frame(g, mouse, down)
    changed :: slider_int(g, "##slider", v, 0, 10)
    result :: WidgetTestFrame.{changed, g.last_item_data.nav_rect, g.last_item_data.id}
    end_widget_test_frame(g)
    return result
}

/** A frame of v_slider_int "##vslider" over v, from 0 to 10, 20 by 100 pixels. */
v_slider_int_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, v : ptr[mut i32]) -> WidgetTestFrame {
    begin_widget_test_frame(g, mouse, down)
    changed :: v_slider_int(g, "##vslider", f32.[20, 100], v, 0, 10)
    result :: WidgetTestFrame.{changed, g.last_item_data.rect, g.last_item_data.id}
    end_widget_test_frame(g)
    return result
}

a_click_on_a_slider_sets_its_value #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    v : f32 = 0
    _ = slider_float_frame(g, NOWHERE, false, &v)
    frame :: slider_float_frame(g, NOWHERE, false, &v).frame
    testing.expect(t, frame.max.x > frame.min.x, "drawn the second frame")

    /*
     * Where the grab's middle can go: the frame less its padding and half the grab at each end. new_frame floors the
     * mouse's position, so the value expected is the one at the floored position, rounded to "%{.3}".
     */
    grab_half :: g.style.grab_min_size * 0.5
    usable_min :: frame.min.x + 2 + grab_half
    usable_max :: frame.max.x - 2 - grab_half
    middle :: rect_middle(frame)
    expected_at :: fn(x : f32, low : f32, high : f32) -> f32 {
        return (intrinsics.floor(x) - low) / (high - low) * 100
    }

    clicked :: slider_float_frame(g, middle, true, &v)
    testing.expect(t, clicked.changed, "a click in the middle changes it")
    testing.expect_eq(t, g.active_id, clicked.id, "and makes it active")
    expected_middle :: expected_at(middle.x, usable_min, usable_max)
    testing.expect_within(t, v, expected_middle - 0.0011, expected_middle + 0.0011, "to the middle of 0..100")
    testing.expect_within(t, v, 49, 51, "about 50")

    // Dragged past the end, it stops at the most; the grab is half its size from the frame's padding
    _ = slider_float_frame(g, f32.[frame.max.x + 50, rect_middle(frame).y], true, &v)
    testing.expect_eq(t, v, 100, "dragged past the right end, the most")
    released :: slider_float_frame(g, f32.[frame.max.x + 50, rect_middle(frame).y], false, &v)
    testing.expect(t, g.active_id != released.id, "let go")

    // A quarter of the way along
    quarter :: f32.[usable_min + (usable_max - usable_min) * 0.25, middle.y]
    _ = slider_float_frame(g, quarter, true, &v)
    expected_quarter :: expected_at(quarter.x, usable_min, usable_max)
    testing.expect_within(t, v, expected_quarter - 0.0011, expected_quarter + 0.0011, "a quarter along")
    testing.expect_within(t, v, 24, 26, "about 25")
    _ = slider_float_frame(g, quarter, false, &v)
    return .Ok
}

a_click_on_an_int_slider_lands_on_the_nearest_step #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    v : i32 = 0
    _ = slider_int_frame(g, NOWHERE, false, &v)
    frame :: slider_int_frame(g, NOWHERE, false, &v).frame

    // An integer slider's grab is a step long: the frame less padding, over the 11 values of 0..10
    slider_sz :: (frame.max.x - frame.min.x) - 4
    grab_sz :: max(slider_sz / 11, g.style.grab_min_size)
    usable_min :: frame.min.x + 2 + grab_sz * 0.5
    usable_len :: slider_sz - grab_sz
    at :: f32.[usable_min + usable_len * 0.32 + 0.5, rect_middle(frame).y]
    clicked :: slider_int_frame(g, at, true, &v)
    testing.expect(t, clicked.changed, "changed")
    testing.expect_eq(t, v, 3, "3.2 to 3")
    _ = slider_int_frame(g, at, false, &v)
    return .Ok
}

a_vertical_slider_has_its_least_at_the_bottom #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    v : i32 = 5
    _ = v_slider_int_frame(g, NOWHERE, false, &v)
    frame :: v_slider_int_frame(g, NOWHERE, false, &v).frame
    testing.expect_eq(t, frame.max.y - frame.min.y, 100, "its size")
    _ = v_slider_int_frame(g, f32.[rect_middle(frame).x, frame.min.y + 1], true, &v)
    testing.expect_eq(t, v, 10, "the top is the most")
    _ = v_slider_int_frame(g, f32.[rect_middle(frame).x, frame.max.y + 20], true, &v)
    testing.expect_eq(t, v, 0, "dragged below the bottom, the least")
    _ = v_slider_int_frame(g, NOWHERE, false, &v)
    return .Ok
}
