package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Main code
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_MAIN_PORTED :: false

// [SECTION] Tables: Main code

TABLE_DRAW_CHANNEL_BG0 : i32 : 0

TABLE_DRAW_CHANNEL_BG2_FROZEN : i32 : 1

/** When using ImGuiTableFlags_NoClip (this becomes the last visible channel) */
TABLE_DRAW_CHANNEL_NOCLIP : i32 : 2

/** FIXME-TABLE: Currently hard-coded because of clipping assumptions with outer borders rendering. */
TABLE_BORDER_SIZE : f32 : 1.0

/** Extend outside inner borders. */
TABLE_RESIZE_SEPARATOR_HALF_THICKNESS : f32 : 4.0

/**
 * Delay/timer before making the hover feedback (color+cursor) visible because tables/columns tends to be more cramped.
 */
TABLE_RESIZE_SEPARATOR_FEEDBACK_TIMER : f32 : 0.06

// Helper
table_fix_flags :: fn(flags : ImGuiTableFlags, outer_window : ptr[mut ImGuiWindow]) -> ImGuiTableFlags {
    not_ported("TableFixFlags isn't ported")
}

table_find_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiTable]? {
    not_ported("TableFindByID isn't ported")
}

// Read about "TABLE SIZING" at the top of this file.
begin_table :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    columns_count : i32,
    flags : ImGuiTableFlags = 0,
    outer_size : ImVec2 = f32.[0.0, 0.0],
    inner_width : f32 = 0.0
) -> bool {
    not_ported("BeginTable isn't ported")
}

begin_table_ex :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    id : ImGuiID,
    columns_count : i32,
    flags : ImGuiTableFlags,
    outer_size : ImVec2,
    inner_width : f32
) -> bool {
    not_ported("BeginTableEx isn't ported")
}

/*
 * For reference, the average total _allocation count_ for a table is:
 * + 0 (for ImGuiTable instance, we are pooling allocations in g.Tables[])
 * + 1 (for table->RawData allocated below)
 * + 1 (for table->ColumnsNames, if names are used)
 * Shared allocations for the maximum number of simultaneously nested tables (generally a very small number)
 * + 1 (for table->Splitter._Channels)
 * + 2 * active_channels_count (for ImDrawCmd and ImDrawIdx buffers inside channels)
 * Where active_channels_count is variable but often == columns_count or == columns_count + 1, see
 * TableSetupDrawChannels() for details. Unused channels don't perform their +2 allocations.
 */
table_begin_init_memory :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable], columns_count : i32) {
    not_ported("TableBeginInitMemory isn't ported")
}

// Apply queued resizing/reordering/hiding requests
table_apply_queued_requests :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableApplyQueuedRequests isn't ported")
}

// Apply immediately. See TableQueueSetColumnDisplayOrder() for additional checks/constraints.
table_set_column_display_order :: fn(table : ptr[mut ImGuiTable], column_n : i32, dst_order : i32) {
    not_ported("TableSetColumnDisplayOrder isn't ported")
}

table_get_max_display_order_allowed :: fn(table : ptr[mut ImGuiTable], src_order : i32, dst_order : i32) -> i32 {
    not_ported("TableGetMaxDisplayOrderAllowed isn't ported")
}

// Reorder requested by user interaction.
table_queue_set_column_display_order :: fn(table : ptr[mut ImGuiTable], column_n : i32, dst_order : i32) {
    not_ported("TableQueueSetColumnDisplayOrder isn't ported")
}

// Adjust flags: default width mode + stretch columns are not allowed when auto extending
table_setup_column_flags :: fn(
    table : ptr[mut ImGuiTable],
    column : ptr[mut ImGuiTableColumn],
    flags_in : ImGuiTableColumnFlags
) {
    not_ported("TableSetupColumnFlags isn't ported")
}

/*
 * Layout columns for the frame. This is in essence the followup to BeginTable() and this is our largest function.
 * Runs on the first call to TableNextRow(), to give a chance for TableSetupColumn() and other TableSetupXXXXX()
 * functions to be called first. FIXME-TABLE: Our width (and therefore our WorkRect) will be minimal in the first frame
 * for _WidthAuto columns. Increase feedback side-effect with widgets relying on WorkRect.Max.x... Maybe provide a
 * default distribution for _WidthAuto columns?
 */
table_update_layout :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableUpdateLayout isn't ported")
}

// When starting a BeginMultiSelect() after table has been layout we update IsRequestOutput fields.
table_apply_external_unclip_rect :: fn(table : ptr[mut ImGuiTable], rect : ptr[mut ImRect]) {
    not_ported("TableApplyExternalUnclipRect isn't ported")
}

/*
 * Process hit-testing on resizing borders. Actual size change will be applied in EndTable()
 * - Set table->HoveredColumnBorder with a short delay/timer to reduce visual feedback noise.
 */
table_update_borders :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableUpdateBorders isn't ported")
}

end_table :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndTable isn't ported")
}

/*
 * Called in TableUpdateLayout() when initializing/after loading settings.
 * 'init_mask' specify which fields to initialize.
 */
table_init_column_defaults :: fn(
    table : ptr[mut ImGuiTable],
    column : ptr[mut ImGuiTableColumn],
    init_mask : ImGuiTableColumnFlags
) {
    not_ported("TableInitColumnDefaults isn't ported")
}

/*
 * See "COLUMNS SIZING POLICIES" comments at the top of this file
 * If (init_width_or_weight <= 0.0f) it is ignored
 */
table_setup_column_apply :: fn(
    g : ptr[mut ImGuiContext],
    table : ptr[mut ImGuiTable],
    idx : i32,
    id : ImGuiID,
    name_offset : i16,
    flags : ImGuiTableColumnFlags,
    init_width_or_weight : f32,
    user_data : ImGuiID
) {
    not_ported("TableSetupColumnApply isn't ported")
}

table_setup_column :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    flags : ImGuiTableColumnFlags = 0,
    init_width_or_weight : f32 = 0.0,
    user_data : ImGuiID = 0
) {
    not_ported("TableSetupColumn isn't ported")
}

// NB: This was written to be similar to the logic in TableLoadSettingsForColumns().
table_reconcile_columns :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableReconcileColumns isn't ported")
}

// [Public]
table_setup_scroll_freeze :: fn(g : ptr[mut ImGuiContext], columns : i32, rows : i32) {
    not_ported("TableSetupScrollFreeze isn't ported")
}
