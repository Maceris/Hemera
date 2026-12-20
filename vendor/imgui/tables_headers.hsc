package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Headers.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_HEADERS_PORTED :: true

// [SECTION] Tables: Headers

/*
 * - TableGetHeaderRowHeight() [Internal]
 * - TableGetHeaderAngledMaxLabelWidth() [Internal]
 * - TableHeadersRow()
 * - TableHeader()
 * - TableAngledHeadersRow()
 * - TableAngledHeadersRowEx() [Internal]
 */

/** @return The height of the current table's header row, in pixels: its tallest label's, and the cell padding. */
table_get_header_row_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    /*
     * Caring for a minor edge case:
     * Calculate row height, for the unlikely case that some labels may be taller than others.
     * If we didn't do that, uneven header height would highlight but smaller one before the tallest wouldn't catch
     * input for all height.
     * In your custom header row you may omit this altogether and just call TableNextRow() without a height...
     */
    table :: g.current_table or_else intrinsics.trap()
    row_height := g.font_size
    for column_n in 0..<table.columns_count {
        if im_bit_array_test_bit(table.enabled_mask_by_index, column_n) {
            if (table_column(table, column_n).flags & ImGuiTableColumnFlags_NoHeaderLabel) == 0 {
                row_height = max(row_height, calc_text_size(g, table_get_column_name_table(table, column_n)).y)
            }
        }
    }
    return row_height + g.style.cell_padding.y * 2.0
}

/** @return The width of the current table's widest angled header label, in pixels, and the cell padding. */
table_get_header_angled_max_label_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    table :: g.current_table or_else intrinsics.trap()
    width : f32 = 0.0
    for column_n in 0..<table.columns_count {
        if im_bit_array_test_bit(table.enabled_mask_by_index, column_n) {
            if (table_column(table, column_n).flags & ImGuiTableColumnFlags_AngledHeader) != 0 {
                width = max(width, calc_text_size(g, table_get_column_name_table(table, column_n), true).x)
            }
        }
    }
    // Swap padding
    return width + g.style.cell_padding.y * 2.0
}

/*
 * [Public] This is a helper to output TableHeader() calls based on the column names declared in TableSetupColumn().
 * The intent is that advanced users willing to create customized headers would not need to use this helper
 * and can create their own! For example: TableHeader() may be preceded by Checkbox() or other custom widgets.
 * See 'Demo->Tables->Custom headers' for a demonstration of implementing a custom version of this.
 * This code is intentionally written to not make much use of internal functions, to give you better direction
 * if you need to write your own.
 * FIXME-TABLE: TableOpenContextMenu() and TableGetHeaderRowHeight() are not public.
 */
/** A header row of the current table, a table_header for each column, named as table_setup_column named it. */
table_headers_row :: fn(g : ptr[mut ImGuiContext]) {
    table_or_null :: g.current_table
    if !im_assert_user_error(g, table_or_null != null, "Call should only be done while in BeginTable() scope!") {
        return void
    }
    table :: table_or_null or_else intrinsics.trap()

    /*
     * Call layout if not already done. This is automatically done by TableNextRow: we do it here _only_ to make
     * it easier to debug-step in TableUpdateLayout(). Your own version of this function doesn't need this.
     */
    if !table.is_layout_locked {
        table_update_layout(g, table)
    }

    // Open row
    row_height :: table_get_header_row_height(g)
    table_next_row(g, ImGuiTableRowFlags_Headers, row_height)
    row_y1 :: get_cursor_screen_pos(g).y
    // Merely an optimization, you may skip in your own code.
    if table.host_skip_items {
        return void
    }

    columns_count :: table_get_column_count(g)
    for column_n in 0..<columns_count {
        if !table_set_column_index(g, column_n) && cast[i32](table.last_held_header_column) != column_n {
            continue
        }

        /*
         * Push an id to allow empty/unnamed headers. This is also idiomatic as it ensure there is a consistent ID path
         * to access columns (for e.g. automation)
         */
        name :: if (table_get_column_flags(g, column_n) & ImGuiTableColumnFlags_NoHeaderLabel) != 0 {
            ""
        }
        else {
            table_get_column_name(g, column_n)
        }
        push_id_int(g, column_n)
        table_header(g, name)
        pop_id(g)
    }

    // Allow opening popup from the right-most section after the last column.
    mouse_pos :: get_mouse_pos(g)
    if is_mouse_released(g, ImGuiMouseButton.Right) && table_get_hovered_column(g) == columns_count {
        if mouse_pos.y >= row_y1 && mouse_pos.y < row_y1 + row_height {
            // Will open a non-column-specific popup.
            table_open_context_menu(g, columns_count)
        }
    }
}

/*
 * Emit a column header (text + optional sort order)
 * We cpu-clip text here so that all columns headers can be merged into a same draw call.
 * Note that because of how we cpu-clip and display sorting indicators, you _cannot_ use SameLine() after a
 * TableHeader()
 */
/**
 * @param label_arg The header's text, shown up to a "##", which with what follows is its ID in the column; null is
 *     "".
 */
table_header :: fn(g : ptr[mut ImGuiContext], label_arg : string?) {
    window :: current_window_must(g)
    if window.skip_items {
        return void
    }

    table_or_null :: g.current_table
    if !im_assert_user_error(g, table_or_null != null, "Call should only be done while in BeginTable() scope!") {
        return void
    }
    table :: table_or_null or_else intrinsics.trap()
    assert(table.current_column != -1, "TableHeader: outside a cell")
    column_n :: table.current_column
    column :: table_column(table, column_n)

    // Label
    label :: label_arg or_else ""
    label_end :: find_rendered_text_end(string_bytes(label))
    label_shown :: label[0..<min(label_end, label.count)]
    label_size := calc_text_size(g, label_shown, false)
    label_pos :: window.dc.cursor_pos

    /*
     * If we already got a row height, there's use that.
     * FIXME-TABLE: Padding problem if the correct outer-padding CellBgRect strays off our ClipRect?
     */
    cell_r :: table_get_cell_bg_rect(table, column_n)
    label_height :: max(label_size.y, table.row_min_height - table.row_cell_padding_y * 2.0)

    // Calculate ideal size for sort order arrow
    w_arrow : f32 = 0.0
    w_sort_text : f32 = 0.0
    sort_arrow := false
    sort_order_suf_bytes : u8[4]
    sort_order_suf := text_buffer.make(sort_order_suf_bytes[..])
    ARROW_SCALE : f32 : 0.65
    if (table.flags & ImGuiTableFlags_Sortable) != 0 && (column.flags & ImGuiTableColumnFlags_NoSort) == 0 {
        w_arrow = im_trunc(g.font_size * ARROW_SCALE + g.style.frame_padding.x)
        if column.sort_order != -1 {
            sort_arrow = true
        }
        if column.sort_order > 0 {
            text_buffer.append_format(&sort_order_suf, "%", cast[i32](column.sort_order) + 1)
            w_sort_text = g.style.item_inner_spacing.x + calc_text_size(g, text_buffer.as_string(&sort_order_suf)).x
        }
    }

    /*
     * We feed our unclipped width to the column without writing on CursorMaxPos, so that column is still considered
     * for merging.
     */
    max_pos_x :: label_pos.x + label_size.x + w_sort_text + w_arrow
    column.content_max_x_headers_used = max(
        column.content_max_x_headers_used,
        if sort_arrow { cell_r.max.x } else { min(max_pos_x, cell_r.max.x) }
    )
    column.content_max_x_headers_ideal = max(column.content_max_x_headers_ideal, max_pos_x)

    // Keep header highlighted when context menu is open.
    id :: window_get_id(g, window, label)
    bb :: ImRect.{
        cell_r.min,
        f32.[cell_r.max.x, max(cell_r.max.y, cell_r.min.y + label_height + g.style.cell_padding.y * 2.0)]
    }
    // Don't declare unclipped width, it'll be fed ContentMaxPosHeadersIdeal
    item_size(g, f32.[0.0, label_height])
    if !item_add(g, bb, id) {
        return void
    }

    /*
     * GetForegroundDrawList()->AddRect(cell_r.Min, cell_r.Max, IM_COL32(255, 0, 0, 255)); // [DEBUG]
     * GetForegroundDrawList()->AddRect(bb.Min, bb.Max, IM_COL32(255, 0, 0, 255)); // [DEBUG]
     */

    // Using AllowOverlap mode because we cover the whole cell, and we want user to be able to submit subsequent items.
    highlight :: cast[i32](table.highlight_column_header) == column_n
    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held, ImGuiButtonFlags_AllowOverlap)
    if held || hovered || highlight {
        col :: get_color_u32(
            g,
            if held { ImGuiCol.HeaderActive } else if hovered { ImGuiCol.HeaderHovered } else { ImGuiCol.Header }
        )
        // RenderFrame(bb.Min, bb.Max, col, false, 0.0f);
        table_set_bg_color(g, ImGuiTableBgTarget.CellBg, col, table.current_column)
    }
    else {
        // Submit single cell bg color in the case we didn't submit a full header row
        if (table.row_flags & ImGuiTableRowFlags_Headers) == 0 {
            table_set_bg_color(
                g,
                ImGuiTableBgTarget.CellBg,
                get_color_u32(g, ImGuiCol.TableHeaderBg),
                table.current_column
            )
        }
    }
    render_nav_cursor(g, bb, id, ImGuiNavRenderCursorFlags_Compact, 0.0)
    if held {
        table.held_header_column = cast[ImGuiTableColumnIdx](column_n)
    }
    window.dc.cursor_pos.y -= g.style.item_spacing.y * 0.5

    /*
     * Drag and drop to re-order columns.
     * FIXME-TABLE: Scroll request while reordering a column and it lands out of the scrolling zone.
     */
    if held
        && (table.flags & ImGuiTableFlags_Reorderable) != 0
        && is_mouse_dragging(g, ImGuiMouseButton.Left)
        && !g.drag_drop_active {
        /*
         * - While moving a column it will jump on the other side of the mouse, so we also test for MouseDelta.x
         * - We need to handle reordering across hidden columns.
         *   In the configuration below, moving C to the right of E will lead to:
         *      ... C [D] E  --->  ... [D] E  C   (Column name/index)
         *      ... 2  3  4        ...  2  3  4   (Display order)
         * - The other constraints are enforced by TableQueueSetColumnDisplayOrder() which might early out.
         */
        table.instance_interacted = table.instance_current
        if g.io.mouse_delta.x < 0.0 && g.io.mouse_pos.x < cell_r.min.x {
            if column.prev_enabled_column != -1 {
                prev_column :: table_column(table, cast[i32](column.prev_enabled_column))
                table_queue_set_column_display_order(table, column_n, cast[i32](prev_column.display_order))
            }
        }
        if g.io.mouse_delta.x > 0.0 && g.io.mouse_pos.x > cell_r.max.x {
            if column.next_enabled_column != -1 {
                next_column :: table_column(table, cast[i32](column.next_enabled_column))
                table_queue_set_column_display_order(table, column_n, cast[i32](next_column.display_order))
            }
        }
    }

    /*
     * Sort order arrow
     * - Only clip label for a visible arrow. Auto-fit still accounts for a possible arrow, but when
     *   manually sized smaller we don't clip the label for the sake of an arrow that isn't displayed.
     */
    ellipsis_max :: max(cell_r.max.x - (if sort_arrow { w_arrow + w_sort_text } else { 0.0 }), label_pos.x)
    if (table.flags & ImGuiTableFlags_Sortable) != 0 && (column.flags & ImGuiTableColumnFlags_NoSort) == 0 {
        if column.sort_order != -1 {
            x := max(cell_r.min.x, cell_r.max.x - w_arrow - w_sort_text)
            y :: label_pos.y
            if column.sort_order > 0 {
                push_style_color_u32(g, ImGuiCol.Text, get_color_u32(g, ImGuiCol.Text, 0.70))
                render_text(g, f32.[x + g.style.item_inner_spacing.x, y], text_buffer.as_string(&sort_order_suf))
                pop_style_color(g)
                x += w_sort_text
            }
            render_arrow(
                g,
                window.draw_list,
                f32.[x + (g.font_size * (1.0 - ARROW_SCALE) * 0.5), y],
                get_color_u32(g, ImGuiCol.Text),
                if column.sort_direction == cast[u8](ImGuiSortDirection.Ascending) {
                    ImGuiDir.Up
                }
                else {
                    ImGuiDir.Down
                },
                ARROW_SCALE
            )
        }

        // Handle clicking on column header to adjust Sort Order
        if pressed && cast[i32](table.reorder_column) != column_n {
            sort_direction :: table_get_column_next_sort_direction(column)
            table_set_column_sort_direction(g, column_n, sort_direction, g.io.key_shift)
        }
    }

    /*
     * Render clipped label. Clipping here ensure that in the majority of situations, all our header cells will
     * be merged into a single draw call.
     * window->DrawList->AddCircleFilled(ImVec2(ellipsis_max, label_pos.y), 40, IM_COL32_WHITE);
     */
    render_text_ellipsis(
        g,
        window.draw_list,
        label_pos,
        f32.[ellipsis_max, bb.max.y],
        ellipsis_max,
        label_shown,
        &label_size
    )

    text_clipped :: label_size.x > (ellipsis_max - label_pos.x)
    if text_clipped && hovered && g.active_id == 0 {
        set_item_tooltip(g, "%", label_shown)
    }

    // We don't use BeginPopupContextItem() because we want the popup to stay up even after the column is hidden
    if is_popup_open_request_for_item(g, ImGuiPopupFlags_None, id) {
        table_open_context_menu(g, column_n)
    }

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
}

/*
 * Unlike TableHeadersRow() it is not expected that you can reimplement or customize this with custom widgets.
 * FIXME: No hit-testing/button on the angled header.
 */
/** A row of angled headers for the current table's columns with ImGuiTableColumnFlags_AngledHeader, its first row. */
table_angled_headers_row :: fn(g : ptr[mut ImGuiContext]) {
    table :: g.current_table or_else intrinsics.trap()
    temp_data :: table_temp_data_must(table)
    runtime.array_resize(&temp_data.angled_headers_requests, 0)
    runtime.array_reserve(&temp_data.angled_headers_requests, cast[usize](max(table.columns_enabled_count, 0)))

    // Which column needs highlight?
    row_id :: get_id(g, "##AngledHeaders")
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    highlight_column_n := if table.last_held_header_column != -1 {
        cast[i32](table.last_held_header_column)
    }
    else {
        cast[i32](table.highlight_column_header)
    }
    if highlight_column_n == -1 && table.hovered_column_body != -1 {
        if table_instance.hovered_row_last == 0
            && table.hovered_column_border == -1
            && (g.active_id == 0 || g.active_id == row_id || (table.is_active_id_in_table || g.drag_drop_active)) {
            highlight_column_n = cast[i32](table.hovered_column_body)
        }
    }

    // Build up request
    col_header_bg :: get_color_u32(g, ImGuiCol.TableHeaderBg)
    col_text :: get_color_u32(g, ImGuiCol.Text)
    for order_n in 0..<table.columns_count {
        if im_bit_array_test_bit(table.enabled_mask_by_display_order, order_n) {
            column_n :: table_display_order_to_index(table, order_n)
            column :: table_column(table, column_n)
            // Note: can't rely on ImGuiTableColumnFlags_IsVisible test here.
            if (column.flags & ImGuiTableColumnFlags_AngledHeader) == 0 {
                continue
            }
            request :: ImGuiTableHeaderData.{
                index = cast[ImGuiTableColumnIdx](column_n),
                text_color = col_text,
                bg_color0 = col_header_bg,
                bg_color1 = if column_n == highlight_column_n { get_color_u32(g, ImGuiCol.Header) } else { 0 },
            }
            array_add(&temp_data.angled_headers_requests, request)
        }
    }

    // Render row
    table_angled_headers_row_ex(
        g,
        row_id,
        g.style.table_angled_headers_angle,
        0.0,
        temp_data.angled_headers_requests[0..<temp_data.angled_headers_requests.count]
    )
}

/**
 * Important: data must be fed left to right
 *
 * @param row_id The row's ID, which it keeps alive.
 * @param angle_arg The headers' angle in radians, from -IM_PI/2 to +IM_PI/2; negative flips the labels.
 * @param max_label_width_arg The widest label's width in pixels, or 0 for table_get_header_angled_max_label_width's.
 * @param data A header for each of the columns to show, left to right. Upstream: a pointer and a count.
 */
table_angled_headers_row_ex :: fn(
    g : ptr[mut ImGuiContext],
    row_id : ImGuiID,
    angle_arg : f32,
    max_label_width_arg : f32,
    data : ImGuiTableHeaderData[]
) {
    table_or_null :: g.current_table
    window :: current_window_must(g)
    draw_list :: window.draw_list
    if !im_assert_user_error(g, table_or_null != null, "Call should only be done while in BeginTable() scope!") {
        return void
    }
    table :: table_or_null or_else intrinsics.trap()
    assert(table.current_row == -1, "Must be first row")

    max_label_width := max_label_width_arg
    if max_label_width == 0.0 {
        max_label_width = table_get_header_angled_max_label_width(g)
    }

    // Angle argument expressed in (-IM_PI/2 .. +IM_PI/2) as it is easier to think about for user.
    flip_label :: angle_arg < 0.0
    angle :: angle_arg - IM_PI * 0.5
    cos_a :: math.cos(angle)
    sin_a :: math.sin(angle)
    label_cos_a :: if flip_label { math.cos(angle + IM_PI) } else { cos_a }
    label_sin_a :: if flip_label { math.sin(angle + IM_PI) } else { sin_a }
    unit_right :: f32.[cos_a, sin_a]

    /*
     * Calculate our base metrics and set angled headers data _before_ the first call to TableNextRow()
     * FIXME-STYLE: Would it be better for user to submit 'max_label_width' or 'row_height' ? One can be derived from
     * the other.
     */
    header_height :: g.font_size + g.style.cell_padding.x * 2.0
    row_height :: im_trunc(
        abs(im_rotate(f32.[max_label_width, if flip_label { +header_height } else { -header_height }], cos_a, sin_a).y)
    )
    table.angled_headers_height = row_height
    table.angled_headers_slope = if sin_a != 0.0 { cos_a / sin_a } else { 0.0 }
    // vector from bottom-left to top-left, and from bottom-right to top-right
    header_angled_vector :: unit_right * (row_height / -sin_a)

    /*
     * Declare row, override and draw our own background
     * FIXME-TABLE: Generally broken when overlapping frozen columns limit.
     */
    table_next_row(g, ImGuiTableRowFlags_Headers, row_height)
    _ = table_next_column(g)
    row_r :: ImRect.{
        f32.[table.work_rect.min.x, table.bg_clip_rect.min.y],
        f32.[table.work_rect.max.x, table.row_pos_y2]
    }
    draw_list_splitter_set_current_channel(table_draw_splitter_must(table), draw_list, TABLE_DRAW_CHANNEL_BG0)
    clip_rect_min_x := table.bg_clip_rect.min.x
    if table.freeze_columns_count > 0 {
        frozen_last :: table_display_order_to_index(table, cast[i32](table.freeze_columns_count) - 1)
        clip_rect_min_x = max(clip_rect_min_x, table_column(table, frozen_last).max_x)
    }
    // Cancel
    table_set_bg_color(g, ImGuiTableBgTarget.RowBg0, 0, -1)
    // Span all columns
    push_clip_rect(g, table.bg_clip_rect.min, table.bg_clip_rect.max, false)
    // FIXME-STYLE: Change row background with an arbitrary color.
    draw_list_add_rect_filled(
        draw_list,
        f32.[table.bg_clip_rect.min.x, row_r.min.y],
        f32.[table.bg_clip_rect.max.x, row_r.max.y],
        get_color_u32(g, ImGuiCol.TableHeaderBg, 0.25)
    )
    // Span all columns
    push_clip_rect(g, f32.[clip_rect_min_x, table.bg_clip_rect.min.y], table.bg_clip_rect.max, true)

    _ = button_behavior(g, row_r, row_id, null, null)
    keep_alive_id(g, row_id)

    font_baked :: g.font_baked or_else intrinsics.trap()
    // FIXME: Standardize those scaling factors better
    ascent_scaled :: font_baked.ascent * g.font_baked_scale
    line_off_for_ascent_x :: (max((g.font_size - ascent_scaled) * 0.5, 0.0) / -sin_a)
        * (if flip_label { -1.0 } else { 1.0 })
    // We will always use swapped component
    padding :: g.style.cell_padding
    align :: g.style.table_angled_headers_text_align

    // Draw background and labels in first pass, then all borders.
    max_x := -FLT_MAX
    for pass in 0..<2 {
        for request, order_n in data {
            column_n :: cast[i32](request.index)
            column :: table_column(table, column_n)

            bg_shape : ImVec2[4]
            bg_shape[0] = f32.[column.max_x, row_r.max.y]
            bg_shape[1] = f32.[column.min_x, row_r.max.y]
            bg_shape[2] = bg_shape[1] + header_angled_vector
            bg_shape[3] = bg_shape[0] + header_angled_vector
            if pass == 0 {
                // Draw shape
                draw_list_add_quad_filled(
                    draw_list,
                    bg_shape[0],
                    bg_shape[1],
                    bg_shape[2],
                    bg_shape[3],
                    request.bg_color0
                )
                // Optional highlight
                draw_list_add_quad_filled(
                    draw_list,
                    bg_shape[0],
                    bg_shape[1],
                    bg_shape[2],
                    bg_shape[3],
                    request.bg_color1
                )
                max_x = max(max_x, bg_shape[3].x)

                /*
                 * Draw label
                 * - First draw at an offset where RenderTextXXX() function won't meddle with applying current ClipRect,
                 *   then transform to final offset.
                 * - Handle multiple lines manually, as we want each lines to follow on the horizontal border, rather
                 *   than see a whole block rotated.
                 */
                label_full :: table_get_column_name_table(table, column_n)
                label_name_end :: find_rendered_text_end(string_bytes(label_full))
                label_text :: label_full[0..<min(label_name_end, label_full.count)]
                line_off_step_x :: g.font_size / -sin_a
                label_lines :: im_text_count_lines(label_text)

                // Left<>Right alignment
                line_off_curr_x := if flip_label { cast[f32](label_lines - 1) * line_off_step_x } else { 0.0 }
                line_off_for_align_x :: im_floor(
                    max(
                        ((column.max_x - column.min_x) - padding.x * 2.0) - (cast[f32](label_lines) * line_off_step_x),
                        0.0
                    )
                        * align.x
                )
                line_off_curr_x += line_off_for_align_x - line_off_for_ascent_x

                // Register header width
                column.content_max_x_headers_ideal = column.work_min_x
                    + im_ceil(cast[f32](label_lines) * line_off_step_x - line_off_for_align_x)
                column.content_max_x_headers_used = column.content_max_x_headers_ideal

                /*
                 * Upstream: strchr looks for the line's end in the whole C string, past label_name_end into a hidden
                 * "##" part; here it's looked for in the shown label only
                 */
                label_name : usize = 0
                loop {
                    rest :: label_text[min(label_name, label_text.count)..]
                    label_name_eol :: match im_strchr_range(rest, '\n') {
                        case Some(after) => label_name + (rest.count - after.count)
                        case None => label_text.count
                    }
                    line :: label_text[min(label_name, label_name_eol)..<min(label_name_eol, label_text.count)]

                    // FIXME: Individual line clipping for right-most column is broken for negative angles.
                    label_size := calc_text_size(g, line)
                    // Using padding.y*2.0f would be symmetrical but hide more text.
                    clip_width :: max_label_width - padding.y
                    clip_height :: min(label_size.y, column.clip_rect.max.x - column.work_min_x - line_off_curr_x)
                    clip_r :: ImRect.{window.clip_rect.min, window.clip_rect.min + f32.[clip_width, clip_height]}
                    vtx_idx_begin :: cast[i32](draw_list.vtx_current_idx)
                    push_style_color_u32(g, ImGuiCol.Text, request.text_color)
                    render_text_ellipsis(g, draw_list, clip_r.min, clip_r.max, clip_r.max.x, line, &label_size)
                    pop_style_color(g)
                    vtx_idx_end :: cast[i32](draw_list.vtx_current_idx)

                    // Up<>Down alignment
                    available_space :: max(
                        clip_width - label_size.x + abs(padding.x * cos_a) * 2.0 - abs(padding.y * sin_a) * 2.0,
                        0.0
                    )
                    vertical_offset :: available_space * align.y * (if flip_label { -1.0 } else { 1.0 })

                    // Rotate and offset label
                    pivot_in :: f32.[window.clip_rect.min.x - vertical_offset, window.clip_rect.min.y + label_size.y]
                    pivot_out := f32.[column.work_min_x, row_r.max.y]
                    line_off_curr_x += if flip_label { -line_off_step_x } else { line_off_step_x }
                    pivot_out += unit_right * padding.y
                    if flip_label {
                        pivot_out += unit_right * (clip_width - max(0.0, clip_width - label_size.x))
                    }
                    pivot_out.x += if flip_label { line_off_curr_x + line_off_step_x } else { line_off_curr_x }
                    // Rotate and offset
                    shade_verts_transform_pos(
                        draw_list,
                        vtx_idx_begin,
                        vtx_idx_end,
                        pivot_in,
                        label_cos_a,
                        label_sin_a,
                        pivot_out
                    )
                    /*
                     * if (g.IO.KeyShift) { ImDrawList* fg_dl = GetForegroundDrawList(); vtx_idx_begin =
                     * fg_dl->_VtxCurrentIdx; fg_dl->AddRect(clip_r.Min, clip_r.Max, IM_COL32(0, 255, 0, 255), 0.0f, 0,
                     * 1.0f); ShadeVertsTransformPos(fg_dl, vtx_idx_begin, fg_dl->_VtxCurrentIdx, pivot_in, label_cos_a,
                     * label_sin_a, pivot_out); }
                     */

                    label_name = label_name_eol + 1
                }
                while label_name < label_text.count
            }
            if pass == 1 {
                // Draw border
                draw_list_add_line(
                    draw_list,
                    bg_shape[0] + f32.[table.border_size * 0.5, 0.0],
                    bg_shape[3] + f32.[table.border_size * 0.5, 0.0],
                    table_get_column_border_col(g, table, cast[i32](order_n), column_n),
                    table.border_size
                )
            }
        }
    }
    pop_clip_rect(g)
    pop_clip_rect(g)
    table_temp_data_must(
        table
    ).angled_headers_extra_width = max(
        0.0,
        max_x - table_column(table, cast[i32](table.right_most_enabled_column)).max_x
    )
}
