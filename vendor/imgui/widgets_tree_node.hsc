package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: TreeNode, CollapsingHeader, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TREE_NODE_PORTED :: false

// [SECTION] Widgets: TreeNode, CollapsingHeader, etc.

tree_node_str :: fn(g : ptr[mut ImGuiContext], str_id : string, format_string : string, args : any...) -> bool {
    not_ported("TreeNode isn't ported")
}

tree_node_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr, format_string : string, args : any...) -> bool {
    not_ported("TreeNode isn't ported")
}

tree_node :: fn(g : ptr[mut ImGuiContext], label : string) -> bool {
    not_ported("TreeNode isn't ported")
}

tree_node_ex :: fn(g : ptr[mut ImGuiContext], label : string, flags : ImGuiTreeNodeFlags) -> bool {
    not_ported("TreeNodeEx isn't ported")
}

tree_node_ex_str :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    flags : ImGuiTreeNodeFlags,
    format_string : string,
    args : any...
) -> bool {
    not_ported("TreeNodeEx isn't ported")
}

tree_node_ex_ptr :: fn(
    g : ptr[mut ImGuiContext],
    ptr_id : rawptr,
    flags : ImGuiTreeNodeFlags,
    format_string : string,
    args : any...
) -> bool {
    not_ported("TreeNodeEx isn't ported")
}

/*
 * I would like to design a more feature-full and generic API for this.
 * (cc: #3823, #9251, #7553, #6754, #5423, #2958, #2079, #1947, #1131, #722, #9569)
 */
tree_node_get_open :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID, flags : ImGuiTreeNodeFlags) -> bool {
    not_ported("TreeNodeGetOpen isn't ported")
}

tree_node_set_open :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID, is_open : bool) {
    not_ported("TreeNodeSetOpen isn't ported")
}

tree_node_update_next_open :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID, flags : ImGuiTreeNodeFlags) -> bool {
    not_ported("TreeNodeUpdateNextOpen isn't ported")
}

/*
 * Store ImGuiTreeNodeStackData for just submitted node.
 * Currently only supports 32 level deep. Easy to increase to e.g. 64.
 */
tree_node_store_stack_data :: fn(g : ptr[mut ImGuiContext], flags : ImGuiTreeNodeFlags, x1 : f32) {
    not_ported("TreeNodeStoreStackData isn't ported")
}

tree_node_behavior :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, flags : ImGuiTreeNodeFlags, label : string) -> bool {
    not_ported("TreeNodeBehavior isn't ported")
}

/*
 * Draw horizontal line from our parent node
 * This is only called for visible child nodes so we are not too fussy anymore about performances
 */
tree_node_draw_line_to_child_node :: fn(g : ptr[mut ImGuiContext], target_pos : ImVec2) {
    not_ported("TreeNodeDrawLineToChildNode isn't ported")
}

// Draw vertical line of the hierarchy
tree_node_draw_line_to_tree_pop :: fn(g : ptr[mut ImGuiContext], data : ptr[ImGuiTreeNodeStackData]) {
    not_ported("TreeNodeDrawLineToTreePop isn't ported")
}

tree_push :: fn(g : ptr[mut ImGuiContext], str_id : string) {
    not_ported("TreePush isn't ported")
}

tree_push_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr) {
    not_ported("TreePush isn't ported")
}

tree_push_override_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("TreePushOverrideID isn't ported")
}

tree_pop :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("TreePop isn't ported")
}

// Horizontal distance preceding label when using TreeNode() or Bullet()
get_tree_node_to_label_spacing :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetTreeNodeToLabelSpacing isn't ported")
}

// Set next TreeNode/CollapsingHeader open state.
set_next_item_open :: fn(g : ptr[mut ImGuiContext], is_open : bool, cond : ImGuiCond) {
    not_ported("SetNextItemOpen isn't ported")
}

// Set next TreeNode/CollapsingHeader storage id.
set_next_item_storage_id :: fn(g : ptr[mut ImGuiContext], storage_id : ImGuiID) {
    not_ported("SetNextItemStorageID isn't ported")
}

/*
 * CollapsingHeader returns true when opened but do not indent nor push into the ID stack (because of the
 * ImGuiTreeNodeFlags_NoTreePushOnOpen flag). This is basically the same as calling TreeNodeEx(label,
 * ImGuiTreeNodeFlags_CollapsingHeader). You can remove the _NoTreePushOnOpen flag if you want behavior closer to normal
 * TreeNode().
 */
collapsing_header :: fn(g : ptr[mut ImGuiContext], label : string, flags : ImGuiTreeNodeFlags) -> bool {
    not_ported("CollapsingHeader isn't ported")
}

/*
 * p_visible == NULL                        : regular collapsing header
 * p_visible != NULL && *p_visible == true  : show a small close button on the corner of the header, clicking the button
 * will set *p_visible = false p_visible != NULL && *p_visible == false : do not show the header at all
 * Do not mistake this with the Open state of the header itself, which you can adjust with SetNextItemOpen() or
 * ImGuiTreeNodeFlags_DefaultOpen.
 */
collapsing_header_bool_ptr :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    p_visible : ptr[mut bool],
    flags : ImGuiTreeNodeFlags
) -> bool {
    not_ported("CollapsingHeader isn't ported")
}
