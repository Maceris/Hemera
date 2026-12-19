package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Multi-Select support
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MULTI_SELECT_PORTED :: false

// [SECTION] Widgets: Multi-Select support

debug_log_multi_select_requests :: fn(g : ptr[mut ImGuiContext], function : string, io : ptr[ImGuiMultiSelectIO]) {
    not_ported("DebugLogMultiSelectRequests isn't ported")
}

calc_scope_rect :: fn(ms : ptr[mut ImGuiMultiSelectTempData], window : ptr[mut ImGuiWindow]) -> ImRect {
    not_ported("CalcScopeRect isn't ported")
}

/*
 * Return ImGuiMultiSelectIO structure.
 * Lifetime: don't hold onto ImGuiMultiSelectIO* pointers over multiple frames or past any subsequent call to
 * BeginMultiSelect() or EndMultiSelect(). Passing 'selection_size' and 'items_count' parameters is currently optional.
 * - 'selection_size' is useful to disable some shortcut routing: e.g. ImGuiMultiSelectFlags_ClearOnEscape won't claim
 *   Escape key when selection_size is 0,
 * allowing a first press to clear selection THEN the second press to leave child window and return to parent.
 * - 'items_count' is stored in ImGuiMultiSelectIO which makes it a convenient way to pass the information to your
 *   ApplyRequest() handler (but you may pass it differently).
 * - If they are costly for you to compute (e.g. external intrusive selection without maintaining size), you may avoid
 *   them and pass -1.
 * - If you can easily tell if your selection is empty or not, you may pass 0/1, or you may enable
 *   ImGuiMultiSelectFlags_ClearOnEscape flag dynamically.
 */
begin_multi_select :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiMultiSelectFlags,
    selection_size : i32,
    items_count : i32
) -> ptr[mut ImGuiMultiSelectIO]? {
    not_ported("BeginMultiSelect isn't ported")
}

/*
 * Return updated ImGuiMultiSelectIO structure.
 * Lifetime: don't hold onto ImGuiMultiSelectIO* pointers over multiple frames or past any subsequent call to
 * BeginMultiSelect() or EndMultiSelect().
 */
end_multi_select :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiMultiSelectIO]? {
    not_ported("EndMultiSelect isn't ported")
}

set_next_item_selection_user_data :: fn(g : ptr[mut ImGuiContext], selection_user_data : ImGuiSelectionUserData) {
    not_ported("SetNextItemSelectionUserData isn't ported")
}

/*
 * In charge of:
 * - Applying SetAll for submitted items.
 * - Applying SetRange for submitted items and record end points.
 * - Altering button behavior flags to facilitate use with drag and drop.
 */
multi_select_item_header :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    p_selected : ptr[mut bool],
    p_button_flags : ptr[mut ImGuiButtonFlags]?
) {
    not_ported("MultiSelectItemHeader isn't ported")
}

/*
 * In charge of:
 * - Auto-select on navigation.
 * - Box-select toggle handling.
 * - Right-click handling.
 * - Altering selection based on Ctrl/Shift modifiers, both for keyboard and mouse.
 * - Record current selection state for RangeSrc
 * This is all rather complex, best to run and refer to "widgets_multiselect_xxx" tests in imgui_test_suite.
 */
multi_select_item_footer :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    p_selected : ptr[mut bool],
    p_pressed : ptr[mut bool],
    extra_flags : ImGuiMultiSelectFlags
) {
    not_ported("MultiSelectItemFooter isn't ported")
}

multi_select_add_set_all :: fn(ms : ptr[mut ImGuiMultiSelectTempData], selected : bool) {
    not_ported("MultiSelectAddSetAll isn't ported")
}

multi_select_add_set_range :: fn(
    ms : ptr[mut ImGuiMultiSelectTempData],
    selected : bool,
    range_dir : i32,
    first_item : ImGuiSelectionUserData,
    last_item : ImGuiSelectionUserData
) {
    not_ported("MultiSelectAddSetRange isn't ported")
}

debug_node_multi_select_state :: fn(g : ptr[mut ImGuiContext], storage : ptr[mut ImGuiMultiSelectState]) {
    not_ported("DebugNodeMultiSelectState isn't ported")
}
