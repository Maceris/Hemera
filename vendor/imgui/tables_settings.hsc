package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Settings (.ini data)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_SETTINGS_PORTED :: false

// [SECTION] Tables: Settings (.ini data)

// Clear and initialize empty settings instance
table_settings_init :: fn(
    settings : ptr[mut ImGuiTableSettings],
    id : ImGuiID,
    columns_count : i32,
    columns_count_max : i32
) {
    not_ported("TableSettingsInit isn't ported")
}

table_settings_calc_chunk_size :: fn(columns_count : i32) -> usize {
    not_ported("TableSettingsCalcChunkSize isn't ported")
}

table_settings_create :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    columns_count : i32
) -> ptr[mut ImGuiTableSettings]? {
    not_ported("TableSettingsCreate isn't ported")
}

// Find existing settings
table_settings_find_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiTableSettings]? {
    not_ported("TableSettingsFindByID isn't ported")
}

// Get settings for a given table, NULL if none
table_get_bound_settings :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) -> ptr[mut ImGuiTableSettings]? {
    not_ported("TableGetBoundSettings isn't ported")
}

// Restore initial state of table (with or without saved settings)
table_reset_settings :: fn(table : ptr[mut ImGuiTable]) {
    not_ported("TableResetSettings isn't ported")
}

table_save_settings :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableSaveSettings isn't ported")
}

table_load_settings :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableLoadSettings isn't ported")
}

// NB: This was written to be similar to the logic in TableReconcileColumns().
table_load_settings_for_columns :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableLoadSettingsForColumns isn't ported")
}

table_load_settings_for_column :: fn(
    column : ptr[mut ImGuiTableColumn],
    column_settings : ptr[mut ImGuiTableColumnSettings],
    load_flags : ImGuiTableFlags
) {
    not_ported("TableLoadSettingsForColumn isn't ported")
}

ImGuiTableFixDisplayOrderColumnData :: struct {
    idx : ImGuiTableColumnIdx,
    /** This is unfortunate but we don't have userdata in qsort api. */
    table : ptr[mut ImGuiTable]?,
}

// Sort by DisplayOrder and then Index
table_fix_display_order_comparer :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("TableFixDisplayOrderComparer isn't ported")
}

/*
 * Fix invalid display order data: compact values (0,1,3 -> 0,1,2); preserve relative order (0,3,1 -> 0,2,1);
 * deduplicate (0,4,1,1 -> 0,3,1,2)
 */
table_fix_display_order :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableFixDisplayOrder isn't ported")
}

table_settings_handler_clear_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    not_ported("TableSettingsHandler_ClearAll isn't ported")
}

table_settings_handler_cleanup :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    args : ptr[mut ImGuiSettingsCleanupArgs]
) {
    not_ported("TableSettingsHandler_Cleanup isn't ported")
}

// Apply to existing windows (if any)
table_settings_handler_apply_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    not_ported("TableSettingsHandler_ApplyAll isn't ported")
}

table_settings_handler_read_open :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    name : string
) -> rawptr {
    not_ported("TableSettingsHandler_ReadOpen isn't ported")
}

table_settings_handler_read_line :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    entry : rawptr,
    line : string
) {
    not_ported("TableSettingsHandler_ReadLine isn't ported")
}

table_settings_handler_write_all :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    not_ported("TableSettingsHandler_WriteAll isn't ported")
}

table_settings_add_settings_handler :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TableSettingsAddSettingsHandler isn't ported")
}
