package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Box-Select support
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_BOX_SELECT_PORTED :: false

// [SECTION] Widgets: Box-Select support

// Call on the initial click.
box_select_pre_start_drag :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, clicked_item : ImGuiSelectionUserData) {
    not_ported("BoxSelectPreStartDrag isn't ported")
}

box_select_activate_drag :: fn(
    g : ptr[mut ImGuiContext],
    bs : ptr[mut ImGuiBoxSelectState],
    window : ptr[mut ImGuiWindow]
) {
    not_ported("BoxSelectActivateDrag isn't ported")
}

box_select_deactivate_drag :: fn(g : ptr[mut ImGuiContext], bs : ptr[mut ImGuiBoxSelectState]) {
    not_ported("BoxSelectDeactivateDrag isn't ported")
}

box_select_scroll_with_mouse_drag :: fn(
    g : ptr[mut ImGuiContext],
    bs : ptr[mut ImGuiBoxSelectState],
    window : ptr[mut ImGuiWindow],
    inner_r : ImRect
) {
    not_ported("BoxSelectScrollWithMouseDrag isn't ported")
}

begin_box_select :: fn(
    g : ptr[mut ImGuiContext],
    scope_rect : ImRect,
    window : ptr[mut ImGuiWindow],
    box_select_id : ImGuiID,
    ms_flags : ImGuiMultiSelectFlags
) -> bool {
    not_ported("BeginBoxSelect isn't ported")
}

end_box_select :: fn(g : ptr[mut ImGuiContext], scope_rect : ImRect, ms_flags : ImGuiMultiSelectFlags) {
    not_ported("EndBoxSelect isn't ported")
}
