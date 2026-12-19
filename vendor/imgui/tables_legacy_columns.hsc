package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Columns, BeginColumns, EndColumns, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_LEGACY_COLUMNS_PORTED :: false

// [SECTION] Columns, BeginColumns, EndColumns, etc.

/*
 * [Internal] Small optimization to avoid calls to PopClipRect/SetCurrentChannel/PushClipRect in sequences,
 * they would meddle many times with the underlying ImDrawCmd.
 * Instead, we do a preemptive overwrite of clipping rectangle _without_ altering the command-buffer and let
 * the subsequent single call to SetCurrentChannel() do its thing once.
 */
set_window_clip_rect_before_set_channel :: fn(window : ptr[mut ImGuiWindow], clip_rect : ImRect) {
    not_ported("SetWindowClipRectBeforeSetChannel isn't ported")
}

get_column_index :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("GetColumnIndex isn't ported")
}

get_columns_count :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("GetColumnsCount isn't ported")
}

get_column_offset_from_norm :: fn(columns : ptr[ImGuiOldColumns], offset_norm : f32) -> f32 {
    not_ported("GetColumnOffsetFromNorm isn't ported")
}

get_column_norm_from_offset :: fn(columns : ptr[ImGuiOldColumns], offset : f32) -> f32 {
    not_ported("GetColumnNormFromOffset isn't ported")
}

COLUMNS_HIT_RECT_HALF_THICKNESS : f32 : 4.0

get_dragged_column_offset :: fn(
    g : ptr[mut ImGuiContext],
    columns : ptr[mut ImGuiOldColumns],
    column_index : i32
) -> f32 {
    not_ported("GetDraggedColumnOffset isn't ported")
}

get_column_offset :: fn(g : ptr[mut ImGuiContext], column_index : i32) -> f32 {
    not_ported("GetColumnOffset isn't ported")
}

get_column_width_ex :: fn(columns : ptr[mut ImGuiOldColumns], column_index : i32, before_resize : bool = false) -> f32 {
    not_ported("GetColumnWidthEx isn't ported")
}

get_column_width :: fn(g : ptr[mut ImGuiContext], column_index : i32 = -1) -> f32 {
    not_ported("GetColumnWidth isn't ported")
}

set_column_offset :: fn(g : ptr[mut ImGuiContext], column_index : i32, offset : f32) {
    not_ported("SetColumnOffset isn't ported")
}

set_column_width :: fn(g : ptr[mut ImGuiContext], column_index : i32, width : f32) {
    not_ported("SetColumnWidth isn't ported")
}

push_column_clip_rect :: fn(g : ptr[mut ImGuiContext], column_index : i32) {
    not_ported("PushColumnClipRect isn't ported")
}

/*
 * Get into the columns background draw command (which is generally the same draw command as before we called
 * BeginColumns)
 */
push_columns_background :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PushColumnsBackground isn't ported")
}

pop_columns_background :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopColumnsBackground isn't ported")
}

find_or_create_columns :: fn(window : ptr[mut ImGuiWindow], id : ImGuiID) -> ptr[mut ImGuiOldColumns]? {
    not_ported("FindOrCreateColumns isn't ported")
}

get_columns_id :: fn(g : ptr[mut ImGuiContext], str_id : string, columns_count : i32) -> ImGuiID {
    not_ported("GetColumnsID isn't ported")
}

begin_columns :: fn(g : ptr[mut ImGuiContext], str_id : string, columns_count : i32, flags : ImGuiOldColumnFlags) {
    not_ported("BeginColumns isn't ported")
}

next_column :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NextColumn isn't ported")
}

end_columns :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndColumns isn't ported")
}

columns :: fn(g : ptr[mut ImGuiContext], columns_count : i32 = 1, id : string = "", borders : bool = true) {
    not_ported("Columns isn't ported")
}
