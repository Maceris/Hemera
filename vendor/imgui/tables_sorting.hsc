package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Sorting
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_SORTING_PORTED :: false

// [SECTION] Tables: Sorting

/*
 * Return NULL if no sort specs (most often when ImGuiTableFlags_Sortable is not set)
 * When 'sort_specs->SpecsDirty == true' you should sort your data. It will be true when sorting specs have
 * changed since last call, or the first time. Make sure to set 'SpecsDirty = false' after sorting,
 * else you may wastefully sort your data every frame!
 * Lifetime: don't hold onto this pointer over multiple frames or past any subsequent call to BeginTable()!
 */
table_get_sort_specs :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiTableSortSpecs]? {
    not_ported("TableGetSortSpecs isn't ported")
}

table_get_column_avail_sort_direction :: fn(column : ptr[mut ImGuiTableColumn], n : i32) -> ImGuiSortDirection {
    not_ported("TableGetColumnAvailSortDirection isn't ported")
}

/*
 * Fix sort direction if currently set on a value which is unavailable (e.g. activating
 * NoSortAscending/NoSortDescending)
 */
table_fix_column_sort_direction :: fn(table : ptr[mut ImGuiTable], column : ptr[mut ImGuiTableColumn]) {
    not_ported("TableFixColumnSortDirection isn't ported")
}

table_get_column_next_sort_direction :: fn(column : ptr[mut ImGuiTableColumn]) -> ImGuiSortDirection {
    not_ported("TableGetColumnNextSortDirection isn't ported")
}

/*
 * Note that the NoSortAscending/NoSortDescending flags are processed in TableSortSpecsSanitize(), and they may
 * change/revert the value of SortDirection. We could technically also do it here but it would be unnecessary and
 * duplicate code.
 */
table_set_column_sort_direction :: fn(
    g : ptr[mut ImGuiContext],
    column_n : i32,
    sort_direction : ImGuiSortDirection,
    append_to_sort_specs : bool
) {
    not_ported("TableSetColumnSortDirection isn't ported")
}

table_sort_specs_sanitize :: fn(table : ptr[mut ImGuiTable]) {
    not_ported("TableSortSpecsSanitize isn't ported")
}

table_sort_specs_build :: fn(table : ptr[mut ImGuiTable]) {
    not_ported("TableSortSpecsBuild isn't ported")
}
