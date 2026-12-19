package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: BeginTabItem, EndTabItem, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TAB_ITEM_PORTED :: false

// [SECTION] Widgets: BeginTabItem, EndTabItem, etc.

begin_tab_item :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    p_open : ptr[mut bool],
    flags : ImGuiTabItemFlags
) -> bool {
    not_ported("BeginTabItem isn't ported")
}

end_tab_item :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndTabItem isn't ported")
}

tab_item_is_contents_appearing :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("TabItemIsContentsAppearing isn't ported")
}

tab_item_button :: fn(g : ptr[mut ImGuiContext], label : string, flags : ImGuiTabItemFlags) -> bool {
    not_ported("TabItemButton isn't ported")
}

tab_item_spacing :: fn(g : ptr[mut ImGuiContext], str_id : string, flags : ImGuiTabItemFlags, width : f32) {
    not_ported("TabItemSpacing isn't ported")
}

tab_item_ex :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    label : string,
    p_open : ptr[mut bool],
    flags : ImGuiTabItemFlags,
    docked_window : ptr[mut ImGuiWindow]
) -> bool {
    not_ported("TabItemEx isn't ported")
}

/*
 * [Public] This is call is 100% optional but it allows to remove some one-frame glitches when a tab has been
 * unexpectedly removed. To use it to need to call the function SetTabItemClosed() between BeginTabBar() and
 * EndTabBar(). Tabs closed by the close button will automatically be flagged to avoid this issue.
 */
set_tab_item_closed :: fn(g : ptr[mut ImGuiContext], label : string) {
    not_ported("SetTabItemClosed isn't ported")
}

tab_item_calc_size :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    has_close_button_or_unsaved_marker : bool
) -> ImVec2 {
    not_ported("TabItemCalcSize isn't ported")
}

tab_item_calc_size_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    not_ported("TabItemCalcSize isn't ported")
}

tab_item_background :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    bb : ImRect,
    flags : ImGuiTabItemFlags,
    col : u32
) {
    not_ported("TabItemBackground isn't ported")
}

/*
 * Render text label (with custom clipping) + Unsaved Document marker + Close Button logic
 * We tend to lock style.FramePadding for a given tab-bar, hence the 'frame_padding' parameter.
 */
tab_item_label_and_close_button :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    bb : ImRect,
    flags : ImGuiTabItemFlags,
    frame_padding : ImVec2,
    label : string,
    tab_id : ImGuiID,
    close_button_id : ImGuiID,
    is_contents_visible : bool,
    out_just_closed : ptr[mut bool],
    out_text_clipped : ptr[mut bool]
) {
    not_ported("TabItemLabelAndCloseButton isn't ported")
}
