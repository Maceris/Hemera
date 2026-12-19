package imgui_impl_cpu

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import imgui from "vendor:imgui"

/*
 * A renderer backend with no GPU, as imgui_impl_* backends are: ImDrawData's triangles rasterized into pixels, each
 * command's clip rectangle a scissor, its texture the font atlas sampled bilinearly, blended with
 * SrcAlpha / OneMinusSrcAlpha as upstream's backends set up. Pixel centres are sampled, with the top-left rule so
 * triangles that share an edge don't both cover it, which matters for the translucent fringes anti-aliasing adds.
 */

/** Where the CPU backend draws: rows of blue, green, red and alpha bytes, width * 4 bytes each, top row first. */
Target :: struct {
    pixels : u8[..],
    width : usize,
    height : usize,
}

/** Give back a target's pixels. */
free_target :: fn(target : ptr[mut Target]) {
    runtime.array_free(&target.pixels)
}

/** Size a target, every pixel a colour, opaque. */
target_clear :: fn(target : ptr[mut Target], width : usize, height : usize, col : u32) {
    target.width = width
    target.height = height
    runtime.array_resize(&target.pixels, width * height * 4)
    pixels : mut u8[] = target.pixels
    at := cast[usize](0)
    loop {
        if at + 3 < pixels.count {
            pixels[at] = cast[u8]((col >> 16) & 0xFF)
            pixels[at + 1] = cast[u8]((col >> 8) & 0xFF)
            pixels[at + 2] = cast[u8](col & 0xFF)
            pixels[at + 3] = 0xFF
        }
        at += 4
    }
    while at < pixels.count
}

/** One of the atlas's texels, its coordinates clamped to the texture as a GPU's clamp-to-edge does. */
atlas_texel :: fn(atlas : ptr[imgui.ImFontAtlas], x : i64, y : i64) -> f32 {
    if atlas.width == 0 || atlas.height == 0 {
        return 1
    }
    cx :: cast[usize](clamp(x, 0, cast[i64](atlas.width) - 1))
    cy :: cast[usize](clamp(y, 0, cast[i64](atlas.height) - 1))
    at :: cy * atlas.width + cx
    pixels :: atlas.pixels
    // Bounds: the atlas has width * height pixels, which the checks don't know of its fields
    if at < pixels.count {
        return cast[f32](pixels[at]) / 255.0
    }
    return 0
}

/** The atlas's coverage at a UV, bilinear between the four nearest texels. */
sample_atlas :: fn(atlas : ptr[imgui.ImFontAtlas], uv : imgui.ImVec2) -> f32 {
    tx :: uv.x * cast[f32](atlas.width) - 0.5
    ty :: uv.y * cast[f32](atlas.height) - 0.5
    fx0 :: intrinsics.floor(tx)
    fy0 :: intrinsics.floor(ty)
    fx :: tx - fx0
    fy :: ty - fy0
    x0 :: cast[i64](fx0)
    y0 :: cast[i64](fy0)
    top :: atlas_texel(atlas, x0, y0) * (1 - fx) + atlas_texel(atlas, x0 + 1, y0) * fx
    bottom :: atlas_texel(atlas, x0, y0 + 1) * (1 - fx) + atlas_texel(atlas, x0 + 1, y0 + 1) * fx
    return top * (1 - fy) + bottom * fy
}

/** Twice the signed area of p, q, r: positive when r is clockwise of p to q on a y-down screen. */
edge_function :: fn(p : imgui.ImVec2, q : imgui.ImVec2, r : imgui.ImVec2) -> f32 {
    return (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
}

/** The top-left rule: a pixel centre on an edge is in only if the edge is a top or a left one. */
covers :: fn(w : f32, p : imgui.ImVec2, q : imgui.ImVec2) -> bool {
    if w > 0 {
        return true
    }
    if w < 0 {
        return false
    }
    dy :: q.y - p.y
    dx :: q.x - p.x
    return dy < 0 || (dy == 0 && dx > 0)
}

/** A colour's channels, 0 to 1. */
unpack_col :: fn(col : u32) -> imgui.ImVec4 {
    return f32.[
        cast[f32](col & 0xFF) / 255.0,
        cast[f32]((col >> 8) & 0xFF) / 255.0,
        cast[f32]((col >> 16) & 0xFF) / 255.0,
        cast[f32]((col >> 24) & 0xFF) / 255.0
    ]
}

/** A pixel's integer bounds of a clip rectangle, within the target. */
ClipBox :: struct {
    x0 : i64,
    y0 : i64,
    x1 : i64,
    y1 : i64,
}

/** Fill a triangle into the target: colours and UVs interpolated, the atlas sampled, blended over what's there. */
raster_triangle :: fn(
    target : ptr[mut Target],
    atlas : ptr[imgui.ImFontAtlas],
    clip : ClipBox,
    v0 : imgui.ImDrawVert,
    v1_in : imgui.ImDrawVert,
    v2_in : imgui.ImDrawVert
) {
    v1 := v1_in
    v2 := v2_in
    area := edge_function(v0.pos, v1.pos, v2.pos)
    if area == 0 {
        return void
    }
    if area < 0 {
        v1 = v2_in
        v2 = v1_in
        area = -area
    }
    inv_area :: 1.0 / area
    x_start :: max(clip.x0, cast[i64](intrinsics.floor(min(min(v0.pos.x, v1.pos.x), v2.pos.x))))
    y_start :: max(clip.y0, cast[i64](intrinsics.floor(min(min(v0.pos.y, v1.pos.y), v2.pos.y))))
    x_end :: min(clip.x1, cast[i64](intrinsics.ceil(max(max(v0.pos.x, v1.pos.x), v2.pos.x))))
    y_end :: min(clip.y1, cast[i64](intrinsics.ceil(max(max(v0.pos.y, v1.pos.y), v2.pos.y))))
    if x_start >= x_end || y_start >= y_end {
        return void
    }
    c0 :: unpack_col(v0.col)
    c1 :: unpack_col(v1.col)
    c2 :: unpack_col(v2.col)
    pixels : mut u8[] = target.pixels
    for y in y_start..<y_end {
        for x in x_start..<x_end {
            p :: f32.[cast[f32](x) + 0.5, cast[f32](y) + 0.5]
            w0 :: edge_function(v1.pos, v2.pos, p)
            w1 :: edge_function(v2.pos, v0.pos, p)
            w2 :: edge_function(v0.pos, v1.pos, p)
            if !covers(w0, v1.pos, v2.pos) || !covers(w1, v2.pos, v0.pos) || !covers(w2, v0.pos, v1.pos) {
                continue
            }
            l0 :: w0 * inv_area
            l1 :: w1 * inv_area
            l2 :: w2 * inv_area
            uv :: v0.uv * l0 + v1.uv * l1 + v2.uv * l2
            col :: c0 * l0 + c1 * l1 + c2 * l2
            alpha :: col.w * sample_atlas(atlas, uv)
            if alpha <= 0 {
                continue
            }
            at :: (cast[usize](y) * target.width + cast[usize](x)) * 4
            if at < pixels.count && at + 2 < pixels.count {
                keep :: 1 - alpha
                pixels[at] = cast[u8](col.z * alpha * 255 + cast[f32](pixels[at]) * keep + 0.5)
                pixels[at + 1] = cast[u8](col.y * alpha * 255 + cast[f32](pixels[at + 1]) * keep + 0.5)
                pixels[at + 2] = cast[u8](col.x * alpha * 255 + cast[f32](pixels[at + 2]) * keep + 0.5)
            }
        }
    }
}

/**
 * ImGui_ImplXXX_RenderDrawData: every command of every list, its triangles into the target.
 *
 * @param draw_data From render, its positions in the target's pixels.
 * @param atlas The texture every command samples: the spike has only the font atlas.
 */
render_draw_data :: fn(target : ptr[mut Target], atlas : ptr[imgui.ImFontAtlas], draw_data : ptr[imgui.ImDrawData]) {
    for list in draw_data.cmd_lists {
        vtx :: list.vtx_buffer
        idx :: list.idx_buffer
        for cmd in list.cmd_buffer {
            clip :: ClipBox.{
                x0 = max(cast[i64](intrinsics.floor(cmd.clip_rect.x)), 0),
                y0 = max(cast[i64](intrinsics.floor(cmd.clip_rect.y)), 0),
                x1 = min(cast[i64](intrinsics.ceil(cmd.clip_rect.z)), cast[i64](target.width)),
                y1 = min(cast[i64](intrinsics.ceil(cmd.clip_rect.w)), cast[i64](target.height)),
            }
            if clip.x0 >= clip.x1 || clip.y0 >= clip.y1 {
                continue
            }
            first :: cast[usize](cmd.idx_offset)
            last :: first + cast[usize](cmd.elem_count)
            at := first
            loop {
                if at + 2 < idx.count {
                    a :: cast[usize](idx[at]) + cast[usize](cmd.vtx_offset)
                    b :: cast[usize](idx[at + 1]) + cast[usize](cmd.vtx_offset)
                    c :: cast[usize](idx[at + 2]) + cast[usize](cmd.vtx_offset)
                    if a < vtx.count && b < vtx.count && c < vtx.count {
                        raster_triangle(target, atlas, clip, vtx[a], vtx[b], vtx[c])
                    }
                }
                at += 3
            }
            while at + 2 < last
        }
    }
}
