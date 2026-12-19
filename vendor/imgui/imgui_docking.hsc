package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DOCKING_PORTED :: false

// [SECTION] DOCKING

ImGuiDockRequestType :: enum #backed_by(u32) {
    None,
    Dock,
    Undock,
    /** Split is the same as Dock but without a DockPayload */
    Split,
}

ImGuiDockRequest :: struct {
    type_ : ImGuiDockRequestType = .None,
    /**
     * Destination/Target Window to dock into (may be a loose window or a DockNode, might be NULL in which case
     * DockTargetNode cannot be NULL); upstream's constructor sets DockPayload = UndockTargetWindow = NULL
     */
    dock_target_window : ptr[mut ImGuiWindow]?,
    /** Destination/Target Node to dock into; upstream's constructor sets UndockTargetNode = NULL */
    dock_target_node : ptr[mut ImGuiDockNode]?,
    /** Source/Payload window to dock (may be a loose window or a DockNode), [Optional] */
    dock_payload         : ptr[mut ImGuiWindow]?,
    dock_split_dir       : ImGuiDir = .None,
    dock_split_ratio     : f32      = 0.5,
    dock_split_outer     : bool,
    undock_target_window : ptr[mut ImGuiWindow]?,
    undock_target_node   : ptr[mut ImGuiDockNode]?,
}

ImGuiDockPreviewData :: struct {
    future_node : ImGuiDockNode,
    /** upstream's constructor sets IsCenterAvailable = IsSidesAvailable = IsSplitDirExplicit = false */
    is_drop_allowed : bool,
    is_center_available : bool,
    /** Hold your breath, grammar freaks.. */
    is_sides_available : bool,
    /** Set when hovered the drop rect (vs. implicit SplitDir==None when hovered the window) */
    is_split_dir_explicit : bool,
    split_node            : ptr[mut ImGuiDockNode]?,
    split_dir             : ImGuiDir = .None,
    split_ratio           : f32,
    /** May be slightly different from hit-testing drop rects used in DockNodeCalcDropRects() */
    drop_rects_draw : ImRect[ImGuiDir_COUNT + 1],
}

// Upstream's ImGuiDockPreviewData() does more than set fields: make_dock_preview_data.
make_dock_preview_data :: fn() -> ImGuiDockPreviewData {
    not_ported("ImGuiDockPreviewData::ImGuiDockPreviewData isn't ported")
}

// Persistent Settings data, stored contiguously in SettingsNodes (sizeof() ~32 bytes)
ImGuiDockNodeSettings :: struct {
    id               : ImGuiID,
    parent_node_id   : ImGuiID,
    parent_window_id : ImGuiID,
    selected_tab_id  : ImGuiID,
    split_axis       : i8 = ImGuiAxis.None,
    depth            : u8,
    /** NB: We save individual flags one by one in ascii format (ImGuiDockNodeFlags_SavedFlagsMask_) */
    flags    : ImGuiDockNodeFlags,
    pos      : ImVec2ih,
    size     : ImVec2ih,
    size_ref : ImVec2ih,
}

dock_node_get_host_window_title :: fn(node : ptr[mut ImGuiDockNode], buf : u8[]) -> string {
    not_ported("ImGui::DockNodeGetHostWindowTitle isn't ported")
}

dock_context_initialize :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextInitialize isn't ported")
}

dock_context_shutdown :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextShutdown isn't ported")
}

dock_context_clear_nodes :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID, clear_settings_refs : bool) {
    not_ported("DockContextClearNodes isn't ported")
}

/*
 * [DEBUG] This function also acts as a de facto test to make sure we can rebuild from scratch without a glitch
 * (Different from DockSettingsHandler_ClearAll() + DockSettingsHandler_ApplyAll() because this reuses current
 * settings!)
 */
dock_context_rebuild_nodes :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextRebuildNodes isn't ported")
}

// Docking context update function, called by NewFrame()
dock_context_new_frame_update_undocking :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextNewFrameUpdateUndocking isn't ported")
}

// Docking context update function, called by NewFrame()
dock_context_new_frame_update_docking :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextNewFrameUpdateDocking isn't ported")
}

dock_context_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextEndFrame isn't ported")
}

dock_context_find_node_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockContextFindNodeByID isn't ported")
}

dock_context_gen_node_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    not_ported("DockContextGenNodeID isn't ported")
}

dock_context_add_node :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockContextAddNode isn't ported")
}

dock_context_remove_node :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    merge_sibling_into_parent_node : bool
) {
    not_ported("DockContextRemoveNode isn't ported")
}

// Raw-ish delete
dock_context_delete_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockContextDeleteNode isn't ported")
}

dock_node_comparer_depth_most_first :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("DockNodeComparerDepthMostFirst isn't ported")
}

/*
 * Pre C++0x doesn't allow us to use a function-local type (without linkage) as template parameter, so we moved this
 * here.
 */
ImGuiDockContextPruneNodeData :: struct {
    /** upstream's constructor sets CountChildWindows = CountChildNodes = 0 */
    count_windows       : i32,
    count_child_windows : i32,
    count_child_nodes   : i32,
    root_id             : ImGuiID,
}

// Garbage collect unused nodes (run once at init time)
dock_context_prune_unused_settings_nodes :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockContextPruneUnusedSettingsNodes isn't ported")
}

dock_context_build_nodes_from_settings :: fn(
    g : ptr[mut ImGuiContext],
    node_settings_array : ptr[mut ImGuiDockNodeSettings],
    node_settings_count : i32
) {
    not_ported("DockContextBuildNodesFromSettings isn't ported")
}

dock_context_build_add_windows_to_nodes :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID) {
    not_ported("DockContextBuildAddWindowsToNodes isn't ported")
}

dock_context_queue_dock :: fn(
    g : ptr[mut ImGuiContext],
    target : ptr[mut ImGuiWindow],
    target_node : ptr[mut ImGuiDockNode],
    payload : ptr[mut ImGuiWindow],
    split_dir : ImGuiDir,
    split_ratio : f32,
    split_outer : bool
) {
    not_ported("DockContextQueueDock isn't ported")
}

dock_context_queue_undock_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("DockContextQueueUndockWindow isn't ported")
}

dock_context_queue_undock_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockContextQueueUndockNode isn't ported")
}

dock_context_queue_notify_removed_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockContextQueueNotifyRemovedNode isn't ported")
}

dock_context_process_dock :: fn(g : ptr[mut ImGuiContext], req : ptr[mut ImGuiDockRequest]) {
    not_ported("DockContextProcessDock isn't ported")
}

/*
 * Problem:
 * Undocking a large (~full screen) window would leave it so large that the bottom right sizing corner would more
 * than likely be off the screen and the window would be hard to resize to fit on screen. This can be particularly
 * problematic with 'ConfigWindowsMoveFromTitleBarOnly=true' and/or with 'ConfigWindowsResizeFromEdges=false' as well
 * (the latter can be due to missing ImGuiBackendFlags_HasMouseCursors backend flag).
 * Solution:
 * When undocking a window we currently force its maximum size to 90% of the host viewport or monitor.
 * Reevaluate this when we implement preserving docked/undocked size ("docking_wip/undocked_size" branch).
 */
fix_large_windows_when_undocking :: fn(
    g : ptr[mut ImGuiContext],
    size : ImVec2,
    ref_viewport : ptr[mut ImGuiViewport]
) -> ImVec2 {
    not_ported("FixLargeWindowsWhenUndocking isn't ported")
}

dock_context_process_undock_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    clear_persistent_docking_ref : bool
) {
    not_ported("DockContextProcessUndockWindow isn't ported")
}

dock_context_process_undock_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockContextProcessUndockNode isn't ported")
}

// This is mostly used for automation.
dock_context_calc_drop_pos_for_docking :: fn(
    g : ptr[mut ImGuiContext],
    target : ptr[mut ImGuiWindow],
    target_node : ptr[mut ImGuiDockNode],
    payload_window : ptr[mut ImGuiWindow],
    payload_node : ptr[mut ImGuiDockNode],
    split_dir : ImGuiDir,
    split_outer : bool,
    out_pos : ptr[mut ImVec2]
) -> bool {
    not_ported("DockContextCalcDropPosForDocking isn't ported")
}

dock_node_get_tab_order :: fn(window : ptr[mut ImGuiWindow]) -> i32 {
    not_ported("DockNodeGetTabOrder isn't ported")
}

dock_node_hide_window_during_host_window_creation :: fn(window : ptr[mut ImGuiWindow]) {
    not_ported("DockNodeHideWindowDuringHostWindowCreation isn't ported")
}

dock_node_add_window :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    window : ptr[mut ImGuiWindow],
    add_to_tab_bar : bool
) {
    not_ported("DockNodeAddWindow isn't ported")
}

dock_node_remove_window :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    window : ptr[mut ImGuiWindow],
    save_dock_id : ImGuiID
) {
    not_ported("DockNodeRemoveWindow isn't ported")
}

dock_node_move_child_nodes :: fn(dst_node : ptr[mut ImGuiDockNode], src_node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeMoveChildNodes isn't ported")
}

dock_node_move_windows :: fn(
    g : ptr[mut ImGuiContext],
    dst_node : ptr[mut ImGuiDockNode],
    src_node : ptr[mut ImGuiDockNode]
) {
    not_ported("DockNodeMoveWindows isn't ported")
}

dock_node_apply_pos_size_to_windows :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeApplyPosSizeToWindows isn't ported")
}

dock_node_hide_host_window :: fn(node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeHideHostWindow isn't ported")
}

// Search function called once by root node in DockNodeUpdate()
ImGuiDockNodeTreeInfo :: struct {
    central_node : ptr[mut ImGuiDockNode]?,
    first_node_with_windows : ptr[mut ImGuiDockNode]?,
    count_nodes_with_windows : i32,
}

dock_node_find_info :: fn(node : ptr[mut ImGuiDockNode], info : ptr[mut ImGuiDockNodeTreeInfo]) {
    not_ported("DockNodeFindInfo isn't ported")
}

dock_node_find_window_by_id :: fn(node : ptr[mut ImGuiDockNode], id : ImGuiID) -> ptr[mut ImGuiWindow]? {
    not_ported("DockNodeFindWindowByID isn't ported")
}

/*
 * - Remove inactive windows/nodes.
 * - Update visibility flag.
 */
dock_node_update_flags_and_collapse :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeUpdateFlagsAndCollapse isn't ported")
}

// This is rarely called as DockNodeUpdateForRootNode() generally does it most frames.
dock_node_update_has_central_node_child :: fn(node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeUpdateHasCentralNodeChild isn't ported")
}

dock_node_update_visible_flag :: fn(node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeUpdateVisibleFlag isn't ported")
}

dock_node_start_mouse_moving_window :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    window : ptr[mut ImGuiWindow]
) {
    not_ported("DockNodeStartMouseMovingWindow isn't ported")
}

// Update CentralNode, OnlyNodeWithWindows, LastFocusedNodeID. Copy window class.
dock_node_update_for_root_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeUpdateForRootNode isn't ported")
}

dock_node_setup_host_window :: fn(node : ptr[mut ImGuiDockNode], host_window : ptr[mut ImGuiWindow]) {
    not_ported("DockNodeSetupHostWindow isn't ported")
}

dock_node_update :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeUpdate isn't ported")
}

/*
 * Compare TabItem nodes given the last known DockOrder (will persist in .ini file as hint), used to sort tabs when
 * multiple tabs are added on the same frame.
 */
tab_item_comparer_by_dock_order :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("TabItemComparerByDockOrder isn't ported")
}

/*
 * Default handler for g.DockNodeWindowMenuHandler(): display the list of windows for a given dock-node.
 * This is exceptionally stored in a function pointer to allow user applications to tweak this menu (undocumented)
 * Custom overrides may want to decorate, group, sort entries.
 * Please note those are internal structures: if you copy this expect occasional breakage.
 * (if you don't need to modify the "Tabs.Size == 1" behavior/path it is recommended you call this function in your
 * handler)
 */
dock_node_window_menu_handler_default :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    tab_bar : ptr[mut ImGuiTabBar]
) {
    not_ported("DockNodeWindowMenuHandler_Default isn't ported")
}

dock_node_window_menu_update :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    tab_bar : ptr[mut ImGuiTabBar]
) {
    not_ported("DockNodeWindowMenuUpdate isn't ported")
}

// User helper to append/amend into a dock node tab bar. Most commonly used to add e.g. a "+" button.
dock_node_begin_amend_tab_bar :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) -> bool {
    not_ported("DockNodeBeginAmendTabBar isn't ported")
}

dock_node_end_amend_tab_bar :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DockNodeEndAmendTabBar isn't ported")
}

is_dock_node_title_bar_highlighted :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    root_node : ptr[mut ImGuiDockNode]
) -> bool {
    not_ported("IsDockNodeTitleBarHighlighted isn't ported")
}

// Submit the tab bar corresponding to a dock node and various housekeeping details.
dock_node_update_tab_bar :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    host_window : ptr[mut ImGuiWindow]
) {
    not_ported("DockNodeUpdateTabBar isn't ported")
}

dock_node_add_tab_bar :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeAddTabBar isn't ported")
}

dock_node_remove_tab_bar :: fn(node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeRemoveTabBar isn't ported")
}

dock_node_is_drop_allowed_one :: fn(
    g : ptr[mut ImGuiContext],
    payload : ptr[mut ImGuiWindow],
    host_window : ptr[mut ImGuiWindow]
) -> bool {
    not_ported("DockNodeIsDropAllowedOne isn't ported")
}

dock_node_is_drop_allowed :: fn(
    g : ptr[mut ImGuiContext],
    host_window : ptr[mut ImGuiWindow],
    root_payload : ptr[mut ImGuiWindow]
) -> bool {
    not_ported("DockNodeIsDropAllowed isn't ported")
}

/*
 * window menu button == collapse button when not in a dock node.
 * FIXME: This is similar to RenderWindowTitleBarContents(), may want to share code.
 */
dock_node_calc_tab_bar_layout :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[ImGuiDockNode],
    out_title_rect : ptr[mut ImRect],
    out_tab_bar_rect : ptr[mut ImRect],
    out_window_menu_button_pos : ptr[mut ImVec2],
    out_close_button_pos : ptr[mut ImVec2]
) {
    not_ported("DockNodeCalcTabBarLayout isn't ported")
}

dock_node_calc_split_rects :: fn(
    g : ptr[mut ImGuiContext],
    pos_old : ptr[mut ImVec2],
    size_old : ptr[mut ImVec2],
    pos_new : ptr[mut ImVec2],
    size_new : ptr[mut ImVec2],
    dir : ImGuiDir,
    size_new_desired : ImVec2
) {
    not_ported("DockNodeCalcSplitRects isn't ported")
}

// Retrieve the drop rectangles for a given direction or for the center + perform hit testing.
dock_node_calc_drop_rects_and_test_mouse_pos :: fn(
    g : ptr[mut ImGuiContext],
    parent : ImRect,
    dir : ImGuiDir,
    out_r : ptr[mut ImRect],
    outer_docking : bool,
    test_mouse_pos : ptr[mut ImVec2]
) -> bool {
    not_ported("DockNodeCalcDropRectsAndTestMousePos isn't ported")
}

/*
 * host_node may be NULL if the window doesn't have a DockNode already.
 * FIXME-DOCK: This is misnamed since it's also doing the filtering.
 */
dock_node_preview_dock_setup :: fn(
    g : ptr[mut ImGuiContext],
    host_window : ptr[mut ImGuiWindow],
    host_node : ptr[mut ImGuiDockNode],
    payload_window : ptr[mut ImGuiWindow],
    payload_node : ptr[mut ImGuiDockNode],
    data : ptr[mut ImGuiDockPreviewData],
    is_explicit_target : bool,
    is_outer_docking : bool
) {
    not_ported("DockNodePreviewDockSetup isn't ported")
}

dock_node_preview_dock_render :: fn(
    g : ptr[mut ImGuiContext],
    host_window : ptr[mut ImGuiWindow],
    host_node : ptr[mut ImGuiDockNode],
    root_payload : ptr[mut ImGuiWindow],
    data : ptr[ImGuiDockPreviewData]
) {
    not_ported("DockNodePreviewDockRender isn't ported")
}

dock_node_tree_split :: fn(
    g : ptr[mut ImGuiContext],
    parent_node : ptr[mut ImGuiDockNode],
    split_axis : ImGuiAxis,
    split_inheritor_child_idx : i32,
    split_ratio : f32,
    new_node : ptr[mut ImGuiDockNode]
) {
    not_ported("DockNodeTreeSplit isn't ported")
}

dock_node_tree_merge :: fn(
    g : ptr[mut ImGuiContext],
    parent_node : ptr[mut ImGuiDockNode],
    merge_lead_child : ptr[mut ImGuiDockNode]
) {
    not_ported("DockNodeTreeMerge isn't ported")
}

/*
 * Update Pos/Size for a node hierarchy (don't affect child Windows yet)
 * (Depth-first, Pre-Order)
 */
dock_node_tree_update_pos_size :: fn(
    g : ptr[mut ImGuiContext],
    node : ptr[mut ImGuiDockNode],
    pos : ImVec2,
    size : ImVec2,
    only_write_to_single_node : ptr[mut ImGuiDockNode]
) {
    not_ported("DockNodeTreeUpdatePosSize isn't ported")
}

dock_node_tree_update_splitter_find_touching_node :: fn(
    node : ptr[mut ImGuiDockNode],
    axis : ImGuiAxis,
    side : i32,
    touching_nodes : ptr[mut ptr[mut ImGuiDockNode][..]]
) {
    not_ported("DockNodeTreeUpdateSplitterFindTouchingNode isn't ported")
}

// (Depth-First, Pre-Order)
dock_node_tree_update_splitter :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode]) {
    not_ported("DockNodeTreeUpdateSplitter isn't ported")
}

dock_node_tree_find_fallback_leaf_node :: fn(node : ptr[mut ImGuiDockNode]) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockNodeTreeFindFallbackLeafNode isn't ported")
}

dock_node_tree_find_visible_node_by_pos :: fn(node : ptr[mut ImGuiDockNode], pos : ImVec2) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockNodeTreeFindVisibleNodeByPos isn't ported")
}

// [Internal] Called via SetNextWindowDockID()
set_window_dock :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], dock_id : ImGuiID, cond : ImGuiCond) {
    not_ported("SetWindowDock isn't ported")
}

/*
 * Create an explicit dockspace node within an existing window. Also expose dock node flags and create a CentralNode by
 * default. The Central Node is always displayed even when empty and shrinks/extends according to the requested size of
 * its neighbors. DockSpace() needs to be submitted _before_ any window it can host. If you use a dockspace, submit it
 * early in your app. When ImGuiDockNodeFlags_KeepAliveOnly is set, nothing is submitted in the current window (function
 * may be called from any location).
 */
dock_space :: fn(
    g : ptr[mut ImGuiContext],
    dockspace_id : ImGuiID,
    size_arg : ImVec2,
    flags : ImGuiDockNodeFlags,
    window_class : ptr[ImGuiWindowClass]
) -> ImGuiID {
    not_ported("DockSpace isn't ported")
}

/*
 * Tips: Use with ImGuiDockNodeFlags_PassthruCentralNode!
 * The limitation with this call is that your window won't have a local menu bar, but you can also use
 * BeginMainMenuBar(). Even though we could pass window flags, it would also require the user to be able to call
 * BeginMenuBar() somehow meaning we can't Begin/End in a single function. If you really want a menu bar inside the same
 * window as the one hosting the dockspace, you will need to copy this code somewhere and tweak it.
 */
dock_space_over_viewport :: fn(
    g : ptr[mut ImGuiContext],
    dockspace_id : ImGuiID,
    viewport : ptr[ImGuiViewport],
    dockspace_flags : ImGuiDockNodeFlags,
    window_class : ptr[ImGuiWindowClass]
) -> ImGuiID {
    not_ported("DockSpaceOverViewport isn't ported")
}

dock_builder_dock_window :: fn(g : ptr[mut ImGuiContext], window_name : string, node_id : ImGuiID) {
    not_ported("DockBuilderDockWindow isn't ported")
}

dock_builder_get_node :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockBuilderGetNode isn't ported")
}

dock_builder_set_node_pos :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID, pos : ImVec2) {
    not_ported("DockBuilderSetNodePos isn't ported")
}

dock_builder_set_node_size :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID, size : ImVec2) {
    not_ported("DockBuilderSetNodeSize isn't ported")
}

/*
 * Make sure to use the ImGuiDockNodeFlags_DockSpace flag to create a dockspace node! Otherwise this will create a
 * floating node!
 * - Floating node: you can then call DockBuilderSetNodePos()/DockBuilderSetNodeSize() to position and size the floating
 *   node.
 * - Dockspace node: calling DockBuilderSetNodePos() is unnecessary.
 * - If you intend to split a node immediately after creation using DockBuilderSplitNode(), make sure to call
 *   DockBuilderSetNodeSize() beforehand!
 * For various reasons, the splitting code currently needs a base size otherwise space may not be allocated as precisely
 * as you would expect.
 * - Use (id == 0) to let the system allocate a node identifier.
 * - Existing node with the same id will be removed.
 */
dock_builder_add_node :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID, flags : ImGuiDockNodeFlags) -> ImGuiID {
    not_ported("DockBuilderAddNode isn't ported")
}

dock_builder_remove_node :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID) {
    not_ported("DockBuilderRemoveNode isn't ported")
}

// root_id = 0 to remove all, root_id != 0 to remove child of given node.
dock_builder_remove_node_child_nodes :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID) {
    not_ported("DockBuilderRemoveNodeChildNodes isn't ported")
}

dock_builder_remove_node_docked_windows :: fn(
    g : ptr[mut ImGuiContext],
    root_id : ImGuiID,
    clear_settings_refs : bool
) {
    not_ported("DockBuilderRemoveNodeDockedWindows isn't ported")
}

/*
 * If 'out_id_at_dir' or 'out_id_at_opposite_dir' are non NULL, the function will write out the ID of the two new nodes
 * created. Return value is ID of the node at the specified direction, so same as (*out_id_at_dir) if that pointer is
 * set. FIXME-DOCK: We are not exposing nor using split_outer.
 */
dock_builder_split_node :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    split_dir : ImGuiDir,
    size_ratio_for_node_at_dir : f32,
    out_id_at_dir : ptr[mut ImGuiID],
    out_id_at_opposite_dir : ptr[mut ImGuiID]
) -> ImGuiID {
    not_ported("DockBuilderSplitNode isn't ported")
}

dock_builder_copy_node_rec :: fn(
    g : ptr[mut ImGuiContext],
    src_node : ptr[mut ImGuiDockNode],
    dst_node_id_if_known : ImGuiID,
    out_node_remap_pairs : ptr[mut ImGuiID[..]]
) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockBuilderCopyNodeRec isn't ported")
}

dock_builder_copy_node :: fn(
    g : ptr[mut ImGuiContext],
    src_node_id : ImGuiID,
    dst_node_id : ImGuiID,
    out_node_remap_pairs : ptr[mut ImGuiID[..]]
) {
    not_ported("DockBuilderCopyNode isn't ported")
}

dock_builder_copy_window_settings :: fn(g : ptr[mut ImGuiContext], src_name : string, dst_name : string) {
    not_ported("DockBuilderCopyWindowSettings isn't ported")
}

// FIXME: Will probably want to change this signature, in particular how the window remapping pairs are passed.
dock_builder_copy_dock_space :: fn(
    g : ptr[mut ImGuiContext],
    src_dockspace_id : ImGuiID,
    dst_dockspace_id : ImGuiID,
    in_window_remap_pairs : ptr[mut string[..]]
) {
    not_ported("DockBuilderCopyDockSpace isn't ported")
}

// FIXME-DOCK: This is awkward because in series of split user is likely to lose access to its root node.
dock_builder_finish :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID) {
    not_ported("DockBuilderFinish isn't ported")
}

get_window_always_want_own_tab_bar :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("GetWindowAlwaysWantOwnTabBar isn't ported")
}

dock_context_bind_node_to_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow]
) -> ptr[mut ImGuiDockNode]? {
    not_ported("DockContextBindNodeToWindow isn't ported")
}

store_dock_style_for_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("StoreDockStyleForWindow isn't ported")
}

begin_docked :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], p_open : ptr[mut bool]?) {
    not_ported("BeginDocked isn't ported")
}

begin_dockable_drag_drop_source :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("BeginDockableDragDropSource isn't ported")
}

begin_dockable_drag_drop_target :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("BeginDockableDragDropTarget isn't ported")
}

dock_settings_rename_node_references :: fn(g : ptr[mut ImGuiContext], old_node_id : ImGuiID, new_node_id : ImGuiID) {
    not_ported("DockSettingsRenameNodeReferences isn't ported")
}

// Remove references stored in ImGuiWindowSettings to the given ImGuiDockNodeSettings
dock_settings_remove_node_references :: fn(
    g : ptr[mut ImGuiContext],
    node_ids : ptr[mut ImGuiID],
    node_ids_count : i32
) {
    not_ported("DockSettingsRemoveNodeReferences isn't ported")
}

dock_settings_find_node_settings :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiDockNodeSettings]? {
    not_ported("DockSettingsFindNodeSettings isn't ported")
}

// Clear settings data
dock_settings_handler_clear_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    not_ported("DockSettingsHandler_ClearAll isn't ported")
}

// Recreate nodes based on settings data
dock_settings_handler_apply_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    not_ported("DockSettingsHandler_ApplyAll isn't ported")
}

dock_settings_handler_read_open :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    name : string
) -> rawptr {
    not_ported("DockSettingsHandler_ReadOpen isn't ported")
}

dock_settings_handler_read_line :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    a2 : rawptr,
    line : string
) {
    not_ported("DockSettingsHandler_ReadLine isn't ported")
}

dock_settings_handler_dock_node_to_settings :: fn(
    dc : ptr[mut ImGuiDockContext],
    node : ptr[mut ImGuiDockNode],
    depth : i32
) {
    not_ported("DockSettingsHandler_DockNodeToSettings isn't ported")
}

dock_settings_handler_write_all :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    not_ported("DockSettingsHandler_WriteAll isn't ported")
}
