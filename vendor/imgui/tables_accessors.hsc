package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Simple accessors
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_ACCESSORS_PORTED :: false

// [SECTION] Tables: Simple accessors

table_get_column_count :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("TableGetColumnCount isn't ported")
}

table_get_column_name :: fn(g : ptr[mut ImGuiContext], column_n : i32) -> string {
    not_ported("TableGetColumnName isn't ported")
}

table_get_column_name_table :: fn(table : ptr[ImGuiTable], column_n : i32) -> string {
    not_ported("TableGetColumnName isn't ported")
}

/*
 * Change user accessible enabled/disabled state of a column (often perceived as "showing/hiding" from the user's point
 * of view) Note that end-users can use the context menu to change this themselves (right-click in headers, or
 * right-click in columns body with ImGuiTableFlags_ContextMenuInBody)
 * - Require table to have the ImGuiTableFlags_Hideable flag because we are manipulating user accessible state.
 * - Request will be applied during next layout, which happens on the first call to TableNextRow() after BeginTable().
 * - For the getter you can test (TableGetColumnFlags() & ImGuiTableColumnFlags_IsEnabled) != 0.
 * - Alternative: the ImGuiTableColumnFlags_Disabled is an overriding/master disable flag which will also hide the
 *   column from context menu.
 */
table_set_column_enabled :: fn(g : ptr[mut ImGuiContext], column_n : i32, enabled : bool) {
    not_ported("TableSetColumnEnabled isn't ported")
}

// We allow querying for an extra column in order to poll the IsHovered state of the right-most section
table_get_column_flags :: fn(g : ptr[mut ImGuiContext], column_n : i32) -> ImGuiTableColumnFlags {
    not_ported("TableGetColumnFlags isn't ported")
}

/*
 * Return the cell rectangle based on currently known height.
 * - Important: we generally don't know our row height until the end of the row, so Max.y will be incorrect in many
 *   situations.
 * The only case where this is correct is if we provided a min_row_height to TableNextRow() and don't go below it, or in
 * TableEndRow() when we locked that height.
 * - Important: if ImGuiTableFlags_PadOuterX is set but ImGuiTableFlags_PadInnerX is not set, the outer-most left and
 *   right
 * columns report a small offset so their CellBgRect can extend up to the outer border.
 * FIXME: But the rendering code in TableEndRow() nullifies that with clamping required for scrolling.
 */
table_get_cell_bg_rect :: fn(table : ptr[ImGuiTable], column_n : i32) -> ImRect {
    not_ported("TableGetCellBgRect isn't ported")
}

// Return the resizing ID for the right-side of the given column.
table_get_column_resize_id :: fn(table : ptr[mut ImGuiTable], column_n : i32, instance_no : i32) -> ImGuiID {
    not_ported("TableGetColumnResizeID isn't ported")
}

/*
 * Return -1 when table is not hovered. return columns_count if hovering the unused space at the right of the right-most
 * visible column.
 */
table_get_hovered_column :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("TableGetHoveredColumn isn't ported")
}

/*
 * Return -1 when table is not hovered. Return maxrow+1 if in table but below last submitted row.
 * *IMPORTANT* Unlike TableGetHoveredColumn(), this has a one frame latency in updating the value.
 * This difference with is the reason why this is not public yet.
 */
table_get_hovered_row :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("TableGetHoveredRow isn't ported")
}

table_set_bg_color :: fn(g : ptr[mut ImGuiContext], target : ImGuiTableBgTarget, color : u32, column_n : i32) {
    not_ported("TableSetBgColor isn't ported")
}
