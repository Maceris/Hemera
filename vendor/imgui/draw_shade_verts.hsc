package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section Helpers ShadeVertsXXX functions
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_SHADE_VERTS_PORTED :: false

// [SECTION] Helpers ShadeVertsXXX functions

// Generic linear color gradient, write to RGB fields, leave A untouched.
shade_verts_linear_color_gradient_keep_alpha :: fn(
    draw_list : ptr[mut ImDrawList],
    vert_start_idx : i32,
    vert_end_idx : i32,
    gradient_p0 : ImVec2,
    gradient_p1 : ImVec2,
    col0 : u32,
    col1 : u32
) {
    not_ported("ShadeVertsLinearColorGradientKeepAlpha isn't ported")
}

// Distribute UV over (a, b) rectangle
shade_verts_linear_uv :: fn(
    draw_list : ptr[mut ImDrawList],
    vert_start_idx : i32,
    vert_end_idx : i32,
    a : ImVec2,
    b : ImVec2,
    uv_a : ImVec2,
    uv_b : ImVec2,
    clamp : bool
) {
    not_ported("ShadeVertsLinearUV isn't ported")
}

shade_verts_transform_pos :: fn(
    draw_list : ptr[mut ImDrawList],
    vert_start_idx : i32,
    vert_end_idx : i32,
    pivot_in : ImVec2,
    cos_a : f32,
    sin_a : f32,
    pivot_out : ImVec2
) {
    not_ported("ShadeVertsTransformPos isn't ported")
}
