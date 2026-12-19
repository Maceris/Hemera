package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Context Menu
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_CONTEXT_MENU_PORTED :: false

// [SECTION] Tables: Context Menu

// Use -1 to open menu not specific to a given column.
table_open_context_menu :: fn(g : ptr[mut ImGuiContext], column_n : i32) {
    not_ported("TableOpenContextMenu isn't ported")
}

table_begin_context_menu_popup :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) -> bool {
    not_ported("TableBeginContextMenuPopup isn't ported")
}

// FIXME: Copied from MenuItem() for the purpose of being able to pass _SelectOnRelease (#9312)
menu_item_for_column_reorder :: fn(g : ptr[mut ImGuiContext], label : string, selected : bool, enabled : bool) -> bool {
    not_ported("MenuItemForColumnReorder isn't ported")
}

/*
 * Output context menu into current window (generally a popup)
 * FIXME-TABLE: Ideally this should be writable by the user. Full programmatic access to that data?
 * Sections to display are pulled from 'flags_for_section_to_display', which is typically == table->Flags.
 * - ImGuiTableFlags_Resizable   -> display Sizing menu items
 * - ImGuiTableFlags_Reorderable -> display "Reset Order"
 * //- ImGuiTableFlags_Sortable   -> display sorting options (disabled)
 * - ImGuiTableFlags_Hideable    -> display columns visibility menu items
 * It means if you have a custom context menu you can call this section and omit some sections, and add your own.
 */
table_draw_default_context_menu :: fn(
    g : ptr[mut ImGuiContext],
    table : ptr[mut ImGuiTable],
    flags_for_section_to_display : ImGuiTableFlags
) {
    not_ported("TableDrawDefaultContextMenu isn't ported")
}
