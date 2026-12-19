package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Debugging
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_DEBUGGING_PORTED :: false

// [SECTION] Tables: Debugging

debug_node_table_get_sizing_policy_desc :: fn(sizing_policy : ImGuiTableFlags) -> string {
    not_ported("DebugNodeTableGetSizingPolicyDesc isn't ported")
}

debug_node_table :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("DebugNodeTable isn't ported")
}

debug_node_table_settings :: fn(
    g : ptr[mut ImGuiContext],
    settings : ptr[mut ImGuiTableSettings],
    table : ptr[mut ImGuiTable]
) {
    not_ported("DebugNodeTableSettings isn't ported")
}
