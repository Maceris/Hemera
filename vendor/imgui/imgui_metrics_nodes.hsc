package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section METRICS/DEBUGGER WINDOW, from DebugNodeColumns to its end (the DebugNode* functions)
 * : its functions, stubs until they're ported. imgui_metrics.hsc has the rest of the section.
 */

/** Whether this file's part of the section is ported, the DebugNode* functions. */
IMGUI_METRICS_NODES_PORTED :: false

// [DEBUG] Display contents of Columns
debug_node_columns :: fn(g : ptr[mut ImGuiContext], columns : ptr[mut ImGuiOldColumns]) {
    not_ported("DebugNodeColumns isn't ported")
}

debug_node_dock_node_flags :: fn(
    g : ptr[mut ImGuiContext],
    p_flags : ptr[mut ImGuiDockNodeFlags],
    label : string,
    enabled : bool
) {
    not_ported("DebugNodeDockNodeFlags isn't ported")
}

// [DEBUG] Display contents of ImDockNode
debug_node_dock_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode], label : string) {
    not_ported("DebugNodeDockNode isn't ported")
}

/*
 * [DEBUG] Display contents of ImDrawList
 * Note that both 'window' and 'viewport' may be NULL here. Viewport is generally null for destroyed popups which
 * previously owned a viewport.
 */
debug_node_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    viewport : ptr[mut ImGuiViewportP],
    draw_list : ptr[ImDrawList],
    label : string
) {
    not_ported("DebugNodeDrawList isn't ported")
}

// [DEBUG] Display mesh/aabb of a ImDrawCmd
debug_node_draw_cmd_show_mesh_and_bounding_box :: fn(
    g : ptr[mut ImGuiContext],
    out_draw_list : ptr[mut ImDrawList],
    draw_list : ptr[ImDrawList],
    draw_cmd : ptr[ImDrawCmd],
    show_mesh : bool,
    show_aabb : bool
) {
    not_ported("DebugNodeDrawCmdShowMeshAndBoundingBox isn't ported")
}

// [DEBUG] Compute mask of inputs with the same codepoint.
calc_font_glyph_src_overlap_mask :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont], codepoint : u32) -> i32 {
    not_ported("CalcFontGlyphSrcOverlapMask isn't ported")
}

// [DEBUG] Display details for a single font, called by ShowStyleEditor().
debug_node_font :: fn(g : ptr[mut ImGuiContext], font : ptr[mut ImFont]) {
    not_ported("DebugNodeFont isn't ported")
}

debug_node_font_glyphs_for_src_mask :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    baked : ptr[mut ImFontBaked],
    src_mask : i32
) {
    not_ported("DebugNodeFontGlyphsForSrcMask isn't ported")
}

debug_node_font_glyph :: fn(g : ptr[mut ImGuiContext], font : ptr[mut ImFont], glyph : ptr[ImFontGlyph]) {
    not_ported("DebugNodeFontGlyph isn't ported")
}

// [DEBUG] Display contents of ImGuiStorage
debug_node_storage :: fn(g : ptr[mut ImGuiContext], storage : ptr[mut ImGuiStorage], label : string) {
    not_ported("DebugNodeStorage isn't ported")
}

// [DEBUG] Display contents of ImGuiTabBar
debug_node_tab_bar :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar], label : string) {
    not_ported("DebugNodeTabBar isn't ported")
}

debug_node_viewport :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    not_ported("DebugNodeViewport isn't ported")
}

debug_node_platform_monitor :: fn(
    g : ptr[mut ImGuiContext],
    monitor : ptr[mut ImGuiPlatformMonitor],
    label : string,
    idx : i32
) {
    not_ported("DebugNodePlatformMonitor isn't ported")
}

debug_node_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], label : string) {
    not_ported("DebugNodeWindow isn't ported")
}

debug_node_window_settings :: fn(g : ptr[mut ImGuiContext], settings : ptr[mut ImGuiWindowSettings]) {
    not_ported("DebugNodeWindowSettings isn't ported")
}

debug_node_windows_list :: fn(g : ptr[mut ImGuiContext], windows : ptr[mut ptr[mut ImGuiWindow][..]], label : string) {
    not_ported("DebugNodeWindowsList isn't ported")
}

// FIXME-OPT: This is technically suboptimal, but it is simpler this way.
debug_node_windows_list_by_begin_stack_parent :: fn(
    g : ptr[mut ImGuiContext],
    windows : ptr[mut ptr[mut ImGuiWindow]],
    windows_size : i32,
    parent_in_begin_stack : ptr[mut ImGuiWindow]
) {
    not_ported("DebugNodeWindowsListByBeginStackParent isn't ported")
}
