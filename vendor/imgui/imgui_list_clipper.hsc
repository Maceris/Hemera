package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiListClipper.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LIST_CLIPPER_PORTED :: true

// [SECTION] ImGuiListClipper

/*
 * FIXME-TABLE: This prevents us from using ImGuiListClipper _inside_ a table cell.
 * The problem we have is that without a Begin/End scheme for rows using the clipper is ambiguous.
 */
get_skip_item_for_list_clipping :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return match g.current_table {
        case Some(table) => table.host_skip_items
        case None => current_window_must(g).skip_items
    }
}

im_gui_list_clipper_sort_and_fuse_ranges :: fn(ranges : ptr[mut ImGuiListClipperRange[..]], offset : i32 = 0) {
    if cast[i32](ranges.count) - offset <= 1 {
        return void
    }
    first :: cast[usize](offset)

    /*
     * Helper to order ranges and fuse them together if possible (bubble sort is fine as we are only sorting 2-3
     * entries)
     */
    for sort_end in 1..<(ranges.count - first) #reverse {
        for i in first..<(sort_end + first) {
            // Bounds: i + 1 is at most sort_end + first, before the count, which the checks can't follow
            if i >= ranges.count || i + 1 >= ranges.count {
                break
            }
            if ranges[i].min > ranges[i + 1].min {
                swapped :: ranges[i]
                ranges[i] = ranges[i + 1]
                ranges[i + 1] = swapped
            }
        }
    }

    // Now fuse ranges together as much as possible.
    i := first + 1
    loop {
        // Bounds: i is at least 1, and before the count as the loop's condition says
        if i == 0 || i >= ranges.count {
            break
        }
        current :: ranges[i]
        previous :: &ranges[i - 1]
        assert(
            !current.pos_to_index_convert && !previous.pos_to_index_convert,
            "ImGuiListClipper: ranges are converted to indices before they're fused"
        )
        if previous.max >= current.min {
            previous.min = min(previous.min, current.min)
            previous.max = max(previous.max, current.max)
            runtime.array_remove(ranges, i)
            i -= 1
        }
        i += 1
    }
    while i < ranges.count
}

im_gui_list_clipper_seek_cursor_and_setup_prev_line :: fn(
    g : ptr[mut ImGuiContext],
    clipper : ptr[mut ImGuiListClipper],
    pos_y : f32,
    line_height : f32
) {
    /*
     * Set cursor position and a few other things so that SetScrollHereY() and Columns() can work when seeking cursor.
     * FIXME: It is problematic that we have to do that here, because custom/equivalent end-user code would stumble on
     * the same issue.
     * The clipper should probably have a final step to display the last item in a regular manner, maybe with an
     * opt-out flag for data sets which may have costly seek?
     */
    window :: current_window_must(g)
    off_y :: pos_y - window.dc.cursor_pos.y
    window.dc.cursor_pos.y = pos_y
    window.dc.cursor_max_pos.y = max(window.dc.cursor_max_pos.y, pos_y - g.style.item_spacing.y)
    // Setting those fields so that SetScrollHereY() can properly function after the end of our clipper usage.
    window.dc.cursor_pos_prev_line.y = window.dc.cursor_pos.y - line_height
    /*
     * If we end up needing more accurate data (to e.g. use SameLine) we may as well make the clipper have a fourth
     * step to let user process and display the last item in their list.
     */
    window.dc.prev_line_size.y = line_height - g.style.item_spacing.y
    match window.dc.current_columns {
        case Some(columns) => {
            // Setting this so that cell Y position are set properly
            columns.line_min_y = window.dc.cursor_pos.y
        }
        case None => {}
    }
    match g.current_table {
        case Some(table) => {
            if table.is_inside_row {
                table_end_row(g, table)
            }
            row_increase :: cast[i32]((off_y / line_height) + 0.5)
            /*
             * If your clipper item height is != from actual table row height, consider using
             * ImGuiListClipperFlags_NoSetTableRowCounters. See #8886.
             */
            if row_increase > 0 && (clipper.flags & ImGuiListClipperFlags_NoSetTableRowCounters) == 0 {
                table.current_row += row_increase
                table.row_bg_color_counter += row_increase
            }
            table.row_pos_y2 = window.dc.cursor_pos.y
        }
        case None => {}
    }
}

/**
 * ImGuiListClipper's destructor: ends the clipper if it's still stepping.
 *
 * @param list_clipper A clipper made as ImGuiListClipper.{}, begun or not; it isn't freed itself.
 */
free_list_clipper :: fn(g : ptr[mut ImGuiContext], list_clipper : ptr[mut ImGuiListClipper]) {
    list_clipper_end(g, list_clipper)
}

/*
 * The clipper's data in g.clipper_temp_data: the top of the stack, the clipper stepped or ended being the last one
 * begun. Upstream reaches it through the clipper's TempData, which a nested clipper's Begin() may leave dangling until
 * its End() sets it again; the port finds it here instead, and checks it's the clipper's.
 */
list_clipper_temp_data :: fn(
    g : ptr[mut ImGuiContext],
    clipper : ptr[mut ImGuiListClipper]
) -> ptr[mut ImGuiListClipperData] {
    data :: list_clipper_temp_data_top(g)
    assert(data.list_clipper == cast[uintptr](clipper), "ImGuiListClipper: a clipper stepped or ended out of order")
    return data
}

/** The top of g.clipper_temp_data, which Begin() grew to g.clipper_temp_data_stacked. */
list_clipper_temp_data_top :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiListClipperData] {
    top :: g.clipper_temp_data_stacked - 1
    // Bounds: Begin() grew the array to the stack's height, which the checks can't follow
    if top < 0 || cast[usize](top) >= g.clipper_temp_data.count {
        assert(false, "ImGuiListClipper: no clipper begun")
        intrinsics.trap()
    }
    return &g.clipper_temp_data[top]
}

list_clipper_begin :: fn(
    g : ptr[mut ImGuiContext],
    list_clipper : ptr[mut ImGuiListClipper],
    items_count : i32,
    items_height : f32 = -1.0
) {
    list_clipper.ctx = g.io.ctx

    window :: current_window_must(g)
    imgui_debug_log_clipper(g, "Clipper: Begin(%,%{.2}) in '%'\n", items_count, items_height, window_name(window))

    match g.current_table {
        case Some(table) => {
            if table.is_inside_row {
                table_end_row(g, table)
            }
        }
        case None => {}
    }

    list_clipper.start_pos_y = cast[f64](window.dc.cursor_pos.y)
    list_clipper.items_height = items_height
    list_clipper.items_count = items_count
    list_clipper.display_start = -1
    list_clipper.display_end = 0

    // Acquire temporary buffer
    g.clipper_temp_data_stacked += 1
    if cast[usize](g.clipper_temp_data_stacked) > g.clipper_temp_data.count {
        runtime.array_resize(&g.clipper_temp_data, cast[usize](g.clipper_temp_data_stacked))
    }
    data :: list_clipper_temp_data_top(g)
    list_clipper_data_reset(data, list_clipper)
    data.lossyness_offset = window.dc.cursor_start_pos_lossyness.y
    list_clipper.temp_data = cast[mut rawptr](data)
    list_clipper.start_seek_offset_y = cast[f64](data.lossyness_offset)
}

/** Automatically called on the last call of Step() that returns false. */
list_clipper_end :: fn(g : ptr[mut ImGuiContext], list_clipper : ptr[mut ImGuiListClipper]) {
    if list_clipper.temp_data != null {
        data :: list_clipper_temp_data(g, list_clipper)
        /*
         * In theory here we should assert that we are already at the right position, but it seems saner to just seek
         * at the end and not assert/crash the user.
         */
        imgui_debug_log_clipper(g, "Clipper: End() in '%'\n", window_name(current_window_must(g)))
        if list_clipper.items_count >= 0
            && list_clipper.items_count < max_value(i32)
            && list_clipper.display_start >= 0 {
            list_clipper_seek_cursor_for_item(g, list_clipper, list_clipper.items_count)
        }

        /*
         * Restore temporary buffer and fix back pointers which may be invalidated when nesting
         * Upstream sets the outer clipper's TempData again here, through data->ListClipper; the port's clippers find
         * their data at the top of the stack (list_clipper_temp_data), so there's no back pointer to fix.
         */
        data.step_no = cast[i32](data.ranges.count)
        g.clipper_temp_data_stacked -= 1
        list_clipper.temp_data = null
    }
    // Clear this so code which may be reused past last Step() won't trip on a non-empty range.
    list_clipper.display_start = list_clipper.items_count
    list_clipper.display_end = list_clipper.items_count
    list_clipper.items_count = -1
}

/** item_end is exclusive e.g. use (42, 42+1) to make item 42 never clipped. */
list_clipper_include_items_by_index :: fn(list_clipper : ptr[mut ImGuiListClipper], item_begin : i32, item_end : i32) {
    /*
     * Upstream reads TempData, which a nested clipper's End() points back at this one's data; the port's clippers find
     * their data at the top of the stack instead (see End()), since a nested Begin() may move the stack. The context
     * is the one Begin() kept, as upstream's methods read theirs.
     */
    g :: list_clipper.ctx or_else compute[ptr[mut ImGuiContext]] {
            assert(false, "ImGuiListClipper::IncludeItemsByIndex() before Begin()")
            intrinsics.trap()
        }
    data :: list_clipper_temp_data(g, list_clipper)
    // Only allowed after Begin() and if there has not been a specified range yet.
    assert(list_clipper.display_start < 0, "ImGuiListClipper::IncludeItemsByIndex() after the first Step()")
    assert(item_begin <= item_end, "ImGuiListClipper::IncludeItemsByIndex(): item_begin is after item_end")
    if item_begin < item_end {
        array_add(&data.ranges, list_clipper_range_from_indices(item_begin, item_end))
    }
}

/*
 * This is already called while stepping.
 * The ONLY reason you may want to call this is if you passed INT_MAX to ImGuiListClipper::Begin() because you couldn't
 * step item count beforehand.
 */
list_clipper_seek_cursor_for_item :: fn(
    g : ptr[mut ImGuiContext],
    list_clipper : ptr[mut ImGuiListClipper],
    item_n : i32
) {
    /*
     * - Perform the add and multiply with double to allow seeking through larger ranges.
     * - StartPosY starts from ItemsFrozen, by adding SeekOffsetY we generally cancel that out (SeekOffsetY ==
     *   LossynessOffset - ItemsFrozen * ItemsHeight).
     * - The reason we store SeekOffsetY instead of inferring it, is because we want to allow user to perform Seek
     *   after the last step, where ImGuiListClipperData is already done.
     */
    pos_y :: cast[f32](list_clipper.start_pos_y
        + list_clipper.start_seek_offset_y
        + cast[f64](item_n) * cast[f64](list_clipper.items_height))
    im_gui_list_clipper_seek_cursor_and_setup_prev_line(g, list_clipper, pos_y, list_clipper.items_height)
}

im_gui_list_clipper_step_internal :: fn(g : ptr[mut ImGuiContext], clipper : ptr[mut ImGuiListClipper]) -> bool {
    window :: current_window_must(g)
    assert(
        clipper.temp_data != null,
        "Called ImGuiListClipper::Step() too many times, or before ImGuiListClipper::Begin() ?"
    )
    data :: list_clipper_temp_data(g, clipper)

    table :: g.current_table
    match table {
        case Some(it) => {
            if it.is_inside_row {
                table_end_row(g, it)
            }
        }
        case None => {}
    }

    // No items
    if clipper.items_count == 0 || get_skip_item_for_list_clipping(g) {
        return false
    }

    /*
     * While we are in frozen row state, keep displaying items one by one, unclipped
     * FIXME: Could be stored as a table-agnostic state.
     */
    match table {
        case Some(it) => {
            if data.step_no == 0 && !it.is_unfrozen_rows {
                clipper.display_start = data.items_frozen
                clipper.display_end = min(data.items_frozen + 1, clipper.items_count)
                if clipper.display_start < clipper.display_end {
                    data.items_frozen += 1
                }
                return true
            }
        }
        case None => {}
    }

    /*
     * Step 0: Let you process the first element (regardless of it being visible or not, so we can measure the element
     * height)
     */
    calc_clipping := false
    if data.step_no == 0 {
        clipper.start_pos_y = cast[f64](window.dc.cursor_pos.y)
        if clipper.items_height <= 0.0 {
            // Submit the first item (or range) so we can measure its height (generally the first range is 0..1)
            runtime.array_insert(
                &data.ranges,
                0,
                list_clipper_range_from_indices(data.items_frozen, data.items_frozen + 1)
            )
            first :: data.ranges[0]
            clipper.display_start = max(first.min, data.items_frozen)
            clipper.display_end = min(first.max, clipper.items_count)
            data.step_no = 1
            return true
        }
        // If on the first step with known item height, calculate clipping.
        calc_clipping = true
    }

    // Step 1: Let the clipper infer height from first range
    if clipper.items_height <= 0.0 {
        assert(data.step_no == 1, "ImGuiListClipper: the height is measured on the second step")
        affected_by_floating_point_precision :: im_is_float_above_guaranteed_integer_precision(
            cast[f32](clipper.start_pos_y)
        )
            || im_is_float_above_guaranteed_integer_precision(window.dc.cursor_pos.y)
        if affected_by_floating_point_precision {
            /*
             * Mitigation/hack for very large range: assume last time height constitute line height.
             * FIXME: Technically wouldn't allow multi-line entries.
             */
            clipper.items_height = window.dc.prev_line_size.y + g.style.item_spacing.y
            window.dc.cursor_pos.y = cast[f32](clipper.start_pos_y + cast[f64](clipper.items_height))
        }
        else {
            clipper.items_height = cast[f32](cast[f64](window.dc.cursor_pos.y) - clipper.start_pos_y)
                / cast[f32](clipper.display_end - clipper.display_start)
        }
        // Accept that no item have been submitted if in indeterminate mode.
        if clipper.items_height == 0.0 && clipper.items_count == max_value(i32) {
            return false
        }
        if clipper.items_height <= 0.0 {
            _ = im_assert_user_error(
                g,
                clipper.items_height > 0.0,
                "ImGuiListClipper: Failed to calculate item height! First item hasn't been submitted by user code, or has not moved the cursor vertically!"
            )
            return false
        }
        match table {
            case Some(it) => {
                assert(
                    cast[f64](it.row_pos_y1) == clipper.start_pos_y && it.row_pos_y2 == window.dc.cursor_pos.y,
                    "ImGuiListClipper: the table's row is where the first item was measured"
                )
            }
            case None => {}
        }

        // If item height had to be calculated, calculate clipping afterwards.
        calc_clipping = true
    }

    // Step 0 or 1: Calculate the actual ranges of visible elements.
    already_submitted :: clipper.display_end
    if calc_clipping {
        // Record seek offset, this is so ImGuiListClipper::Seek() can be called after ImGuiListClipperData is done
        clipper.start_seek_offset_y = cast[f64](data.lossyness_offset)
            - cast[f64](data.items_frozen) * cast[f64](clipper.items_height)

        if g.log_enabled {
            // If logging is active, do not perform any clipping
            array_add(&data.ranges, list_clipper_range_from_indices(0, clipper.items_count))
        }
        else {
            // Add range selected to be included for navigation
            nav_window_is_ours :: match g.nav_window {
                case Some(nav_window) => nav_window.root_window_for_nav == window.root_window_for_nav
                case None => false
            }
            is_nav_request :: g.nav_move_scoring_items && nav_window_is_ours
            nav_off_min : i32 : if is_nav_request && g.nav_move_clip_dir == .Up { -1 } else { 0 }
            nav_off_max : i32 : if is_nav_request && g.nav_move_clip_dir == .Down { 1 } else { 0 }
            if is_nav_request {
                array_add(
                    &data.ranges,
                    list_clipper_range_from_positions(
                        g.nav_scoring_rect.min.y,
                        g.nav_scoring_rect.max.y,
                        nav_off_min,
                        nav_off_max
                    )
                )
                if !rect_is_inverted(&g.nav_scoring_no_clip_rect) {
                    array_add(
                        &data.ranges,
                        list_clipper_range_from_positions(
                            g.nav_scoring_no_clip_rect.min.y,
                            g.nav_scoring_no_clip_rect.max.y,
                            nav_off_min,
                            nav_off_max
                        )
                    )
                }
            }
            if is_nav_request && (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0 && g.nav_tabbing_dir == -1 {
                array_add(&data.ranges, list_clipper_range_from_indices(clipper.items_count - 1, clipper.items_count))
            }

            // Add focused/active item
            nav_rect_abs :: window_rect_rel_to_abs(window, window.nav_rect_rel[0])
            if g.nav_id != 0 && window.nav_last_ids[0] == g.nav_id {
                array_add(&data.ranges, list_clipper_range_from_positions(nav_rect_abs.min.y, nav_rect_abs.max.y, 0, 0))
            }

            min_y := window.clip_rect.min.y
            max_y := window.clip_rect.max.y

            // Add box selection range
            bs :: &g.box_select_state
            if bs.is_active && bs.window == window {
                /*
                 * FIXME: Selectable() use of half-ItemSpacing isn't consistent in matter of layout, as ItemAdd(bb)
                 * stray above ItemSize()'s CursorPos.
                 * RangeSelect's BoxSelect relies on comparing overlap of previous and current rectangle and is
                 * sensitive to that.
                 * As a workaround we currently half ItemSpacing worth on each side.
                 */
                pad_y :: g.style.item_spacing.y
                min_y -= pad_y
                max_y += pad_y

                /*
                 * Box-select on 2D area requires different clipping.
                 * (best adding pad_y here than in BeginBoxSelect() as we are closer to current state)
                 */
                if bs.unclip_mode {
                    array_add(
                        &data.ranges,
                        list_clipper_range_from_positions(
                            bs.unclip_rect.min.y - pad_y,
                            bs.unclip_rect.max.y + pad_y,
                            0,
                            0
                        )
                    )
                }
            }

            // Add main visible range
            array_add(&data.ranges, list_clipper_range_from_positions(min_y, max_y, nav_off_min, nav_off_max))
        }

        /*
         * Convert position ranges to item index ranges
         * - Very important: when a starting position is after our maximum item, we set Min to (ItemsCount - 1). This
         *   allows us to handle most forms of wrapping.
         * - Due to how Selectable extra padding they tend to be "unaligned" with exact unit in the item list,
         *   which with the flooring/ceiling tend to lead to 2 items instead of one being submitted.
         */
        for n in 0..<data.ranges.count {
            range :: &data.ranges[n]
            if range.pos_to_index_convert {
                m1 :: cast[i32]((cast[f64](range.min)
                    - cast[f64](window.dc.cursor_pos.y)
                    - cast[f64](data.lossyness_offset))
                    / cast[f64](clipper.items_height))
                m2 :: cast[i32](((cast[f64](range.max)
                    - cast[f64](window.dc.cursor_pos.y)
                    - cast[f64](data.lossyness_offset))
                    / cast[f64](clipper.items_height))
                    + cast[f64](cast[f32](0.999999)))
                range.min = clamp(
                    already_submitted + m1 + cast[i32](range.pos_to_index_offset_min),
                    already_submitted,
                    clipper.items_count - 1
                )
                range.max = clamp(
                    already_submitted + m2 + cast[i32](range.pos_to_index_offset_max),
                    range.min + 1,
                    clipper.items_count
                )
                range.pos_to_index_convert = false
            }
        }
        im_gui_list_clipper_sort_and_fuse_ranges(&data.ranges, data.step_no)
    }

    // Step 0+ (if item height is given in advance) or 1+: Display the next range in line.
    loop {
        step_no :: data.step_no
        // Bounds: the loop's condition, which the checks forget through data
        if step_no < 0 || cast[usize](step_no) >= data.ranges.count {
            break
        }
        step :: data.ranges[step_no]
        clipper.display_start = max(step.min, already_submitted)
        clipper.display_end = min(step.max, clipper.items_count)
        data.step_no += 1
        if clipper.display_start >= clipper.display_end {
            continue
        }
        if clipper.display_start > already_submitted {
            list_clipper_seek_cursor_for_item(g, clipper, clipper.display_start)
        }
        return true
    }
    while data.step_no < cast[i32](data.ranges.count)

    /*
     * After the last step: Let the clipper validate that we have reached the expected Y position (corresponding to
     * element DisplayEnd), Advance the cursor to the end of the list and then returns 'false' to end the loop.
     */
    if clipper.items_count < max_value(i32) {
        list_clipper_seek_cursor_for_item(g, clipper, clipper.items_count)
    }

    return false
}

/** Call until it returns false. The DisplayStart/DisplayEnd fields will be set and you can process/draw those items. */
list_clipper_step :: fn(g : ptr[mut ImGuiContext], list_clipper : ptr[mut ImGuiListClipper]) -> bool {
    need_items_height :: list_clipper.items_height <= 0.0
    ret := im_gui_list_clipper_step_internal(g, list_clipper)
    if ret && list_clipper.display_start >= list_clipper.display_end {
        ret = false
    }
    match g.current_table {
        case Some(table) => {
            if !table.is_unfrozen_rows {
                imgui_debug_log_clipper(g, "Clipper: Step(): inside frozen table row.\n")
            }
        }
        case None => {}
    }
    if need_items_height && list_clipper.items_height > 0.0 {
        imgui_debug_log_clipper(g, "Clipper: Step(): computed ItemsHeight: %{.2}.\n", list_clipper.items_height)
    }
    if ret {
        imgui_debug_log_clipper(
            g,
            "Clipper: Step(): display % to %.\n",
            list_clipper.display_start,
            list_clipper.display_end
        )
    }
    else {
        imgui_debug_log_clipper(g, "Clipper: Step(): End.\n")
        list_clipper_end(g, list_clipper)
    }
    return ret
}

// Generic helper, equivalent to old ImGui::CalcListClipping() but stateless
calc_clip_rect_visible_items_y :: fn(
    clip_rect : ImRect,
    pos : ImVec2,
    items_height : f32,
    out_visible_start : ptr[mut i32],
    out_visible_end : ptr[mut i32]
) {
    out_visible_start^ = max(cast[i32]((clip_rect.min.y - pos.y) / items_height), 0)
    out_visible_end^ = max(cast[i32](im_ceil((clip_rect.max.y - pos.y) / items_height)), out_visible_start^)
}
