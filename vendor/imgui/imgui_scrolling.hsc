package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section SCROLLING
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_SCROLLING_PORTED :: false

// [SECTION] SCROLLING

/*
 * Helper to snap on edges when aiming at an item very close to the edge,
 * So the difference between WindowPadding and ItemSpacing will be in the visible area after scrolling.
 * When we refactor the scrolling API this may be configurable with a flag?
 * Note that the effect for this won't be visible on X axis with default Style settings as WindowPadding.x ==
 * ItemSpacing.x by default.
 */
calc_scroll_edge_snap :: fn(
    target : f32,
    snap_min : f32,
    snap_max : f32,
    snap_threshold : f32,
    center_ratio : f32
) -> f32 {
    not_ported("CalcScrollEdgeSnap isn't ported")
}

calc_next_scroll_from_scroll_target_and_clamp :: fn(window : ptr[mut ImGuiWindow]) -> ImVec2 {
    not_ported("CalcNextScrollFromScrollTargetAndClamp isn't ported")
}

scroll_to_item :: fn(g : ptr[mut ImGuiContext], flags : ImGuiScrollFlags) {
    not_ported("ScrollToItem isn't ported")
}

scroll_to_rect :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    item_rect : ImRect,
    flags : ImGuiScrollFlags
) {
    not_ported("ScrollToRect isn't ported")
}

// Scroll to keep newly navigated item fully into view
scroll_to_rect_ex :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    item_rect : ImRect,
    flags : ImGuiScrollFlags
) -> ImVec2 {
    not_ported("ScrollToRectEx isn't ported")
}

get_scroll_x :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetScrollX isn't ported")
}

get_scroll_y :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetScrollY isn't ported")
}

get_scroll_max_x :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetScrollMaxX isn't ported")
}

get_scroll_max_y :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetScrollMaxY isn't ported")
}

set_scroll_x_window :: fn(window : ptr[mut ImGuiWindow], scroll_x : f32) {
    not_ported("SetScrollX isn't ported")
}

set_scroll_y_window :: fn(window : ptr[mut ImGuiWindow], scroll_y : f32) {
    not_ported("SetScrollY isn't ported")
}

set_scroll_x :: fn(g : ptr[mut ImGuiContext], scroll_x : f32) {
    not_ported("SetScrollX isn't ported")
}

set_scroll_y :: fn(g : ptr[mut ImGuiContext], scroll_y : f32) {
    not_ported("SetScrollY isn't ported")
}

/*
 * Note that a local position will vary depending on initial scroll value,
 * This is a little bit confusing so bear with us:
 * - local_pos = (absolution_pos - window->Pos)
 * - So local_x/local_y are 0.0f for a position at the upper-left corner of a window,
 * and generally local_x/local_y are >(padding+decoration) && <(size-padding-decoration) when in the visible area.
 * - They mostly exist because of legacy API.
 * Following the rules above, when trying to work with scrolling code, consider that:
 * - SetScrollFromPosY(0.0f) == SetScrollY(0.0f + scroll.y) == has no effect!
 * - SetScrollFromPosY(-scroll.y) == SetScrollY(-scroll.y + scroll.y) == SetScrollY(0.0f) == reset scroll. Of course
 *   writing SetScrollY(0.0f) directly then makes more sense
 * We store a target position so centering and clamping can occur on the next frame when we are guaranteed to have a
 * known window size
 */
set_scroll_from_pos_x_window :: fn(window : ptr[mut ImGuiWindow], local_x : f32, center_x_ratio : f32) {
    not_ported("SetScrollFromPosX isn't ported")
}

set_scroll_from_pos_y_window :: fn(window : ptr[mut ImGuiWindow], local_y : f32, center_y_ratio : f32) {
    not_ported("SetScrollFromPosY isn't ported")
}

set_scroll_from_pos_x :: fn(g : ptr[mut ImGuiContext], local_x : f32, center_x_ratio : f32) {
    not_ported("SetScrollFromPosX isn't ported")
}

set_scroll_from_pos_y :: fn(g : ptr[mut ImGuiContext], local_y : f32, center_y_ratio : f32) {
    not_ported("SetScrollFromPosY isn't ported")
}

// center_x_ratio: 0.0f left of last item, 0.5f horizontal center of last item, 1.0f right of last item.
set_scroll_here_x :: fn(g : ptr[mut ImGuiContext], center_x_ratio : f32) {
    not_ported("SetScrollHereX isn't ported")
}

// center_y_ratio: 0.0f top of last item, 0.5f vertical center of last item, 1.0f bottom of last item.
set_scroll_here_y :: fn(g : ptr[mut ImGuiContext], center_y_ratio : f32) {
    not_ported("SetScrollHereY isn't ported")
}
