package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Low-level Layout helpers
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_LAYOUT_PORTED :: false

// [SECTION] Widgets: Low-level Layout helpers

spacing :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("Spacing isn't ported")
}

dummy :: fn(g : ptr[mut ImGuiContext], size : ImVec2) {
    not_ported("Dummy isn't ported")
}

new_line :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NewLine isn't ported")
}

align_text_to_frame_padding :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("AlignTextToFramePadding isn't ported")
}

/*
 * Horizontal/vertical separating line
 * FIXME: Surprisingly, this seemingly trivial widget is a victim of many different legacy/tricky layout issues.
 * Note how thickness == 1.0f is handled specifically as not moving CursorPos by 'thickness', but other values are.
 */
separator_ex :: fn(g : ptr[mut ImGuiContext], flags : ImGuiSeparatorFlags, thickness : f32) {
    not_ported("SeparatorEx isn't ported")
}

separator :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("Separator isn't ported")
}

separator_text_ex :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, label : string, extra_w : f32) {
    not_ported("SeparatorTextEx isn't ported")
}

separator_text :: fn(g : ptr[mut ImGuiContext], label : string) {
    not_ported("SeparatorText isn't ported")
}

/*
 * Using 'hover_visibility_delay' allows us to hide the highlight and mouse cursor for a short time, which can be
 * convenient to reduce visual noise.
 */
splitter_behavior :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    axis : ImGuiAxis,
    size1 : ptr[mut f32],
    size2 : ptr[mut f32],
    min_size1 : f32,
    min_size2 : f32,
    hover_extend : f32,
    hover_visibility_delay : f32,
    bg_col : u32
) -> bool {
    not_ported("SplitterBehavior isn't ported")
}

shrink_width_item_comparer :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("ShrinkWidthItemComparer isn't ported")
}

/*
 * Shrink excess width from a set of item, by removing width from the larger items first.
 * Set items Width to -1.0f to disable shrinking this item.
 */
shrink_widths :: fn(items : ptr[mut ImGuiShrinkWidthItem], count : i32, width_excess : f32, width_min : f32) {
    not_ported("ShrinkWidths isn't ported")
}
