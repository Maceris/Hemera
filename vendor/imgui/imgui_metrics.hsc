package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section METRICS/DEBUGGER WINDOW
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_METRICS_PORTED :: false

// [SECTION] METRICS/DEBUGGER WINDOW

// Avoid naming collision with imgui_demo.cpp's HelpMarker() for unity builds.
metrics_help_marker :: fn(g : ptr[mut ImGuiContext], desc : string) {
    not_ported("MetricsHelpMarker isn't ported")
}

debug_render_viewport_thumbnail :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    viewport : ptr[mut ImGuiViewportP],
    bb : ImRect
) {
    not_ported("DebugRenderViewportThumbnail isn't ported")
}

render_viewports_thumbnails :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("RenderViewportsThumbnails isn't ported")
}

viewport_comparer_by_last_focused_stamp_count :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("ViewportComparerByLastFocusedStampCount isn't ported")
}

// Draw an arbitrary US keyboard layout to visualize translated keys
debug_render_keyboard_preview :: fn(g : ptr[mut ImGuiContext], draw_list : ptr[mut ImDrawList]) {
    not_ported("DebugRenderKeyboardPreview isn't ported")
}

/*
 * Helper tool to diagnose between text encoding issues and font loading issues. Pass your UTF-8 string and verify that
 * there are correct.
 */
debug_text_encoding :: fn(g : ptr[mut ImGuiContext], str : string) {
    not_ported("DebugTextEncoding isn't ported")
}

debug_flash_style_color_stop :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DebugFlashStyleColorStop isn't ported")
}

// Flash a given style color for some + inhibit modifications of this color via PushStyleColor() calls.
debug_flash_style_color :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol) {
    not_ported("DebugFlashStyleColor isn't ported")
}

update_debug_tool_flash_style_color :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateDebugToolFlashStyleColor isn't ported")
}

debug_texture_id_to_u64 :: fn(tex_id : ImTextureID) -> u64 {
    not_ported("DebugTextureIDToU64 isn't ported")
}

format_texture_ref_for_debug_display :: fn(buf : u8[], tex_ref : ImTextureRef) -> string {
    not_ported("FormatTextureRefForDebugDisplay isn't ported")
}

// [DEBUG] List fonts in a font atlas and display its texture
show_font_atlas :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ShowFontAtlas isn't ported")
}

debug_node_texture :: fn(
    g : ptr[mut ImGuiContext],
    tex : ptr[mut ImTextureData],
    int_id : i32,
    highlight_rect : ptr[ImFontAtlasRect]
) {
    not_ported("DebugNodeTexture isn't ported")
}

show_metrics_window :: fn(g : ptr[mut ImGuiContext], p_open : ptr[mut bool]) {
    not_ported("ShowMetricsWindow isn't ported")
}

debug_break_clear_data :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DebugBreakClearData isn't ported")
}

debug_break_button_tooltip :: fn(g : ptr[mut ImGuiContext], keyboard_only : bool, description_of_location : string) {
    not_ported("DebugBreakButtonTooltip isn't ported")
}

/*
 * Special button that doesn't take focus, doesn't take input owner, and can be activated without a click etc.
 * In order to reduce interferences with the contents we are trying to debug into.
 */
debug_break_button :: fn(g : ptr[mut ImGuiContext], label : string, description_of_location : string) -> bool {
    not_ported("DebugBreakButton isn't ported")
}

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
