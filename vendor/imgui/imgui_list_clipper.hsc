package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiListClipper
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LIST_CLIPPER_PORTED :: false

// [SECTION] ImGuiListClipper

/*
 * FIXME-TABLE: This prevents us from using ImGuiListClipper _inside_ a table cell.
 * The problem we have is that without a Begin/End scheme for rows using the clipper is ambiguous.
 */
get_skip_item_for_list_clipping :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("GetSkipItemForListClipping isn't ported")
}

im_gui_list_clipper_sort_and_fuse_ranges :: fn(ranges : ptr[mut ImGuiListClipperRange[..]], offset : i32 = 0) {
    not_ported("ImGuiListClipper_SortAndFuseRanges isn't ported")
}

im_gui_list_clipper_seek_cursor_and_setup_prev_line :: fn(
    g : ptr[mut ImGuiContext],
    clipper : ptr[mut ImGuiListClipper],
    pos_y : f32,
    line_height : f32
) {
    not_ported("ImGuiListClipper_SeekCursorAndSetupPrevLine isn't ported")
}

list_clipper_begin :: fn(
    g : ptr[mut ImGuiContext],
    list_clipper : ptr[mut ImGuiListClipper],
    items_count : i32,
    items_height : f32 = -1.0
) {
    not_ported("ImGuiListClipper::Begin isn't ported")
}

/** Automatically called on the last call of Step() that returns false. */
list_clipper_end :: fn(g : ptr[mut ImGuiContext], list_clipper : ptr[mut ImGuiListClipper]) {
    not_ported("ImGuiListClipper::End isn't ported")
}

/** item_end is exclusive e.g. use (42, 42+1) to make item 42 never clipped. */
list_clipper_include_items_by_index :: fn(list_clipper : ptr[mut ImGuiListClipper], item_begin : i32, item_end : i32) {
    not_ported("ImGuiListClipper::IncludeItemsByIndex isn't ported")
}

/*
 * This is already called while stepping.
 * The ONLY reason you may want to call this is if you passed INT_MAX to ImGuiListClipper::Begin() because you couldn't
 * step item count beforehand.
 */
list_clipper_seek_cursor_for_item :: fn(
    g : ptr[mut ImGuiContext],
    list_clipper : ptr[mut ImGuiListClipper],
    item_index : i32
) {
    not_ported("ImGuiListClipper::SeekCursorForItem isn't ported")
}

im_gui_list_clipper_step_internal :: fn(g : ptr[mut ImGuiContext], clipper : ptr[mut ImGuiListClipper]) -> bool {
    not_ported("ImGuiListClipper_StepInternal isn't ported")
}

/** Call until it returns false. The DisplayStart/DisplayEnd fields will be set and you can process/draw those items. */
list_clipper_step :: fn(g : ptr[mut ImGuiContext], list_clipper : ptr[mut ImGuiListClipper]) -> bool {
    not_ported("ImGuiListClipper::Step isn't ported")
}

// Generic helper, equivalent to old ImGui::CalcListClipping() but stateless
calc_clip_rect_visible_items_y :: fn(
    clip_rect : ImRect,
    pos : ImVec2,
    items_height : f32,
    out_visible_start : ptr[mut i32],
    out_visible_end : ptr[mut i32]
) {
    not_ported("CalcClipRectVisibleItemsY isn't ported")
}
