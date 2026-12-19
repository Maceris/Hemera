package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section Helpers ShadeVertsXXX functions
 * : its functions.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_SHADE_VERTS_PORTED :: true

// [SECTION] Helpers ShadeVertsXXX functions

/**
 * ShadeVertsLinearColorGradientKeepAlpha: generic linear color gradient, write to RGB fields, leave A untouched.
 *
 * @param vert_start_idx The first vertex shaded, an index into the list's vertex buffer.
 * @param vert_end_idx Past the last; vertices outside the buffer are left alone.
 * @param gradient_p0 Where the gradient is col0, in pixels; it's col0 before.
 * @param gradient_p1 Where it's col1, and after; not gradient_p0.
 */
shade_verts_linear_color_gradient_keep_alpha :: fn(
    draw_list : ptr[mut ImDrawList],
    vert_start_idx : i32,
    vert_end_idx : i32,
    gradient_p0 : ImVec2,
    gradient_p1 : ImVec2,
    col0 : u32,
    col1 : u32
) {
    gradient_extent :: f32.[gradient_p1.x - gradient_p0.x, gradient_p1.y - gradient_p0.y]
    gradient_inv_length2 :: 1.0 / im_length_sqr(gradient_extent)
    col0_r :: cast[i32](col0 >> IM_COL32_R_SHIFT) & 0xFF
    col0_g :: cast[i32](col0 >> IM_COL32_G_SHIFT) & 0xFF
    col0_b :: cast[i32](col0 >> IM_COL32_B_SHIFT) & 0xFF
    col_delta_r :: (cast[i32](col1 >> IM_COL32_R_SHIFT) & 0xFF) - col0_r
    col_delta_g :: (cast[i32](col1 >> IM_COL32_G_SHIFT) & 0xFF) - col0_g
    col_delta_b :: (cast[i32](col1 >> IM_COL32_B_SHIFT) & 0xFF) - col0_b
    for &vert in shaded_verts(draw_list, vert_start_idx, vert_end_idx) {
        d :: im_dot(f32.[vert.pos.x - gradient_p0.x, vert.pos.y - gradient_p0.y], gradient_extent)
        t :: clamp(d * gradient_inv_length2, 0.0, 1.0)
        r :: cast[i32](cast[f32](col0_r) + cast[f32](col_delta_r) * t)
        g :: cast[i32](cast[f32](col0_g) + cast[f32](col_delta_g) * t)
        b :: cast[i32](cast[f32](col0_b) + cast[f32](col_delta_b) * t)
        vert.col = (cast[u32](r) << IM_COL32_R_SHIFT)
            | (cast[u32](g) << IM_COL32_G_SHIFT)
            | (cast[u32](b) << IM_COL32_B_SHIFT)
            | (vert.col & IM_COL32_A_MASK)
    }
}

/**
 * ShadeVertsLinearUV: distribute UV over (a, b) rectangle.
 *
 * @param vert_start_idx The first vertex given UVs, an index into the list's vertex buffer.
 * @param vert_end_idx Past the last; vertices outside the buffer are left alone.
 * @param a The rectangle's corner where the UV is uv_a, in pixels.
 * @param b The opposite corner, where it's uv_b; on a side where it's level with a, the UV is uv_a's all along.
 * @param clamp Whether UVs outside the rectangle are clamped to uv_a..uv_b.
 */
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
    size :: f32.[b.x - a.x, b.y - a.y]
    uv_size :: f32.[uv_b.x - uv_a.x, uv_b.y - uv_a.y]
    scale :: f32.[
        if size.x != 0.0 { (uv_size.x / size.x) } else { 0.0 },
        if size.y != 0.0 { (uv_size.y / size.y) } else { 0.0 }
    ]

    if clamp {
        min_uv :: f32.[min(uv_a.x, uv_b.x), min(uv_a.y, uv_b.y)]
        max_uv :: f32.[max(uv_a.x, uv_b.x), max(uv_a.y, uv_b.y)]
        for &vertex in shaded_verts(draw_list, vert_start_idx, vert_end_idx) {
            uv :: im_mul(f32.[vertex.pos.x - a.x, vertex.pos.y - a.y], scale)
            vertex.uv = f32.[clamp_uv(uv_a.x + uv.x, min_uv.x, max_uv.x), clamp_uv(uv_a.y + uv.y, min_uv.y, max_uv.y)]
        }
    }
    else {
        for &vertex in shaded_verts(draw_list, vert_start_idx, vert_end_idx) {
            uv :: im_mul(f32.[vertex.pos.x - a.x, vertex.pos.y - a.y], scale)
            vertex.uv = f32.[uv_a.x + uv.x, uv_a.y + uv.y]
        }
    }
}

/**
 * ShadeVertsTransformPos: vertices turned about pivot_in by the angle of (cos_a, sin_a), then moved so pivot_in
 * lands on pivot_out.
 *
 * @param vert_start_idx The first vertex moved, an index into the list's vertex buffer.
 * @param vert_end_idx Past the last; vertices outside the buffer are left alone.
 */
shade_verts_transform_pos :: fn(
    draw_list : ptr[mut ImDrawList],
    vert_start_idx : i32,
    vert_end_idx : i32,
    pivot_in : ImVec2,
    cos_a : f32,
    sin_a : f32,
    pivot_out : ImVec2
) {
    for &vertex in shaded_verts(draw_list, vert_start_idx, vert_end_idx) {
        rotated :: im_rotate(f32.[vertex.pos.x - pivot_in.x, vertex.pos.y - pivot_in.y], cos_a, sin_a)
        vertex.pos = f32.[rotated.x + pivot_out.x, rotated.y + pivot_out.y]
    }
}

/**
 * The vertices from vert_start_idx to before vert_end_idx, which upstream walks with pointers unchecked; the range is
 * kept within the buffer here.
 */
shaded_verts :: fn(draw_list : ptr[mut ImDrawList], vert_start_idx : i32, vert_end_idx : i32) -> mut ImDrawVert[] {
    count :: draw_list.vtx_buffer.count
    start :: min(cast[usize](max(vert_start_idx, 0)), count)
    end :: clamp(cast[usize](max(vert_end_idx, 0)), start, count)
    vtx : mut ImDrawVert[] = draw_list.vtx_buffer
    // Bounds: start <= end <= count, by the clamps above
    if end > vtx.count || start > end {
        return vtx[0..<0]
    }
    return vtx[start..<end]
}

/** ImClamp() for ShadeVertsLinearUV(), whose clamp parameter hides the builtin. */
clamp_uv :: fn(v : f32, mn : f32, mx : f32) -> f32 {
    return clamp(v, mn, mx)
}
