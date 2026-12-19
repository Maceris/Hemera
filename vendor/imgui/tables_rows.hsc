package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Row changes.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_ROWS_PORTED :: true

// [SECTION] Tables: Row changes

/*
 * - TableGetRowIndex()
 * - TableNextRow()
 * - TableBeginRow() [Internal]
 * - TableEndRow() [Internal]
 */

/**
 * TableGetRowIndex: [Public] the current row's index in the current table, from 0 (header rows counted); 0 outside a
 * table, -1 before its first row. Note: for row coloring we use ->RowBgColorCounter which is the same value without
 * counting header rows
 */
table_get_row_index :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    match g.current_table {
        case Some(table) => return table.current_row
        case None => return 0
    }
}

/**
 * TableNextRow: [Public] Starts into the first cell of a new row of the current table; submit its cells with
 * table_next_column or table_set_column_index.
 *
 * @param row_flags ImGuiTableRowFlags_: Headers for a row of headers.
 * @param row_min_height Its least height in pixels, padding included; the row grows to fit its contents.
 */
table_next_row :: fn(g : ptr[mut ImGuiContext], row_flags : ImGuiTableRowFlags = 0, row_min_height : f32 = 0.0) {
    table :: current_table_must(g)

    if !table.is_layout_locked {
        table_update_layout(g, table)
    }
    if table.is_inside_row {
        table_end_row(g, table)
    }

    table.last_row_flags = table.row_flags
    table.row_flags = row_flags
    table.row_cell_padding_y = g.style.cell_padding.y
    table.row_min_height = row_min_height
    table_begin_row(g, table)

    /*
     * We honor min_row_height requested by user, but cannot guarantee per-row maximum height,
     * because that would essentially require a unique clipping rectangle per-cell.
     */
    table.row_pos_y2 += table.row_cell_padding_y * 2.0
    table.row_pos_y2 = max(table.row_pos_y2, table.row_pos_y1 + row_min_height)

    // Disable output until user calls TableNextColumn()
    window_must(table.inner_window).skip_items = true
}

/**
 * g.CurrentTable, where upstream trusts it's set, as it is between begin_table and end_table: its being null is a
 * fault in the caller. The port's own.
 */
current_table_must :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiTable] {
    return g.current_table or_else compute[ptr[mut ImGuiTable]] {
            assert(false, "ImGui: a table call outside begin_table and end_table")
            intrinsics.trap()
        }
}

// [Internal] Only called by TableNextRow()
table_begin_row :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    window :: window_must(table.inner_window)
    assert(!table.is_inside_row, "ImGui: TableBeginRow() inside a row")

    // New row
    table.current_row += 1
    table.current_column = -1
    table.row_bg_color[0] = IM_COL32_DISABLE
    table.row_bg_color[1] = IM_COL32_DISABLE
    table.row_cell_data_current = -1
    table.is_inside_row = true

    // Begin frozen rows
    next_y1 := table.row_pos_y2
    if table.current_row == 0 && table.freeze_rows_count > 0 {
        window.dc.cursor_pos.y = table.outer_rect.min.y
        next_y1 = table.outer_rect.min.y
    }

    table.row_pos_y1 = next_y1
    table.row_pos_y2 = next_y1
    table.row_text_baseline = 0.0
    table.row_indent_offset_x = window.dc.indent.x - table.host_indent_x // Lock indent

    window.dc.prev_line_text_base_offset = 0.0
    // This allows users to call SameLine() to share LineSize between columns.
    window.dc.cursor_pos_prev_line = f32.[window.dc.cursor_pos.x, window.dc.cursor_pos.y + table.row_cell_padding_y]
    // This allows users to call SameLine() to share LineSize between columns, and to call it from first column too.
    window.dc.prev_line_size = f32.[0.0, 0.0]
    window.dc.curr_line_size = f32.[0.0, 0.0]
    window.dc.is_same_line = false
    window.dc.is_set_pos = false
    window.dc.cursor_max_pos.y = next_y1

    /*
     * Making the header BG color non-transparent will allow us to overlay it multiple times when handling smooth
     * dragging.
     */
    if (table.row_flags & ImGuiTableRowFlags_Headers) != 0 {
        table_set_bg_color(g, ImGuiTableBgTarget.RowBg0, get_color_u32(g, ImGuiCol.TableHeaderBg))
        if table.current_row == 0 {
            table.is_using_headers = true
        }
    }
}

// [Internal] Called by TableNextRow()
table_end_row :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    window :: current_window_must(g)
    assert(window == table.inner_window, "ImGui: TableEndRow() in another window than the table's")
    assert(table.is_inside_row, "ImGui: TableEndRow() outside a row")

    if table.current_column != -1 {
        table_end_cell(g, table)
        table.current_column = -1
    }

    // Logging
    if g.log_enabled {
        log_rendered_text(g, null, "|")
    }

    /*
     * Position cursor at the bottom of our row so it can be used for e.g. clipping calculation. However it is
     * likely that the next call to TableBeginCell() will reposition the cursor to take account of vertical padding.
     */
    window.dc.cursor_pos.y = table.row_pos_y2

    // Row background fill
    bg_y1 :: table.row_pos_y1
    bg_y2 :: table.row_pos_y2
    unfreeze_rows_actual :: table.current_row + 1 == cast[i32](table.freeze_rows_count)
    unfreeze_rows_request :: table.current_row + 1 == cast[i32](table.freeze_rows_request)
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    if (table.row_flags & ImGuiTableRowFlags_Headers) != 0
        && (table.current_row == 0 || (table.last_row_flags & ImGuiTableRowFlags_Headers) != 0) {
        table_instance.last_top_headers_row_height += bg_y2 - bg_y1
    }

    is_visible :: bg_y2 >= table.inner_clip_rect.min.y && bg_y1 <= table.inner_clip_rect.max.y
    if is_visible {
        // Update data for TableGetHoveredRow()
        if table.hovered_column_body != -1
            && g.io.mouse_pos.y >= bg_y1
            && g.io.mouse_pos.y < bg_y2
            && table_instance.hovered_row_next < 0 {
            table_instance.hovered_row_next = table.current_row
        }

        // Decide of background color for the row
        bg_col0 : u32 = 0
        bg_col1 : u32 = 0
        if table.row_bg_color[0] != IM_COL32_DISABLE {
            bg_col0 = table.row_bg_color[0]
        }
        else if (table.flags & ImGuiTableFlags_RowBg) != 0 {
            bg_col0 = get_color_u32(
                g,
                if (table.row_bg_color_counter & 1) != 0 { ImGuiCol.TableRowBgAlt } else { ImGuiCol.TableRowBg }
            )
        }
        if table.row_bg_color[1] != IM_COL32_DISABLE {
            bg_col1 = table.row_bg_color[1]
        }

        // Decide of top border color
        top_border_col : u32 = 0
        if table.current_row > 0 && (table.flags & ImGuiTableFlags_BordersInnerH) != 0 {
            top_border_col = if (table.last_row_flags & ImGuiTableRowFlags_Headers) != 0 {
                table.border_color_strong
            }
            else {
                table.border_color_light
            }
        }

        draw_cell_bg_color :: table.row_cell_data_current >= 0
        draw_strong_bottom_border :: unfreeze_rows_actual
        if (bg_col0 | bg_col1 | top_border_col) != 0 || draw_strong_bottom_border || draw_cell_bg_color {
            /*
             * In theory we could call SetWindowClipRectBeforeSetChannel() but since we know TableEndRow() is
             * always followed by a change of clipping rectangle we perform the smallest overwrite possible here.
             */
            if (table.flags & ImGuiTableFlags_NoClip) == 0 {
                window.draw_list.cmd_header.clip_rect = rect_to_vec4(&table.bg0_clip_rect_for_draw_cmd)
            }
            draw_list_splitter_set_current_channel(
                table_draw_splitter_must(table),
                window.draw_list,
                TABLE_DRAW_CHANNEL_BG0
            )
        }

        /*
         * Draw row background
         * We soft/cpu clip this so all backgrounds and borders can share the same clipping rectangle
         */
        if bg_col0 != 0 || bg_col1 != 0 {
            row_rect := ImRect.{f32.[table.work_rect.min.x, bg_y1], f32.[table.work_rect.max.x, bg_y2]}
            row_rect = rect_clip_with(row_rect, table.bg_clip_rect)
            if bg_col0 != 0 && row_rect.min.y < row_rect.max.y {
                draw_list_add_rect_filled(window.draw_list, row_rect.min, row_rect.max, bg_col0)
            }
            if bg_col1 != 0 && row_rect.min.y < row_rect.max.y {
                draw_list_add_rect_filled(window.draw_list, row_rect.min, row_rect.max, bg_col1)
            }
        }

        // Draw cell background color
        if draw_cell_bg_color {
            for cell_data_n in 0..=cast[i32](table.row_cell_data_current) {
                cell_data :: table_row_cell_data(table, cell_data_n)
                /*
                 * As we render the BG here we need to clip things (for layout we would not)
                 * FIXME: This cancels the OuterPadding addition done by TableGetCellBgRect(), need to keep it while
                 * rendering correctly while scrolling.
                 */
                column :: table_column(table, cast[i32](cell_data.column))
                cell_bg_rect := table_get_cell_bg_rect(table, cast[i32](cell_data.column))
                cell_bg_rect = rect_clip_with(cell_bg_rect, table.bg_clip_rect)
                // So that first column after frozen one gets clipped when scrolling
                cell_bg_rect.min.x = max(cell_bg_rect.min.x, column.clip_rect.min.x)
                cell_bg_rect.max.x = min(cell_bg_rect.max.x, column.max_x)
                if cell_bg_rect.min.y < cell_bg_rect.max.y {
                    draw_list_add_rect_filled(window.draw_list, cell_bg_rect.min, cell_bg_rect.max, cell_data.bg_color)
                }
            }
        }

        // Draw top border
        if top_border_col != 0 && bg_y1 >= table.bg_clip_rect.min.y && bg_y1 < table.bg_clip_rect.max.y {
            draw_list_add_line_h(
                window.draw_list,
                table.border_x1,
                table.border_x2,
                bg_y1,
                top_border_col,
                table.border_size,
                ImDrawFlags_StrokeCenterBiased
            )
        }

        // Draw bottom border at the row unfreezing mark (always strong)
        if draw_strong_bottom_border && bg_y2 >= table.bg_clip_rect.min.y && bg_y2 < table.bg_clip_rect.max.y {
            draw_list_add_line_h(
                window.draw_list,
                table.border_x1,
                table.border_x2,
                bg_y2,
                table.border_color_strong,
                table.border_size,
                ImDrawFlags_StrokeCenterBiased
            )
        }
    }

    /*
     * End frozen rows (when we are past the last frozen row line, teleport cursor and alter clipping rectangle)
     * - We need to do that in TableEndRow() instead of TableBeginRow() so the list clipper can mark
     *   end of row and get the new cursor position.
     */
    if unfreeze_rows_request {
        assert(table.freeze_rows_request > 0, "ImGui: a table unfreezing rows it has none of")
        for &column in table.columns {
            column.nav_layer_current = table.nav_layer
        }
        y0 :: max(table.row_pos_y2 + 1, table.inner_clip_rect.min.y)
        table_instance.last_frozen_height = y0 - table.outer_rect.min.y

        if unfreeze_rows_actual {
            assert(table.is_unfrozen_rows == false, "ImGui: a table's rows unfrozen twice")
            table.is_unfrozen_rows = true

            // BgClipRect starts as table->InnerClipRect, reduce it now and make BgClipRectForDrawCmd == BgClipRect
            table.bg_clip_rect.min.y = min(y0, table.inner_clip_rect.max.y)
            table.bg2_clip_rect_for_draw_cmd.min.y = table.bg_clip_rect.min.y
            table.bg_clip_rect.max.y = table.inner_clip_rect.max.y
            table.bg2_clip_rect_for_draw_cmd.max.y = table.inner_clip_rect.max.y
            table.bg2_draw_channel_current = table.bg2_draw_channel_unfrozen
            assert(
                table.bg2_clip_rect_for_draw_cmd.min.y <= table.bg2_clip_rect_for_draw_cmd.max.y,
                "ImGui: an inverted table background clip rectangle"
            )

            row_height :: table.row_pos_y2 - table.row_pos_y1
            table.row_pos_y2 = table.work_rect.min.y + table.row_pos_y2 - table.outer_rect.min.y
            window.dc.cursor_pos.y = table.row_pos_y2
            table.row_pos_y1 = table.row_pos_y2 - row_height
            for &column in table.columns {
                column.draw_channel_current = column.draw_channel_unfrozen
                column.clip_rect.min.y = table.bg2_clip_rect_for_draw_cmd.min.y
            }

            // Update cliprect ahead of TableBeginCell() so clipper can access to new ClipRect->Min.y
            first_column :: table_column(table, 0)
            // Until Columns, BeginColumns, EndColumns, etc. is ported
            if TABLES_LEGACY_COLUMNS_PORTED {
                set_window_clip_rect_before_set_channel(window, first_column.clip_rect)
            }
            // Until Tables: Drawing is ported
            if TABLES_DRAWING_PORTED {
                draw_list_splitter_set_current_channel(
                    table_draw_splitter_must(table),
                    window.draw_list,
                    cast[i32](first_column.draw_channel_current)
                )
            }
        }
    }

    if (table.row_flags & ImGuiTableRowFlags_Headers) == 0 {
        table.row_bg_color_counter += 1
    }
    table.is_inside_row = false
}
