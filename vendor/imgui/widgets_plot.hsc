package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: PlotLines, PlotHistogram
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_PLOT_PORTED :: true

// [SECTION] Widgets: PlotLines, PlotHistogram

/*
 * - PlotEx() [Internal]
 * - PlotLines()
 * - PlotHistogram()
 *
 * Plot/Graph widgets are not very good.
 * Consider using ImPlot (https://github.com/epezent/implot) which is much better!
 */

/**
 * PlotEx: a framed plot of values, as lines or a histogram, with a tooltip on the value hovered.
 *
 * @param label Shown up to any "##", at its right, and its ID.
 * @param values_getter A value, from data and its index.
 * @param values_count How many values there are.
 * @param values_offset The index drawn first; the values wrap around from there.
 * @param overlay_text Text centered at its top; "" for none.
 * @param scale_min_arg The value at its bottom; FLT_MAX for the values' smallest (NaNs left out).
 * @param scale_max_arg The value at its top; FLT_MAX for the values' largest.
 * @param size_arg Its frame's size: 0 across for the item width, 0 down for a line of text; below 0 for that far from
 *     the window's right or bottom.
 * @return The index of the value hovered, or -1 for none.
 */
plot_ex :: fn(
    g : ptr[mut ImGuiContext],
    plot_type : ImGuiPlotType,
    label : string,
    values_getter : (fn(a0 : rawptr, a1 : i32) -> f32),
    data : rawptr,
    values_count : i32,
    values_offset : i32,
    overlay_text : string,
    scale_min_arg : f32,
    scale_max_arg : f32,
    size_arg : ImVec2
) -> i32 {
    window :: get_current_window(g)
    if window.skip_items {
        return -1
    }

    style :: &g.style
    id :: window_get_id(g, window, label)

    label_size :: calc_text_size(g, label, true)
    frame_size :: calc_item_size(g, size_arg, calc_item_width(g), label_size.y + style.frame_padding.y * 2)

    frame_bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + frame_size}
    inner_bb :: ImRect.{frame_bb.min + style.frame_padding, frame_bb.max - style.frame_padding}
    total_bb :: ImRect.{
        frame_bb.min,
        frame_bb.max + f32.[if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0 }, 0]
    }
    item_size_rect(g, total_bb, style.frame_padding.y)
    if !item_add(g, total_bb, id, &frame_bb, ImGuiItemFlags_NoNav) {
        return -1
    }
    hovered := false
    _ = button_behavior_flags(g, frame_bb, id, &hovered, null)

    // Determine scale from values if not specified
    scale_min := scale_min_arg
    scale_max := scale_max_arg
    if scale_min == FLT_MAX || scale_max == FLT_MAX {
        v_min := FLT_MAX
        v_max := -FLT_MAX
        for i in 0..<values_count {
            v :: values_getter(data, i)
            // Ignore NaN values
            if v != v {
                continue
            }
            v_min = min(v_min, v)
            v_max = max(v_max, v)
        }
        if scale_min == FLT_MAX {
            scale_min = v_min
        }
        if scale_max == FLT_MAX {
            scale_max = v_max
        }
    }

    render_frame(g, frame_bb.min, frame_bb.max, get_color_u32(g, .FrameBg), true, style.frame_rounding)

    values_count_min :: if plot_type == .Lines { 2 } else { 1 }
    idx_hovered : i32 = -1
    if values_count >= values_count_min {
        res_w :: min(cast[i32](frame_size.x), values_count) + (if plot_type == .Lines { -1 } else { 0 })
        item_count :: values_count + (if plot_type == .Lines { -1 } else { 0 })

        // Tooltip on hover
        if hovered && rect_contains(inner_bb, g.io.mouse_pos) {
            t :: base.clamp((g.io.mouse_pos.x - inner_bb.min.x) / (inner_bb.max.x - inner_bb.min.x), 0.0, 0.999)
            v_idx :: cast[i32](t * cast[f32](item_count))
            assert(v_idx >= 0 && v_idx < values_count, "the value hovered is one of them")

            v0 :: values_getter(data, (v_idx + values_offset) % values_count)
            v1 :: values_getter(data, (v_idx + 1 + values_offset) % values_count)
            // Upstream writes the values "%8.4g": Hemera's formats have no %g, so they're the shortest, 8 wide
            if plot_type == .Lines {
                set_tooltip(g, "%: %{8}\n%: %{8}", v_idx, v0, v_idx + 1, v1)
            }
            else if plot_type == .Histogram {
                set_tooltip(g, "%: %{8}", v_idx, v0)
            }
            idx_hovered = v_idx
        }

        t_step :: 1.0 / cast[f32](res_w)
        inv_scale :: if scale_min == scale_max { 0.0 } else { 1.0 / (scale_max - scale_min) }

        v0 :: values_getter(data, (0 + values_offset) % values_count)
        t0 := cast[f32](0)
        // Point in the normalized space of our target rectangle
        tp0 := f32.[t0, 1 - im_saturate((v0 - scale_min) * inv_scale)]
        // Where does the zero line stands
        histogram_zero_line_t :: if scale_min * scale_max < 0 {
            1 + scale_min * inv_scale
        }
        else if scale_min < 0 {
            0.0
        }
        else {
            1.0
        }

        col_base :: get_color_u32(g, if plot_type == .Lines { ImGuiCol.PlotLines } else { ImGuiCol.PlotHistogram })
        col_hovered :: get_color_u32(
            g,
            if plot_type == .Lines { ImGuiCol.PlotLinesHovered } else { ImGuiCol.PlotHistogramHovered }
        )

        for n in 0..<res_w {
            t1 :: t0 + t_step
            v1_idx :: cast[i32](t0 * cast[f32](item_count) + 0.5)
            assert(v1_idx >= 0 && v1_idx < values_count, "the value drawn is one of them")
            v1 :: values_getter(data, (v1_idx + values_offset + 1) % values_count)
            tp1 :: f32.[t1, 1 - im_saturate((v1 - scale_min) * inv_scale)]

            /*
             * We could render lower-level to save a bit of CPU.
             * ImLerp(ImVec2, ImVec2, ImVec2): each axis by its own t
             */
            pos0 := inner_bb.min + (inner_bb.max - inner_bb.min) * tp0
            pos1 := inner_bb.min
                + (inner_bb.max - inner_bb.min)
                    * (if plot_type == .Lines { tp1 } else { f32.[tp1.x, histogram_zero_line_t] })
            if plot_type == .Lines {
                draw_list_add_line(
                    window.draw_list,
                    pos0,
                    pos1,
                    if idx_hovered == v1_idx { col_hovered } else { col_base }
                )
            }
            else if plot_type == .Histogram {
                if pos1.x >= pos0.x + 2 {
                    pos1.x -= 1
                }
                if pos0.y > pos1.y {
                    swap_y :: pos0.y
                    pos0.y = pos1.y
                    pos1.y = swap_y
                }
                draw_list_add_rect_filled(
                    window.draw_list,
                    pos0,
                    pos1,
                    if idx_hovered == v1_idx { col_hovered } else { col_base }
                )
            }

            t0 = t1
            tp0 = tp1
        }
    }

    // Text overlay
    if overlay_text.count != 0 {
        render_text_clipped(
            g,
            f32.[frame_bb.min.x, frame_bb.min.y + style.frame_padding.y],
            frame_bb.max,
            overlay_text,
            null,
            f32.[0.5, 0.0]
        )
    }

    if label_size.x > 0 {
        render_text(g, f32.[frame_bb.max.x + style.item_inner_spacing.x, inner_bb.min.y], label)
    }

    /*
     * Return hovered index or -1 if none are hovered.
     * This is currently not exposed in the public API because we need a larger redesign of the whole thing, but in the
     * short-term we are making it available in PlotEx().
     */
    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return idx_hovered
}

/** What plot_array_getter reads: values every stride bytes. Scoped, as it points at the caller's values. */
ImGuiPlotArrayGetterData :: struct #scoped {
    values : ptr[f32],
    /** Bytes from one value to the next */
    stride : i32,
}

/** Plot_ArrayGetter: the value at an index of a strided array, data an ImGuiPlotArrayGetterData. */
plot_array_getter :: fn(data : rawptr, idx : i32) -> f32 {
    plot_data :: cast[ptr[ImGuiPlotArrayGetterData]](data)
    values :: cast[rawptr](plot_data.values)
    v :: cast[ptr[f32]](values + cast[usize](idx) * cast[usize](plot_data.stride))^
    return v
}

/**
 * PlotLines(values): values plotted as a line.
 *
 * @param values The first value; values_count of them follow, stride bytes apart.
 * @param stride Bytes from one value to the next; size_of(f32) for an array of them.
 */
plot_lines :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values : ptr[f32],
    values_count : i32,
    values_offset : i32 = 0,
    overlay_text : string = "",
    scale_min : f32 = FLT_MAX,
    scale_max : f32 = FLT_MAX,
    graph_size : ImVec2 = f32.[0, 0],
    stride : i32 = cast[i32](size_of(f32))
) {
    data := ImGuiPlotArrayGetterData.{values = values, stride = stride}
    _ = plot_ex(
        g,
        .Lines,
        label,
        plot_array_getter,
        cast[rawptr](&data),
        values_count,
        values_offset,
        overlay_text,
        scale_min,
        scale_max,
        graph_size
    )
}

/** PlotLines(values_getter): the values a getter gives plotted as a line. */
plot_lines_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values_getter : (fn(a0 : rawptr, a1 : i32) -> f32),
    data : rawptr,
    values_count : i32,
    values_offset : i32 = 0,
    overlay_text : string = "",
    scale_min : f32 = FLT_MAX,
    scale_max : f32 = FLT_MAX,
    graph_size : ImVec2 = f32.[0, 0]
) {
    _ = plot_ex(
        g,
        .Lines,
        label,
        values_getter,
        data,
        values_count,
        values_offset,
        overlay_text,
        scale_min,
        scale_max,
        graph_size
    )
}

// Plot Histogram (the data provided _is_ histogram data. it doesn't compute the histogram of your data)
/**
 * PlotHistogram(values): values plotted as bars.
 *
 * @param values The first value; values_count of them follow, stride bytes apart.
 * @param stride Bytes from one value to the next; size_of(f32) for an array of them.
 */
plot_histogram :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values : ptr[f32],
    values_count : i32,
    values_offset : i32 = 0,
    overlay_text : string = "",
    scale_min : f32 = FLT_MAX,
    scale_max : f32 = FLT_MAX,
    graph_size : ImVec2 = f32.[0, 0],
    stride : i32 = cast[i32](size_of(f32))
) {
    data := ImGuiPlotArrayGetterData.{values = values, stride = stride}
    _ = plot_ex(
        g,
        .Histogram,
        label,
        plot_array_getter,
        cast[rawptr](&data),
        values_count,
        values_offset,
        overlay_text,
        scale_min,
        scale_max,
        graph_size
    )
}

/** PlotHistogram(values_getter): the values a getter gives plotted as bars. */
plot_histogram_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    values_getter : (fn(a0 : rawptr, a1 : i32) -> f32),
    data : rawptr,
    values_count : i32,
    values_offset : i32 = 0,
    overlay_text : string = "",
    scale_min : f32 = FLT_MAX,
    scale_max : f32 = FLT_MAX,
    graph_size : ImVec2 = f32.[0, 0]
) {
    _ = plot_ex(
        g,
        .Histogram,
        label,
        values_getter,
        data,
        values_count,
        values_offset,
        overlay_text,
        scale_min,
        scale_max,
        graph_size
    )
}
