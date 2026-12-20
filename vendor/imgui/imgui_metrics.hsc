package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section METRICS/DEBUGGER WINDOW
 * : its functions, stubs until they're ported.
 */

/**
 * Whether this file's part of the section is ported: ShowMetricsWindow and the helpers before the DebugNode* functions.
 */
IMGUI_METRICS_WINDOW_PORTED :: false

/** Whether all of this section is ported (both files), so the suite's tests that need it run. */
IMGUI_METRICS_PORTED :: IMGUI_METRICS_WINDOW_PORTED && IMGUI_METRICS_NODES_PORTED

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
