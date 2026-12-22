package imgui_test_driver

import intrinsics from "base:intrinsics"
import strings from "std:strings"
import imgui from ".."

/* Reads of a table that the bounds checks can follow, and its headers' IDs: what the driver acts on tables through. */

/**
 * TableGetHeaderID(): the ID of a table's column header, as table_headers_row submits it (the column's index pushed,
 * then its name), by the column's name.
 *
 * @param ctx The test's context; a failure is recorded if the table has no such column.
 * @param table The table.
 * @param column The column's name, as table_setup_column gave it.
 * @param instance_no Which of the table's instances, 0 for the first.
 * @return The header's ID; 0 if there's no such column.
 */
table_get_header_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column : string,
    instance_no : i32 = 0
) -> imgui.ImGuiID {
    for column_n in 0..<table.columns_count {
        if strings.equal(imgui.table_get_column_name_table(table, column_n), column) {
            return table_get_header_id_int(ctx, table, column_n, instance_no)
        }
    }
    report(ctx, "TableGetHeaderID: the table has no column of that name", ImGuiTestOpFlags_None)
    return 0
}

/** TableGetHeaderID(table, column_n, instance_no): a header's ID by its column's index. */
table_get_header_id_int :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    instance_no : i32 = 0
) -> imgui.ImGuiID {
    g :: ctx.ui_context
    seed :: if instance_no > 0 { imgui.table_get_instance_id(table, instance_no) } else { table.id }
    column_id :: imgui.get_id_with_seed_int(g, column_n, seed)
    return imgui.im_hash_str(imgui.table_get_column_name_table(table, column_n), column_id)
}

/**
 * table->Columns[column_n]: a table's column, by its index. Out of range (upstream would read past the array), a
 * failure is recorded and the first column is given, so the test goes on to fail its own checks.
 *
 * @param ctx The test's context.
 * @param table The table.
 * @param column_n The column's index, 0 to table.columns_count - 1.
 * @return The column; good while the table is.
 */
table_column :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    location := #caller_location
) -> ptr[mut imgui.ImGuiTableColumn] {
    // Bounds: the table's columns are as many as columns_count, which the checks can't follow
    if column_n >= 0 && cast[usize](column_n) < table.columns.count {
        return cast[ptr[mut imgui.ImGuiTableColumn]](&table.columns[cast[usize](column_n)])
    }
    report(ctx, "table->Columns[]: no column of that index", ImGuiTestOpFlags_None, location)
    if table.columns.count == 0 {
        // begin_table makes at least one column
        assert(false, "a table with no columns")
        intrinsics.trap()
    }
    return cast[ptr[mut imgui.ImGuiTableColumn]](&table.columns[0])
}

/**
 * table->DisplayOrderToIndex[order_n]: which column is shown at a place, by the place's index. Out of range, a failure
 * is recorded and -1 given.
 *
 * @param ctx The test's context.
 * @param table The table.
 * @param order_n The place, 0 for the leftmost, to table.columns_count - 1.
 * @return The column's index.
 */
table_display_order_to_index :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    order_n : i32,
    location := #caller_location
) -> i32 {
    if order_n >= 0 && cast[usize](order_n) < table.display_order_to_index.count {
        return cast[i32](table.display_order_to_index[cast[usize](order_n)])
    }
    report(ctx, "table->DisplayOrderToIndex[]: no place of that index", ImGuiTestOpFlags_None, location)
    return -1
}
