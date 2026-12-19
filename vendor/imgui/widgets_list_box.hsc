package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: ListBox
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_LIST_BOX_PORTED :: false

// [SECTION] Widgets: ListBox

/*
 * This is essentially a thin wrapper around BeginChild/EndChild with the ImGuiChildFlags_FrameStyle flag for stylistic
 * changes + displaying a label. This handles some subtleties with capturing info from the label.
 * If you don't need a label you can pretty much directly use ImGui::BeginChild() with ImGuiChildFlags_FrameStyle.
 * Tip: To have a list filling the entire window width, use size.x = -FLT_MIN and pass a non-visible label e.g.
 * "##empty" Tip: If your vertical size is calculated from an item count (e.g. 10 * item_height) consider adding a
 * fractional part to facilitate seeing scrolling boundaries (e.g. 10.5f * item_height).
 */
begin_list_box :: fn(g : ptr[mut ImGuiContext], label : string, size_arg : ImVec2) -> bool {
    not_ported("BeginListBox isn't ported")
}

end_list_box :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndListBox isn't ported")
}

list_box :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    items : string[],
    height_items : i32
) -> bool {
    not_ported("ListBox isn't ported")
}

/*
 * This is merely a helper around BeginListBox(), EndListBox().
 * Considering using those directly to submit custom data or store selection differently.
 */
list_box_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    getter : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr,
    items_count : i32,
    height_in_items : i32
) -> bool {
    not_ported("ListBox isn't ported")
}
