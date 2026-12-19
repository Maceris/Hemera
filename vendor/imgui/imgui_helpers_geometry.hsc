package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (Geometry functions)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_GEOMETRY_PORTED :: false

// [SECTION] MISC HELPERS/UTILITIES (Geometry functions)

/** For curves with explicit number of segments */
im_bezier_cubic_closest_point :: fn(
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    p : ImVec2,
    num_segments : i32
) -> ImVec2 {
    not_ported("ImBezierCubicClosestPoint isn't ported")
}

// Closely mimics PathBezierToCasteljau() in imgui_draw.cpp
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
    not_ported("ImBezierCubicClosestPointCasteljauStep isn't ported")
}

/*
 * tess_tol is generally the same value you would find in ImGui::GetStyle().CurveTessellationMaxError
 * Because those ImXXX functions are lower-level than ImGui:: we cannot access this value automatically.
 */
/** For auto-tessellated curves you can use max_error = style.CurveTessellationMaxError */
im_bezier_cubic_closest_point_casteljau :: fn(
    p1 : ImVec2,
    p2 : ImVec2,
    p3 : ImVec2,
    p4 : ImVec2,
    p : ImVec2,
    max_error : f32
) -> ImVec2 {
    not_ported("ImBezierCubicClosestPointCasteljau isn't ported")
}

im_line_closest_point :: fn(a : ImVec2, b : ImVec2, p : ImVec2) -> ImVec2 {
    not_ported("ImLineClosestPoint isn't ported")
}

im_triangle_contains_point :: fn(a : ImVec2, b : ImVec2, c : ImVec2, p : ImVec2) -> bool {
    not_ported("ImTriangleContainsPoint isn't ported")
}

im_triangle_barycentric_coords :: fn(
    a : ImVec2,
    b : ImVec2,
    c : ImVec2,
    p : ImVec2,
    out_u : ptr[mut f32],
    out_v : ptr[mut f32],
    out_w : ptr[mut f32]
) {
    not_ported("ImTriangleBarycentricCoords isn't ported")
}

im_triangle_closest_point :: fn(a : ImVec2, b : ImVec2, c : ImVec2, p : ImVec2) -> ImVec2 {
    not_ported("ImTriangleClosestPoint isn't ported")
}
