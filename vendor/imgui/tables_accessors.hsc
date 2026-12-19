package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Simple accessors.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_ACCESSORS_PORTED :: true

// [SECTION] Tables: Simple accessors

/*
 * - TableGetColumnCount()
 * - TableGetColumnName()
 * - TableGetColumnName() [Internal]
 * - TableSetColumnEnabled()
 * - TableGetColumnFlags()
 * - TableGetCellBgRect() [Internal]
 * - TableGetColumnResizeID() [Internal]
 * - TableGetHoveredColumn() [Internal]
 * - TableGetHoveredRow() [Internal]
 * - TableSetBgColor()
 */

/** TableGetColumnCount: the current table's count of columns, as begin_table was given it; 0 outside a table. */
table_get_column_count :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    match g.current_table {
        case Some(table) => return table.columns_count
        case None => return 0
    }
}

/**
 * TableGetColumnName: a column's name in the current table, as table_setup_column was given it; "" if column didn't
 * have a name declared by table_setup_column.
 *
 * @param column_n_arg The column's index; -1 for the current column.
 * @return Its name, good until the table's next begin_table; null outside a table.
 */
table_get_column_name :: fn(g : ptr[mut ImGuiContext], column_n_arg : i32 = -1) -> string? {
    table :: match g.current_table {
        case Some(it) => it
        case None => return null
    }
    column_n := column_n_arg
    if column_n < 0 {
        column_n = table.current_column
    }
    return table_get_column_name_table(table, column_n)
}

/**
 * TableGetColumnName [Internal]: a column's name, "" for none.
 *
 * @param column_n The column's index, one of the table's.
 * @return Its name, good until the table's next begin_table.
 */
table_get_column_name_table :: fn(table : ptr[ImGuiTable], column_n : i32) -> string {
    if table.is_layout_locked == false && column_n >= cast[i32](table.decl_columns_count) {
        return "" // NameOffset is invalid at this point
    }
    column :: table_column(table, column_n)
    if column.name_offset == -1 {
        return ""
    }
    names :: table.columns_names.buf
    start :: cast[usize](column.name_offset)
    // Bounds: upstream trusts a name offset is in its names; one past them reads as no name
    if column.name_offset < 0 || start >= names.count {
        return ""
    }
    // Upstream hands out the name's zero-terminated start; here it's cut at the zero
    return text_before_zero(names[start..<names.count])
}

/**
 * TableSetColumnEnabled: Change user accessible enabled/disabled state of a column (often perceived as
 * "showing/hiding" from the user's point of view) Note that end-users can use the context menu to change this
 * themselves (right-click in headers, or right-click in columns body with ImGuiTableFlags_ContextMenuInBody)
 * - Require table to have the ImGuiTableFlags_Hideable flag because we are manipulating user accessible state.
 * - Request will be applied during next layout, which happens on the first call to TableNextRow() after BeginTable().
 * - For the getter you can test (TableGetColumnFlags() & ImGuiTableColumnFlags_IsEnabled) != 0.
 * - Alternative: the ImGuiTableColumnFlags_Disabled is an overriding/master disable flag which will also hide the
 *   column from context menu.
 *
 * @param column_n_arg The column's index in the current table; -1 for the current column.
 * @param enabled Whether it's shown from the next layout on.
 */
table_set_column_enabled :: fn(g : ptr[mut ImGuiContext], column_n_arg : i32, enabled : bool) {
    table :: match g.current_table {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Call should only be done while in BeginTable() scope!")
            return void
        }
    }
    assert((table.flags & ImGuiTableFlags_Hideable) != 0, "ImGui: TableSetColumnEnabled() of a table not Hideable")
    column_n := column_n_arg
    if column_n < 0 {
        column_n = table.current_column
    }
    assert(column_n >= 0 && column_n < table.columns_count, "ImGui: TableSetColumnEnabled(): no such column")
    column :: table_column(table, column_n)
    column.is_user_enabled_next_frame = enabled
}

/**
 * TableGetColumnFlags: a column's flags in the current table, its status flags (IsEnabled, IsVisible, IsSorted,
 * IsHovered) among them; None outside a table. We allow querying for an extra column in order to poll the IsHovered
 * state of the right-most section.
 *
 * @param column_n_arg The column's index; -1 for the current column; the count of columns for the space right of the
 *     last one, which only says IsHovered.
 */
table_get_column_flags :: fn(g : ptr[mut ImGuiContext], column_n_arg : i32 = -1) -> ImGuiTableColumnFlags {
    table :: match g.current_table {
        case Some(it) => it
        case None => return ImGuiTableColumnFlags_None
    }
    column_n := column_n_arg
    if column_n < 0 {
        column_n = table.current_column
    }
    if column_n == table.columns_count {
        return if cast[i32](table.hovered_column_body) == column_n {
            ImGuiTableColumnFlags_IsHovered
        }
        else {
            ImGuiTableColumnFlags_None
        }
    }
    return table_column(table, column_n).flags
}

/*
 * Return the cell rectangle based on currently known height.
 * - Important: we generally don't know our row height until the end of the row, so Max.y will be incorrect in many
 *   situations. The only case where this is correct is if we provided a min_row_height to TableNextRow() and don't go
 *   below it, or in TableEndRow() when we locked that height.
 * - Important: if ImGuiTableFlags_PadOuterX is set but ImGuiTableFlags_PadInnerX is not set, the outer-most left and
 *   right columns report a small offset so their CellBgRect can extend up to the outer border.
 *   FIXME: But the rendering code in TableEndRow() nullifies that with clamping required for scrolling.
 */
table_get_cell_bg_rect :: fn(table : ptr[ImGuiTable], column_n : i32) -> ImRect {
    column :: table_column(table, column_n)
    x1 := column.min_x
    x2 := column.max_x
    /*
     * if (column->PrevEnabledColumn == -1)
     *    x1 -= table->OuterPaddingX;
     * if (column->NextEnabledColumn == -1)
     *    x2 += table->OuterPaddingX;
     */
    x1 = max(x1, table.work_rect.min.x)
    x2 = min(x2, table.work_rect.max.x)
    return ImRect.{f32.[x1, table.row_pos_y1], f32.[x2, table.row_pos_y2]}
}

// Return the resizing ID for the right-side of the given column.
table_get_column_resize_id :: fn(table : ptr[mut ImGuiTable], column_n : i32, instance_no : i32 = 0) -> ImGuiID {
    assert(column_n >= 0 && column_n < table.columns_count, "ImGui: TableGetColumnResizeID(): no such column")
    instance_id :: table_get_instance_id(table, instance_no)
    return instance_id + 1 + cast[ImGuiID](column_n) // FIXME: #6140: still not ideal
}

/**
 * TableGetHoveredColumn: Return -1 when table is not hovered. return columns_count if hovering the unused space at
 * the right of the right-most visible column. -1 outside a table too.
 */
table_get_hovered_column :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    match g.current_table {
        case Some(table) => return cast[i32](table.hovered_column_body)
        case None => return -1
    }
}

/**
 * TableGetHoveredRow: Return -1 when table is not hovered. Return maxrow+1 if in table but below last submitted row.
 * *IMPORTANT* Unlike TableGetHoveredColumn(), this has a one frame latency in updating the value.
 * This difference with is the reason why this is not public yet. -1 outside a table too.
 */
table_get_hovered_row :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    table :: match g.current_table {
        case Some(it) => it
        case None => return -1
    }
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    return table_instance.hovered_row_last
}

/**
 * TableSetBgColor: a background colour for the current row or a cell of it in the current table, drawn when the row
 * ends; a row below the table's clip rectangle is left alone.
 *
 * @param target RowBg0, RowBg1 or CellBg, not None.
 * @param color_arg The colour; IM_COL32_DISABLE for none (back to the default).
 * @param column_n_arg CellBg's column, -1 for the current one; -1 for the rows' targets.
 */
table_set_bg_color :: fn(
    g : ptr[mut ImGuiContext],
    target : ImGuiTableBgTarget,
    color_arg : u32,
    column_n_arg : i32 = -1
) {
    table :: match g.current_table {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Call should only be done while in BeginTable() scope!")
            return void
        }
    }
    assert(target != ImGuiTableBgTarget.None, "ImGui: TableSetBgColor() with no target")

    color := color_arg
    if color == IM_COL32_DISABLE {
        color = 0
    }

    /*
     * We cannot draw neither the cell or row background immediately as we don't know the row height at this point in
     * time.
     */
    match target {
        case .CellBg => {
            if table.row_pos_y1 > table.inner_clip_rect.max.y {
                // Discard
                return void
            }
            column_n := column_n_arg
            if column_n == -1 {
                column_n = table.current_column
            }
            if !im_bit_array_test_bit(table.visible_mask_by_index, column_n) {
                return void
            }
            if table.row_cell_data_current < 0
                || cast[i32](table_row_cell_data(table, cast[i32](table.row_cell_data_current)).column) != column_n {
                table.row_cell_data_current += 1
            }
            cell_data :: table_row_cell_data(table, cast[i32](table.row_cell_data_current))
            cell_data.bg_color = color
            cell_data.column = cast[ImGuiTableColumnIdx](column_n)
        }
        case .RowBg0, .RowBg1 => {
            if table.row_pos_y1 > table.inner_clip_rect.max.y {
                // Discard
                return void
            }
            assert(column_n_arg == -1, "ImGui: TableSetBgColor() of a row with a column")
            bg_idx :: if target == ImGuiTableBgTarget.RowBg1 { 1 } else { 0 }
            table.row_bg_color[bg_idx] = color
        }
        case .None => assert(false, "ImGui: TableSetBgColor() with no target")
    }
}

/** table->RowCellData[n], which has to be one of the table's. The port's own. */
table_row_cell_data :: fn(table : ptr[ImGuiTable], n : i32) -> ptr[mut ImGuiTableCellData] {
    at :: cast[usize](n)
    assert(n >= 0 && at < table.row_cell_data.count, "ImGui: no such table row cell")
    // Bounds: the assert's at < count, which the checks don't carry from a cast
    if at >= table.row_cell_data.count {
        intrinsics.trap()
    }
    return &table.row_cell_data[at]
}
