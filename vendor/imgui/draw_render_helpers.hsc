package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImGui Internal Render Helpers
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_RENDER_HELPERS_PORTED :: false

// [SECTION] ImGui Internal Render Helpers

/*
 * Upstream's static: static const ImVec2 g_ImGuiDirCosSin[4] = { { -1.0f, 0.0f }, { +1.0f, 0.0f }, { 0.0f, -1.0f }, {
 * 0.0
 */

/*
 * arrow_h, arrow_w, arrow_th are normalized: 0.0f..1.0f
 * arrow_th: 0.0f == fill, >0.0f == stroke weight.
 */
render_arrow_ex :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos : ImVec2,
    col : u32,
    cos_a : f32,
    sin_a : f32,
    scale : f32,
    arrow_sizes : ImVec2,
    arrow_th : f32
) {
    not_ported("RenderArrowEx isn't ported")
}

// Render an arrow aimed to be aligned with text.
render_arrow :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos : ImVec2,
    col : u32,
    dir : ImGuiDir,
    scale : f32
) {
    not_ported("RenderArrow isn't ported")
}

render_bullet :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, col : u32) {
    not_ported("RenderBullet isn't ported")
}

render_check_mark :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, col : u32, sz : f32) {
    not_ported("RenderCheckMark isn't ported")
}

/*
 * This is less wide than RenderArrow() and we use it in dock nodes instead of the regular RenderArrow() to denote a
 * change of functionality, and because the saved space means that the left-most tab label can stay at exactly the same
 * position as the label of a loose window.
 */
render_arrow_dock_menu :: fn(draw_list : ptr[mut ImDrawList], p_min : ImVec2, sz : f32, col : u32) {
    not_ported("RenderArrowDockMenu isn't ported")
}

im_acos01 :: fn(x : f32) -> f32 {
    not_ported("ImAcos01 isn't ported")
}

/*
 * FIXME: Cleanup and move code to ImDrawList.
 * - Before 2025-12-04: RenderRectFilledRangeH()   with 'float x_start_norm, float x_end_norm` <- normalized
 * - After  2025-12-04: RenderRectFilledInRangeH() with 'float x1, float x2'                   <- absolute coords!!
 */
render_rect_filled_in_range_h :: fn(
    draw_list : ptr[mut ImDrawList],
    rect : ImRect,
    col : u32,
    fill_x0 : f32,
    fill_x1 : f32,
    rounding : f32
) {
    not_ported("RenderRectFilledInRangeH isn't ported")
}

render_rect_filled_with_hole :: fn(
    draw_list : ptr[mut ImDrawList],
    outer : ImRect,
    inner : ImRect,
    col : u32,
    rounding : f32
) {
    not_ported("RenderRectFilledWithHole isn't ported")
}

calc_rounding_flags_for_rect_in_rect :: fn(r_in : ImRect, r_outer : ImRect, threshold : f32) -> ImDrawFlags {
    not_ported("CalcRoundingFlagsForRectInRect isn't ported")
}

/*
 * Helper for ColorPicker4()
 * NB: This is rather brittle and will show artifact when rounding this enabled if rounded corners overlap multiple
 * cells. Caller currently responsible for avoiding that. Spent a non reasonable amount of time trying to getting this
 * right for ColorButton with rounding+anti-aliasing+ImGuiColorEditFlags_HalfAlphaPreview flag + various grid sizes and
 * offsets, and eventually gave up... probably more reasonable to disable rounding altogether.
 */
render_color_rect_with_alpha_checkerboard :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    alpha : f32,
    grid_step : f32,
    grid_off : ImVec2,
    rounding : f32,
    flags : ImDrawFlags
) {
    not_ported("RenderColorRectWithAlphaCheckerboard isn't ported")
}
