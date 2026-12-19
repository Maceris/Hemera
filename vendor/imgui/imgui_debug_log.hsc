package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DEBUG LOG WINDOW
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DEBUG_LOG_PORTED :: false

// [SECTION] DEBUG LOG WINDOW

debug_log :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("DebugLog isn't ported")
}

// FIXME-LAYOUT: To be done automatically via layout mode once we rework ItemSize/ItemAdd into ItemLayout.
same_line_or_wrap :: fn(g : ptr[mut ImGuiContext], size : ImVec2) {
    not_ported("SameLineOrWrap isn't ported")
}

show_debug_log_flag :: fn(g : ptr[mut ImGuiContext], name : string, flags : ImGuiDebugLogFlags) {
    not_ported("ShowDebugLogFlag isn't ported")
}

show_debug_log_window :: fn(g : ptr[mut ImGuiContext], p_open : ptr[mut bool]) {
    not_ported("ShowDebugLogWindow isn't ported")
}

// Display line, search for 0xXXXXXXXX identifiers and call DebugLocateItemOnHover() when hovered.
debug_text_unformatted_with_locate_item :: fn(g : ptr[mut ImGuiContext], line : string) {
    not_ported("DebugTextUnformattedWithLocateItem isn't ported")
}
