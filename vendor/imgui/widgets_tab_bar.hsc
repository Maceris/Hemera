package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: BeginTabBar, EndTabBar, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TAB_BAR_PORTED :: false

// [SECTION] Widgets: BeginTabBar, EndTabBar, etc.

ImGuiTabBarSection :: struct {
    /** Number of tabs in this section. */
    tab_count : i32,
    /** Sum of width of tabs in this section (after shrinking down) */
    width : f32,
    width_after_shrink_min_width : f32,
    /** Horizontal spacing at the end of the section. */
    spacing : f32,
}

tab_item_get_section_idx :: fn(tab : ptr[ImGuiTabItem]) -> i32 {
    not_ported("TabItemGetSectionIdx isn't ported")
}

tab_item_comparer_by_section :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("TabItemComparerBySection isn't ported")
}

tab_item_comparer_by_begin_order :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("TabItemComparerByBeginOrder isn't ported")
}

get_tab_bar_from_tab_bar_ref :: fn(g : ptr[mut ImGuiContext], ref : ptr[ImGuiPtrOrIndex]) -> ptr[mut ImGuiTabBar]? {
    not_ported("GetTabBarFromTabBarRef isn't ported")
}

get_tab_bar_ref_from_tab_bar :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) -> ImGuiPtrOrIndex {
    not_ported("GetTabBarRefFromTabBar isn't ported")
}

tab_bar_find_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiTabBar]? {
    not_ported("TabBarFindByID isn't ported")
}

// Remove TabBar data (currently only used by TestEngine)
tab_bar_remove :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) {
    not_ported("TabBarRemove isn't ported")
}

begin_tab_bar :: fn(g : ptr[mut ImGuiContext], str_id : string, flags : ImGuiTabBarFlags) -> bool {
    not_ported("BeginTabBar isn't ported")
}

begin_tab_bar_ex :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    tab_bar_bb : ImRect,
    flags : ImGuiTabBarFlags
) -> bool {
    not_ported("BeginTabBarEx isn't ported")
}

end_tab_bar :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndTabBar isn't ported")
}

// Scrolling happens only in the central section (leading/trailing sections are not scrolling)
tab_bar_calc_scrollable_width :: fn(tab_bar : ptr[mut ImGuiTabBar], sections : ptr[mut ImGuiTabBarSection]) -> f32 {
    not_ported("TabBarCalcScrollableWidth isn't ported")
}

/*
 * This is called only once a frame before by the first call to ItemTab()
 * The reason we're not calling it in BeginTabBar() is to leave a chance to the user to call the SetTabItemClosed()
 * functions.
 */
tab_bar_layout :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) {
    not_ported("TabBarLayout isn't ported")
}

// Dockable windows uses Name/ID in the global namespace. Non-dockable items use the ID stack.
tab_bar_calc_tab_id :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    label : string,
    docked_window : ptr[mut ImGuiWindow]
) -> u32 {
    not_ported("TabBarCalcTabID isn't ported")
}

tab_bar_calc_max_tab_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("TabBarCalcMaxTabWidth isn't ported")
}

tab_bar_find_tab_by_id :: fn(tab_bar : ptr[mut ImGuiTabBar], tab_id : ImGuiID) -> ptr[mut ImGuiTabItem]? {
    not_ported("TabBarFindTabByID isn't ported")
}

// Order = visible order, not submission order! (which is tab->BeginOrder)
tab_bar_find_tab_by_order :: fn(tab_bar : ptr[mut ImGuiTabBar], order : i32) -> ptr[mut ImGuiTabItem]? {
    not_ported("TabBarFindTabByOrder isn't ported")
}

// FIXME: See references to #2304 in TODO.txt
tab_bar_find_most_recently_selected_tab_for_active_window :: fn(
    tab_bar : ptr[mut ImGuiTabBar]
) -> ptr[mut ImGuiTabItem]? {
    not_ported("TabBarFindMostRecentlySelectedTabForActiveWindow isn't ported")
}

tab_bar_get_current_tab :: fn(tab_bar : ptr[mut ImGuiTabBar]) -> ptr[mut ImGuiTabItem]? {
    not_ported("TabBarGetCurrentTab isn't ported")
}

tab_bar_get_tab_name :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) -> string {
    not_ported("TabBarGetTabName isn't ported")
}

tab_bar_get_tab_pos :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) -> ImVec2 {
    not_ported("TabBarGetTabPos isn't ported")
}

/*
 * The purpose of this call is to register tabs in advance so we can control their order at the time they appear.
 * Otherwise calling this is unnecessary as tabs are appended as needed by the BeginTabItem() function.
 */
tab_bar_add_tab :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    tab_flags : ImGuiTabItemFlags,
    window : ptr[mut ImGuiWindow]
) {
    not_ported("TabBarAddTab isn't ported")
}

/*
 * The *TabId fields are already set by the docking system _before_ the actual TabItem was created, so we clear them
 * regardless.
 */
tab_bar_remove_tab :: fn(tab_bar : ptr[mut ImGuiTabBar], tab_id : ImGuiID) {
    not_ported("TabBarRemoveTab isn't ported")
}

// Called on manual closure attempt
tab_bar_close_tab :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) {
    not_ported("TabBarCloseTab isn't ported")
}

tab_bar_scroll_clamp :: fn(tab_bar : ptr[mut ImGuiTabBar], scrolling : f32) -> f32 {
    not_ported("TabBarScrollClamp isn't ported")
}

// Note: we may scroll to tab that are not selected! e.g. using keyboard arrow keys
tab_bar_scroll_to_tab :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    tab_id : ImGuiID,
    sections : ptr[mut ImGuiTabBarSection]
) {
    not_ported("TabBarScrollToTab isn't ported")
}

tab_bar_queue_focus :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) {
    not_ported("TabBarQueueFocus isn't ported")
}

tab_bar_queue_focus_str :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar], tab_name : string) {
    not_ported("TabBarQueueFocus isn't ported")
}

tab_bar_queue_reorder :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem], offset : i32) {
    not_ported("TabBarQueueReorder isn't ported")
}

tab_bar_queue_reorder_from_mouse_pos :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar],
    src_tab : ptr[mut ImGuiTabItem],
    mouse_pos : ImVec2
) {
    not_ported("TabBarQueueReorderFromMousePos isn't ported")
}

tab_bar_process_reorder :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) -> bool {
    not_ported("TabBarProcessReorder isn't ported")
}

tab_bar_scrolling_buttons :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar]) -> ptr[mut ImGuiTabItem]? {
    not_ported("TabBarScrollingButtons isn't ported")
}

tab_bar_tab_list_popup_button :: fn(
    g : ptr[mut ImGuiContext],
    tab_bar : ptr[mut ImGuiTabBar]
) -> ptr[mut ImGuiTabItem]? {
    not_ported("TabBarTabListPopupButton isn't ported")
}
