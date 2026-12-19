package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import canvas from "std:canvas"
import fonts from "std:fonts"
import math from "std:math"
import unicode from "std:unicode"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp, the parts a window, Text and Button draw with: ImDrawList's commands and clip rectangles, the
 * primitive writers, anti-aliased polylines and convex fills as upstream tessellates them, the fast arc table, and
 * rectangles; and ImFontAtlas and ImFont, cut down to one font at one size.
 *
 * Upstream writes through raw cursors (_VtxWritePtr, _IdxWritePtr) into memory PrimReserve made; here the cursors are
 * indexes, and each write is bounds checked (put_vtx, put_tri), since the compiler can't see that PrimReserve reserved
 * enough. The atlas holds the printable ASCII glyphs, baked once into an alpha8 texture with the white pixel and the
 * line texture _AddPolyline samples: upstream rasterizes with stb_truetype or FreeType and grows its atlas as glyphs
 * are asked for; here std/fonts reads the outlines and std/canvas rasterizes them, so far all up front. Growing as
 * upstream does will keep a std/fonts KeptFont in the atlas to bake from later.
 */

// [SECTION] Style functions

/** StyleColorsDark, for the colours the spike uses. */
style_colors_dark :: fn(style : ptr[mut ImGuiStyle]) {
    style.colors[cast[usize](ImGuiCol.Text)] = f32.[1.00, 1.00, 1.00, 1.00]
    style.colors[cast[usize](ImGuiCol.WindowBg)] = f32.[0.15, 0.15, 0.15, 1.00]
    style.colors[cast[usize](ImGuiCol.Border)] = f32.[0.43, 0.43, 0.50, 0.50]
    style.colors[cast[usize](ImGuiCol.BorderShadow)] = f32.[0.00, 0.00, 0.00, 0.00]
    style.colors[cast[usize](ImGuiCol.TitleBg)] = f32.[0.04, 0.04, 0.04, 1.00]
    style.colors[cast[usize](ImGuiCol.TitleBgActive)] = f32.[0.16, 0.29, 0.48, 1.00]
    style.colors[cast[usize](ImGuiCol.TitleBgCollapsed)] = f32.[0.00, 0.00, 0.00, 0.51]
    style.colors[cast[usize](ImGuiCol.Button)] = f32.[0.26, 0.59, 0.98, 0.40]
    style.colors[cast[usize](ImGuiCol.ButtonHovered)] = f32.[0.26, 0.59, 0.98, 1.00]
    style.colors[cast[usize](ImGuiCol.ButtonActive)] = f32.[0.06, 0.53, 0.98, 1.00]
}

// [SECTION] ImDrawList

/** ImDrawListSharedData(): the arc table. */
make_draw_list_shared_data :: fn() -> ImDrawListSharedData {
    data := ImDrawListSharedData.{}
    for i in 0..<IM_DRAWLIST_ARCFAST_TABLE_SIZE {
        a :: (cast[f32](i) * 2 * IM_PI) / cast[f32](IM_DRAWLIST_ARCFAST_TABLE_SIZE)
        data.arc_fast_vtx[i] = f32.[math.cos(a), math.sin(a)]
    }
    return data
}

/** Give back a shared data's scratch. */
free_draw_list_shared_data :: fn(data : ptr[mut ImDrawListSharedData]) {
    array_free(&data.temp_normals)
    array_free(&data.temp_lengths)
}

/** ImDrawListSharedData::SetCircleTessellationMaxError. */
draw_list_shared_data_set_circle_tessellation_max_error :: fn(data : ptr[mut ImDrawListSharedData], max_error : f32) {
    if data.circle_tessellation_max_error == max_error {
        return void
    }
    assert(max_error > 0, "a circle's error has to be more than nothing")
    data.circle_tessellation_max_error = max_error
    for i in 0..<data.circle_segment_counts.count {
        data.circle_segment_counts[i] = if i > 0 {
            cast[u8](im_drawlist_circle_auto_segment_calc(cast[f32](i), max_error))
        }
        else {
            cast[u8](IM_DRAWLIST_ARCFAST_SAMPLE_MAX)
        }
    }
    data.arc_fast_radius_cutoff = im_drawlist_circle_auto_segment_calc_r(
        cast[f32](IM_DRAWLIST_ARCFAST_SAMPLE_MAX),
        max_error
    )
}

/** _ResetForNewFrame: empty, keeping memory, with one command ready. */
draw_list_reset_for_new_frame :: fn(dl : ptr[mut ImDrawList]) {
    array_reset(&dl.cmd_buffer)
    array_reset(&dl.idx_buffer)
    array_reset(&dl.vtx_buffer)
    dl.flags = dl.data.initial_flags
    dl.cmd_header = ImDrawCmd.{}
    dl.vtx_current_idx = 0
    dl.vtx_write_ptr = 0
    dl.idx_write_ptr = 0
    array_reset(&dl.clip_rect_stack)
    array_reset(&dl.texture_stack)
    array_reset(&dl.path)
    array_add(&dl.cmd_buffer, ImDrawCmd.{})
}

/** Give back a draw list's buffers. */
free_draw_list :: fn(dl : ptr[mut ImDrawList]) {
    array_free(&dl.cmd_buffer)
    array_free(&dl.idx_buffer)
    array_free(&dl.vtx_buffer)
    array_free(&dl.clip_rect_stack)
    array_free(&dl.texture_stack)
    array_free(&dl.path)
}

/** AddDrawCmd. */
draw_list_add_draw_cmd :: fn(dl : ptr[mut ImDrawList]) {
    cmd := ImDrawCmd.{
        clip_rect = dl.cmd_header.clip_rect,
        texture = dl.cmd_header.texture,
        vtx_offset = dl.cmd_header.vtx_offset,
        idx_offset = cast[u32](dl.idx_buffer.count),
    }
    assert(
        cmd.clip_rect.x <= cmd.clip_rect.z && cmd.clip_rect.y <= cmd.clip_rect.w,
        "a clip rectangle the right way round"
    )
    array_add(&dl.cmd_buffer, cmd)
}

/**
 * The last command, which shapes are added to.
 *
 * Upstream reads CmdBuffer.Data[CmdBuffer.Size - 1] and relies on there always being one; that's an invariant of the
 * list, which the bounds prover can't see, so it's asserted.
 */
current_cmd :: fn(dl : ptr[mut ImDrawList]) -> ptr[mut ImDrawCmd] {
    count :: dl.cmd_buffer.count
    // Bounds: a draw list always has a command, which is the list's invariant, not something the checks can see
    assert(count > 0, "a draw list always has a command")
    return &dl.cmd_buffer[count - 1]
}

/** The command before the last, when there is one. */
previous_cmd :: fn(dl : ptr[mut ImDrawList]) -> ptr[mut ImDrawCmd]? {
    count :: dl.cmd_buffer.count
    if count < 2 {
        return null
    }
    return &dl.cmd_buffer[count - 2]
}

/** _PopUnusedDrawCmd: drop empty commands at the end, before rendering. */
draw_list_pop_unused_draw_cmd :: fn(dl : ptr[mut ImDrawList]) {
    loop {
        if current_cmd(dl).elem_count != 0 {
            return void
        }
        _ = runtime.pop(&dl.cmd_buffer)
    }
    while dl.cmd_buffer.count > 0
}

/** ImDrawCmd_HeaderCompare == 0: the same clip rectangle, texture and vertex offset. */
same_header :: fn(a : ImDrawCmd, b : ImDrawCmd) -> bool {
    return a.clip_rect == b.clip_rect && a.texture == b.texture && a.vtx_offset == b.vtx_offset
}

/** _OnChangedClipRect. */
draw_list_on_changed_clip_rect :: fn(dl : ptr[mut ImDrawList]) {
    curr :: current_cmd(dl)
    if curr.elem_count != 0 && curr.clip_rect != dl.cmd_header.clip_rect {
        draw_list_add_draw_cmd(dl)
        return void
    }
    match previous_cmd(dl) {
        case Some(prev) => {
            if curr.elem_count == 0
                && same_header(dl.cmd_header, prev^)
                && prev.idx_offset + prev.elem_count == curr.idx_offset {
                _ = runtime.pop(&dl.cmd_buffer)
                return void
            }
        }
        case None => {}
    }
    curr.clip_rect = dl.cmd_header.clip_rect
}

/** _OnChangedTexture. */
draw_list_on_changed_texture :: fn(dl : ptr[mut ImDrawList]) {
    curr :: current_cmd(dl)
    if curr.elem_count != 0 && curr.texture != dl.cmd_header.texture {
        draw_list_add_draw_cmd(dl)
        return void
    }
    match previous_cmd(dl) {
        case Some(prev) => {
            if curr.elem_count == 0
                && same_header(dl.cmd_header, prev^)
                && prev.idx_offset + prev.elem_count == curr.idx_offset {
                _ = runtime.pop(&dl.cmd_buffer)
                return void
            }
        }
        case None => {}
    }
    curr.texture = dl.cmd_header.texture
}

/** _CalcCircleAutoSegmentCount. */
draw_list_calc_circle_auto_segment_count :: fn(dl : ptr[ImDrawList], radius_in : f32) -> i32 {
    radius :: radius_in * dl.inv_fringe_scale
    radius_idx :: cast[i64](radius + 0.999)
    counts :: dl.data.circle_segment_counts
    if radius_idx >= 0 && radius_idx < cast[i64](counts.count) {
        return cast[i32](counts[cast[usize](radius_idx)])
    }
    return im_drawlist_circle_auto_segment_calc(radius, dl.data.circle_tessellation_max_error)
}

/** PushClipRect: clip what's drawn to a rectangle, within the one in force when intersecting. */
draw_list_push_clip_rect :: fn(
    dl : ptr[mut ImDrawList],
    cr_min : ImVec2,
    cr_max : ImVec2,
    intersect_with_current : bool = false
) {
    cr := f32.[cr_min.x, cr_min.y, cr_max.x, cr_max.y]
    if intersect_with_current {
        current :: dl.cmd_header.clip_rect
        if cr.x < current.x {
            cr.x = current.x
        }
        if cr.y < current.y {
            cr.y = current.y
        }
        if cr.z > current.z {
            cr.z = current.z
        }
        if cr.w > current.w {
            cr.w = current.w
        }
    }
    cr.z = max(cr.x, cr.z)
    cr.w = max(cr.y, cr.w)
    array_add(&dl.clip_rect_stack, cr)
    dl.cmd_header.clip_rect = cr
    draw_list_on_changed_clip_rect(dl)
}

/** PushClipRectFullScreen. */
draw_list_push_clip_rect_full_screen :: fn(dl : ptr[mut ImDrawList]) {
    full :: dl.data.clip_rect_fullscreen
    draw_list_push_clip_rect(dl, full.xy, full.zw)
}

/** PopClipRect. */
draw_list_pop_clip_rect :: fn(dl : ptr[mut ImDrawList]) {
    _ = runtime.pop(&dl.clip_rect_stack)
    count :: dl.clip_rect_stack.count
    dl.cmd_header.clip_rect = if count == 0 { dl.data.clip_rect_fullscreen } else { dl.clip_rect_stack[count - 1] }
    draw_list_on_changed_clip_rect(dl)
}

/** PushTexture. */
draw_list_push_texture :: fn(dl : ptr[mut ImDrawList], texture : ImTextureID) {
    array_add(&dl.texture_stack, texture)
    dl.cmd_header.texture = texture
    draw_list_on_changed_texture(dl)
}

/** PopTexture. */
draw_list_pop_texture :: fn(dl : ptr[mut ImDrawList]) {
    _ = runtime.pop(&dl.texture_stack)
    count :: dl.texture_stack.count
    dl.cmd_header.texture = if count == 0 { cast[ImTextureID](0) } else { dl.texture_stack[count - 1] }
    draw_list_on_changed_texture(dl)
}

/**
 * Grow an array to a count, doubling its capacity when it has to grow, as ImVector::resize does through
 * _grow_capacity. array_resize alone grows to exactly what's asked, which would copy the whole buffer on every
 * shape.
 */
grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    if count > array.capacity {
        array_reserve(array, max(count, array.capacity * 2))
    }
    array_resize(array, count)
}

/** PrimReserve: room for idx_count indexes and vtx_count vertices, counted into the last command. */
draw_list_prim_reserve :: fn(dl : ptr[mut ImDrawList], idx_count : usize, vtx_count : usize) {
    current_cmd(dl).elem_count += cast[u32](idx_count)
    vtx_old :: dl.vtx_buffer.count
    grow_to(&dl.vtx_buffer, vtx_old + vtx_count)
    dl.vtx_write_ptr = vtx_old
    idx_old :: dl.idx_buffer.count
    grow_to(&dl.idx_buffer, idx_old + idx_count)
    dl.idx_write_ptr = idx_old
}

/** PrimUnreserve: give back what the last PrimReserve didn't use. */
draw_list_prim_unreserve :: fn(dl : ptr[mut ImDrawList], idx_count : usize, vtx_count : usize) {
    current_cmd(dl).elem_count -= cast[u32](idx_count)
    array_resize(&dl.vtx_buffer, dl.vtx_buffer.count - vtx_count)
    array_resize(&dl.idx_buffer, dl.idx_buffer.count - idx_count)
}

/**
 * IM_APPEND_VTX. Upstream writes through _VtxWritePtr with no check, trusting PrimReserve's count; the compiler can't
 * prove that, so the write is checked, and one past what was reserved is dropped rather than written.
 */
put_vtx :: fn(dl : ptr[mut ImDrawList], x : f32, y : f32, uv : ImVec2, col : u32) {
    at :: dl.vtx_write_ptr
    // Bounds: PrimReserve reserved it, which its caller knows but this function can't be told
    if at < dl.vtx_buffer.count {
        dl.vtx_buffer[at] = ImDrawVert.{pos = f32.[x, y], uv = uv, col = col}
    }
    dl.vtx_write_ptr = at + 1
    dl.vtx_current_idx += 1
}

/** IM_APPEND_TRI, checked as put_vtx is. */
put_tri :: fn(dl : ptr[mut ImDrawList], a : u32, b : u32, c : u32) {
    at :: dl.idx_write_ptr
    indexes : mut ImDrawIdx[] = dl.idx_buffer
    // Bounds: PrimReserve reserved them, as put_vtx's vertex
    if at < indexes.count && at + 2 < indexes.count {
        indexes[at] = cast[ImDrawIdx](a)
        indexes[at + 1] = cast[ImDrawIdx](b)
        indexes[at + 2] = cast[ImDrawIdx](c)
    }
    dl.idx_write_ptr = at + 3
}

/** PrimRect: an axis-aligned rectangle, after PrimReserve(6, 4). */
draw_list_prim_rect :: fn(dl : ptr[mut ImDrawList], a : ImVec2, c : ImVec2, col : u32) {
    uv :: dl.data.tex_uv_white_pixel
    idx :: dl.vtx_current_idx
    put_tri(dl, idx, idx + 1, idx + 2)
    put_tri(dl, idx, idx + 2, idx + 3)
    put_vtx(dl, a.x, a.y, uv, col)
    put_vtx(dl, c.x, a.y, uv, col)
    put_vtx(dl, c.x, c.y, uv, col)
    put_vtx(dl, a.x, c.y, uv, col)
}

/** PrimRectUV: a textured rectangle, after PrimReserve(6, 4). */
draw_list_prim_rect_uv :: fn(
    dl : ptr[mut ImDrawList],
    a : ImVec2,
    c : ImVec2,
    uv_a : ImVec2,
    uv_c : ImVec2,
    col : u32
) {
    idx :: dl.vtx_current_idx
    put_tri(dl, idx, idx + 1, idx + 2)
    put_tri(dl, idx, idx + 2, idx + 3)
    put_vtx(dl, a.x, a.y, uv_a, col)
    put_vtx(dl, c.x, a.y, f32.[uv_c.x, uv_a.y], col)
    put_vtx(dl, c.x, c.y, uv_c, col)
    put_vtx(dl, a.x, c.y, f32.[uv_a.x, uv_c.y], col)
}

/** _CalculateCenterBiasedOffset. */
draw_list_calculate_center_biased_offset :: fn(dl : ptr[ImDrawList], thickness : f32) -> f32 {
    screen_thickness :: thickness * dl.inv_fringe_scale
    s_thickness :: cast[i32](screen_thickness)
    return (cast[f32](s_thickness / 2) + cast[f32](s_thickness & 1) * (screen_thickness - cast[f32](s_thickness)))
        * dl.fringe_scale
}

/** IM_HAS_ROUNDING: whether a radius is worth rounding with. */
im_has_rounding :: fn(dl : ptr[ImDrawList], radius : f32) -> bool {
    return radius >= 0.25 * dl.fringe_scale
}

IM_POLYLINE_MITER_ANGLE_LIMIT : f32 : -0.9999619
IM_POLYLINE_MITER_LIMIT : f32 : 4.0
IM_POLYLINE_CONVEX_POLY_MAX_BEVELS :: 2

/** ImAlphaMultiply: a colour with its alpha scaled, alpha_mul from 0 to 1. */
im_alpha_multiply :: fn(col : u32, alpha_mul : f32) -> u32 {
    a :: cast[u32](cast[f32]((col & IM_COL32_A_MASK) >> 24) * alpha_mul)
    return (col & ~IM_COL32_A_MASK) | (a << 24)
}

/** What _SelectLineTexture gives. */
LineTexture :: struct {
    uv0 : ImVec2,
    uv1 : ImVec2,
    fringe : f32,
}

/**
 * _SelectLineTexture: the baked line texture for a thickness, and the fringe that scales it to the line.
 *
 * Upstream gives its three results through out-pointers; a struct does here.
 */
draw_list_select_line_texture :: fn(dl : ptr[ImDrawList], screen_thickness : f32, flags : ImDrawFlags) -> LineTexture {
    if (flags & ImDrawFlags_AALines) == 0 {
        white :: dl.data.tex_uv_white_pixel
        return LineTexture.{uv0 = white, uv1 = white, fringe = 0}
    }
    texture_idx := cast[usize](IM_DRAWLIST_TEX_LINES_WIDTH_MAX - 1)
    if screen_thickness <= cast[f32](IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH) {
        texture_idx = cast[usize]((screen_thickness - 1) * IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT + 0.5)
            + (IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1)
    }
    else if screen_thickness < cast[f32](IM_DRAWLIST_TEX_LINES_WIDTH_MAX) - 1.5 {
        texture_idx = cast[usize](screen_thickness + 0.5)
    }
    // Bounds: upstream's branches keep it in range from screen_thickness >= 1, which isn't followed through the casts
    if texture_idx >= DRAWLIST_TEX_LINES_COUNT {
        texture_idx = DRAWLIST_TEX_LINES_COUNT - 1
    }
    tex_uvs :: dl.data.tex_uv_lines[texture_idx]
    return LineTexture.{
        uv0 = f32.[tex_uvs.x, tex_uvs.z],
        uv1 = f32.[tex_uvs.y, tex_uvs.z],
        fringe = dl.fringe_scale * screen_thickness * tex_uvs.w,
    }
}

/** _GetStrokePos: the stroke position in flags, or a default when they have none. */
get_stroke_pos :: fn(flags : ImDrawFlags, default : ImDrawFlags) -> ImDrawFlags {
    stroke :: flags & ImDrawFlags_StrokeMask_
    return if stroke != 0 { stroke } else { default }
}

/** Scratch of normals and squared lengths for n points: leaves both of the shared data's arrays n long. */
temp_buffers :: fn(data : ptr[mut ImDrawListSharedData], n : usize) {
    grow_to(&data.temp_normals, n)
    grow_to(&data.temp_lengths, n)
}

/**
 * _AddPolyline: a stroke along points, anti-aliased through the baked line texture, joined by miters or clipped
 * bevels, and capped or closed.
 *
 * @param points The path, in pixels; fewer than 2 draw nothing.
 * @param col_in Its colour.
 * @param thickness_in In pixels; under one pixel, the line is drawn one pixel wide and fainter.
 * @param max_inner_offset How far inside the path the stroke may reach, FLT_MAX for any; rectangles limit it so a
 *     thick border doesn't fold over.
 */
draw_list_add_polyline_internal :: fn(
    dl : ptr[mut ImDrawList],
    points : ImVec2[],
    col_in : u32,
    thickness_in : f32,
    flags_in : ImDrawFlags,
    max_inner_offset : f32
) {
    points_count :: points.count
    if points_count < 2 || (col_in & IM_COL32_A_MASK) == 0 {
        return void
    }
    col := col_in
    thickness := thickness_in
    screen_thickness := thickness * dl.inv_fringe_scale
    if screen_thickness < 1 {
        if screen_thickness < 1.0 / 255.0 {
            return void
        }
        col = im_alpha_multiply(col, screen_thickness)
        screen_thickness = 1
        thickness = dl.fringe_scale
    }
    flags := flags_in | dl.flags
    if (flags & ImDrawFlags_InvalidMask_) != 0 {
        log_error("Incorrect parameter. Did you swap 'thickness' and 'flags'?")
        return void
    }

    // Normals and squared lengths of each segment
    data :: dl.data
    // Upstream points normals and sqr_lengths into one temp buffer; temp_buffers leaves both points_count long
    temp_buffers(data, points_count)
    normals :: data.temp_normals[0..<points_count]
    sqr_lengths :: data.temp_lengths[0..<points_count]
    last :: points_count - 1
    for i in 0..<last {
        d :: points[i + 1] - points[i]
        d2 :: d.x * d.x + d.y * d.y
        inv_len :: if d2 > 0 { im_rsqrt(d2) } else { 0.0 }
        normals[i] = f32.[-d.y * inv_len, d.x * inv_len]
        sqr_lengths[i] = d2
    }
    if (flags & ImDrawFlags_Closed) != 0 {
        d :: points[0] - points[last]
        d2 :: d.x * d.x + d.y * d.y
        inv_len :: if d2 > 0 { im_rsqrt(d2) } else { 0.0 }
        normals[last] = f32.[-d.y * inv_len, d.x * inv_len]
        sqr_lengths[last] = d2
    }
    else {
        normals[last] = normals[last - 1]
        sqr_lengths[last] = 0
    }

    texture :: draw_list_select_line_texture(dl, screen_thickness, flags)
    uv0 := texture.uv0
    uv1 := texture.uv1
    fringe :: texture.fringe
    col_trans :: col & ~IM_COL32_A_MASK

    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeCenter)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        flags = (flags | ImDrawFlags_JoinMiter) & ~ImDrawFlags_AALineEnds
    }
    closed :: (flags & ImDrawFlags_Closed) != 0
    miters_only :: (flags & ImDrawFlags_JoinMiter) != 0
    miter_distance_limit_sqr :: IM_POLYLINE_MITER_LIMIT * IM_POLYLINE_MITER_LIMIT

    thickness0 := (thickness + fringe) * 0.5
    if stroke_pos == ImDrawFlags_StrokeOutside {
        thickness0 = thickness + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        thickness0 = draw_list_calculate_center_biased_offset(dl, thickness) + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeInside {
        thickness0 = fringe * 0.5
    }
    thickness1 := (thickness + fringe) - thickness0

    max_verts_per_point :: if miters_only { cast[usize](2) } else { cast[usize](4) }
    max_tris_per_point :: if miters_only { cast[usize](2) } else { cast[usize](5) }
    vtx_count :: if closed {
        points_count * max_verts_per_point + 2
    }
    else {
        (points_count - 2) * max_verts_per_point + 4 * 2
    }
    idx_count :: if closed {
        (points_count * max_tris_per_point + 2) * 3
    }
    else {
        ((points_count - 2) * max_tris_per_point + 2 + 2 * 2) * 3
    }
    draw_list_prim_reserve(dl, idx_count, vtx_count)

    ratio :: thickness0 / (thickness0 + thickness1)
    uv2 :: f32.[uv0.x + (uv1.x - uv0.x) * ratio, uv0.y]
    if thickness1 > max_inner_offset {
        thickness1 = max_inner_offset
        s :: (thickness0 + thickness1) / (thickness + fringe)
        du :: uv1.x - uv0.x
        uv1.x = uv0.x + du * s
    }

    half_aa :: dl.fringe_scale * 0.5
    use_aa_ends :: (flags & (ImDrawFlags_AALines | ImDrawFlags_AALineEnds))
        == (ImDrawFlags_AALines | ImDrawFlags_AALineEnds)
    first_vtx_offset :: dl.vtx_write_ptr
    base_idx := dl.vtx_current_idx

    p1 : ImVec2
    n1 : ImVec2
    len_sqr1 : f32
    point_idx := cast[usize](0)
    point_end := points_count
    if !closed {
        // Start cap
        point_idx += 1
        point_end -= 1
        p1 = points[0]
        n1 = normals[0]
        len_sqr1 = sqr_lengths[0]
        dir :: f32.[n1.y, -n1.x]
        if (flags & ImDrawFlags_CapSquare) != 0 {
            p1 -= dir * thickness * 0.5
        }
        if !use_aa_ends {
            base_idx = dl.vtx_current_idx
            put_vtx(dl, p1.x - n1.x * thickness0, p1.y - n1.y * thickness0, uv0, col)
            put_vtx(dl, p1.x + n1.x * thickness1, p1.y + n1.y * thickness1, uv1, col)
        }
        else {
            pa :: p1 - dir * half_aa
            pb :: p1 + dir * half_aa
            base_idx = dl.vtx_current_idx
            put_vtx(dl, pa.x - n1.x * thickness0, pa.y - n1.y * thickness0, uv0, col_trans)
            put_vtx(dl, pa.x + n1.x * thickness1, pa.y + n1.y * thickness1, uv1, col_trans)
            next_base_idx :: dl.vtx_current_idx
            put_vtx(dl, pb.x - n1.x * thickness0, pb.y - n1.y * thickness0, uv0, col)
            put_vtx(dl, pb.x + n1.x * thickness1, pb.y + n1.y * thickness1, uv1, col)
            put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
            put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
            base_idx = next_base_idx
        }
    }
    else {
        // Wrap around segment, filled in at the end
        p1 = points[last]
        n1 = normals[last]
        len_sqr1 = sqr_lengths[last]
        base_idx = dl.vtx_current_idx
        put_vtx(dl, 0, 0, uv0, col)
        put_vtx(dl, 0, 0, uv1, col)
    }

    if miters_only {
        loop {
            n0 :: n1
            p1 = points[point_idx]
            n1 = normals[point_idx]
            cos_theta :: n0.x * n1.x + n0.y * n1.y
            cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta)
            miter_scale_factor :: min(1.0 / (1.0 + cos_theta_clamped), 1000.0)
            miter_offset :: (n0 + n1) * miter_scale_factor
            next_base_idx :: dl.vtx_current_idx
            put_vtx(dl, p1.x - miter_offset.x * thickness0, p1.y - miter_offset.y * thickness0, uv0, col)
            put_vtx(dl, p1.x + miter_offset.x * thickness1, p1.y + miter_offset.y * thickness1, uv1, col)
            put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
            put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
            base_idx = next_base_idx
            point_idx += 1
        }
        while point_idx < point_end
    }
    else {
        loop {
            n0 :: n1
            len_sqr0 :: len_sqr1
            p1 = points[point_idx]
            n1 = normals[point_idx]
            len_sqr1 = sqr_lengths[point_idx]
            cos_theta :: n0.x * n1.x + n0.y * n1.y
            sin_theta :: n0.y * n1.x - n0.x * n1.y
            cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta)
            miter_scale_factor :: min(1.0 / (1.0 + cos_theta_clamped), 1000.0)
            miter_offset := (n0 + n1) * miter_scale_factor
            miter_distance_sqr :: miter_offset.x * miter_offset.x + miter_offset.y * miter_offset.y
            if miter_distance_sqr > miter_distance_limit_sqr {
                // Clipped bevel
                ref_thickness :: if sin_theta < 0 { thickness1 } else { thickness0 }
                ref_thickness_sqr :: ref_thickness * ref_thickness
                limit_sqr :: max(max(len_sqr0, len_sqr1), ref_thickness_sqr)
                ref_miter_dist_sqr :: miter_distance_sqr * ref_thickness_sqr
                if ref_miter_dist_sqr > limit_sqr {
                    miter_offset *= intrinsics.square_root(limit_sqr / ref_miter_dist_sqr)
                }
                bn := n0 + n1
                bn_d2 :: bn.x * bn.x + bn.y * bn.y
                if bn_d2 > 0 {
                    bn *= im_rsqrt(bn_d2)
                }
                side_offset :: ((n0.x * bn.x + n0.y * bn.y) - 1.0) / (n0.y * bn.x - n0.x * bn.y)
                sd :: f32.[bn.y * side_offset, -bn.x * side_offset]
                if sin_theta < 0 {
                    put_vtx(dl, p1.x - (bn.x + sd.x) * thickness0, p1.y - (bn.y + sd.y) * thickness0, uv0, col)
                    put_vtx(dl, p1.x, p1.y, uv2, col)
                    next_base_idx :: dl.vtx_current_idx
                    put_vtx(dl, p1.x - (bn.x - sd.x) * thickness0, p1.y - (bn.y - sd.y) * thickness0, uv0, col)
                    put_vtx(dl, p1.x + miter_offset.x * thickness1, p1.y + miter_offset.y * thickness1, uv1, col)
                    put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 5)
                    put_tri(dl, base_idx + 0, base_idx + 5, base_idx + 1)
                    put_tri(dl, base_idx + 3, base_idx + 5, base_idx + 2)
                    put_tri(dl, base_idx + 3, base_idx + 2, base_idx + 4)
                    put_tri(dl, base_idx + 3, base_idx + 4, base_idx + 5)
                    base_idx = next_base_idx
                }
                else {
                    put_vtx(dl, p1.x + (bn.x + sd.x) * thickness1, p1.y + (bn.y + sd.y) * thickness1, uv1, col)
                    put_vtx(dl, p1.x, p1.y, uv2, col)
                    next_base_idx :: dl.vtx_current_idx
                    put_vtx(dl, p1.x - miter_offset.x * thickness0, p1.y - miter_offset.y * thickness0, uv0, col)
                    put_vtx(dl, p1.x + (bn.x - sd.x) * thickness1, p1.y + (bn.y - sd.y) * thickness1, uv1, col)
                    put_tri(dl, base_idx + 0, base_idx + 4, base_idx + 2)
                    put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 1)
                    put_tri(dl, base_idx + 3, base_idx + 2, base_idx + 4)
                    put_tri(dl, base_idx + 3, base_idx + 4, base_idx + 5)
                    put_tri(dl, base_idx + 3, base_idx + 5, base_idx + 2)
                    base_idx = next_base_idx
                }
            }
            else {
                // Miter
                next_base_idx :: dl.vtx_current_idx
                put_vtx(dl, p1.x - miter_offset.x * thickness0, p1.y - miter_offset.y * thickness0, uv0, col)
                put_vtx(dl, p1.x + miter_offset.x * thickness1, p1.y + miter_offset.y * thickness1, uv1, col)
                put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
                put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
                base_idx = next_base_idx
            }
            point_idx += 1
        }
        while point_idx < point_end
    }

    if !closed {
        // End cap
        p1 = points[last]
        n1 = normals[last]
        dir :: f32.[n1.y, -n1.x]
        if (flags & ImDrawFlags_CapSquare) != 0 {
            p1 += dir * thickness * 0.5
        }
        if !use_aa_ends {
            put_vtx(dl, p1.x - n1.x * thickness0, p1.y - n1.y * thickness0, uv0, col)
            put_vtx(dl, p1.x + n1.x * thickness1, p1.y + n1.y * thickness1, uv1, col)
            put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
            put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
        }
        else {
            pa :: p1 - dir * half_aa
            pb :: p1 + dir * half_aa
            next_base_idx :: dl.vtx_current_idx
            put_vtx(dl, pa.x - n1.x * thickness0, pa.y - n1.y * thickness0, uv0, col)
            put_vtx(dl, pa.x + n1.x * thickness1, pa.y + n1.y * thickness1, uv1, col)
            put_vtx(dl, pb.x - n1.x * thickness0, pb.y - n1.y * thickness0, uv0, col_trans)
            put_vtx(dl, pb.x + n1.x * thickness1, pb.y + n1.y * thickness1, uv1, col_trans)
            put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
            put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
            base_idx = next_base_idx
            put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
            put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
        }
    }
    else {
        // Connect the path: the wrap-around pair is the last pair written
        source :: cast[usize](dl.cmd_header.vtx_offset) + cast[usize](base_idx)
        vtx : mut ImDrawVert[] = dl.vtx_buffer
        if source < vtx.count
            && source + 1 < vtx.count
            && first_vtx_offset < vtx.count
            && first_vtx_offset + 1 < vtx.count {
            vtx[first_vtx_offset] = vtx[source]
            vtx[first_vtx_offset + 1] = vtx[source + 1]
        }
    }

    // Give back what wasn't used
    draw_list_prim_unreserve(
        dl,
        dl.idx_buffer.count - min(dl.idx_write_ptr, dl.idx_buffer.count),
        dl.vtx_buffer.count - min(dl.vtx_write_ptr, dl.vtx_buffer.count)
    )
}

/**
 * AddConvexPolyFilled: a convex polygon, clockwise, filled, with an anti-aliased fringe when AAFill is on.
 *
 * @param points Its corners, clockwise; fewer than 3 draw nothing.
 */
draw_list_add_convex_poly_filled :: fn(
    dl : ptr[mut ImDrawList],
    points : ImVec2[],
    col : u32,
    flags_in : ImDrawFlags = ImDrawFlags_None
) {
    points_count :: points.count
    if points_count < 3 || (col & IM_COL32_A_MASK) == 0 {
        return void
    }
    uv :: dl.data.tex_uv_white_pixel
    flags :: flags_in | dl.flags
    if (flags & ImDrawFlags_AAFill) == 0 {
        // Not anti-aliased
        draw_list_prim_reserve(dl, (points_count - 2) * 3, points_count)
        base_idx :: dl.vtx_current_idx
        for p in points {
            put_vtx(dl, p.x, p.y, uv, col)
        }
        for i in cast[u32](2)..<cast[u32](points_count) {
            put_tri(dl, base_idx, base_idx + i - 1, base_idx + i)
        }
        return void
    }

    half_aa :: dl.fringe_scale * 0.5
    col_trans :: col & ~IM_COL32_A_MASK
    miters_only :: (flags & ImDrawFlags_JoinMiter) != 0
    miter_distance_limit_sqr :: IM_POLYLINE_MITER_LIMIT * IM_POLYLINE_MITER_LIMIT
    idx_count :: ((points_count - 2) + points_count * 2 + IM_POLYLINE_CONVEX_POLY_MAX_BEVELS) * 3
    vtx_count :: points_count * 2 + IM_POLYLINE_CONVEX_POLY_MAX_BEVELS
    draw_list_prim_reserve(dl, idx_count, vtx_count)
    start_vtx :: dl.vtx_write_ptr
    start_idx :: dl.idx_write_ptr

    data :: dl.data
    temp_buffers(data, points_count)
    temp_normals :: data.temp_normals[0..<points_count]
    temp_sqr_lengths :: data.temp_lengths[0..<points_count]
    i0 := points_count - 1
    for i1 in 0..<points_count {
        d := points[i1] - points[i0]
        d2 :: d.x * d.x + d.y * d.y
        if d2 > 0 {
            d *= im_rsqrt(d2)
        }
        temp_normals[i0] = f32.[d.y, -d.x]
        temp_sqr_lengths[i0] = d2
        i0 = i1
    }

    // Inner vertices are written in place as each corner's worked out; outer ones go after them
    vtx_inner_idx :: dl.vtx_current_idx
    inner_write := dl.vtx_write_ptr
    dl.vtx_write_ptr += points_count
    dl.vtx_current_idx += cast[u32](points_count)

    prev_outer_idx := cast[u32](0)
    bevel_count := 0
    i0 = points_count - 1
    for i1 in 0..<points_count {
        p1 :: points[i1]
        n0 :: temp_normals[i0]
        n1 :: temp_normals[i1]
        cos_theta :: n0.x * n1.x + n0.y * n1.y
        cos_theta_clamped :: max(IM_POLYLINE_MITER_ANGLE_LIMIT, cos_theta)
        miter_scale_factor :: min(1.0 / (1.0 + cos_theta_clamped), 1000.0)
        miter_offset := (n0 + n1) * miter_scale_factor
        bevel := false
        if !miters_only {
            miter_distance_sqr :: miter_offset.x * miter_offset.x + miter_offset.y * miter_offset.y
            bevel = miter_distance_sqr > miter_distance_limit_sqr
            if bevel {
                ref_thickness_sqr :: half_aa * half_aa
                limit_sqr :: max(temp_sqr_lengths[i0], temp_sqr_lengths[i1])
                ref_miter_dist_sqr :: miter_distance_sqr * ref_thickness_sqr
                if ref_miter_dist_sqr > limit_sqr {
                    miter_offset *= intrinsics.square_root(limit_sqr / ref_miter_dist_sqr)
                }
            }
        }
        miter_offset *= half_aa

        // Inner
        if inner_write < dl.vtx_buffer.count {
            dl.vtx_buffer[inner_write] = ImDrawVert.{pos = p1 - miter_offset, uv = uv, col = col}
        }
        inner_write += 1

        prev_inner_idx :: vtx_inner_idx + cast[u32](i0)
        inner_idx :: vtx_inner_idx + cast[u32](i1)
        outer_idx := dl.vtx_current_idx

        // Outer
        if bevel && bevel_count < IM_POLYLINE_CONVEX_POLY_MAX_BEVELS {
            bevel_count += 1
            put_vtx(dl, p1.x + n0.x * half_aa, p1.y + n0.y * half_aa, uv, col_trans)
            put_vtx(dl, p1.x + n1.x * half_aa, p1.y + n1.y * half_aa, uv, col_trans)
            put_tri(dl, prev_outer_idx, outer_idx, inner_idx)
            put_tri(dl, prev_outer_idx, inner_idx, prev_inner_idx)
            put_tri(dl, outer_idx, outer_idx + 1, inner_idx)
            outer_idx += 1
        }
        else {
            put_vtx(dl, p1.x + miter_offset.x, p1.y + miter_offset.y, uv, col_trans)
            put_tri(dl, prev_outer_idx, outer_idx, inner_idx)
            put_tri(dl, prev_outer_idx, inner_idx, prev_inner_idx)
        }
        prev_outer_idx = outer_idx
        i0 = i1
    }

    // Patch the first segment to wrap around
    indexes : mut ImDrawIdx[] = dl.idx_buffer
    if start_idx < indexes.count && start_idx + 3 < indexes.count {
        indexes[start_idx] = cast[ImDrawIdx](prev_outer_idx)
        indexes[start_idx + 3] = cast[ImDrawIdx](prev_outer_idx)
    }

    // The fill
    for i in cast[u32](2)..<cast[u32](points_count) {
        put_tri(dl, vtx_inner_idx, vtx_inner_idx + i - 1, vtx_inner_idx + i)
    }

    idx_used :: dl.idx_write_ptr - start_idx
    vtx_used :: dl.vtx_write_ptr - start_vtx
    assert(idx_used <= idx_count && vtx_used <= vtx_count, "no more written than reserved")
    if idx_used < idx_count || vtx_used < vtx_count {
        draw_list_prim_unreserve(dl, idx_count - idx_used, vtx_count - vtx_used)
    }
}

/** CalcCornerArcStepAndCount: the step through the arc table, and how many make a quarter circle. */
calc_corner_arc_step_and_count :: fn(segment_count : i32) -> (arc_step : i32, arc_step_count : i32) {
    quarter :: IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4
    step := clamp(IM_DRAWLIST_ARCFAST_SAMPLE_MAX / max(segment_count, 1), 1, quarter)
    count :: quarter / step
    if step * count != quarter {
        step = quarter / count
    }
    return step, count
}

/** A sample of the arc table, its index wrapped into the table. */
arc_fast_sample :: fn(data : ptr[ImDrawListSharedData], index : i32) -> ImVec2 {
    wrapped :: index %% IM_DRAWLIST_ARCFAST_SAMPLE_MAX
    return data.arc_fast_vtx[cast[usize](wrapped)]
}

/** _PathArcToFastEx: an arc from the table, from sample a_min_sample to a_max_sample. */
draw_list_path_arc_to_fast_ex :: fn(
    dl : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    a_min_sample : i32,
    a_max_sample : i32,
    a_step_in : i32
) {
    if !im_has_rounding(dl, radius) {
        array_add(&dl.path, center)
        return void
    }
    a_step := a_step_in
    if a_step <= 0 {
        a_step, _ = calc_corner_arc_step_and_count(draw_list_calc_circle_auto_segment_count(dl, radius))
    }
    else {
        a_step = clamp(a_step, 1, IM_DRAWLIST_ARCFAST_TABLE_SIZE / 4)
    }
    sample_range :: if a_max_sample > a_min_sample { a_max_sample - a_min_sample } else { a_min_sample - a_max_sample }
    a_next_step :: a_step
    extra_max_sample := false
    if a_step > 1 {
        overstep :: sample_range % a_step
        if overstep > 0 {
            extra_max_sample = true
            if sample_range > 0 {
                a_step -= (a_step - overstep) / 2
            }
        }
    }
    /*
     * Upstream resizes _Path by the samples it worked out and writes through a pointer; adding each point says the same
     * without a count to keep in step.
     */
    data :: dl.data
    if a_max_sample >= a_min_sample {
        a := a_min_sample
        loop {
            s :: arc_fast_sample(data, a)
            array_add(&dl.path, center + s * radius)
            a += a_step
            a_step = a_next_step
        }
        while a <= a_max_sample
    }
    else {
        a := a_min_sample
        loop {
            s :: arc_fast_sample(data, a)
            array_add(&dl.path, center + s * radius)
            a -= a_step
            a_step = a_next_step
        }
        while a >= a_max_sample
    }
    if extra_max_sample {
        s :: arc_fast_sample(data, a_max_sample)
        array_add(&dl.path, center + s * radius)
    }
}

/** PathArcToFast: an arc in twelfths of a circle, 0 east, 3 south, 6 west, 9 north. */
draw_list_path_arc_to_fast :: fn(
    dl : ptr[mut ImDrawList],
    center : ImVec2,
    radius : f32,
    a_min_of_12 : i32,
    a_max_of_12 : i32
) {
    if !im_has_rounding(dl, radius) {
        array_add(&dl.path, center)
        return void
    }
    draw_list_path_arc_to_fast_ex(
        dl,
        center,
        radius,
        a_min_of_12 * IM_DRAWLIST_ARCFAST_SAMPLE_MAX / 12,
        a_max_of_12 * IM_DRAWLIST_ARCFAST_SAMPLE_MAX / 12,
        0
    )
}

/** The rounding a rectangle's corners can have, at most half its side where two corners share it. */
constrain_rounding :: fn(rounding : f32, width : f32, height : f32, flags : ImDrawFlags) -> f32 {
    across_top_or_bottom :: (flags & ImDrawFlags_RoundTop) == ImDrawFlags_RoundTop
        || (flags & ImDrawFlags_RoundBottom) == ImDrawFlags_RoundBottom
    across_left_or_right :: (flags & ImDrawFlags_RoundLeft) == ImDrawFlags_RoundLeft
        || (flags & ImDrawFlags_RoundRight) == ImDrawFlags_RoundRight
    r := min(rounding, abs(width) * (if across_top_or_bottom { 0.5 } else { 1.0 }) - 1)
    r = min(r, abs(height) * (if across_left_or_right { 0.5 } else { 1.0 }) - 1)
    return r
}

/** PathRect: a rectangle's outline into the path, its corners rounded as flags say. */
draw_list_path_rect :: fn(dl : ptr[mut ImDrawList], a : ImVec2, b : ImVec2, rounding_in : f32, flags_in : ImDrawFlags) {
    rounding := rounding_in
    flags := flags_in
    rounded :: im_has_rounding(dl, rounding)
    if rounded {
        if (flags & ImDrawFlags_RoundMask_) == 0 {
            flags |= ImDrawFlags_RoundAll
        }
        rounding = constrain_rounding(rounding, b.x - a.x, b.y - a.y, flags)
    }
    if !rounded || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
        draw_list_path_line_to(dl, a)
        draw_list_path_line_to(dl, f32.[b.x, a.y])
        draw_list_path_line_to(dl, b)
        draw_list_path_line_to(dl, f32.[a.x, b.y])
        return void
    }
    rounding_tl :: if (flags & ImDrawFlags_RoundTopLeft) != 0 { rounding } else { 0.0 }
    rounding_tr :: if (flags & ImDrawFlags_RoundTopRight) != 0 { rounding } else { 0.0 }
    rounding_br :: if (flags & ImDrawFlags_RoundBottomRight) != 0 { rounding } else { 0.0 }
    rounding_bl :: if (flags & ImDrawFlags_RoundBottomLeft) != 0 { rounding } else { 0.0 }
    draw_list_path_arc_to_fast(dl, f32.[a.x + rounding_tl, a.y + rounding_tl], rounding_tl, 6, 9)
    draw_list_path_arc_to_fast(dl, f32.[b.x - rounding_tr, a.y + rounding_tr], rounding_tr, 9, 12)
    draw_list_path_arc_to_fast(dl, f32.[b.x - rounding_br, b.y - rounding_br], rounding_br, 0, 3)
    draw_list_path_arc_to_fast(dl, f32.[a.x + rounding_bl, b.y - rounding_bl], rounding_bl, 3, 6)
}

/** _AddLine: one segment, as its own quad, anti-aliased through the line texture. */
draw_list_add_line_internal :: fn(
    dl : ptr[mut ImDrawList],
    p1_in : ImVec2,
    p2_in : ImVec2,
    col_in : u32,
    thickness_in : f32,
    flags_in : ImDrawFlags
) {
    if (col_in & IM_COL32_A_MASK) == 0 {
        return void
    }
    col := col_in
    thickness := thickness_in
    screen_thickness := thickness * dl.inv_fringe_scale
    if screen_thickness < 1 {
        if screen_thickness < 1.0 / 255.0 {
            return void
        }
        col = im_alpha_multiply(col, screen_thickness)
        screen_thickness = 1
        thickness = dl.fringe_scale
    }
    flags := flags_in | dl.flags
    texture :: draw_list_select_line_texture(dl, screen_thickness, flags)
    uv0 :: texture.uv0
    uv1 :: texture.uv1
    fringe :: texture.fringe

    dir := p2_in - p1_in
    d2 :: dir.x * dir.x + dir.y * dir.y
    inv_len :: if d2 > 0 { im_rsqrt(d2) } else { cast[f32](0) }
    dir *= inv_len
    norm :: f32.[-dir.y, dir.x]
    col_trans :: col & ~IM_COL32_A_MASK

    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeCenter)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        flags = (flags | ImDrawFlags_JoinMiter) & ~ImDrawFlags_AALineEnds
    }
    thickness0 := (thickness + fringe) * 0.5
    if stroke_pos == ImDrawFlags_StrokeOutside {
        thickness0 = thickness + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        thickness0 = draw_list_calculate_center_biased_offset(dl, thickness) + fringe * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeInside {
        thickness0 = fringe * 0.5
    }
    thickness1 :: (thickness + fringe) - thickness0
    half_aa :: dl.fringe_scale * 0.5
    use_aa_ends :: (flags & (ImDrawFlags_AALines | ImDrawFlags_AALineEnds))
        == (ImDrawFlags_AALines | ImDrawFlags_AALineEnds)
    if !use_aa_ends {
        draw_list_prim_reserve(dl, 2 * 3, 4)
    }
    else {
        draw_list_prim_reserve(dl, 6 * 3, 8)
    }
    p1 := p1_in
    p2 := p2_in
    if (flags & ImDrawFlags_CapSquare) != 0 {
        p1 -= dir * thickness * 0.5
        p2 += dir * thickness * 0.5
    }
    base_idx := dl.vtx_current_idx
    if !use_aa_ends {
        put_vtx(dl, p1.x - norm.x * thickness0, p1.y - norm.y * thickness0, uv0, col)
        put_vtx(dl, p1.x + norm.x * thickness1, p1.y + norm.y * thickness1, uv1, col)
        put_vtx(dl, p2.x - norm.x * thickness0, p2.y - norm.y * thickness0, uv0, col)
        put_vtx(dl, p2.x + norm.x * thickness1, p2.y + norm.y * thickness1, uv1, col)
        put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
        put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
        return void
    }
    pa := p1 - dir * half_aa
    pb := p1 + dir * half_aa
    put_vtx(dl, pa.x - norm.x * thickness0, pa.y - norm.y * thickness0, uv0, col_trans)
    put_vtx(dl, pa.x + norm.x * thickness1, pa.y + norm.y * thickness1, uv1, col_trans)
    next_base_idx := dl.vtx_current_idx
    put_vtx(dl, pb.x - norm.x * thickness0, pb.y - norm.y * thickness0, uv0, col)
    put_vtx(dl, pb.x + norm.x * thickness1, pb.y + norm.y * thickness1, uv1, col)
    put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
    put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
    base_idx = next_base_idx
    pa = p2 - dir * half_aa
    pb = p2 + dir * half_aa
    next_base_idx = dl.vtx_current_idx
    put_vtx(dl, pa.x - norm.x * thickness0, pa.y - norm.y * thickness0, uv0, col)
    put_vtx(dl, pa.x + norm.x * thickness1, pa.y + norm.y * thickness1, uv1, col)
    put_vtx(dl, pb.x - norm.x * thickness0, pb.y - norm.y * thickness0, uv0, col_trans)
    put_vtx(dl, pb.x + norm.x * thickness1, pb.y + norm.y * thickness1, uv1, col_trans)
    put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
    put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
    base_idx = next_base_idx
    put_tri(dl, base_idx + 0, base_idx + 2, base_idx + 3)
    put_tri(dl, base_idx + 0, base_idx + 3, base_idx + 1)
}

/** AddLine. */
draw_list_add_line :: fn(
    dl : ptr[mut ImDrawList],
    p1 : ImVec2,
    p2 : ImVec2,
    col : u32,
    thickness : f32 = 1.0,
    flags_in : ImDrawFlags = ImDrawFlags_None
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }
    flags :: flags_in | dl.flags
    if get_stroke_pos(flags, ImDrawFlags_StrokeCenter) == ImDrawFlags_StrokeLegacy {
        draw_list_add_line_internal(dl, p1 + 0.5, p2 + 0.5, col, thickness, flags)
        return void
    }
    draw_list_add_line_internal(dl, p1, p2, col, thickness, flags)
}

/**
 * AddRect: a rectangle's border, inside its edges by default.
 *
 * Not ported in the spike: the baked-corner and tiny-rounding paths (_AddRectBaked, _AddRectTinyRounding), which
 * need the atlas's corner textures; rounded borders always go through the polyline.
 */
draw_list_add_rect :: fn(
    dl : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col : u32,
    rounding : f32 = 0,
    thickness : f32 = 1.0,
    flags_in : ImDrawFlags = ImDrawFlags_None
) {
    if (flags_in & ImDrawFlags_InvalidMask_) != 0 {
        log_error("Incorrect parameter. Did you swap 'thickness' and 'flags'?")
        return void
    }
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }
    flags := flags_in | dl.flags
    stroke_pos :: get_stroke_pos(flags, ImDrawFlags_StrokeInside)
    if stroke_pos == ImDrawFlags_StrokeLegacy {
        inset :: if (flags & ImDrawFlags_AALines) != 0 { cast[f32](0.50) } else { cast[f32](0.49) }
        draw_list_path_rect(dl, p_min + 0.5, p_max - inset, rounding, flags)
        draw_list_path_stroke(
            dl,
            col,
            thickness,
            ImDrawFlags_Closed | ImDrawFlags_JoinMiter | ImDrawFlags_StrokeCenter | (flags & ~ImDrawFlags_StrokeMask_)
        )
        return void
    }
    rounded :: im_has_rounding(dl, rounding)
    offset := cast[f32](0)
    if stroke_pos == ImDrawFlags_StrokeCenter {
        offset = thickness * 0.5
    }
    else if stroke_pos == ImDrawFlags_StrokeCenterBiased {
        offset = draw_list_calculate_center_biased_offset(dl, thickness)
    }
    else if stroke_pos == ImDrawFlags_StrokeOutside {
        offset = thickness
    }
    outer_min :: p_min - offset
    outer_max :: p_max + offset
    outer_rounding := rounding + (if rounded { offset } else { 0.0 })
    width :: outer_max.x - outer_min.x
    height :: outer_max.y - outer_min.y
    half_min_dim :: min(width, height) * 0.5
    if half_min_dim <= thickness {
        draw_list_add_rect_filled(dl, outer_min, outer_max, col, outer_rounding, flags)
        return void
    }
    if (flags & ImDrawFlags_RoundMask_) == 0 {
        flags |= ImDrawFlags_RoundAll
    }
    if rounded {
        outer_rounding = constrain_rounding(outer_rounding, width, height, flags)
    }
    truncated :: im_is_truncated(outer_min.x)
        && im_is_truncated(outer_min.y)
        && im_is_truncated(outer_max.x)
        && im_is_truncated(outer_max.y)
        && im_is_truncated(outer_rounding)
        && im_is_truncated(thickness)
    if dl.fringe_scale_is_integer && truncated {
        s_rounding :: cast[i32](outer_rounding * dl.inv_fringe_scale)
        s_thickness :: cast[i32](thickness * dl.inv_fringe_scale)
        if s_thickness <= 0 {
            return void
        }
        if s_rounding <= 0 || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
            // Pixel aligned, not rounded
            opaque_uv :: dl.data.tex_uv_white_pixel
            t :: cast[f32](s_thickness) * dl.fringe_scale
            draw_list_prim_reserve(dl, 8 * 3, 8)
            idx :: dl.vtx_current_idx
            put_vtx(dl, outer_min.x, outer_min.y, opaque_uv, col)
            put_vtx(dl, outer_min.x + t, outer_min.y + t, opaque_uv, col)
            put_vtx(dl, outer_max.x, outer_min.y, opaque_uv, col)
            put_vtx(dl, outer_max.x - t, outer_min.y + t, opaque_uv, col)
            put_vtx(dl, outer_max.x, outer_max.y, opaque_uv, col)
            put_vtx(dl, outer_max.x - t, outer_max.y - t, opaque_uv, col)
            put_vtx(dl, outer_min.x, outer_max.y, opaque_uv, col)
            put_vtx(dl, outer_min.x + t, outer_max.y - t, opaque_uv, col)
            put_tri(dl, idx + 0, idx + 3, idx + 1)
            put_tri(dl, idx + 0, idx + 2, idx + 3)
            put_tri(dl, idx + 2, idx + 5, idx + 3)
            put_tri(dl, idx + 2, idx + 4, idx + 5)
            put_tri(dl, idx + 4, idx + 7, idx + 5)
            put_tri(dl, idx + 4, idx + 6, idx + 7)
            put_tri(dl, idx + 6, idx + 1, idx + 7)
            put_tri(dl, idx + 6, idx + 0, idx + 1)
            return void
        }
    }
    if !rounded || (flags & ImDrawFlags_RoundMask_) == ImDrawFlags_RoundNone {
        points :: ImVec2.[outer_min, f32.[outer_max.x, outer_min.y], outer_max, f32.[outer_min.x, outer_max.y]]
        draw_list_add_polyline_internal(
            dl,
            points,
            col,
            thickness,
            ImDrawFlags_Closed | ImDrawFlags_JoinMiter | ImDrawFlags_StrokeInside,
            half_min_dim
        )
        array_reset(&dl.path)
        return void
    }
    rounding_tl :: if (flags & ImDrawFlags_RoundTopLeft) != 0 { outer_rounding } else { 0.0 }
    rounding_tr :: if (flags & ImDrawFlags_RoundTopRight) != 0 { outer_rounding } else { 0.0 }
    rounding_br :: if (flags & ImDrawFlags_RoundBottomRight) != 0 { outer_rounding } else { 0.0 }
    rounding_bl :: if (flags & ImDrawFlags_RoundBottomLeft) != 0 { outer_rounding } else { 0.0 }
    draw_list_path_arc_to_fast(dl, f32.[outer_min.x + rounding_tl, outer_min.y + rounding_tl], rounding_tl, 6, 9)
    draw_list_path_arc_to_fast(dl, f32.[outer_max.x - rounding_tr, outer_min.y + rounding_tr], rounding_tr, 9, 12)
    draw_list_path_arc_to_fast(dl, f32.[outer_max.x - rounding_br, outer_max.y - rounding_br], rounding_br, 0, 3)
    draw_list_path_arc_to_fast(dl, f32.[outer_min.x + rounding_bl, outer_max.y - rounding_bl], rounding_bl, 3, 6)
    draw_list_add_polyline_internal(
        dl,
        dl.path,
        col,
        thickness,
        ImDrawFlags_Closed | ImDrawFlags_JoinMiter | ImDrawFlags_StrokeInside | (flags & ~ImDrawFlags_StrokeMask_),
        half_min_dim
    )
    array_reset(&dl.path)
}

/**
 * AddRectFilled: a filled rectangle, its corners rounded as flags say.
 *
 * Not ported in the spike: the baked-corner path (_AddRectFilledBaked), which needs the atlas's corner textures.
 */
draw_list_add_rect_filled :: fn(
    dl : ptr[mut ImDrawList],
    p_min : ImVec2,
    p_max : ImVec2,
    col_in : u32,
    rounding_in : f32 = 0,
    flags_in : ImDrawFlags = ImDrawFlags_None
) {
    if (col_in & IM_COL32_A_MASK) == 0 {
        return void
    }
    col := col_in
    rounding := rounding_in
    width := p_max.x - p_min.x
    height := p_max.y - p_min.y
    min_dim :: min(width, height)
    flags := flags_in | dl.flags
    if (flags & ImDrawFlags_StrokeMask_) == ImDrawFlags_StrokeLegacy && rounding < 0.5 {
        draw_list_prim_reserve(dl, 6, 4)
        draw_list_prim_rect(dl, p_min, p_max, col)
        return void
    }
    if min_dim < dl.fringe_scale {
        // Thinner than a pixel: a pixel wide, fainter
        if min_dim < (1.0 / 255.0) * dl.fringe_scale {
            return void
        }
        if width < dl.fringe_scale {
            col = im_alpha_multiply(col, width * dl.inv_fringe_scale)
            width = dl.fringe_scale
        }
        if height < dl.fringe_scale {
            col = im_alpha_multiply(col, height * dl.inv_fringe_scale)
            height = dl.fringe_scale
        }
        points :: ImVec2.[
            p_min,
            f32.[p_min.x + width, p_min.y],
            f32.[p_min.x + width, p_min.y + height],
            f32.[p_min.x, p_min.y + height]
        ]
        draw_list_add_convex_poly_filled(dl, points, col, ImDrawFlags_JoinMiter)
        return void
    }
    rounded :: (flags & ImDrawFlags_RoundMask_) != ImDrawFlags_RoundNone && im_has_rounding(dl, rounding)
    truncated :: im_is_truncated(p_min.x)
        && im_is_truncated(p_min.y)
        && im_is_truncated(p_max.x)
        && im_is_truncated(p_max.y)
        && im_is_truncated(rounding)
    if dl.fringe_scale_is_integer && truncated {
        if !rounded {
            draw_list_prim_reserve(dl, 6, 4)
            draw_list_prim_rect(dl, p_min, p_max, col)
            return void
        }
        if (flags & ImDrawFlags_RoundMask_) == 0 {
            flags |= ImDrawFlags_RoundAll
        }
        rounding = constrain_rounding(rounding, width, height, flags)
        if cast[i32](rounding * dl.inv_fringe_scale) <= 0 {
            draw_list_prim_reserve(dl, 6, 4)
            draw_list_prim_rect(dl, p_min, p_max, col)
            return void
        }
    }
    if !rounded {
        points :: ImVec2.[p_min, f32.[p_max.x, p_min.y], p_max, f32.[p_min.x, p_max.y]]
        draw_list_add_convex_poly_filled(dl, points, col, ImDrawFlags_JoinMiter)
        return void
    }
    draw_list_path_rect(dl, p_min, p_max, rounding, flags)
    draw_list_path_fill_convex(dl, col, ImDrawFlags_JoinMiter)
}

/** AddTriangleFilled. */
draw_list_add_triangle_filled :: fn(dl : ptr[mut ImDrawList], p1 : ImVec2, p2 : ImVec2, p3 : ImVec2, col : u32) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }
    draw_list_path_line_to(dl, p1)
    draw_list_path_line_to(dl, p2)
    draw_list_path_line_to(dl, p3)
    draw_list_path_fill_convex(dl, col)
}

/** AddText: text in the atlas's font at a size, its top left at a point, clipped to the list's clip rectangle. */
draw_list_add_text_font :: fn(
    dl : ptr[mut ImDrawList],
    atlas : ptr[ImFontAtlas],
    size : f32,
    pos : ImVec2,
    col : u32,
    text : u8[]
) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }
    font_render_text(dl, atlas, size, pos, col, dl.cmd_header.clip_rect, text, false)
}

// [SECTION] ImFontAtlas, ImFontAtlasBuilder

/** Give back an atlas's texture. */
free_font_atlas :: fn(atlas : ptr[mut ImFontAtlas]) {
    runtime.array_free(&atlas.pixels)
}

/** ImFontAtlasBuildUpdateLinesTexData: each width's row of the line texture, and its UVs. */
im_font_atlas_build_update_tex_data_lines :: fn(atlas : ptr[mut ImFontAtlas], r : PackRect, uv_scale : ImVec2) {
    // Rows 0 to WIDTH_MAX: a line of n solid texels between empty ones
    for n in cast[usize](0)..<(IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1) {
        y :: n
        line_width :: n
        pad_left :: (r.w - line_width) / 2
        for i in 0..<r.w {
            set_texel(atlas, r.x + i, r.y + y, if i >= pad_left && i < pad_left + line_width { 0xFF } else { 0x00 })
        }
        uv0 :: f32.[cast[f32](r.x + pad_left) - 0.5, cast[f32](r.y + y)] * uv_scale
        uv1 :: f32.[cast[f32](r.x + pad_left + line_width) + 0.5, cast[f32](r.y + y + 1)] * uv_scale
        half_v :: (uv0.y + uv1.y) * 0.5
        inv_line_width :: if line_width > 0 { 1.0 / cast[f32](line_width) } else { cast[f32](0) }
        atlas.tex_uv_lines[n] = f32.[uv0.x, uv1.x, half_v, inv_line_width]
    }
    // The detailed rows: thin widths super sampled, a ramp either side
    ramp : u8[IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT]
    for n in cast[usize](0)..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT {
        ramp[n] = cast[u8]((cast[f32](n) / cast[f32](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT)) * 255.0)
    }
    for n in cast[usize](0)..<IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT {
        y :: IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + n
        line_width :: 1 + n
        idx := cast[usize](0)
        for i in 0..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT {
            set_texel(atlas, r.x + idx, r.y + y, ramp[i])
            idx += 1
        }
        for solid in 0..<line_width {
            set_texel(atlas, r.x + idx, r.y + y, 0xFF)
            idx += 1
        }
        for i in 0..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT #reverse {
            set_texel(atlas, r.x + idx, r.y + y, ramp[i])
            idx += 1
        }
        loop {
            set_texel(atlas, r.x + idx, r.y + y, 0)
            idx += 1
        }
        while idx < r.w
        uv0 :: f32.[cast[f32](r.x) + 0.5, cast[f32](r.y + y)] * uv_scale
        uv1 :: f32.[cast[f32](r.x + IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT * 2 + line_width) - 0.5, cast[f32](r.y + y + 1)]
            * uv_scale
        half_v :: (uv0.y + uv1.y) * 0.5
        inv_line_width :: 1.0 / (1.0 + cast[f32](n) / cast[f32](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT))
        atlas.tex_uv_lines[IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + n] = f32.[uv0.x, uv1.x, half_v, inv_line_width]
    }
}

/** The first and last character baked: printable ASCII. */
FIRST_CHAR : u32 : 32
LAST_CHAR : u32 : 126
GLYPH_COUNT :: LAST_CHAR - FIRST_CHAR + 1

/** The character drawn for any not baked. */
FALLBACK_CHAR : u32 : 0x3F

/** The atlas's width, in pixels; its height is what the glyphs need. */
ATLAS_WIDTH :: 512

/** Empty pixels around each glyph, so bilinear sampling doesn't bleed. */
GLYPH_PADDING :: 1

/** A rectangle the atlas packs: the line texture, the white pixel. */
PackRect :: struct {
    x : usize,
    y : usize,
    w : usize,
    h : usize,
}

/** The rows a shelf packer has filled, and where the next rectangle goes. */
Packer :: struct {
    x : usize,
    y : usize,
    row_height : usize,
}

/** Place a rectangle: on the current row if it fits, else on a new one. */
pack :: fn(packer : ptr[mut Packer], w : usize, h : usize) -> PackRect {
    if packer.x + w > ATLAS_WIDTH {
        packer.x = 0
        packer.y += packer.row_height + 1
        packer.row_height = 0
    }
    placed :: PackRect.{x = packer.x, y = packer.y, w = w, h = h}
    packer.x += w + 1
    packer.row_height = max(packer.row_height, h)
    return placed
}

/**
 * Bake a font into an atlas: its printable ASCII glyphs at a size, the white pixel and the line texture.
 *
 * @param atlas Filled in; its texture's on the context allocator, free_font_atlas gives it back.
 * @param font_data A TrueType font's bytes, read only while baking.
 * @param size A line's height in pixels, as upstream's font size: the font's ascender to descender, scaled to it.
 * @return False when the bytes aren't a font std/fonts reads, or the size isn't from 1 to 256.
 */
font_atlas_build :: fn(atlas : ptr[mut ImFontAtlas], font_data : u8[], size : f32) -> bool {
    if !(size >= 1 && size <= 256) {
        return false
    }
    font :: fonts.open(font_data) or_else compute[fonts.Font] {
            return false
        }
    // As stb_truetype's ScaleForPixelHeight, as upstream sizes fonts
    units_tall :: font.ascender - font.descender
    if units_tall <= 0 {
        return false
    }
    scale :: size / cast[f32](units_tall)
    atlas.font_size = size
    atlas.ascent = intrinsics.ceil(cast[f32](font.ascender) * scale)
    atlas.descent = intrinsics.floor(cast[f32](font.descender) * scale)

    // Pack: the line texture, the white pixel, then each glyph by its outline's bounds
    packer := Packer.{}
    lines :: pack(
        &packer,
        IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 2,
        IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT
    )
    white :: pack(&packer, 2, 2)
    outline := fonts.Outline.{}
    defer fonts.free_outline(&outline)
    for i in 0..<GLYPH_COUNT {
        glyph :: &atlas.glyphs[i]
        index :: fonts.glyph_index(&font, cast[u32](FIRST_CHAR + i))
        glyph^ = ImFontGlyph.{advance_x = cast[f32](fonts.advance(&font, index)) * scale}
        fonts.clear(&outline)
        if !fonts.glyph_outline(&font, index, &outline) || outline.points.count == 0 {
            continue
        }
        // The outline's bounds in pixels, y down from the baseline; its control points bound its curves
        x_min := FLT_MAX
        y_min := FLT_MAX
        x_max := -FLT_MAX
        y_max := -FLT_MAX
        for point in outline.points {
            x_min = min(x_min, point.x * scale)
            x_max = max(x_max, point.x * scale)
            y_min = min(y_min, -point.y * scale)
            y_max = max(y_max, -point.y * scale)
        }
        left :: intrinsics.floor(x_min) - GLYPH_PADDING
        top :: intrinsics.floor(y_min) - GLYPH_PADDING
        w :: cast[usize](intrinsics.ceil(x_max) + GLYPH_PADDING - left)
        h :: cast[usize](intrinsics.ceil(y_max) + GLYPH_PADDING - top)
        if w > ATLAS_WIDTH {
            continue
        }
        placed :: pack(&packer, w, h)
        glyph.visible = true
        glyph.x0 = left
        glyph.y0 = top + atlas.ascent
        glyph.x1 = left + cast[f32](w)
        glyph.y1 = top + atlas.ascent + cast[f32](h)
        glyph.pack_x = placed.x
        glyph.pack_y = placed.y
        glyph.pack_w = w
        glyph.pack_h = h
    }
    atlas.width = ATLAS_WIDTH
    atlas.height = packer.y + packer.row_height
    uv_scale :: f32.[1.0 / cast[f32](atlas.width), 1.0 / cast[f32](atlas.height)]

    // Rasterize: each glyph filled white into a BGRA image, its alpha kept
    texels :: atlas.width * atlas.height
    bgra : u8[..]
    defer runtime.array_free(&bgra)
    runtime.array_resize(&bgra, texels * 4)
    painter :: new(canvas.Canvas)
    defer {
        canvas.free_canvas(painter)
        free(painter)
    }
    painter^ = canvas.make(
        canvas.Image.{
            pixels = bgra[0..<bgra.count],
            width = atlas.width,
            height = atlas.height,
            stride = atlas.width * 4,
        }
    )
    // Color.{} is opaque black: alpha defaults to 1
    canvas.clear(painter, canvas.Color.{a = 0})
    path := canvas.Path.{}
    defer canvas.free_path(&path)
    for i in 0..<GLYPH_COUNT {
        glyph :: &atlas.glyphs[i]
        if !glyph.visible {
            continue
        }
        index :: fonts.glyph_index(&font, cast[u32](FIRST_CHAR + i))
        fonts.clear(&outline)
        _ = fonts.glyph_outline(&font, index, &outline)
        canvas.reset(&path)
        // The pen where the glyph's left and top land in its place
        pen_x :: cast[f32](glyph.pack_x) - glyph.x0
        baseline :: cast[f32](glyph.pack_y) - (glyph.y0 - atlas.ascent)
        canvas.add_outline(&path, &outline, scale, pen_x, baseline)
        canvas.fill(painter, &path, canvas.Paint.Solid(canvas.Color.{r = 1, g = 1, b = 1, a = 1}))
        glyph.u0 = cast[f32](glyph.pack_x) * uv_scale.x
        glyph.v0 = cast[f32](glyph.pack_y) * uv_scale.y
        glyph.u1 = cast[f32](glyph.pack_x + glyph.pack_w) * uv_scale.x
        glyph.v1 = cast[f32](glyph.pack_y + glyph.pack_h) * uv_scale.y
    }
    runtime.array_reset(&atlas.pixels)
    runtime.array_resize(&atlas.pixels, texels)
    for at in 0..<texels {
        alpha :: at * 4 + 3
        if alpha < bgra.count && at < atlas.pixels.count {
            atlas.pixels[at] = bgra[alpha]
        }
    }

    // The white pixel: a 2x2 block, sampled in its middle
    for y in cast[usize](0)..<2 {
        for x in cast[usize](0)..<2 {
            set_texel(atlas, white.x + x, white.y + y, 0xFF)
        }
    }
    atlas.tex_uv_white_pixel = f32.[(cast[f32](white.x) + 0.5) * uv_scale.x, (cast[f32](white.y) + 0.5) * uv_scale.y]

    im_font_atlas_build_update_tex_data_lines(atlas, lines, uv_scale)

    // The fallback's advance, as FindGlyph falls back
    fallback :: atlas.glyphs[FALLBACK_CHAR - FIRST_CHAR]
    atlas.fallback_advance_x = fallback.advance_x
    return true
}

/** One texel, when it's in the texture. */
set_texel :: fn(atlas : ptr[mut ImFontAtlas], x : usize, y : usize, value : u8) {
    at :: y * atlas.width + x
    if x < atlas.width && at < atlas.pixels.count {
        atlas.pixels[at] = value
    }
}

// [SECTION] ImFontBaked, ImFont

/** ImFontBaked::FindGlyph: a character's glyph, or the fallback's. */
font_baked_find_glyph :: fn(atlas : ptr[ImFontAtlas], c : u32) -> ptr[ImFontGlyph] {
    if c >= FIRST_CHAR && c <= LAST_CHAR {
        return &atlas.glyphs[c - FIRST_CHAR]
    }
    return &atlas.glyphs[FALLBACK_CHAR - FIRST_CHAR]
}

/**
 * ImFont::CalcTextSizeA without wrapping: how big text is, at a size.
 *
 * @param size The size drawn at, in pixels; the atlas's glyphs are scaled to it.
 * @param text UTF-8; a line break starts a new line.
 * @return The widest line's width, and the lines' height.
 */
font_calc_text_size_a :: fn(atlas : ptr[ImFontAtlas], size : f32, text : u8[]) -> ImVec2 {
    scale :: size / atlas.font_size
    line_height :: size
    width := cast[f32](0)
    line_width := cast[f32](0)
    height := line_height
    at := cast[usize](0)
    loop {
        c, length :: unicode.decode(text, at)
        at += if length > 0 { length } else { cast[usize](1) }
        if c == 0x0A {
            width = max(width, line_width)
            line_width = 0
            height += line_height
            continue
        }
        if c == 0x0D {
            continue
        }
        line_width += font_baked_find_glyph(atlas, c).advance_x * scale
    }
    while at < text.count
    width = max(width, line_width)
    return f32.[width, height]
}

/**
 * ImFont::RenderText without wrapping: text's glyphs as textured quads, clipped to a rectangle.
 *
 * @param pos The first line's top left, in pixels; snapped to whole pixels unless the list says not to.
 * @param clip_rect x1, y1, x2, y2: glyphs wholly outside it are skipped; with cpu_fine_clip, those across it cut.
 */
font_render_text :: fn(
    dl : ptr[mut ImDrawList],
    atlas : ptr[ImFontAtlas],
    size : f32,
    pos : ImVec2,
    col : u32,
    clip_rect : ImVec4,
    text : u8[],
    cpu_fine_clip : bool
) {
    x := pos.x
    y := pos.y
    if y > clip_rect.w || text.count == 0 {
        return void
    }
    if (dl.flags & ImDrawFlags_TextNoPixelSnap) == 0 {
        x = im_trunc(x)
        y = im_trunc(y)
    }
    line_height :: size
    scale :: size / atlas.font_size
    origin_x :: x

    // The worst case reserved; what isn't used is given back
    vtx_count_max :: text.count * 4
    idx_count_max :: text.count * 6
    draw_list_prim_reserve(dl, idx_count_max, vtx_count_max)
    start_vtx :: dl.vtx_write_ptr
    start_idx :: dl.idx_write_ptr

    at := cast[usize](0)
    loop {
        c, length :: unicode.decode(text, at)
        at += if length > 0 { length } else { cast[usize](1) }
        if c < 32 {
            if c == 0x0A {
                x = origin_x
                y += line_height
                if y > clip_rect.w {
                    break
                }
                continue
            }
            if c == 0x0D {
                continue
            }
        }
        glyph :: font_baked_find_glyph(atlas, c)
        char_width :: glyph.advance_x * scale
        if glyph.visible {
            x1 := x + glyph.x0 * scale
            x2 := x + glyph.x1 * scale
            y1 := y + glyph.y0 * scale
            y2 := y + glyph.y1 * scale
            if x1 <= clip_rect.z && x2 >= clip_rect.x {
                u1 := glyph.u0
                v1 := glyph.v0
                u2 := glyph.u1
                v2 := glyph.v1
                if cpu_fine_clip {
                    if x1 < clip_rect.x {
                        u1 = u1 + (1.0 - (x2 - clip_rect.x) / (x2 - x1)) * (u2 - u1)
                        x1 = clip_rect.x
                    }
                    if y1 < clip_rect.y {
                        v1 = v1 + (1.0 - (y2 - clip_rect.y) / (y2 - y1)) * (v2 - v1)
                        y1 = clip_rect.y
                    }
                    if x2 > clip_rect.z {
                        u2 = u1 + ((clip_rect.z - x1) / (x2 - x1)) * (u2 - u1)
                        x2 = clip_rect.z
                    }
                    if y2 > clip_rect.w {
                        v2 = v1 + ((clip_rect.w - y1) / (y2 - y1)) * (v2 - v1)
                        y2 = clip_rect.w
                    }
                    if y1 >= y2 {
                        x += char_width
                        continue
                    }
                }
                draw_list_prim_rect_uv(dl, f32.[x1, y1], f32.[x2, y2], f32.[u1, v1], f32.[u2, v2], col)
            }
        }
        x += char_width
    }
    while at < text.count

    idx_used :: dl.idx_write_ptr - start_idx
    vtx_used :: dl.vtx_write_ptr - start_vtx
    draw_list_prim_unreserve(
        dl,
        idx_count_max - min(idx_used, idx_count_max),
        vtx_count_max - min(vtx_used, vtx_count_max)
    )
}
