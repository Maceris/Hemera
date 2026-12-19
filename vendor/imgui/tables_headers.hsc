package imgui

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Headers
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_HEADERS_PORTED :: false

// [SECTION] Tables: Headers

table_get_header_row_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("TableGetHeaderRowHeight isn't ported")
}

table_get_header_angled_max_label_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("TableGetHeaderAngledMaxLabelWidth isn't ported")
}

/*
 * [Public] This is a helper to output TableHeader() calls based on the column names declared in TableSetupColumn().
 * The intent is that advanced users willing to create customized headers would not need to use this helper
 * and can create their own! For example: TableHeader() may be preceded by Checkbox() or other custom widgets.
 * See 'Demo->Tables->Custom headers' for a demonstration of implementing a custom version of this.
 * This code is intentionally written to not make much use of internal functions, to give you better direction
 * if you need to write your own.
 * FIXME-TABLE: TableOpenContextMenu() and TableGetHeaderRowHeight() are not public.
 */
table_headers_row :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TableHeadersRow isn't ported")
}

/*
 * Emit a column header (text + optional sort order)
 * We cpu-clip text here so that all columns headers can be merged into a same draw call.
 * Note that because of how we cpu-clip and display sorting indicators, you _cannot_ use SameLine() after a
 * TableHeader()
 */
table_header :: fn(g : ptr[mut ImGuiContext], label : string) {
    not_ported("TableHeader isn't ported")
}

/*
 * Unlike TableHeadersRow() it is not expected that you can reimplement or customize this with custom widgets.
 * FIXME: No hit-testing/button on the angled header.
 */
table_angled_headers_row :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TableAngledHeadersRow isn't ported")
}

// Important: data must be fed left to right
table_angled_headers_row_ex :: fn(
    g : ptr[mut ImGuiContext],
    row_id : ImGuiID,
    angle : f32,
    max_label_width : f32,
    data : ptr[ImGuiTableHeaderData],
    data_count : i32
) {
    not_ported("TableAngledHeadersRowEx isn't ported")
}
