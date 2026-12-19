package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Columns changes
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_COLUMN_CHANGES_PORTED :: false

// [SECTION] Tables: Columns changes

table_get_column_index :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("TableGetColumnIndex isn't ported")
}

// [Public] Append into a specific column
table_set_column_index :: fn(g : ptr[mut ImGuiContext], column_n : i32) -> bool {
    not_ported("TableSetColumnIndex isn't ported")
}

// [Public] Append into the next column, wrap and create a new row when already on last column
table_next_column :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("TableNextColumn isn't ported")
}

/*
 * [Internal] Called by TableSetColumnIndex()/TableNextColumn()
 * This is called very frequently, so we need to be mindful of unnecessary overhead.
 * FIXME-TABLE FIXME-OPT: Could probably shortcut some things for non-active or clipped columns.
 */
table_begin_cell :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable], column_n : i32) {
    not_ported("TableBeginCell isn't ported")
}

// [Internal] Called by TableNextRow()/TableSetColumnIndex()/TableNextColumn()
table_end_cell :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableEndCell isn't ported")
}
