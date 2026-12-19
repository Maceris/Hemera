package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Low-level Layout helpers.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_LAYOUT_PORTED :: true

// [SECTION] Widgets: Low-level Layout helpers

/*
 * - Spacing()
 * - Dummy()
 * - NewLine()
 * - AlignTextToFramePadding()
 * - SeparatorEx() [Internal]
 * - Separator()
 * - SplitterBehavior() [Internal]
 * - ShrinkWidths() [Internal]
 */

/** Spacing: an empty item of no size, so the cursor moves down by the style's item spacing. */
spacing :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    item_size(g, f32.[0, 0])
}

/**
 * Dummy: an empty item of a given size, which takes its room in the layout and can be hovered and tested like any
 * other.
 *
 * @param size Its width and height, in pixels.
 */
dummy :: fn(g : ptr[mut ImGuiContext], size : ImVec2) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + size}
    item_size(g, size)
    item_add(g, bb, 0)
}

/**
 * NewLine: ends the current line, even after same_line or in a horizontal layout; on an empty line, moves down by a
 * line of text.
 */
new_line :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    backup_layout_type :: window.dc.layout_type
    window.dc.layout_type = .Vertical
    window.dc.is_same_line = false
    // In the event that we are on a line with items that is smaller that FontSize high, we will preserve its height.
    if window.dc.curr_line_size.y > 0 {
        item_size(g, f32.[0, 0])
    }
    else {
        item_size(g, f32.[0, g.font_size])
    }
    window.dc.layout_type = backup_layout_type
}

/**
 * AlignTextToFramePadding: the current line made as tall as a framed widget, its text baseline moved down by the
 * frame padding, so text submitted next lines up with the frames beside it.
 */
align_text_to_frame_padding :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    window.dc.curr_line_size.y = max(window.dc.curr_line_size.y, g.font_size + g.style.frame_padding.y * 2)
    window.dc.curr_line_text_base_offset = max(window.dc.curr_line_text_base_offset, g.style.frame_padding.y)
}

/*
 * Horizontal/vertical separating line
 * FIXME: Surprisingly, this seemingly trivial widget is a victim of many different legacy/tricky layout issues.
 * Note how thickness == 1.0f is handled specifically as not moving CursorPos by 'thickness', but other values are.
 */
/**
 * SeparatorEx: a separating line, an item of its own.
 *
 * @param flags One of ImGuiSeparatorFlags_Horizontal (across the work rectangle, `thickness` high) and
 *     ImGuiSeparatorFlags_Vertical (the current line's height, `thickness` wide), not both; with
 *     ImGuiSeparatorFlags_SpanAllColumns too, a horizontal one inside legacy columns spans them all.
 * @param thickness In pixels, above 0; it's what the line takes in the layout too.
 */
separator_ex :: fn(g : ptr[mut ImGuiContext], flags : ImGuiSeparatorFlags, thickness : f32) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    // Check that only 1 option is selected
    assert(
        im_is_power_of_two(flags & (ImGuiSeparatorFlags_Horizontal | ImGuiSeparatorFlags_Vertical)),
        "ImGui: separator_ex takes one of ImGuiSeparatorFlags_Horizontal and ImGuiSeparatorFlags_Vertical"
    )
    assert(thickness > 0, "ImGui: separator_ex's thickness above 0")

    if (flags & ImGuiSeparatorFlags_Vertical) != 0 {
        // Vertical separator, for menu bars (use current line height).
        y1 :: window.dc.cursor_pos.y
        y2 :: window.dc.cursor_pos.y + window.dc.curr_line_size.y
        bb :: ImRect.{f32.[window.dc.cursor_pos.x, y1], f32.[window.dc.cursor_pos.x + thickness, y2]}
        item_size(g, f32.[thickness, 0])
        if !item_add(g, bb, 0) {
            return void
        }

        // Draw
        draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, get_color_u32(g, .Separator))
        if g.log_enabled {
            log_text(g, " |")
        }
    }
    else if (flags & ImGuiSeparatorFlags_Horizontal) != 0 {
        // Horizontal Separator
        x1 := window.dc.cursor_pos.x
        x2 := window.work_rect.max.x

        /*
         * Preserve legacy behavior inside Columns()
         * Before Tables API happened, we relied on Separator() to span all columns of a Columns() set.
         * We currently don't need to provide the same feature for tables because tables naturally have border
         * features.
         */
        columns :: if (flags & ImGuiSeparatorFlags_SpanAllColumns) != 0 { window.dc.current_columns } else { null }
        if columns != null {
            x1 = window.pos.x + window.dc.indent.x // Used to be Pos.x before 2023/10/03
            x2 = window.pos.x + window.size.x
            push_columns_background(g)
        }

        /*
         * We don't provide our width to the layout so that it doesn't get fed back into AutoFit
         * FIXME: This prevents ->CursorMaxPos based bounding box evaluation from working (e.g. TableEndCell)
         */

        /*
         * Between 1.71 and 1.92.7, we maintained a hack where a 1.0f thin Separator() would not impact layout.
         * This was mostly chosen to allow backward compatibility with user's code assuming zero-height when calculating
         * height for layout (e.g. bottom alignment of a status bar).
         * In order to handle scaling we need to scale separator thickness and it would not make sense to have a
         * disparity depending on height.
         * //float thickness_for_layout = (thickness == 1.0f) ? 0.0f : thickness; // FIXME: See 1.70/1.71 Separator()
         * change: makes legacy 1-px separator not affect layout yet. Should change.
         */
        bb :: ImRect.{f32.[x1, window.dc.cursor_pos.y], f32.[x2, window.dc.cursor_pos.y + thickness]}
        item_size(g, f32.[0, thickness])

        if item_add(g, bb, 0) {
            // Draw
            draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, get_color_u32(g, .Separator))
            if g.log_enabled {
                log_rendered_text(g, &bb.min, "--------------------------------\n")
            }
        }
        match columns {
            case Some(columns_) => {
                pop_columns_background(g)
                columns_.line_min_y = window.dc.cursor_pos.y
            }
            case None => {}
        }
    }
}

/**
 * Separator: a horizontal line across the window's work rectangle, or a vertical one in a horizontal layout (a menu
 * bar); inside legacy columns, across all of them.
 */
separator :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if window.skip_items {
        return void
    }

    // Those flags should eventually be configurable by the user
    flags := if window.dc.layout_type == .Horizontal {
        ImGuiSeparatorFlags_Vertical
    }
    else {
        ImGuiSeparatorFlags_Horizontal
    }

    // Only applies to legacy Columns() api as they relied on Separator() a lot.
    if window.dc.current_columns != null {
        flags |= ImGuiSeparatorFlags_SpanAllColumns
    }

    separator_ex(g, flags, max(g.style.separator_size, 1.0))
}

/**
 * SeparatorTextEx: a horizontal separator with a label in it, placed by the style's separator_text_align.
 *
 * @param id The item's ID, 0 for one that can't be interacted with.
 * @param label Shown, up to its end: the caller cuts any "##" off.
 * @param extra_w Room kept after the label, in pixels, for something same_line puts there.
 */
separator_text_ex :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, label : string, extra_w : f32) {
    window :: current_window_must(g)
    style :: &g.style

    label_size :: calc_text_size(g, label, false)
    pos :: window.dc.cursor_pos
    padding :: style.separator_text_padding

    separator_thickness :: style.separator_text_border_size
    min_size :: f32.[label_size.x + extra_w + padding.x * 2, max(label_size.y + padding.y * 2, separator_thickness)]
    bb :: ImRect.{pos, f32.[window.work_rect.max.x, pos.y + min_size.y]}
    // ImMax(padding.y, ImTrunc((style.SeparatorTextSize - label_size.y) * 0.5f));
    text_baseline_y :: im_trunc((rect_get_height(&bb) - label_size.y) * style.separator_text_align.y + 0.999)
    item_size(g, min_size, text_baseline_y)
    if !item_add(g, bb, id) {
        return void
    }

    sep1_x1 :: pos.x
    sep2_x2 :: bb.max.x
    seps_y :: im_trunc((bb.min.y + bb.max.y) * 0.5) + 1

    label_avail_w :: max(cast[f32](0), sep2_x2 - sep1_x1 - padding.x * 2)
    label_pos :: f32.[
        pos.x + padding.x + max(cast[f32](0), (label_avail_w - label_size.x - extra_w) * style.separator_text_align.x),
        pos.y + text_baseline_y
    ] // FIXME-ALIGN

    // This allows using SameLine() to position something in the 'extra_w'
    window.dc.cursor_pos_prev_line.x = label_pos.x + label_size.x

    separator_col :: get_color_u32(g, .Separator)
    if label_size.x > 0 {
        sep1_x2 :: label_pos.x - style.item_spacing.x
        sep2_x1 :: label_pos.x + label_size.x + extra_w + style.item_spacing.x
        if sep1_x2 > sep1_x1 && separator_thickness > 0 {
            draw_list_add_line_h(
                window.draw_list,
                sep1_x1,
                sep1_x2,
                seps_y,
                separator_col,
                separator_thickness,
                ImDrawFlags_StrokeCenterBiased
            )
        }
        if sep2_x2 > sep2_x1 && separator_thickness > 0 {
            draw_list_add_line_h(
                window.draw_list,
                sep2_x1,
                sep2_x2,
                seps_y,
                separator_col,
                separator_thickness,
                ImDrawFlags_StrokeCenterBiased
            )
        }
        if g.log_enabled {
            log_set_next_text_decoration(g, "---", "")
        }
        render_text_ellipsis(
            g,
            window.draw_list,
            label_pos,
            f32.[bb.max.x, bb.max.y + style.item_spacing.y],
            bb.max.x,
            label,
            &label_size
        )
    }
    else {
        if g.log_enabled {
            log_text(g, "---")
        }
        if separator_thickness > 0 {
            draw_list_add_line_h(
                window.draw_list,
                sep1_x1,
                sep2_x2,
                seps_y,
                separator_col,
                separator_thickness,
                ImDrawFlags_StrokeCenterBiased
            )
        }
    }
}

/**
 * SeparatorText: a horizontal separator with a label in it.
 *
 * @param label Shown, up to any "##".
 */
separator_text :: fn(g : ptr[mut ImGuiContext], label : string) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    /*
     * The SeparatorText() vs SeparatorTextEx() distinction is designed to be considerate that we may want:
     * - allow separator-text to be draggable items (would require a stable ID + a noticeable highlight)
     * - this high-level entry point to allow formatting? (which in turn may require ID separate from formatted string)
     * - because of this we probably can't turn 'const char* label' into 'const char* fmt, ...'
     * Otherwise, we can decide that users wanting to drag this would layout a dedicated drag-item,
     * and then we can turn this into a format function.
     */
    bytes :: string_bytes(label)
    separator_text_ex(g, 0, string_of_bytes(bytes[0..<find_rendered_text_end(bytes)]), 0)
}

/*
 * Using 'hover_visibility_delay' allows us to hide the highlight and mouse cursor for a short time, which can be
 * convenient to reduce visual noise.
 */
/**
 * SplitterBehavior: a bar between two panes that's dragged to move room from one to the other.
 *
 * @param bb The bar, in screen pixels.
 * @param id Its ID.
 * @param axis The axis it moves along: .X for a vertical bar between panes side by side, .Y for a horizontal one.
 * @param size1 The first pane's size (left or above), in pixels; dragging changes it.
 * @param size2 The second pane's size, in pixels; dragging changes it by the opposite amount.
 * @param min_size1 The least size1 is dragged down to, in pixels.
 * @param min_size2 The least size2 is dragged down to, in pixels.
 * @param hover_extend How far the bar is hoverable past bb on each side along `axis`, in pixels.
 * @param hover_visibility_delay How long it's hovered, in seconds, before its highlight and resize cursor show.
 * @param bg_col A color drawn under the bar, or one with alpha 0 for none.
 * @return Whether it's held this frame.
 */
splitter_behavior :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    axis : ImGuiAxis,
    size1 : ptr[mut f32],
    size2 : ptr[mut f32],
    min_size1 : f32,
    min_size2 : f32,
    hover_extend : f32 = 0.0,
    hover_visibility_delay : f32 = 0.0,
    bg_col : u32 = 0
) -> bool {
    window :: current_window_must(g)

    if !item_add(g, bb, id, null, ImGuiItemFlags_NoNav) {
        return false
    }

    /*
     * FIXME: AFAIK the only leftover reason for passing ImGuiButtonFlags_AllowOverlap here is
     * to allow caller of SplitterBehavior() to call SetItemAllowOverlap() after the item.
     * Nowadays we would instead want to use SetNextItemAllowOverlap() before the item.
     * Upstream adds ImGuiButtonFlags_AllowOverlap under #ifndef IMGUI_DISABLE_OBSOLETE_FUNCTIONS, which the port is
     * without (README, What Isn't Ported); it's kept, as upstream's default build has it.
     */
    button_flags := ImGuiButtonFlags_FlattenChildren
    button_flags |= ImGuiButtonFlags_AllowOverlap

    bb_interact := bb
    rect_expand_vec2(&bb_interact, if axis == .Y { f32.[0, hover_extend] } else { f32.[hover_extend, 0] })
    // Until Widgets: Main is ported, the spike's button_behavior, which takes no flags
    state :: button_behavior(g, bb_interact, id)
    hovered :: state.hovered
    held :: state.held
    if hovered {
        // for IsItemHovered(), because bb_interact is larger than bb
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredRect
    }

    if held || (hovered && g.hovered_id_previous_frame == id && g.hovered_id_timer >= hover_visibility_delay) {
        set_mouse_cursor(g, if axis == .Y { .ResizeNS } else { .ResizeEW })
    }

    bb_render := bb
    if held {
        mouse_offset :: g.io.mouse_pos - g.active_id_click_offset - bb_interact.min
        mouse_delta := if axis == .X { mouse_offset.x } else { mouse_offset.y }

        // Minimum pane size
        size_1_maximum_delta :: max(cast[f32](0), size1^ - min_size1)
        size_2_maximum_delta :: max(cast[f32](0), size2^ - min_size2)
        if mouse_delta < -size_1_maximum_delta {
            mouse_delta = -size_1_maximum_delta
        }
        if mouse_delta > size_2_maximum_delta {
            mouse_delta = size_2_maximum_delta
        }

        // Apply resize
        if mouse_delta != 0 {
            size1^ = max(size1^ + mouse_delta, min_size1)
            size2^ = max(size2^ - mouse_delta, min_size2)
            rect_translate(&bb_render, if axis == .X { f32.[mouse_delta, 0] } else { f32.[0, mouse_delta] })
            mark_item_edited(g, id)
        }
    }

    // Render at new position
    if (bg_col & IM_COL32_A_MASK) != 0 {
        draw_list_add_rect_filled(window.draw_list, bb_render.min, bb_render.max, bg_col, 0)
    }
    col :: get_color_u32(
        g,
        if held {
            ImGuiCol.SeparatorActive
        }
        else if hovered && g.hovered_id_timer >= hover_visibility_delay {
            ImGuiCol.SeparatorHovered
        }
        else {
            ImGuiCol.Separator
        }
    )
    draw_list_add_rect_filled(window.draw_list, bb_render.min, bb_render.max, col, 0)

    return held
}

/**
 * ShrinkWidthItemComparer: ImQsort's order for shrink_widths, the widest first, and of equal widths (to the pixel,
 * truncated), the higher index first.
 *
 * @param lhs An ImGuiShrinkWidthItem.
 * @param rhs Another.
 * @return Below 0 when lhs goes first, above 0 when rhs does, 0 for the same item.
 */
shrink_width_item_comparer :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[ImGuiShrinkWidthItem]](lhs)
    b :: cast[ptr[ImGuiShrinkWidthItem]](rhs)
    d :: cast[i32](b.width - a.width)
    if d != 0 {
        return d
    }
    return b.index - a.index
}

/*
 * Shrink excess width from a set of item, by removing width from the larger items first.
 * Set items Width to -1.0f to disable shrinking this item.
 */
/**
 * ShrinkWidths: items' widths made smaller by a total, the widest first, then rounded down to whole pixels with the
 * remainder given back a pixel at a time. The items are left sorted, widest first.
 *
 * Upstream takes a pointer and a count; a view of the items here.
 *
 * @param items The items: width is changed, initial_width is how wide each may grow back to, index orders equal
 *     widths. A width of -1 isn't shrunk.
 * @param width_excess_arg How much to take off, in pixels, in all.
 * @param width_min The least any item is shrunk to, in pixels.
 */
shrink_widths :: fn(items : mut ImGuiShrinkWidthItem[], width_excess_arg : f32, width_min : f32) {
    count :: items.count
    if count == 0 {
        // Bounds: upstream is never given none, and reads items[0]
        return void
    }
    width_excess := width_excess_arg
    if count == 1 {
        if items[0].width >= 0 {
            items[0].width = max(items[0].width - width_excess, width_min)
        }
        return void
    }
    // Sort largest first, smallest last.
    im_qsort(cast[mut rawptr](&items[0]), count, size_of(ImGuiShrinkWidthItem), shrink_width_item_comparer)
    count_same_width := cast[usize](1)
    loop {
        loop {
            if count_same_width < count && items[0].width <= items[count_same_width].width {
                count_same_width += 1
            }
            else {
                break
            }
        }
        max_width_to_remove_per_item := if count_same_width < count && items[count_same_width].width >= 0 {
            items[0].width - items[count_same_width].width
        }
        else {
            items[0].width - 1
        }
        max_width_to_remove_per_item = min(items[0].width - width_min, max_width_to_remove_per_item)
        if max_width_to_remove_per_item <= 0 {
            break
        }
        base_width_to_remove_per_item :: min(width_excess / cast[f32](count_same_width), max_width_to_remove_per_item)
        for item_n in 0..<count_same_width {
            width_to_remove_for_this_item :: min(base_width_to_remove_per_item, items[item_n].width - width_min)
            items[item_n].width -= width_to_remove_for_this_item
            width_excess -= width_to_remove_for_this_item
        }
    }
    while width_excess > 0.001 && count_same_width < count

    /*
     * Round width and redistribute remainder
     * Ensure that e.g. the right-most tab of a shrunk tab-bar always reaches exactly at the same distance from the
     * right-most edge of the tab bar separator.
     */
    width_excess = 0
    for n in 0..<count {
        width_rounded :: im_trunc(items[n].width)
        width_excess += items[n].width - width_rounded
        items[n].width = width_rounded
    }
    loop {
        for n in 0..<count {
            if width_excess <= 0 {
                break
            }
            width_to_add :: min(items[n].initial_width - items[n].width, 1.0)
            items[n].width += width_to_add
            width_excess -= width_to_add
        }
    }
    while width_excess > 0
}
