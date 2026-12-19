package imgui

import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section OTHER DEBUG TOOLS (ITEM PICKER, ID STACK TOOL)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DEBUG_TOOLS_PORTED :: false

// [SECTION] OTHER DEBUG TOOLS (ITEM PICKER, ID STACK TOOL)

// Draw a small cross at current CursorPos in current window's DrawList
debug_draw_cursor_pos :: fn(g : ptr[mut ImGuiContext], col : u32) {
    not_ported("DebugDrawCursorPos isn't ported")
}

// Draw a 10px wide rectangle around CurposPos.x using Line Y1/Y2 in current window's DrawList
debug_draw_line_extents :: fn(g : ptr[mut ImGuiContext], col : u32) {
    not_ported("DebugDrawLineExtents isn't ported")
}

// Draw last item rect in ForegroundDrawList (so it is always visible)
debug_draw_item_rect :: fn(g : ptr[mut ImGuiContext], col : u32) {
    not_ported("DebugDrawItemRect isn't ported")
}

// Upstream's static: static const ImU32 DEBUG_LOCATE_ITEM_COLOR = IM_COL32

debug_locate_item :: fn(g : ptr[mut ImGuiContext], target_id : ImGuiID) {
    not_ported("DebugLocateItem isn't ported")
}

// FIXME: Doesn't work over through a modal window, because they clear HoveredWindow.
debug_locate_item_on_hover :: fn(g : ptr[mut ImGuiContext], target_id : ImGuiID) {
    not_ported("DebugLocateItemOnHover isn't ported")
}

debug_locate_item_resolve_with_last_item :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DebugLocateItemResolveWithLastItem isn't ported")
}

debug_start_item_picker :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DebugStartItemPicker isn't ported")
}

/*
 * [DEBUG] Item picker tool - start with DebugStartItemPicker() - useful to visually select an item and break into its
 * call-stack.
 */
update_debug_tool_item_picker :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateDebugToolItemPicker isn't ported")
}

/*
 * Update queries. The steps are: -1: query Stack, >= 0: query each stack item
 * We can only perform 1 ID Info query every frame. This is designed so the GetID() tests are cheap and constant-time
 */
debug_item_path_query_update_and_get_hook_id :: fn(
    g : ptr[mut ImGuiContext],
    query : ptr[mut ImGuiDebugItemPathQuery],
    id : ImGuiID
) -> ImGuiID {
    not_ported("DebugItemPathQuery_UpdateAndGetHookId isn't ported")
}

// [DEBUG] ID Stack Tool: update query. Called by NewFrame()
update_debug_tool_item_path_query :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateDebugToolItemPathQuery isn't ported")
}

// [DEBUG] ID Stack tool: hooks called by GetID() family functions
debug_hook_id_info :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    data_type : ImGuiDataType,
    data_id : rawptr,
    data_id_end : rawptr
) {
    not_ported("DebugHookIdInfo isn't ported")
}

debug_item_path_query_format_level_info :: fn(
    g : ptr[mut ImGuiContext],
    query : ptr[mut ImGuiDebugItemPathQuery],
    n : i32,
    format_for_ui : bool,
    buf : u8[]
) -> i32 {
    not_ported("DebugItemPathQuery_FormatLevelInfo isn't ported")
}

debug_item_path_query_get_result_as_path :: fn(
    g : ptr[mut ImGuiContext],
    query : ptr[mut ImGuiDebugItemPathQuery],
    hex_encode_non_ascii_chars : bool
) -> string {
    not_ported("DebugItemPathQuery_GetResultAsPath isn't ported")
}

// ID Stack Tool: Display UI
show_id_stack_tool_window :: fn(g : ptr[mut ImGuiContext], p_open : ptr[mut bool]) {
    not_ported("ShowIDStackToolWindow isn't ported")
}

/*
 * Demo helper function to select among loaded fonts.
 * Here we use the regular BeginCombo()/EndCombo() api which is the more flexible one.
 */
show_font_selector :: fn(g : ptr[mut ImGuiContext], label : string) {
    not_ported("ShowFontSelector isn't ported")
}
