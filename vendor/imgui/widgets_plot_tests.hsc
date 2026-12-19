package imgui

import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: PlotLines, PlotHistogram: the scale PlotEx works out from the values, or is
 * given, as where it draws the bars, upstream's behavior as the expectation. Each runs frames of test_fixtures.hsc's
 * UiFixture.
 */

/**
 * Where a histogram's bars reach: the highest and lowest y of their opaque vertices, and the plot's inner rectangle.
 * Anti-aliased fills put those half a pixel inside the rectangle asked for, the fringe outside them.
 */
HistogramFrame :: struct {
    top     : f32,
    bottom  : f32,
    inner   : ImRect,
    hovered : i32,
}

/** Two frames of a window "W" holding a histogram of values, the second's bars measured. */
run_histogram_frames :: fn(
    g : ptr[mut ImGuiContext],
    values : ptr[mut f32[2]],
    scale_min : f32,
    scale_max : f32
) -> HistogramFrame {
    seen := HistogramFrame.{}
    for frame in 0..<2 {
        g.io.mouse_pos = NOWHERE
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
        set_next_window_size(g, f32.[300, 200])
        _ = begin(g, "W")
        window :: get_current_window(g)
        vtx_start :: window.draw_list.vtx_buffer.count
        data := ImGuiPlotArrayGetterData.{values = &values[0], stride = cast[i32](size_of(f32))}
        seen.hovered = plot_ex(
            g,
            .Histogram,
            "Histogram",
            plot_array_getter,
            cast[rawptr](&data),
            2,
            0,
            "",
            scale_min,
            scale_max,
            f32.[0, 80]
        )
        frame_bb :: g.last_item_data.nav_rect
        seen.inner = ImRect.{frame_bb.min + g.style.frame_padding, frame_bb.max - g.style.frame_padding}
        seen.top = FLT_MAX
        seen.bottom = -FLT_MAX
        col :: get_color_u32(g, .PlotHistogram)
        vertices :: window.draw_list.vtx_buffer
        for i in vtx_start..<vertices.count {
            vtx :: vertices[i]
            if vtx.col == col {
                seen.top = min(seen.top, vtx.pos.y - AA_INSET)
                seen.bottom = max(seen.bottom, vtx.pos.y + AA_INSET)
            }
        }
        end(g)
        render(g)
    }
    return seen
}

/** How far inside its rectangle an anti-aliased fill's opaque vertices are, in pixels. */
AA_INSET :: cast[f32](0.5)

plot_ex_works_out_its_scale_from_the_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    values := f32.[5, 10]

    // Unspecified (FLT_MAX), the scale is the values' own: 5 at the bottom, 10 at the top
    auto :: run_histogram_frames(g, &values, FLT_MAX, FLT_MAX)
    testing.expect_eq(t, auto.hovered, -1, "nothing hovered")
    testing.expect_eq(t, auto.top, auto.inner.min.y, "the largest value reaches the top")
    testing.expect_eq(t, auto.bottom, auto.inner.max.y, "the bars stand on the bottom, the smallest value")

    // Given 0 to 20, 10 is halfway up
    given :: run_histogram_frames(g, &values, 0, 20)
    testing.expect_eq(t, given.top, (given.inner.min.y + given.inner.max.y) * 0.5, "10 of 0 to 20 is halfway up")
    testing.expect_eq(t, given.bottom, given.inner.max.y, "from the bottom, zero")

    // A scale across zero puts the zero line inside: -10 to 10 has it halfway
    across :: run_histogram_frames(g, &values, -10, 10)
    middle :: (across.inner.min.y + across.inner.max.y) * 0.5
    testing.expect_eq(t, across.bottom, middle, "bars stand on the zero line")
    testing.expect_eq(t, across.top, across.inner.min.y, "10 of -10 to 10 is the top")
    return .Ok
}

plot_lines_and_histogram_lay_out_a_frame_and_label #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    values := f32.[1, 3, 2, 4]
    for frame in 0..<2 {
        g.io.mouse_pos = NOWHERE
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
        set_next_window_size(g, f32.[300, 200])
        _ = begin(g, "W")
        window :: get_current_window(g)
        pos :: window.dc.cursor_pos
        plot_lines(g, "Lines", &values[0], 4, 0, "overlay", FLT_MAX, FLT_MAX, f32.[100, 40])
        rect :: g.last_item_data.rect
        frame_rect :: g.last_item_data.nav_rect
        if frame == 1 {
            testing.expect(t, frame_rect.min.x == pos.x && frame_rect.max.x == pos.x + 100, "its frame the size asked")
            testing.expect_eq(t, frame_rect.max.y, pos.y + 40, "and high")
            label_w :: calc_text_size(g, "Lines").x
            testing.expect_eq(t, rect.max.x, frame_rect.max.x + g.style.item_inner_spacing.x + label_w, "label after")
            testing.expect_eq(t, window.dc.cursor_pos.y, pos.y + 40 + g.style.item_spacing.y, "laid out below")
        }
        plot_histogram(g, "##hidden", &values[0], 4)
        if frame == 1 {
            testing.expect_eq(
                t,
                g.last_item_data.rect.max.x,
                g.last_item_data.nav_rect.max.x,
                "a hidden label adds no width"
            )
        }
        end(g)
        render(g)
    }
    return .Ok
}
