package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Columns width management
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_COLUMN_WIDTHS_PORTED :: false

// [SECTION] Tables: Columns width management

// Maximum column content width given current layout. Use column->MinX so this value differs on a per-column basis.
table_calc_max_column_width :: fn(table : ptr[ImGuiTable], column_n : i32) -> f32 {
    not_ported("TableCalcMaxColumnWidth isn't ported")
}

// Note this is meant to be stored in column->WidthAuto, please generally use the WidthAuto field
table_get_column_width_auto :: fn(table : ptr[mut ImGuiTable], column : ptr[mut ImGuiTableColumn]) -> f32 {
    not_ported("TableGetColumnWidthAuto isn't ported")
}

// 'width' = inner column width, without padding
table_set_column_width :: fn(g : ptr[mut ImGuiContext], column_n : i32, width : f32) {
    not_ported("TableSetColumnWidth isn't ported")
}

/*
 * Disable clipping then auto-fit, will take 2 frames
 * (we don't take a shortcut for unclipped columns to reduce inconsistencies when e.g. resizing multiple columns)
 */
table_set_column_width_auto_single :: fn(table : ptr[mut ImGuiTable], column_n : i32) {
    not_ported("TableSetColumnWidthAutoSingle isn't ported")
}

/*
 * FIXME: AutoFitQueue for Stretch columns can do a "reset" if InitStretchWeightOrWidth is valid, therefore might be
 * misnamed.
 */
table_set_column_width_auto_all :: fn(table : ptr[mut ImGuiTable]) {
    not_ported("TableSetColumnWidthAutoAll isn't ported")
}

table_update_columns_weight_from_width :: fn(table : ptr[mut ImGuiTable]) {
    not_ported("TableUpdateColumnsWeightFromWidth isn't ported")
}
