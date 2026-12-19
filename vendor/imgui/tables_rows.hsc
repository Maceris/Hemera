package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Row changes
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_ROWS_PORTED :: false

// [SECTION] Tables: Row changes

// [Public] Note: for row coloring we use ->RowBgColorCounter which is the same value without counting header rows
table_get_row_index :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("TableGetRowIndex isn't ported")
}

// [Public] Starts into the first cell of a new row
table_next_row :: fn(g : ptr[mut ImGuiContext], row_flags : ImGuiTableRowFlags = 0, row_min_height : f32 = 0.0) {
    not_ported("TableNextRow isn't ported")
}

// [Internal] Only called by TableNextRow()
table_begin_row :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableBeginRow isn't ported")
}

// [Internal] Called by TableNextRow()
table_end_row :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableEndRow isn't ported")
}
