package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Columns changes.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_COLUMN_CHANGES_PORTED :: true

// [SECTION] Tables: Columns changes

/*
 * - TableGetColumnIndex()
 * - TableSetColumnIndex()
 * - TableNextColumn()
 * - TableBeginCell() [Internal]
 * - TableEndCell() [Internal]
 */

/** TableGetColumnIndex: the current table's current column; 0 outside a table, -1 before its first cell. */
table_get_column_index :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    table :: g.current_table or_return 0
    return table.current_column
}

/**
 * [Public] Append into a specific column
 *
 * @param column_n From 0 to below the table's columns count.
 * @return Whether the column is visible (false outside a table, or for a column index out of range): items may be
 *     skipped when it isn't, but not in a column that may be the tallest of its row.
 */
table_set_column_index :: fn(g : ptr[mut ImGuiContext], column_n : i32) -> bool {
    table :: g.current_table or_return false

    if table.current_column != column_n {
        if table.current_column != -1 {
            table_end_cell(g, table)
        }
        if !im_assert_user_error(
            g,
            column_n >= 0 && column_n < table.columns_count,
            "TableSetColumnIndex() invalid column index!"
        ) {
            return false
        }
        table_begin_cell(g, table, column_n)
    }

    /*
     * Return whether the column is visible. User may choose to skip submitting items based on this return value,
     * however they shouldn't skip submitting for columns that may have the tallest contribution to row height.
     */
    return table_column(table, column_n).is_request_output
}

/**
 * [Public] Append into the next column, wrap and create a new row when already on last column
 *
 * @return Whether the column is visible, as table_set_column_index's; false outside a table.
 */
table_next_column :: fn(g : ptr[mut ImGuiContext]) -> bool {
    table :: g.current_table or_return false

    if table.is_inside_row && table.current_column + 1 < table.columns_count {
        if table.current_column != -1 {
            table_end_cell(g, table)
        }
        table_begin_cell(g, table, table.current_column + 1)
    }
    else {
        table_next_row(g)
        table_begin_cell(g, table, 0)
    }

    /*
     * Return whether the column is visible. User may choose to skip submitting items based on this return value,
     * however they shouldn't skip submitting for columns that may have the tallest contribution to row height.
     */
    return table_column(table, table.current_column).is_request_output
}

/*
 * [Internal] Called by TableSetColumnIndex()/TableNextColumn()
 * This is called very frequently, so we need to be mindful of unnecessary overhead.
 * FIXME-TABLE FIXME-OPT: Could probably shortcut some things for non-active or clipped columns.
 */
/**
 * @param table The current table, laid out, in a row.
 * @param column_n From 0 to below its columns count.
 */
table_begin_cell :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable], column_n : i32) {
    column :: table_column(table, column_n)
    window :: table.inner_window or_else intrinsics.trap()
    table.current_column = column_n

    // Start position is roughly ~~ CellRect.Min + CellPadding + Indent
    start_x := column.work_min_x
    if (column.flags & ImGuiTableColumnFlags_IndentEnable) != 0 {
        // ~~ += window.DC.Indent.x - table->HostIndentX, except we locked it for the row.
        start_x += table.row_indent_offset_x
    }

    window.dc.cursor_pos.x = start_x
    window.dc.cursor_pos.y = table.row_pos_y1 + table.row_cell_padding_y
    window.dc.cursor_max_pos.x = window.dc.cursor_pos.x
    // FIXME-WORKRECT
    window.dc.columns_offset.x = start_x - window.pos.x - window.dc.indent.x
    // PrevLine.y is preserved. This allows users to call SameLine() to share LineSize between columns.
    window.dc.cursor_pos_prev_line.x = window.dc.cursor_pos.x
    window.dc.curr_line_text_base_offset = table.row_text_baseline
    window.dc.nav_layer_current = cast[ImGuiNavLayer](column.nav_layer_current)

    // Note how WorkRect.Max.y is only set once during layout
    window.work_rect.min.y = window.dc.cursor_pos.y
    window.work_rect.min.x = column.work_min_x
    window.work_rect.max.x = column.work_max_x
    window.dc.item_width = column.item_width

    window.skip_items = column.is_skip_items
    if column.is_skip_items {
        g.last_item_data.id = 0
        g.last_item_data.status_flags = 0
    }

    // Also see TablePushColumnChannel()
    splitter :: table_draw_splitter_must(table)
    if (table.flags & ImGuiTableFlags_NoClip) != 0 {
        /*
         * FIXME: if we end up drawing all borders/bg in EndTable, could remove this and just assert that channel hasn't
         * changed.
         */
        draw_list_splitter_set_current_channel(splitter, window.draw_list, TABLE_DRAW_CHANNEL_NOCLIP)
        // IM_ASSERT(table->DrawSplitter._Current == TABLE_DRAW_CHANNEL_NOCLIP);
    }
    else {
        // FIXME-TABLE: Could avoid this if draw channel is dummy channel?
        set_window_clip_rect_before_set_channel(window, column.clip_rect)
        draw_list_splitter_set_current_channel(splitter, window.draw_list, cast[i32](column.draw_channel_current))
    }

    // Logging
    if g.log_enabled && !column.is_skip_items {
        log_rendered_text(g, &window.dc.cursor_pos, "|")
        g.log_line_pos_y = FLT_MAX
    }
}

/**
 * [Internal] Called by TableNextRow()/TableSetColumnIndex()/TableNextColumn()
 *
 * @param table The current table, in one of its cells (current_column isn't -1).
 */
table_end_cell :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    column :: table_column(table, table.current_column)
    window :: table.inner_window or_else intrinsics.trap()

    if window.dc.is_set_pos {
        error_check_using_set_cursor_pos_to_extend_parent_boundaries(g)
    }

    // Report maximum position so we can infer content size per column.
    p_max_pos_x : ptr[mut f32] = if (table.row_flags & ImGuiTableRowFlags_Headers) != 0 {
        // Useful in case user submit contents in header row that is not a TableHeader() call
        &column.content_max_x_headers_used
    }
    else if table.is_unfrozen_rows {
        &column.content_max_x_unfrozen
    }
    else {
        &column.content_max_x_frozen
    }
    p_max_pos_x^ = max(p_max_pos_x^, window.dc.cursor_max_pos.x)
    if column.is_enabled {
        table.row_pos_y2 = max(table.row_pos_y2, window.dc.cursor_max_pos.y + table.row_cell_padding_y)
    }
    column.item_width = window.dc.item_width

    /*
     * Propagate text baseline for the entire row
     * FIXME-TABLE: Here we propagate text baseline from the last line of the cell.. instead of the first one.
     */
    table.row_text_baseline = max(table.row_text_baseline, window.dc.prev_line_text_base_offset)
}
