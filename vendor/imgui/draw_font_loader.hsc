package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import canvas from "std:canvas"
import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontAtlas: backend for stb_truetype.
 *
 * Upstream reads fonts with stb_truetype; this loader reads them with std:fonts and rasterizes their outlines with
 * std:canvas, keeping stb_truetype's metrics, oversampling and box prefilter, so glyphs are placed as upstream's are.
 * Font collections (ImFontConfig::FontNo other than 0) aren't read: std:fonts has no TTC.
 *
 * Upstream reads what stb_truetype reads; std:fonts reads TrueType outlines only (not CFF's, an 'OTTO' font) and cmap
 * formats 4 and 12 (stb also reads 0, 6 and 13), so such a font fails to load here, with stbtt_InitFont()'s message.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_FONT_LOADER_PORTED :: true

// [SECTION] ImFontAtlas: backend for stb_truetype

// One for each ConfigData
ImGui_ImplStbTrueType_FontSrcData :: struct {
    /** The source's font, over its ImFontConfig::FontData. */
    font_info : fonts.KeptFont,
    /** Design units to pixels at a size of 1, with the source's scale. */
    scale_factor : f32,
}

/** STBTT_MAX_OVERSAMPLE: the most a glyph is oversampled, which the prefilter's ring buffer holds. */
STBTT_MAX_OVERSAMPLE :: 8

/** The source's loader data, which FontSrcInit made. */
im_gui_impl_stb_true_type_src_data :: fn(src : ptr[ImFontConfig]) -> ptr[mut ImGui_ImplStbTrueType_FontSrcData] {
    assert(src.font_loader_data != null, "stb_truetype loader: the source wasn't initialized")
    return cast[ptr[mut ImGui_ImplStbTrueType_FontSrcData]](src.font_loader_data)
}

/** stbtt_ScaleForPixelHeight: design units to pixels for a height from the ascender to the descender. */
stbtt_scale_for_pixel_height :: fn(info : ptr[fonts.FontInfo], height : f32) -> f32 {
    fheight :: cast[f32](info.ascender - info.descender)
    return if fheight != 0.0 { height / fheight } else { cast[f32](0.0) }
}

/** stbtt__oversample_shift: where an oversampled glyph's first sample is, in pixels. */
stbtt_oversample_shift :: fn(oversample : i32) -> f32 {
    if oversample == 0 {
        return 0.0
    }
    return -cast[f32](oversample - 1) / (2.0 * cast[f32](oversample))
}

/**
 * The bounds of a glyph's outline, in design units, y up: stbtt_GetGlyphBox's, from its points.
 *
 * Upstream reads the box the glyf table's header gives; the points' box is the same for a well-made font.
 *
 * @return x0 The left; 0 for a glyph without an outline, as the rest.
 * @return y0 The bottom.
 * @return x1 The right.
 * @return y1 The top.
 * @return ok False for a glyph without an outline.
 */
stbtt_glyph_box :: fn(outline : ptr[fonts.Outline]) -> (x0 : f32, y0 : f32, x1 : f32, y1 : f32, ok : bool) {
    if outline.points.count == 0 {
        return 0.0, 0.0, 0.0, 0.0, false
    }
    x0 := FLT_MAX
    y0 := FLT_MAX
    x1 := -FLT_MAX
    y1 := -FLT_MAX
    for p in outline.points {
        x0 = min(x0, p.x)
        y0 = min(y0, p.y)
        x1 = max(x1, p.x)
        y1 = max(y1, p.y)
    }
    return x0, y0, x1, y1, true
}

/**
 * stbtt_GetGlyphBitmapBoxSubpixel: the pixels a glyph covers at a scale, from its pen position, y down.
 *
 * @return ix0 The box's left; 0 for a glyph without an outline, as the rest.
 * @return iy0 Its top.
 * @return ix1 Past its right.
 * @return iy1 Past its bottom.
 */
stbtt_glyph_bitmap_box :: fn(
    outline : ptr[fonts.Outline],
    scale_x : f32,
    scale_y : f32,
    shift_x : f32,
    shift_y : f32
) -> (ix0 : i32, iy0 : i32, ix1 : i32, iy1 : i32) {
    x0, y0, x1, y1, ok :: stbtt_glyph_box(outline)
    if !ok {
        // e.g. space character
        return 0, 0, 0, 0
    }
    // move to integral bboxes (treating pixels as little squares, what pixels get touched)?
    return cast[i32](im_floor(
        x0 * scale_x + shift_x
    )), cast[i32](im_floor(
        -y1 * scale_y + shift_y
    )), cast[i32](im_ceil(x1 * scale_x + shift_x)), cast[i32](im_ceil(-y0 * scale_y + shift_y))
}

/**
 * stbtt__h_prefilter: a box filter kernel_width wide across each row, in place, which smooths an oversampled glyph.
 *
 * @param pixels w by h bytes, rows stride_in_bytes apart; the last kernel_width - 1 columns have to be 0.
 */
stbtt_h_prefilter :: fn(pixels : mut u8[], w : i32, h : i32, stride_in_bytes : i32, kernel_width : i32) {
    assert(kernel_width >= 1 && kernel_width <= STBTT_MAX_OVERSAMPLE, "stbtt__h_prefilter: a kernel too wide")
    buffer : u8[STBTT_MAX_OVERSAMPLE]
    safe_w :: w - kernel_width
    kw :: cast[u32](kernel_width)
    for j in cast[i32](0)..<h {
        for &b in buffer {
            b^ = 0
        }
        total := cast[u32](0)
        row :: cast[usize](j * stride_in_bytes)
        // make kernel_width a constant in common cases so compiler can optimize out the divide
        i := cast[i32](0)
        loop {
            at :: row + cast[usize](i)
            assert(at < pixels.count, "stbtt__h_prefilter: past the pixels")
            total += cast[u32](pixels[at]) - cast[u32](buffer[cast[usize](i) & 7])
            buffer[cast[usize](i + kernel_width) & 7] = pixels[at]
            pixels[at] = cast[u8](total / kw)
            i += 1
        }
        while i <= safe_w
        loop {
            at :: row + cast[usize](i)
            assert(at < pixels.count, "stbtt__h_prefilter: past the pixels")
            assert(pixels[at] == 0, "stbtt__h_prefilter: a padding pixel isn't clear")
            total -= cast[u32](buffer[cast[usize](i) & 7])
            pixels[at] = cast[u8](total / kw)
            i += 1
        }
        while i < w
    }
}

/**
 * stbtt__v_prefilter: a box filter kernel_width tall down each column, in place, which smooths an oversampled glyph.
 *
 * @param pixels w by h bytes, rows stride_in_bytes apart; the last kernel_width - 1 rows have to be 0.
 */
stbtt_v_prefilter :: fn(pixels : mut u8[], w : i32, h : i32, stride_in_bytes : i32, kernel_width : i32) {
    assert(kernel_width >= 1 && kernel_width <= STBTT_MAX_OVERSAMPLE, "stbtt__v_prefilter: a kernel too wide")
    buffer : u8[STBTT_MAX_OVERSAMPLE]
    safe_h :: h - kernel_width
    kw :: cast[u32](kernel_width)
    for j in cast[i32](0)..<w {
        for &b in buffer {
            b^ = 0
        }
        total := cast[u32](0)
        i := cast[i32](0)
        loop {
            at :: cast[usize](i * stride_in_bytes + j)
            assert(at < pixels.count, "stbtt__v_prefilter: past the pixels")
            total += cast[u32](pixels[at]) - cast[u32](buffer[cast[usize](i) & 7])
            buffer[cast[usize](i + kernel_width) & 7] = pixels[at]
            pixels[at] = cast[u8](total / kw)
            i += 1
        }
        while i <= safe_h
        loop {
            at :: cast[usize](i * stride_in_bytes + j)
            assert(at < pixels.count, "stbtt__v_prefilter: past the pixels")
            assert(pixels[at] == 0, "stbtt__v_prefilter: a padding pixel isn't clear")
            total -= cast[u32](buffer[cast[usize](i) & 7])
            pixels[at] = cast[u8](total / kw)
            i += 1
        }
        while i < h
    }
}

/**
 * stbtt_MakeGlyphBitmapSubpixelPrefilter: a glyph's coverage, oversampled and filtered, into an 8-bit bitmap.
 *
 * @param out w by h bytes, rows w apart, all 0; the glyph's box is drawn from its top left.
 * @param ix0 The glyph's box's left, from stbtt_glyph_bitmap_box at the same scales.
 * @param iy0 The glyph's box's top.
 * @return sub_x Where the filtered glyph's first sample is across, in pixels.
 * @return sub_y Where it is down.
 */
stbtt_make_glyph_bitmap_prefilter :: fn(
    outline : ptr[fonts.Outline],
    out : mut u8[],
    w : i32,
    h : i32,
    scale_x : f32,
    scale_y : f32,
    ix0 : i32,
    iy0 : i32,
    oversample_h : i32,
    oversample_v : i32
) -> (sub_x : f32, sub_y : f32) {
    // Upstream rasterizes with stb_truetype; here std:canvas fills the outline into a BGRA scratch, whose alpha is kept
    draw_w :: w - (oversample_h - 1)
    draw_h :: h - (oversample_v - 1)
    if draw_w > 0 && draw_h > 0 {
        scratch, error :: runtime.new_array(u8, cast[usize](draw_w * draw_h * 4))
        assert(error == null, "stb_truetype loader: out of memory")
        defer runtime.free_array(scratch)
        painter := canvas.make(
            canvas.Image.{
                pixels = scratch,
                width = cast[usize](draw_w),
                height = cast[usize](draw_h),
                stride = cast[usize](draw_w * 4),
            }
        )
        defer canvas.free_canvas(&painter)
        // add_outline at a scale of 1 puts a point at (x, -y); this takes it to the box's pixels
        canvas.set_transform(
            &painter,
            canvas.Affine.{a = scale_x, d = scale_y, e = -cast[f32](ix0), f = -cast[f32](iy0)}
        )
        path := canvas.Path.{}
        defer canvas.free_path(&path)
        canvas.add_outline(&path, outline, 1.0, 0.0, 0.0)
        canvas.fill(&painter, &path, canvas.Paint.Solid(canvas.Color.{r = 1, g = 1, b = 1, a = 1}))
        for y in cast[i32](0)..<draw_h {
            for x in cast[i32](0)..<draw_w {
                from :: cast[usize]((y * draw_w + x) * 4 + 3)
                to :: cast[usize](y * w + x)
                assert(from < scratch.count && to < out.count, "stb_truetype loader: a pixel past the bitmap")
                out[to] = scratch[from]
            }
        }
    }

    if oversample_h > 1 {
        stbtt_h_prefilter(out, w, h, w, oversample_h)
    }
    if oversample_v > 1 {
        stbtt_v_prefilter(out, w, h, w, oversample_v)
    }
    return stbtt_oversample_shift(oversample_h), stbtt_oversample_shift(oversample_v)
}

im_gui_impl_stb_true_type_font_src_init :: fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) -> bool {
    assert(src.font_loader_data == null, "stb_truetype loader: the source is already initialized")

    /*
     * Initialize helper structure for font loading and verify that the TTF/OTF data is correct
     * Upstream finds font FontNo in a collection (.ttc); std:fonts reads one font, so only 0 is found
     */
    if src.font_no != 0 {
        _ = im_font_atlas_assert_user_error(
            atlas,
            false,
            "stbtt_GetFontOffsetForIndex(): FontData is incorrect, or FontNo cannot be found."
        )
        return false
    }
    kept :: fonts.open_kept(src.font_data) or_else compute[fonts.KeptFont] {
            _ = im_font_atlas_assert_user_error(
                atlas,
                false,
                "stbtt_InitFont(): failed to parse FontData. It is correct and complete? Check FontDataSize."
            )
            return false
        }
    bd_font_data :: new(ImGui_ImplStbTrueType_FontSrcData)
    bd_font_data.font_info = kept
    src.font_loader_data = bd_font_data

    dst_font :: src.dst_font or_else compute[ptr[mut ImFont]] {
            assert(false, "stb_truetype loader: the source has no font")
            intrinsics.trap()
        }
    ref_size :: im_font_ref_size(dst_font)
    if src.merge_mode && src.size_pixels == 0.0 {
        src.size_pixels = ref_size
    }

    bd_font_data.scale_factor = stbtt_scale_for_pixel_height(&bd_font_data.font_info.info, 1.0)
    if src.merge_mode && src.size_pixels != 0.0 && ref_size != 0.0 {
        bd_font_data.scale_factor *= src.size_pixels / ref_size // FIXME-NEWATLAS: Should tidy up that a bit
    }
    bd_font_data.scale_factor *= src.extra_size_scale

    return true
}

im_gui_impl_stb_true_type_font_src_destroy :: fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) {
    if src.font_loader_data != null {
        free(cast[ptr[mut ImGui_ImplStbTrueType_FontSrcData]](src.font_loader_data))
    }
    src.font_loader_data = null
}

im_gui_impl_stb_true_type_font_src_get_glyph_index_from_codepoint :: fn(
    atlas : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    codepoint : u32
) -> i32 {
    bd_font_data :: im_gui_impl_stb_true_type_src_data(src)
    font :: fonts.font_of(&bd_font_data.font_info)
    return cast[i32](fonts.glyph_index(&font, codepoint))
}

im_gui_impl_stb_true_type_font_src_contains_glyph :: fn(
    atlas : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    glyph_index : i32
) -> bool {
    bd_font_data :: im_gui_impl_stb_true_type_src_data(src)
    return glyph_index > 0 && cast[u32](glyph_index) < bd_font_data.font_info.info.glyph_count
}

im_gui_impl_stb_true_type_font_baked_init :: fn(
    atlas : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    baked : ptr[mut ImFontBaked],
    loader_data_for_baked_src : rawptr
) -> bool {
    bd_font_data :: im_gui_impl_stb_true_type_src_data(src)
    if !src.merge_mode {
        /*
         * FIXME-NEWFONTS: reevaluate how to use sizing metrics
         * FIXME-NEWFONTS: make use of line gap value
         */
        scale_for_layout :: bd_font_data.scale_factor * baked.size / src.extra_size_scale
        info :: &bd_font_data.font_info.info
        baked.ascent = im_ceil(cast[f32](info.ascender) * scale_for_layout)
        baked.descent = im_floor(cast[f32](info.descender) * scale_for_layout)
        // FIXME: round to rasterizer density? (#9348)
    }
    return true
}

im_gui_impl_stb_true_type_font_baked_load_glyph :: fn(
    atlas : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    baked : ptr[mut ImFontBaked],
    loader_data_for_baked_src : rawptr,
    glyph_index : i32,
    out_glyph_in : ptr[mut ImFontGlyph]?,
    out_advance_x_in : ptr[mut f32]?
) -> bool {
    // Search for first font which has the glyph
    bd_font_data :: im_gui_impl_stb_true_type_src_data(src)
    assert(glyph_index != 0, "stb_truetype loader: glyph 0, the missing glyph")
    font :: fonts.font_of(&bd_font_data.font_info)

    // Fonts unit to pixels
    oversample_h := cast[i32](0)
    oversample_v := cast[i32](0)
    im_font_atlas_build_get_oversample_factors(src, baked, &oversample_h, &oversample_v)
    scale_for_layout :: bd_font_data.scale_factor * baked.size
    rasterizer_density :: src.rasterizer_density * baked.rasterizer_density
    scale_for_raster_x :: bd_font_data.scale_factor * baked.size * rasterizer_density * cast[f32](oversample_h)
    scale_for_raster_y :: bd_font_data.scale_factor * baked.size * rasterizer_density * cast[f32](oversample_v)

    // Obtain size and advance
    outline := fonts.Outline.{}
    defer fonts.free_outline(&outline)
    if !fonts.glyph_outline(&font, cast[u32](glyph_index), &outline) {
        fonts.clear(&outline)
    }
    x0, y0, x1, y1 :: stbtt_glyph_bitmap_box(&outline, scale_for_raster_x, scale_for_raster_y, 0.0, 0.0)
    advance :: fonts.advance(&font, cast[u32](glyph_index))

    // Load metrics only mode
    match out_advance_x_in {
        case Some(out_advance_x) => {
            assert(out_glyph_in is_none, "stb_truetype loader: both a glyph and only its advance asked for")
            out_advance_x^ = cast[f32](advance) * scale_for_layout
            return true
        }
        case None => {}
    }
    out_glyph :: out_glyph_in or_else compute[ptr[mut ImFontGlyph]] {
            assert(false, "stb_truetype loader: neither a glyph nor its advance asked for")
            intrinsics.trap()
        }

    // Prepare glyph
    out_glyph.advance_x = cast[f32](advance) * scale_for_layout

    /*
     * Pack and retrieve position inside texture atlas
     * (generally based on stbtt_PackFontRangesRenderIntoRects)
     */
    is_visible :: x0 != x1 && y0 != y1
    if is_visible {
        w :: x1 - x0 + oversample_h - 1
        h :: y1 - y0 + oversample_v - 1
        pack_id :: im_font_atlas_pack_add_rect(atlas, w, h)
        if pack_id == ImFontAtlasRectId_Invalid {
            // Pathological out of memory case (TexMaxWidth/TexMaxHeight set too small?)
            assert(pack_id != ImFontAtlasRectId_Invalid, "Out of texture memory.")
            return false
        }
        r :: im_font_atlas_pack_get_rect(atlas, pack_id)

        // Render
        builder :: im_font_atlas_get_builder(atlas)
        runtime.array_resize(&builder.temp_buffer, cast[usize](w * h * 1))
        for &p in builder.temp_buffer {
            p^ = 0
        }
        bitmap_pixels :: builder.temp_buffer[0..<builder.temp_buffer.count]

        /*
         * Render with oversampling
         * (those functions conveniently assert if pixels are not cleared, which is another safety layer)
         */
        sub_x, sub_y :: stbtt_make_glyph_bitmap_prefilter(
            &outline,
            bitmap_pixels,
            w,
            h,
            scale_for_raster_x,
            scale_for_raster_y,
            x0,
            y0,
            oversample_h,
            oversample_v
        )

        owner_font :: font_baked_owner_font(baked)
        ref_size :: im_font_ref_size(owner_font)
        offsets_scale :: if ref_size != 0.0 { baked.size / ref_size } else { cast[f32](1.0) }
        font_off_x := im_floor(src.glyph_offset.x * offsets_scale + 0.5) // Snap scaled offset.
        font_off_y := im_floor(src.glyph_offset.y * offsets_scale + 0.5)
        font_off_x += sub_x
        font_off_y += sub_y + im_round(baked.ascent)
        recip_h :: 1.0 / (cast[f32](oversample_h) * rasterizer_density)
        recip_v :: 1.0 / (cast[f32](oversample_v) * rasterizer_density)

        /*
         * Register glyph
         * r->x r->y are coordinates inside texture (in pixels)
         * glyph.X0, glyph.Y0 are drawing coordinates from base text position, and accounting for oversampling.
         */
        out_glyph.x0 = cast[f32](x0) * recip_h + font_off_x
        out_glyph.y0 = cast[f32](y0) * recip_v + font_off_y
        out_glyph.x1 = cast[f32](x0 + cast[i32](r.w)) * recip_h + font_off_x
        out_glyph.y1 = cast[f32](y0 + cast[i32](r.h)) * recip_v + font_off_y
        out_glyph.visible = 1
        out_glyph.pack_id = pack_id
        im_font_atlas_baked_set_font_glyph_bitmap(atlas, baked, src, out_glyph, r, bitmap_pixels, .Alpha8, w)
    }

    return true
}

/** Upstream's static ImFontLoader, filled on each call; a constant here. */
IM_FONT_LOADER_STB_TRUETYPE :: ImFontLoader.{
    name = "stb_truetype",
    font_src_init = im_gui_impl_stb_true_type_font_src_init,
    font_src_destroy = im_gui_impl_stb_true_type_font_src_destroy,
    font_src_get_glyph_index_from_codepoint = im_gui_impl_stb_true_type_font_src_get_glyph_index_from_codepoint,
    font_src_contains_glyph = im_gui_impl_stb_true_type_font_src_contains_glyph,
    font_baked_init = im_gui_impl_stb_true_type_font_baked_init,
    font_baked_destroy = null,
    font_baked_load_glyph = im_gui_impl_stb_true_type_font_baked_load_glyph,
}

/** The loader that reads fonts with std:fonts, which upstream's stb_truetype loader is here. */
im_font_atlas_get_font_loader_for_stb_truetype :: fn() -> ptr[ImFontLoader] {
    return &IM_FONT_LOADER_STB_TRUETYPE
}
