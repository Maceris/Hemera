package imgui

import math from "std:math"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImGui Internal Render Helpers
 * : its functions.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_RENDER_HELPERS_PORTED :: true

// [SECTION] ImGui Internal Render Helpers

/*
 * Vaguely redesigned to stop accessing ImGui global state:
 * - RenderArrow()
 * - RenderBullet()
 * - RenderCheckMark()
 * - RenderArrowDockMenu()
 * - RenderRectFilledInRangeH()
 * - RenderRectFilledWithHole()
 *
 * Function in need of a redesign (legacy mess)
 * - RenderColorRectWithAlphaCheckerboard()
 */

/** g_ImGuiDirCosSin: each ImGuiDir's direction, as the cosine and sine of its angle. */
G_IMGUI_DIR_COS_SIN :: ImVec2.[f32.[-1.0, 0.0], f32.[+1.0, 0.0], f32.[0.0, -1.0], f32.[0.0, +1.0]]

/*
 * arrow_h, arrow_w, arrow_th are normalized: 0.0f..1.0f
 * arrow_th: 0.0f == fill, >0.0f == stroke weight.
 */
/**
 * RenderArrowEx: an arrow a font's height across, pointing along (cos_a, sin_a).
 *
 * @param pos Its box's upper-left corner, in pixels.
 * @param scale Of the shared data's font size.
 * @param arrow_sizes Its width and length, as fractions of half its box.
 * @param arrow_th 0 or less to fill it; otherwise its stroke, as a fraction of half its box.
 */
render_arrow_ex :: fn(
    draw_list : ptr[mut ImDrawList],
    pos : ImVec2,
    col : u32,
    cos_a : f32,
    sin_a : f32,
    scale : f32,
    arrow_sizes : ImVec2,
    arrow_th : f32
) {
    is_fill :: (arrow_th <= 0.0)
    r :: draw_list_data(draw_list).font_size * 0.50 * scale
    thickness :: if is_fill { 0.0 } else { im_round(clamp(r * arrow_th, 1.0, r * 0.5)) }

    // Bias for shape to feel more centered
    bias :: if is_fill { (r * 0.05) } else { (thickness * 0.8 * 0.7071) }
    center :: f32.[pos.x + r + bias * cos_a, pos.y + r + bias * sin_a]

    arrow_h :: arrow_sizes.y * r
    arrow_w :: arrow_sizes.x * r
    p : ImVec2[3]
    p[0] = f32.[center.x - arrow_h * cos_a - arrow_w * -sin_a, center.y - arrow_h * sin_a - arrow_w * cos_a]
    p[1] = f32.[center.x + arrow_h * cos_a, center.y + arrow_h * sin_a]
    p[2] = f32.[center.x - arrow_h * cos_a + arrow_w * -sin_a, center.y - arrow_h * sin_a + arrow_w * cos_a]

    // Pixel align when at a right angle
    if is_fill && (cos_a * sin_a >= -FLT_EPSILON) && (cos_a * sin_a <= FLT_EPSILON) {
        p[0] = im_round_signed_vec2(p[0])
        p[1] = im_round_signed_vec2(p[1])
        p[2] = im_round_signed_vec2(p[2])
    }

    if is_fill {
        draw_list_add_convex_poly_filled(draw_list, p, col)
    }
    else {
        draw_list_add_polyline_internal(
            draw_list,
            p,
            col,
            thickness,
            ImDrawFlags_StrokeInside | ImDrawFlags_AALineEnds,
            FLT_MAX
        ) // FIXME-OPT: baked filled shape?
    }
}

/**
 * RenderArrow: an arrow aimed to be aligned with text, sized and stroked as the style says.
 *
 * @param dir Which way it points; not ImGuiDir.None.
 */
render_arrow :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    pos : ImVec2,
    col : u32,
    dir : ImGuiDir,
    scale : f32 = 1.0
) {
    assert(dir != .None, "an arrow's direction")
    dir_index :: cast[usize](dir)
    // Bounds: ImGuiDir.None is after the four directions, and asserted against above
    if dir_index >= G_IMGUI_DIR_COS_SIN.count {
        return void
    }
    cos_sin :: G_IMGUI_DIR_COS_SIN[dir_index]
    render_arrow_ex(
        draw_list,
        pos,
        col,
        cos_sin.x,
        cos_sin.y,
        scale,
        g.style.symbol_arrow_size_factor,
        g.style.symbol_arrow_thickness_factor
    )
}

/** RenderBullet: a bullet a fifth of the shared data's font size in radius, centered on pos. */
render_bullet :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, col : u32) {
    // FIXME-OPT: This should be baked in font now that it's easier.
    font_size :: draw_list_data(draw_list).font_size
    draw_list_add_circle_filled(
        draw_list,
        pos,
        font_size * 0.20,
        col,
        if font_size < 22 { 8 } else if font_size < 40 { 12 } else { 0 }
    ) // Hardcode optimal/nice tessellation threshold
}

/**
 * RenderCheckMark: a check mark in a box.
 *
 * @param pos The box's upper-left corner, in pixels.
 * @param sz The box's side, in pixels.
 */
render_check_mark :: fn(draw_list : ptr[mut ImDrawList], pos : ImVec2, col : u32, sz : f32) {
    thickness :: max(sz / 5.0, 1.0)
    sz :: sz - thickness * 0.5
    pos :: f32.[pos.x + thickness * 0.25, pos.y + thickness * 0.25]

    third :: sz / 3.0
    bx :: pos.x + third
    by :: pos.y + sz - third * 0.5
    draw_list_path_line_to(draw_list, f32.[bx - third, by - third])
    draw_list_path_line_to(draw_list, f32.[bx, by])
    draw_list_path_line_to(draw_list, f32.[bx + third * 2.0, by - third * 2.0])
    draw_list_path_stroke(draw_list, col, thickness, ImDrawFlags_AALineEnds)
}

/*
 * This is less wide than RenderArrow() and we use it in dock nodes instead of the regular RenderArrow() to denote a
 * change of functionality, and because the saved space means that the left-most tab label can stay at exactly the same
 * position as the label of a loose window.
 */
/**
 * RenderArrowDockMenu: a bar over a down arrow, in a box.
 *
 * @param p_min The box's upper-left corner, in pixels.
 * @param sz The box's side, in pixels.
 */
render_arrow_dock_menu :: fn(draw_list : ptr[mut ImDrawList], p_min : ImVec2, sz : f32, col : u32) {
    draw_list_add_rect_filled(
        draw_list,
        f32.[p_min.x + sz * 0.20, p_min.y + sz * 0.15],
        f32.[p_min.x + sz * 0.80, p_min.y + sz * 0.30],
        col
    )
    draw_list_add_triangle_filled(
        draw_list,
        f32.[p_min.x + sz * 0.20, p_min.y + sz * 0.45],
        f32.[p_min.x + sz * 0.80, p_min.y + sz * 0.45],
        f32.[p_min.x + sz * 0.50, p_min.y + sz * 0.85],
        col
    )
}

/** ImAcos01: acos(x), x clamped to 0 to 1, so pi/2 to 0 exactly at the ends. */
im_acos01 :: fn(x : f32) -> f32 {
    if x <= 0.0 {
        return IM_PI * 0.5
    }
    if x >= 1.0 {
        return 0.0
    }
    return math.acos(x)
    /*
     * return (-0.69813170079773212f * x * x - 0.87266462599716477f) * x + 1.5707963267948966f; // Cheap approximation,
     * may be enough for what we do.
     */
}

/*
 * FIXME: Cleanup and move code to ImDrawList.
 * - Before 2025-12-04: RenderRectFilledRangeH()   with 'float x_start_norm, float x_end_norm` <- normalized
 * - After  2025-12-04: RenderRectFilledInRangeH() with 'float x1, float x2'                   <- absolute coords!!
 */
/**
 * RenderRectFilledInRangeH: the part of a rounded rectangle from fill_x0 to fill_x1 filled, its ends following the
 * rounding.
 *
 * @param fill_x0 Where the fill starts, in pixels; past fill_x1, nothing is drawn.
 * @param fill_x1 Where it ends.
 * @param rounding The rectangle's corner radius, in pixels.
 */
render_rect_filled_in_range_h :: fn(
    draw_list : ptr[mut ImDrawList],
    rect : ImRect,
    col : u32,
    fill_x0 : f32,
    fill_x1 : f32,
    rounding : f32
) {
    if fill_x0 > fill_x1 {
        return void
    }

    p0 :: f32.[fill_x0, rect.min.y]
    p1 :: f32.[fill_x1, rect.max.y]
    if rounding == 0.0 {
        draw_list_add_rect_filled(draw_list, p0, p1, col, 0.0)
        return void
    }

    rounding :: clamp(min((rect.max.x - rect.min.x) * 0.5, (rect.max.y - rect.min.y) * 0.5) - 1.0, 0.0, rounding)
    inv_rounding :: 1.0 / rounding
    arc0_b :: im_acos01(1.0 - (p0.x - rect.min.x) * inv_rounding)
    arc0_e :: im_acos01(1.0 - (p1.x - rect.min.x) * inv_rounding)
    half_pi :: IM_PI * 0.5 // We will == compare to this because we know this is the exact value ImAcos01 can return.
    x0 :: max(p0.x, rect.min.x + rounding)
    if arc0_b == arc0_e {
        draw_list_path_line_to(draw_list, f32.[x0, p1.y])
        draw_list_path_line_to(draw_list, f32.[x0, p0.y])
    }
    else if arc0_b == 0.0 && arc0_e == half_pi {
        draw_list_path_arc_to_fast(draw_list, f32.[x0, p1.y - rounding], rounding, 3, 6) // BL
        draw_list_path_arc_to_fast(draw_list, f32.[x0, p0.y + rounding], rounding, 6, 9) // TR
    }
    else {
        draw_list_path_arc_to(draw_list, f32.[x0, p1.y - rounding], rounding, IM_PI - arc0_e, IM_PI - arc0_b) // BL
        draw_list_path_arc_to(draw_list, f32.[x0, p0.y + rounding], rounding, IM_PI + arc0_b, IM_PI + arc0_e) // TR
    }
    if p1.x > rect.min.x + rounding {
        arc1_b :: im_acos01(1.0 - (rect.max.x - p1.x) * inv_rounding)
        arc1_e :: im_acos01(1.0 - (rect.max.x - p0.x) * inv_rounding)
        x1 :: min(p1.x, rect.max.x - rounding)
        if arc1_b == arc1_e {
            draw_list_path_line_to(draw_list, f32.[x1, p0.y])
            draw_list_path_line_to(draw_list, f32.[x1, p1.y])
        }
        else if arc1_b == 0.0 && arc1_e == half_pi {
            draw_list_path_arc_to_fast(draw_list, f32.[x1, p0.y + rounding], rounding, 9, 12) // TR
            draw_list_path_arc_to_fast(draw_list, f32.[x1, p1.y - rounding], rounding, 0, 3) // BR
        }
        else {
            draw_list_path_arc_to(draw_list, f32.[x1, p0.y + rounding], rounding, -arc1_e, -arc1_b) // TR
            draw_list_path_arc_to(draw_list, f32.[x1, p1.y - rounding], rounding, +arc1_b, +arc1_e) // BR
        }
    }
    draw_list_path_fill_convex(draw_list, col, ImDrawFlags_JoinMiter)
}

/**
 * RenderRectFilledWithHole: outer filled except for inner, which has to be inside it; the outer corners rounded.
 *
 * @param rounding The outer corners' radius, in pixels.
 */
render_rect_filled_with_hole :: fn(
    draw_list : ptr[mut ImDrawList],
    outer : ImRect,
    inner : ImRect,
    col : u32,
    rounding : f32
) {
    fill_l :: (inner.min.x > outer.min.x)
    fill_r :: (inner.max.x < outer.max.x)
    fill_u :: (inner.min.y > outer.min.y)
    fill_d :: (inner.max.y < outer.max.y)
    if fill_l {
        draw_list_add_rect_filled(
            draw_list,
            f32.[outer.min.x, inner.min.y],
            f32.[inner.min.x, inner.max.y],
            col,
            rounding,
            ImDrawFlags_RoundNone
                | (if fill_u { 0 } else { ImDrawFlags_RoundTopLeft })
                | (if fill_d { 0 } else { ImDrawFlags_RoundBottomLeft })
        )
    }
    if fill_r {
        draw_list_add_rect_filled(
            draw_list,
            f32.[inner.max.x, inner.min.y],
            f32.[outer.max.x, inner.max.y],
            col,
            rounding,
            ImDrawFlags_RoundNone
                | (if fill_u { 0 } else { ImDrawFlags_RoundTopRight })
                | (if fill_d { 0 } else { ImDrawFlags_RoundBottomRight })
        )
    }
    if fill_u {
        draw_list_add_rect_filled(
            draw_list,
            f32.[inner.min.x, outer.min.y],
            f32.[inner.max.x, inner.min.y],
            col,
            rounding,
            ImDrawFlags_RoundNone
                | (if fill_l { 0 } else { ImDrawFlags_RoundTopLeft })
                | (if fill_r { 0 } else { ImDrawFlags_RoundTopRight })
        )
    }
    if fill_d {
        draw_list_add_rect_filled(
            draw_list,
            f32.[inner.min.x, inner.max.y],
            f32.[inner.max.x, outer.max.y],
            col,
            rounding,
            ImDrawFlags_RoundNone
                | (if fill_l { 0 } else { ImDrawFlags_RoundBottomLeft })
                | (if fill_r { 0 } else { ImDrawFlags_RoundBottomRight })
        )
    }
    if fill_l && fill_u {
        draw_list_add_rect_filled(
            draw_list,
            f32.[outer.min.x, outer.min.y],
            f32.[inner.min.x, inner.min.y],
            col,
            rounding,
            ImDrawFlags_RoundTopLeft
        )
    }
    if fill_r && fill_u {
        draw_list_add_rect_filled(
            draw_list,
            f32.[inner.max.x, outer.min.y],
            f32.[outer.max.x, inner.min.y],
            col,
            rounding,
            ImDrawFlags_RoundTopRight
        )
    }
    if fill_l && fill_d {
        draw_list_add_rect_filled(
            draw_list,
            f32.[outer.min.x, inner.max.y],
            f32.[inner.min.x, outer.max.y],
            col,
            rounding,
            ImDrawFlags_RoundBottomLeft
        )
    }
    if fill_r && fill_d {
        draw_list_add_rect_filled(
            draw_list,
            f32.[inner.max.x, inner.max.y],
            f32.[outer.max.x, outer.max.y],
            col,
            rounding,
            ImDrawFlags_RoundBottomRight
        )
    }
}

/**
 * CalcRoundingFlagsForRectInRect: which of r_in's corners to round so they follow r_outer's, those within threshold
 * pixels of its edges on both sides.
 */
calc_rounding_flags_for_rect_in_rect :: fn(r_in : ImRect, r_outer : ImRect, threshold : f32) -> ImDrawFlags {
    round_l :: r_in.min.x <= r_outer.min.x + threshold
    round_r :: r_in.max.x >= r_outer.max.x - threshold
    round_t :: r_in.min.y <= r_outer.min.y + threshold
    round_b :: r_in.max.y >= r_outer.max.y - threshold
    return ImDrawFlags_RoundNone
        | (if round_t && round_l { ImDrawFlags_RoundTopLeft } else { 0 })
        | (if round_t && round_r { ImDrawFlags_RoundTopRight } else { 0 })
        | (if round_b && round_l { ImDrawFlags_RoundBottomLeft } else { 0 })
        | (if round_b && round_r { ImDrawFlags_RoundBottomRight } else { 0 })
}

/*
 * Helper for ColorPicker4()
 * NB: This is rather brittle and will show artifact when rounding this enabled if rounded corners overlap multiple
 * cells. Caller currently responsible for avoiding that. Spent a non reasonable amount of time trying to getting this
 * right for ColorButton with rounding+anti-aliasing+ImGuiColorEditFlags_HalfAlphaPreview flag + various grid sizes and
 * offsets, and eventually gave up... probably more reasonable to disable rounding altogether.
 */
/**
 * RenderColorRectWithAlphaCheckerboard: a colour over a grey checkerboard, so its transparency shows; an opaque colour
 * is just filled.
 *
 * @param alpha The checkerboard's own alpha, 0 to 1; at 1 the cells are drawn over one filled rectangle.
 * @param grid_step A cell's side, in pixels.
 * @param grid_off Where the grid starts, from p_min.
 * @param flags ImDrawFlags_Round* for the corners to round, none meaning all.
 */
render_color_rect_with_alpha_checkerboard :: fn(
    draw_list : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    alpha : f32,
    grid_step : f32,
    grid_off : ImVec2,
    rounding : f32 = 0.0,
    flags : ImDrawFlags = 0
) {
    flags := flags
    if (flags & ImDrawFlags_RoundMask_) == 0 {
        flags = ImDrawFlags_RoundAll
    }
    if ((col & IM_COL32_A_MASK) >> IM_COL32_A_SHIFT) < 0xFF {
        assert(alpha >= 0.0 && alpha <= 1.0, "an alpha from 0 to 1")
        a_mask :: cast[u32](alpha * 255.0) << IM_COL32_A_SHIFT
        col_bg1 :: (im_alpha_blend_colors(im_col32(128, 128, 128, 255), col) & ~IM_COL32_A_MASK) | a_mask
        col_bg2 :: (im_alpha_blend_colors(im_col32(204, 204, 204, 255), col) & ~IM_COL32_A_MASK) | a_mask
        dual_layer :: (alpha == 1.0) // Dual layer is faster but incorrect if blending.
        if dual_layer {
            draw_list_add_rect_filled(draw_list, p_min, p_max, col_bg1, rounding, flags)
        }

        yi := 0
        y := p_min.y + grid_off.y
        loop {
            y1 :: clamp(cast[f32](cast[i32](y)), p_min.y, p_max.y)
            y2 :: min(cast[f32](cast[i32](y + grid_step)), p_max.y)
            if y2 > y1 {
                x_start_off :: if dual_layer { cast[f32](((yi ~ 1) & 1)) * grid_step } else { 0.0 }
                x_step :: if dual_layer { (grid_step * 2.0) } else { (grid_step) }
                xi := 0
                x := p_min.x + grid_off.x + x_start_off
                loop {
                    x1 :: clamp(cast[f32](cast[i32](x)), p_min.x, p_max.x)
                    x2 :: min(cast[f32](cast[i32](x + grid_step)), p_max.x)
                    if x2 > x1 {
                        cell_flags := ImDrawFlags_RoundNone // FIXME: Could use CalcRoundingFlagsForRectInRect()
                        if y1 <= p_min.y {
                            if x1 <= p_min.x {
                                cell_flags |= ImDrawFlags_RoundTopLeft
                            }
                            if x2 >= p_max.x {
                                cell_flags |= ImDrawFlags_RoundTopRight
                            }
                        }
                        if y2 >= p_max.y {
                            if x1 <= p_min.x {
                                cell_flags |= ImDrawFlags_RoundBottomLeft
                            }
                            if x2 >= p_max.x {
                                cell_flags |= ImDrawFlags_RoundBottomRight
                            }
                        }

                        // Combine flags
                        cell_flags = if flags == ImDrawFlags_RoundNone || cell_flags == ImDrawFlags_RoundNone {
                            ImDrawFlags_RoundNone
                        }
                        else {
                            (cell_flags & flags)
                        }
                        col_bg :: if dual_layer {
                            col_bg2
                        }
                        else {
                            if ((yi + xi) & 1) != 0 {
                                col_bg2
                            }
                            else {
                                col_bg1
                            }
                        }
                        draw_list_add_rect_filled(draw_list, f32.[x1, y1], f32.[x2, y2], col_bg, rounding, cell_flags)
                    }
                    x += x_step
                    xi += 1
                }
                while x < p_max.x
            }
            y += grid_step
            yi += 1
        }
        while y < p_max.y
    }
    else {
        draw_list_add_rect_filled(draw_list, p_min, p_max, col, rounding, flags)
    }
}
