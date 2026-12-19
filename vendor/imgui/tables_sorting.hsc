package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Sorting.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_SORTING_PORTED :: true

// [SECTION] Tables: Sorting

/*
 * - TableGetSortSpecs()
 * - TableFixColumnSortDirection() [Internal]
 * - TableGetColumnNextSortDirection() [Internal]
 * - TableSetColumnSortDirection() [Internal]
 * - TableSortSpecsSanitize() [Internal]
 * - TableSortSpecsBuild() [Internal]
 */

/*
 * Return NULL if no sort specs (most often when ImGuiTableFlags_Sortable is not set)
 * When 'sort_specs->SpecsDirty == true' you should sort your data. It will be true when sorting specs have
 * changed since last call, or the first time. Make sure to set 'SpecsDirty = false' after sorting,
 * else you may wastefully sort your data every frame!
 * Lifetime: don't hold onto this pointer over multiple frames or past any subsequent call to BeginTable()!
 */
/**
 * @return The current table's sort specs, in the table: good until the next begin_table. Null outside a table, or for
 *     one without ImGuiTableFlags_Sortable.
 */
table_get_sort_specs :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiTableSortSpecs]? {
    table :: g.current_table or_return null
    if (table.flags & ImGuiTableFlags_Sortable) == 0 {
        return null
    }

    // Require layout (in case TableHeadersRow() hasn't been called) as it may alter IsSortSpecsDirty in some paths.
    if !table.is_layout_locked {
        table_update_layout(g, table)
    }

    table_sort_specs_build(table)
    return &table.sort_specs
}

/**
 * One of the sort directions a column may take, in the order clicks go through them.
 *
 * @param n From 0 to below its sort_directions_avail_count.
 */
table_get_column_avail_sort_direction :: fn(column : ptr[mut ImGuiTableColumn], n : i32) -> ImGuiSortDirection {
    assert(n < cast[i32](column.sort_directions_avail_count), "TableGetColumnAvailSortDirection: no such direction")
    return cast[ImGuiSortDirection]((column.sort_directions_avail_list >> cast[u8](n << 1)) & 0x03)
}

/*
 * Fix sort direction if currently set on a value which is unavailable (e.g. activating
 * NoSortAscending/NoSortDescending)
 */
table_fix_column_sort_direction :: fn(table : ptr[mut ImGuiTable], column : ptr[mut ImGuiTableColumn]) {
    if column.sort_order == -1 || (column.sort_directions_avail_mask & (cast[u8](1) << column.sort_direction)) != 0 {
        return void
    }
    column.sort_direction = cast[u8](table_get_column_avail_sort_direction(column, 0))
    table.is_sort_specs_dirty = true
}

/*
 * Calculate next sort direction that would be set after clicking the column
 * - If the PreferSortDescending flag is set, we will default to a Descending direction on the first click.
 * - Note that the PreferSortAscending flag is never checked, it is essentially the default and therefore a no-op.
 */
#assert cast[u32](ImGuiSortDirection.None) == 0
    && cast[u32](ImGuiSortDirection.Ascending) == 1
    && cast[u32](ImGuiSortDirection.Descending) == 2
/** @param column A column with at least one sort direction available. */
table_get_column_next_sort_direction :: fn(column : ptr[mut ImGuiTableColumn]) -> ImGuiSortDirection {
    assert(column.sort_directions_avail_count > 0, "TableGetColumnNextSortDirection: no sort direction available")
    if column.sort_order == -1 {
        return table_get_column_avail_sort_direction(column, 0)
    }
    for n in cast[i32](0)..<3 {
        if column.sort_direction == cast[u8](table_get_column_avail_sort_direction(column, n)) {
            return table_get_column_avail_sort_direction(
                column,
                (n + 1) % cast[i32](column.sort_directions_avail_count)
            )
        }
    }
    assert(false, "TableGetColumnNextSortDirection: the column's direction isn't one it has")
    return ImGuiSortDirection.None
}

/*
 * Note that the NoSortAscending/NoSortDescending flags are processed in TableSortSpecsSanitize(), and they may
 * change/revert the value of SortDirection. We could technically also do it here but it would be unnecessary and
 * duplicate code.
 */
/**
 * @param column_n From 0 to below the current table's columns count.
 * @param sort_direction None only for a table with ImGuiTableFlags_SortTristate.
 * @param append_to_sort_specs_arg Whether to sort on this column after the others (with ImGuiTableFlags_SortMulti),
 *     rather than on it alone.
 */
table_set_column_sort_direction :: fn(
    g : ptr[mut ImGuiContext],
    column_n : i32,
    sort_direction : ImGuiSortDirection,
    append_to_sort_specs_arg : bool
) {
    table :: g.current_table or_else intrinsics.trap()

    append_to_sort_specs := append_to_sort_specs_arg
    if (table.flags & ImGuiTableFlags_SortMulti) == 0 {
        append_to_sort_specs = false
    }
    if (table.flags & ImGuiTableFlags_SortTristate) == 0 {
        assert(sort_direction != ImGuiSortDirection.None, "TableSetColumnSortDirection: no direction without tristate")
    }

    sort_order_max : ImGuiTableColumnIdx = 0
    if append_to_sort_specs {
        for other_column_n in 0..<table.columns_count {
            sort_order_max = max(sort_order_max, table_column(table, other_column_n).sort_order)
        }
    }

    column :: table_column(table, column_n)
    column.sort_direction = cast[u8](sort_direction)
    if column.sort_direction == cast[u8](ImGuiSortDirection.None) {
        column.sort_order = -1
    }
    else if column.sort_order == -1 || !append_to_sort_specs {
        column.sort_order = if append_to_sort_specs { sort_order_max + 1 } else { 0 }
    }

    for other_column_n in 0..<table.columns_count {
        other_column :: table_column(table, other_column_n)
        if other_column != column && !append_to_sort_specs {
            other_column.sort_order = -1
        }
        table_fix_column_sort_direction(table, other_column)
    }
    table.is_settings_dirty = true
    table.is_sort_specs_dirty = true
}

/** Makes a sortable table's columns' sort orders 0 to n - 1, one column's alone without ImGuiTableFlags_SortMulti. */
table_sort_specs_sanitize :: fn(table : ptr[mut ImGuiTable]) {
    assert((table.flags & ImGuiTableFlags_Sortable) != 0, "TableSortSpecsSanitize: the table isn't sortable")

    // Clear SortOrder from hidden column and verify that there's no gap or duplicate.
    sort_order_count : i32 = 0
    sort_order_mask : u64 = 0x00
    for column_n in 0..<table.columns_count {
        column :: table_column(table, column_n)
        if column.sort_order != -1 && !column.is_enabled {
            column.sort_order = -1
        }
        if column.sort_order == -1 {
            continue
        }
        sort_order_count += 1
        sort_order_mask |= cast[u64](1) << cast[u64](column.sort_order)
        assert(sort_order_count < cast[i32](size_of(u64)) * 8, "TableSortSpecsSanitize: too many sorted columns")
    }

    need_fix_linearize :: (cast[u64](1) << cast[u64](sort_order_count)) != (sort_order_mask + 1)
    need_fix_single_sort_order :: sort_order_count > 1 && (table.flags & ImGuiTableFlags_SortMulti) == 0
    if need_fix_linearize || need_fix_single_sort_order {
        fixed_mask : u64 = 0x00
        for sort_n in 0..<sort_order_count {
            /*
             * Fix: Rewrite sort order fields if needed so they have no gap or duplicate.
             * (e.g. SortOrder 0 disappeared, SortOrder 1..2 exists --> rewrite then as SortOrder 0..1)
             */
            column_with_smallest_sort_order : i32 = -1
            for column_n in 0..<table.columns_count {
                if (fixed_mask & (cast[u64](1) << cast[u64](column_n))) == 0
                    && table_column(table, column_n).sort_order != -1 {
                    if column_with_smallest_sort_order == -1
                        || table_column(table, column_n).sort_order
                            < table_column(table, column_with_smallest_sort_order).sort_order {
                        column_with_smallest_sort_order = column_n
                    }
                }
            }
            assert(column_with_smallest_sort_order != -1, "TableSortSpecsSanitize: fewer sorted columns than counted")
            fixed_mask |= cast[u64](1) << cast[u64](column_with_smallest_sort_order)
            table_column(table, column_with_smallest_sort_order).sort_order = cast[ImGuiTableColumnIdx](sort_n)

            // Fix: Make sure only one column has a SortOrder if ImGuiTableFlags_MultiSortable is not set.
            if need_fix_single_sort_order {
                sort_order_count = 1
                for column_n in 0..<table.columns_count {
                    if column_n != column_with_smallest_sort_order {
                        table_column(table, column_n).sort_order = -1
                    }
                }
                break
            }
        }
    }

    // Fallback default sort order (if no column with the ImGuiTableColumnFlags_DefaultSort flag)
    if sort_order_count == 0 && (table.flags & ImGuiTableFlags_SortTristate) == 0 {
        for column_n in 0..<table.columns_count {
            column :: table_column(table, column_n)
            if column.is_enabled && (column.flags & ImGuiTableColumnFlags_NoSort) == 0 {
                sort_order_count = 1
                column.sort_order = 0
                column.sort_direction = cast[u8](table_get_column_avail_sort_direction(column, 0))
                break
            }
        }
    }

    table.sort_specs_count = cast[ImGuiTableColumnIdx](sort_order_count)
}

/**
 * Writes a table's sort_specs from its columns' sort orders, sanitizing them first when they changed.
 *
 * @param table One of g.tables, which sort_specs.specs may then point into.
 */
table_sort_specs_build :: fn(table : ptr[mut ImGuiTable]) {
    dirty :: table.is_sort_specs_dirty
    if dirty {
        table_sort_specs_sanitize(table)
        // Upstream: one spec goes in SortSpecsSingle; here in sort_specs_multi too (see below)
        runtime.array_resize(&table.sort_specs_multi, cast[usize](max(table.sort_specs_count, 0)))
        // Mark as dirty for user
        table.sort_specs.specs_dirty = true
        // Mark as not dirty for us
        table.is_sort_specs_dirty = false
    }

    /*
     * Write output
     * May be able to move all SortSpecs data from table (48 bytes) to ImGuiTableTempData if we decide to write it back
     * on every BeginTable()
     * Upstream points at SortSpecsSingle for one spec, SortSpecsMulti.Data for more. A table holding a pointer into
     * itself can't be copied soundly, so Specs always points at SortSpecsMulti's elements, on the heap; one spec costs
     * an allocation upstream avoids.
     */
    sort_specs :: table.sort_specs_multi[0..<table.sort_specs_multi.count]
    if dirty && sort_specs.count != 0 {
        for column_n in 0..<table.columns_count {
            column :: table_column(table, column_n)
            if column.sort_order == -1 {
                continue
            }
            assert(column.sort_order < table.sort_specs_count, "TableSortSpecsBuild: a sort order past the count")
            // Bounds: the sort orders are 0 to sort_specs_count - 1, as TableSortSpecsSanitize left them
            at :: cast[usize](column.sort_order)
            if column.sort_order < 0 || at >= sort_specs.count {
                continue
            }
            sort_spec :: &sort_specs[at]
            sort_spec.column_user_id = column.user_data
            sort_spec.column_index = cast[ImGuiTableColumnIdx](column_n)
            sort_spec.sort_order = column.sort_order
            sort_spec.sort_direction = cast[ImGuiSortDirection](column.sort_direction)
        }
    }

    if table.sort_specs_count == 0 {
        table.sort_specs.specs = null
    }
    else if table.sort_specs_multi.count != 0 {
        table.sort_specs.specs = &table.sort_specs_multi[0]
    }
    table.sort_specs.specs_count = cast[i32](table.sort_specs_count)
}
