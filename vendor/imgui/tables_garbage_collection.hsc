package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Garbage Collection
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_GARBAGE_COLLECTION_PORTED :: false

// [SECTION] Tables: Garbage Collection

// Remove Table data (currently only used by TestEngine)
table_remove :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableRemove isn't ported")
}

// Free up/compact internal Table buffers for when it gets unused
table_gc_compact_transient_buffers :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    not_ported("TableGcCompactTransientBuffers isn't ported")
}

table_gc_compact_transient_buffers_table_temp_data :: fn(temp_data : ptr[mut ImGuiTableTempData]) {
    not_ported("TableGcCompactTransientBuffers isn't ported")
}

/*
 * Compact and remove unused or resize settings data (only TestEngine mark unused, but resizing table down can lead to
 * compaction)
 */
table_gc_compact_settings :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TableGcCompactSettings isn't ported")
}
