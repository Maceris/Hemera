package imgui_impl_cpu

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import imgui from "vendor:imgui"

/*
 * A renderer backend with no GPU, as imgui_impl_* backends are: ImDrawData's triangles rasterized into pixels, each
 * command's clip rectangle a scissor, its texture sampled bilinearly and multiplying the vertex colour, blended with
 * SrcAlpha / OneMinusSrcAlpha as upstream's backends set up. Pixel centres are sampled, with the top-left rule so
 * triangles that share an edge don't both cover it, which matters for the translucent fringes anti-aliasing adds.
 *
 * It has ImGuiBackendFlags_RendererHasTextures: it keeps its own RGBA copy of each texture, made, updated and
 * destroyed as ImDrawData::Textures asks, as upstream's backends keep theirs on the GPU.
 */

/** A texture as the backend keeps it: RGBA bytes, width * 4 a row, top row first. */
Texture :: struct {
    /** The ImTextureID it's drawn by, which the backend gave it: never ImTextureID_Invalid. */
    id     : imgui.ImTextureID,
    pixels : u8[..],
    width  : i32,
    height : i32,
}

/** The backend's state: upstream's backends keep theirs in io.BackendRendererUserData. */
Renderer :: struct {
    /** Its textures, each its own, on the heap. */
    textures : ptr[mut Texture][..],
    /** The next texture's ImTextureID. */
    next_id : imgui.ImTextureID = 1,
}

/**
 * ImGui_ImplXXX_Init: the backend's name and flags set in the context's IO.
 *
 * @param renderer Its state, the caller's, kept for as long as the context draws through it.
 */
init :: fn(renderer : ptr[mut Renderer], io : ptr[mut imgui.ImGuiIO]) {
    io.backend_renderer_name = "imgui_impl_cpu"
    io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasVtxOffset // We can honor the ImDrawCmd::VtxOffset field, allowing for large meshes.
    io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures // We can honor ImGuiPlatformIO::Textures[] requests during render.
}

/**
 * ImGui_ImplXXX_Shutdown: every texture the backend made destroyed, as each's ImTextureData is told, its state given
 * back, and the context's IO told there's no renderer.
 *
 * @param io The context's, which init set up.
 * @param platform_io The context's, whose textures are let go of.
 */
shutdown :: fn(
    renderer : ptr[mut Renderer],
    io : ptr[mut imgui.ImGuiIO],
    platform_io : ptr[mut imgui.ImGuiPlatformIO]
) {
    for tex in platform_io.textures {
        if tex.ref_count == 1 {
            destroy_texture(renderer, tex)
        }
    }
    for texture in renderer.textures {
        runtime.array_free(&texture.pixels)
        free(texture)
    }
    runtime.array_free(&renderer.textures)

    io.backend_renderer_name = ""
    io.backend_flags &= ~(imgui.ImGuiBackendFlags_RendererHasVtxOffset | imgui.ImGuiBackendFlags_RendererHasTextures)
}

/** The backend's texture drawn by an ID, or null for one it didn't make. */
find_texture :: fn(renderer : ptr[Renderer], id : imgui.ImTextureID) -> ptr[mut Texture]? {
    for texture in renderer.textures {
        if texture.id == id {
            return texture
        }
    }
    return null
}

/** The texture's pixels in a rectangle copied into the backend's copy, as RGBA whatever their format. */
upload_rect :: fn(texture : ptr[mut Texture], tex : ptr[mut imgui.ImTextureData], x : i32, y : i32, w : i32, h : i32) {
    pixels : mut u8[] = texture.pixels
    for row in y..<(y + h) {
        src :: imgui.texture_data_get_pixels_at(tex, x, row)
        for col in cast[i32](0)..<w {
            at :: cast[usize]((row * texture.width + x + col) * 4)
            if tex.format == .Alpha8 {
                from :: cast[usize](col)
                if from < src.count && pixels.count >= 4 && at <= pixels.count - 4 {
                    pixels[at] = 255
                    pixels[at + 1] = 255
                    pixels[at + 2] = 255
                    pixels[at + 3] = src[from]
                }
            }
            else {
                from :: cast[usize](col * 4)
                if src.count >= 4 && from <= src.count - 4 && pixels.count >= 4 && at <= pixels.count - 4 {
                    pixels[at] = src[from]
                    pixels[at + 1] = src[from + 1]
                    pixels[at + 2] = src[from + 2]
                    pixels[at + 3] = src[from + 3]
                }
            }
        }
    }
}

/** Let a texture go: the backend's copy freed, and the ImTextureData told. */
destroy_texture :: fn(renderer : ptr[mut Renderer], tex : ptr[mut imgui.ImTextureData]) {
    match find_texture(renderer, tex.tex_id) {
        case Some(texture) => {
            match runtime.array_find(renderer.textures, texture) {
                case Some(at) => runtime.array_remove(&renderer.textures, at)
                case None => {}
            }
            runtime.array_free(&texture.pixels)
            free(texture)
        }
        case None => {}
    }
    // Clear identifiers and mark as destroyed (in order to allow e.g. calling InvalidateDeviceObjects while running)
    imgui.texture_data_set_tex_id(tex, imgui.ImTextureID_Invalid)
    tex.backend_user_data = null
    imgui.texture_data_set_status(tex, .Destroyed)
}

/**
 * ImGui_ImplXXX_UpdateTexture: carry out what a texture asks: made, its changed rectangles copied, or destroyed.
 *
 * @param tex One of ImDrawData::Textures; its status is OK after, or Destroyed.
 */
update_texture :: fn(renderer : ptr[mut Renderer], tex : ptr[mut imgui.ImTextureData]) {
    if tex.status == .WantCreate {
        // Create and upload new texture to graphics system
        assert(
            tex.tex_id == imgui.ImTextureID_Invalid && tex.backend_user_data == null,
            "imgui_impl_cpu: the texture already exists"
        )
        texture :: new(Texture)
        texture.id = renderer.next_id
        renderer.next_id += 1
        texture.width = tex.width
        texture.height = tex.height
        runtime.array_resize(&texture.pixels, cast[usize](tex.width * tex.height * 4))
        upload_rect(texture, tex, 0, 0, tex.width, tex.height)
        runtime.array_add(&renderer.textures, texture)

        // Store identifiers
        imgui.texture_data_set_tex_id(tex, texture.id)
        imgui.texture_data_set_status(tex, .OK)
    }
    else if tex.status == .WantUpdates {
        // Update selected blocks. We only ever write to textures regions which have never been used before!
        match find_texture(renderer, tex.tex_id) {
            case Some(texture) => {
                for r in tex.updates {
                    upload_rect(texture, tex, cast[i32](r.x), cast[i32](r.y), cast[i32](r.w), cast[i32](r.h))
                }
            }
            case None => assert(false, "imgui_impl_cpu: an update to a texture it didn't make")
        }
        imgui.texture_data_set_status(tex, .OK)
    }
    else if tex.status == .WantDestroy && tex.unused_frames > 0 {
        destroy_texture(renderer, tex)
    }
}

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

/** One of a texture's texels, 0 to 1 a channel, its coordinates clamped as a GPU's clamp-to-edge does. */
texel :: fn(texture : ptr[mut Texture], x : i64, y : i64) -> imgui.ImVec4 {
    if texture.width == 0 || texture.height == 0 {
        return f32.[1, 1, 1, 1]
    }
    cx :: cast[usize](clamp(x, 0, cast[i64](texture.width) - 1))
    cy :: cast[usize](clamp(y, 0, cast[i64](texture.height) - 1))
    at :: (cy * cast[usize](texture.width) + cx) * 4
    pixels :: texture.pixels
    // Bounds: the texture has width * height pixels, which the checks don't know of its fields
    if pixels.count >= 4 && at <= pixels.count - 4 {
        return f32.[
            cast[f32](pixels[at]) / 255.0,
            cast[f32](pixels[at + 1]) / 255.0,
            cast[f32](pixels[at + 2]) / 255.0,
            cast[f32](pixels[at + 3]) / 255.0
        ]
    }
    return f32.[0, 0, 0, 0]
}

/** A texture's colour at a UV, bilinear between the four nearest texels; white without a texture. */
sample_texture :: fn(texture_in : ptr[mut Texture]?, uv : imgui.ImVec2) -> imgui.ImVec4 {
    texture :: texture_in or_return f32.[1, 1, 1, 1]
    tx :: uv.x * cast[f32](texture.width) - 0.5
    ty :: uv.y * cast[f32](texture.height) - 0.5
    fx0 :: intrinsics.floor(tx)
    fy0 :: intrinsics.floor(ty)
    fx :: tx - fx0
    fy :: ty - fy0
    x0 :: cast[i64](fx0)
    y0 :: cast[i64](fy0)
    top :: texel(texture, x0, y0) * (1 - fx) + texel(texture, x0 + 1, y0) * fx
    bottom :: texel(texture, x0, y0 + 1) * (1 - fx) + texel(texture, x0 + 1, y0 + 1) * fx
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

/**
 * A position moved to the nearest 1/256 of a pixel, as GPUs keep them (Vulkan's subPixelPrecisionBits, 8 on most): an
 * edge a hair from a pixel's centre is on it, so the top-left rule decides whether the pixel is drawn, as it does
 * there.
 */
snapped :: fn(p : imgui.ImVec2) -> imgui.ImVec2 {
    return f32.[intrinsics.floor(p.x * 256 + 0.5) / 256, intrinsics.floor(p.y * 256 + 0.5) / 256]
}

/** Fill a triangle into the target: colours and UVs interpolated, the texture sampled, blended over what's there. */
raster_triangle :: fn(
    target : ptr[mut Target],
    texture : ptr[mut Texture]?,
    clip : ClipBox,
    v0_in : imgui.ImDrawVert,
    v1_in : imgui.ImDrawVert,
    v2_in : imgui.ImDrawVert
) {
    v0 := v0_in
    v1 := v1_in
    v2 := v2_in
    v0.pos = snapped(v0.pos)
    v1.pos = snapped(v1.pos)
    v2.pos = snapped(v2.pos)
    area := edge_function(v0.pos, v1.pos, v2.pos)
    if area == 0 {
        return void
    }
    if area < 0 {
        swapped :: v1
        v1 = v2
        v2 = swapped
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
            col :: (c0 * l0 + c1 * l1 + c2 * l2) * sample_texture(texture, uv)
            alpha :: col.w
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
 * What a frame's textures ask carried out, as render_draw_data does first: for a caller that draws only some frames,
 * to keep up with the textures of those it doesn't.
 *
 * @param draw_data From render.
 */
update_textures :: fn(renderer : ptr[mut Renderer], draw_data : ptr[imgui.ImDrawData]) {
    /*
     * Catch up with texture updates. Most of the times, the list will have 1 element with an OK status, aka nothing to
     * do. (This almost always points to ImGui::GetPlatformIO().Textures[] but is part of ImDrawData to allow overriding
     * or disabling texture updates).
     */
    match draw_data.textures {
        case Some(textures) => {
            for tex in textures^ {
                if tex.status != .OK {
                    update_texture(renderer, tex)
                }
            }
        }
        case None => {}
    }
}

/** A vertex moved from ImGui's coordinates into the target's pixels, as upstream's backends' projections move it. */
to_framebuffer :: fn(v : imgui.ImDrawVert, clip_off : imgui.ImVec2, clip_scale : imgui.ImVec2) -> imgui.ImDrawVert {
    moved := v
    moved.pos = (v.pos - clip_off) * clip_scale
    return moved
}

/**
 * ImGui_ImplXXX_RenderDrawData: every command of every list, its triangles into the target, or its user callback
 * called.
 *
 * @param target The framebuffer: draw_data's display_size times its framebuffer_scale, display_pos at its top left.
 * @param renderer The backend's state, whose textures are made and updated as draw_data's textures ask first.
 * @param draw_data From render.
 */
render_draw_data :: fn(target : ptr[mut Target], renderer : ptr[mut Renderer], draw_data : ptr[imgui.ImDrawData]) {
    // Avoid rendering when minimized
    if draw_data.display_size.x <= 0.0 || draw_data.display_size.y <= 0.0 {
        return void
    }

    update_textures(renderer, draw_data)

    // Will project scissor/clipping rectangles into framebuffer space
    clip_off :: draw_data.display_pos // (0,0) unless using multi-viewports
    clip_scale :: draw_data.framebuffer_scale // (1,1) unless using retina display which are often (2,2)

    for list in draw_data.cmd_lists {
        vtx :: list.vtx_buffer
        idx :: list.idx_buffer
        for &cmd in list.cmd_buffer {
            match cmd.user_callback {
                case Some(callback) => {
                    // User callback, registered via draw_list_add_callback()
                    callback(list, cmd)
                    continue
                }
                case None => {}
            }
            // Project scissor/clipping rectangles into framebuffer space
            clip :: ClipBox.{
                x0 = max(cast[i64](intrinsics.floor((cmd.clip_rect.x - clip_off.x) * clip_scale.x)), 0),
                y0 = max(cast[i64](intrinsics.floor((cmd.clip_rect.y - clip_off.y) * clip_scale.y)), 0),
                x1 = min(
                    cast[i64](intrinsics.ceil((cmd.clip_rect.z - clip_off.x) * clip_scale.x)),
                    cast[i64](target.width)
                ),
                y1 = min(
                    cast[i64](intrinsics.ceil((cmd.clip_rect.w - clip_off.y) * clip_scale.y)),
                    cast[i64](target.height)
                ),
            }
            if clip.x0 >= clip.x1 || clip.y0 >= clip.y1 {
                continue
            }
            texture :: find_texture(renderer, imgui.draw_cmd_get_tex_id(cmd))
            first :: cast[usize](cmd.idx_offset)
            last :: first + cast[usize](cmd.elem_count)
            at := first
            loop {
                if at + 2 < idx.count {
                    a :: cast[usize](idx[at]) + cast[usize](cmd.vtx_offset)
                    b :: cast[usize](idx[at + 1]) + cast[usize](cmd.vtx_offset)
                    c :: cast[usize](idx[at + 2]) + cast[usize](cmd.vtx_offset)
                    if a < vtx.count && b < vtx.count && c < vtx.count {
                        raster_triangle(
                            target,
                            texture,
                            clip,
                            to_framebuffer(vtx[a], clip_off, clip_scale),
                            to_framebuffer(vtx[b], clip_off, clip_scale),
                            to_framebuffer(vtx[c], clip_off, clip_scale)
                        )
                    }
                }
                at += 3
            }
            while at + 2 < last
        }
    }
}
