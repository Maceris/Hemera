package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (Geometry functions)
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_GEOMETRY_PORTED :: true

// [SECTION] MISC HELPERS/UTILITIES (Geometry functions)

/**
 * For curves with explicit number of segments
 *
 * @param num_segments How many straight pieces the curve is taken as, above 0.
 * @return The point nearest p on those pieces.
 */
im_bezier_cubic_closest_point :: fn(
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    p : ImVec2,
    num_segments : i32
) -> ImVec2 {
    // Use im_bezier_cubic_closest_point_casteljau()
    assert(num_segments > 0, "ImBezierCubicClosestPoint: num_segments must be above 0")
    p_last := p1
    p_closest : ImVec2
    p_closest_dist2 := FLT_MAX
    t_step :: 1.0 / cast[f32](num_segments)
    for i_step in 1..=num_segments {
        p_current :: im_bezier_cubic_calc(p1, p2, p3, p4, t_step * cast[f32](i_step))
        p_line :: im_line_closest_point(p_last, p_current, p)
        dist2 :: im_length_sqr(p - p_line)
        if dist2 < p_closest_dist2 {
            p_closest = p_line
            p_closest_dist2 = dist2
        }
        p_last = p_current
    }
    return p_closest
}

// Closely mimics path_bezier_cubic_curve_to_casteljau() in draw_draw_list.hsc
im_bezier_cubic_closest_point_casteljau_step :: fn(
    p : ImVec2,
    p_closest : ptr[mut ImVec2],
    p_last : ptr[mut ImVec2],
    p_closest_dist2 : ptr[mut f32],
    x1 : f32,
    y1 : f32,
    x2 : f32,
    y2 : f32,
    x3 : f32,
    y3 : f32,
    x4 : f32,
    y4 : f32,
    max_error_sqr : f32,
    level : i32
) {
    dx :: x4 - x1
    dy :: y4 - y1
    d2 := ((x2 - x4) * dy - (y2 - y4) * dx)
    d3 := ((x3 - x4) * dy - (y3 - y4) * dx)
    d2 = if d2 >= 0 { d2 } else { -d2 }
    d3 = if d3 >= 0 { d3 } else { -d3 }
    if (d2 + d3) * (d2 + d3) < max_error_sqr * (dx * dx + dy * dy) {
        p_current : ImVec2 : f32.[x4, y4]
        p_line :: im_line_closest_point(p_last^, p_current, p)
        dist2 :: im_length_sqr(p - p_line)
        if dist2 < p_closest_dist2^ {
            p_closest^ = p_line
            p_closest_dist2^ = dist2
        }
        p_last^ = p_current
    }
    else if level < 10 {
        x12 :: (x1 + x2) * 0.5
        y12 :: (y1 + y2) * 0.5
        x23 :: (x2 + x3) * 0.5
        y23 :: (y2 + y3) * 0.5
        x34 :: (x3 + x4) * 0.5
        y34 :: (y3 + y4) * 0.5
        x123 :: (x12 + x23) * 0.5
        y123 :: (y12 + y23) * 0.5
        x234 :: (x23 + x34) * 0.5
        y234 :: (y23 + y34) * 0.5
        x1234 :: (x123 + x234) * 0.5
        y1234 :: (y123 + y234) * 0.5
        im_bezier_cubic_closest_point_casteljau_step(
            p,
            p_closest,
            p_last,
            p_closest_dist2,
            x1,
            y1,
            x12,
            y12,
            x123,
            y123,
            x1234,
            y1234,
            max_error_sqr,
            level + 1
        )
        im_bezier_cubic_closest_point_casteljau_step(
            p,
            p_closest,
            p_last,
            p_closest_dist2,
            x1234,
            y1234,
            x234,
            y234,
            x34,
            y34,
            x4,
            y4,
            max_error_sqr,
            level + 1
        )
    }
}

/*
 * tess_tol is generally the same value you would find in ImGui::GetStyle().CurveTessellationMaxError
 * Because those ImXXX functions are lower-level than ImGui:: we cannot access this value automatically.
 */
/**
 * For auto-tessellated curves you can use max_error = style.CurveTessellationMaxError
 *
 * @param max_error How far the straight pieces the curve is taken as may stray from it, in pixels, above 0.
 * @return The point nearest p on those pieces.
 */
im_bezier_cubic_closest_point_casteljau :: fn(
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    p : ImVec2,
    max_error : f32
) -> ImVec2 {
    assert(max_error > 0.0, "ImBezierCubicClosestPointCasteljau: max_error must be above 0")
    p_last := p1
    p_closest : ImVec2
    p_closest_dist2 := FLT_MAX
    max_error_sqr :: max_error * max_error
    im_bezier_cubic_closest_point_casteljau_step(
        p,
        &p_closest,
        &p_last,
        &p_closest_dist2,
        p1.x,
        p1.y,
        p2.x,
        p2.y,
        p3.x,
        p3.y,
        p4.x,
        p4.y,
        max_error_sqr,
        0
    )
    return p_closest
}

/** ImLineClosestPoint: the point of segment a-b nearest p; a or b where p's projection falls outside it. */
im_line_closest_point :: fn(a : ImVec2, b : ImVec2, p : ImVec2) -> ImVec2 {
    ap :: p - a
    ab_dir :: b - a
    dot :: ap.x * ab_dir.x + ap.y * ab_dir.y
    if dot < 0.0 {
        return a
    }
    ab_len_sqr :: ab_dir.x * ab_dir.x + ab_dir.y * ab_dir.y
    if dot > ab_len_sqr {
        return b
    }
    return a + ab_dir * dot / ab_len_sqr
}

/** ImTriangleContainsPoint: whether p is inside triangle a-b-c, in either winding; a point on an edge may be either. */
im_triangle_contains_point :: fn(a : ImVec2, b : ImVec2, c : ImVec2, p : ImVec2) -> bool {
    b1 :: ((p.x - b.x) * (a.y - b.y) - (p.y - b.y) * (a.x - b.x)) < 0.0
    b2 :: ((p.x - c.x) * (b.y - c.y) - (p.y - c.y) * (b.x - c.x)) < 0.0
    b3 :: ((p.x - a.x) * (c.y - a.y) - (p.y - a.y) * (c.x - a.x)) < 0.0
    return (b1 == b2) && (b2 == b3)
}

/**
 * ImTriangleBarycentricCoords: p's weights for a, b and c, which sum to 1; upstream's float& out parameters are
 * pointers. A degenerate triangle divides by 0.
 */
im_triangle_barycentric_coords :: fn(
    a : ImVec2,
    b : ImVec2,
    c : ImVec2,
    p : ImVec2,
    out_u : ptr[mut f32],
    out_v : ptr[mut f32],
    out_w : ptr[mut f32]
) {
    v0 :: b - a
    v1 :: c - a
    v2 :: p - a
    denom :: v0.x * v1.y - v1.x * v0.y
    out_v^ = (v2.x * v1.y - v1.x * v2.y) / denom
    out_w^ = (v0.x * v2.y - v2.x * v0.y) / denom
    out_u^ = 1.0 - out_v^ - out_w^
}

/** ImTriangleClosestPoint: the point of triangle a-b-c's edges nearest p, inside or not. */
im_triangle_closest_point :: fn(a : ImVec2, b : ImVec2, c : ImVec2, p : ImVec2) -> ImVec2 {
    proj_ab :: im_line_closest_point(a, b, p)
    proj_bc :: im_line_closest_point(b, c, p)
    proj_ca :: im_line_closest_point(c, a, p)
    dist2_ab :: im_length_sqr(p - proj_ab)
    dist2_bc :: im_length_sqr(p - proj_bc)
    dist2_ca :: im_length_sqr(p - proj_ca)
    m :: min(dist2_ab, min(dist2_bc, dist2_ca))
    if m == dist2_ab {
        return proj_ab
    }
    if m == dist2_bc {
        return proj_bc
    }
    return proj_ca
}
