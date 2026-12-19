package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Typing-Select support
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TYPING_SELECT_PORTED :: false

// [SECTION] Widgets: Typing-Select support

/*
 * [Experimental] Currently not exposed in public API.
 * Consume character inputs and return search request, if any.
 * This would typically only be called on the focused window or location you want to grab inputs for, e.g.
 * if (ImGui::IsWindowFocused(...))
 * if (ImGuiTypingSelectRequest* req = ImGui::GetTypingSelectRequest())
 * focus_idx = ImGui::TypingSelectFindMatch(req, my_items.size(), [](void*, int n) { return my_items[n]->Name; },
 * &my_items, -1); However the code is written in a way where calling it from multiple locations is safe (e.g. to obtain
 * buffer).
 */
get_typing_select_request :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiTypingSelectFlags
) -> ptr[mut ImGuiTypingSelectRequest]? {
    not_ported("GetTypingSelectRequest isn't ported")
}

im_strimatchlen :: fn(s1 : string, s2 : string) -> i32 {
    not_ported("ImStrimatchlen isn't ported")
}

/*
 * Default handler for finding a result for typing-select. You may implement your own.
 * You might want to display a tooltip to visualize the current request SearchBuffer
 * When SingleCharMode is set:
 * - it is better to NOT display a tooltip or other on-screen display indicator.
 * - the index of the currently focused item is required.
 * if your SetNextItemSelectionUserData() values are indices, you can obtain it from ImGuiMultiSelectIO::NavIdItem,
 * otherwise from g.NavLastValidSelectionUserData.
 */
typing_select_find_match :: fn(
    g : ptr[mut ImGuiContext],
    req : ptr[mut ImGuiTypingSelectRequest],
    items_count : i32,
    get_item_name_func : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr,
    nav_item_idx : i32
) -> i32 {
    not_ported("TypingSelectFindMatch isn't ported")
}

// Special handling when a single character is repeated: perform search on a single letter and goes to next.
typing_select_find_next_single_char_match :: fn(
    req : ptr[mut ImGuiTypingSelectRequest],
    items_count : i32,
    get_item_name_func : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr,
    nav_item_idx : i32
) -> i32 {
    not_ported("TypingSelectFindNextSingleCharMatch isn't ported")
}

typing_select_find_best_leading_match :: fn(
    req : ptr[mut ImGuiTypingSelectRequest],
    items_count : i32,
    get_item_name_func : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr
) -> i32 {
    not_ported("TypingSelectFindBestLeadingMatch isn't ported")
}

debug_node_typing_select_state :: fn(g : ptr[mut ImGuiContext], data : ptr[mut ImGuiTypingSelectState]) {
    not_ported("DebugNodeTypingSelectState isn't ported")
}
