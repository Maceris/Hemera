package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontBaked, ImFont.
 *
 * Upstream walks text with char pointers; here text is a string and a position in it is a byte offset from its start,
 * so what upstream returns as a pointer into the text is an offset (a word wrap's end, the text left over).
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_FONT_PORTED :: true

// [SECTION] ImFontBaked, ImFont

font_baked_clear_output_data :: fn(font_baked : ptr[mut ImFontBaked]) {
    font_baked.fallback_advance_x = 0.0
    runtime.array_free(&font_baked.glyphs)
    runtime.array_free(&font_baked.index_advance_x)
    // Hemera: a generic bound to u16[..] and to ImDrawIdx[..] collides, so u16[..] goes as the alias's
    runtime.array_free(cast[ptr[mut ImDrawIdx[..]]](&font_baked.index_lookup))
    font_baked.fallback_glyph_index = -1
    font_baked.ascent = 0.0
    font_baked.descent = 0.0
    font_baked.metrics_total_surface = 0
}

/** The font a baked font belongs to, which it always has once ImFontAtlasBakedAdd made it. */
font_baked_owner_font :: fn(font_baked : ptr[ImFontBaked]) -> ptr[mut ImFont] {
    return font_baked.owner_font or_else compute[ptr[mut ImFont]] {
            assert(false, "ImFontBaked: no owner font")
            intrinsics.trap()
        }
}

/** Upstream's Sources[0]->SizePixels: the size the font's offsets and advances are given at, in pixels; 0 for none. */
im_font_ref_size :: fn(font : ptr[ImFont]) -> f32 {
    assert(font.sources.count > 0, "ImFont: no sources")
    if font.sources.count == 0 {
        return 0.0
    }
    return font.sources[0].size_pixels
}

/** Upstream's Glyphs.index_from_ptr(glyph): which of the baked font's glyphs it is. */
font_baked_glyph_index :: fn(font_baked : ptr[ImFontBaked], glyph : ptr[ImFontGlyph]) -> i32 {
    for i in cast[usize](0)..<font_baked.glyphs.count {
        if &font_baked.glyphs[i] == glyph {
            return cast[i32](i)
        }
    }
    assert(false, "ImFontBaked: the glyph isn't the baked font's")
    return -1
}

/** ~ImFont: its bakes discarded and what it holds given back; the font itself is its owner's to free. */
free_font :: fn(font : ptr[mut ImFont]) {
    font_clear_output_data(font)
    runtime.array_free(&font.sources)
    runtime.array_free(&font.remap_pairs.data) // As ImGuiStorage's destructor does
}

font_clear_output_data :: fn(font : ptr[mut ImFont]) {
    match font.owner_atlas {
        case Some(atlas) => im_font_atlas_font_discard_bakes(atlas, font, 0)
        case None => {}
    }
    // FallbackChar = EllipsisChar = 0;
    for &page in font.used8k_pages_map {
        page^ = 0
    }
    font.last_baked = null
}

/*
 * API is designed this way to avoid exposing the 8K page size
 * e.g. use with IsGlyphRangeUnused(0, 255)
 */
font_is_glyph_range_unused :: fn(font : ptr[ImFont], c_begin : u32, c_last : u32) -> bool {
    page_begin :: c_begin / 8192
    page_last :: c_last / 8192
    for page_n in page_begin..=page_last {
        at :: cast[usize](page_n >> 3)
        if at < font.used8k_pages_map.count {
            if (font.used8k_pages_map[at] & cast[u8](1 << (page_n & 7))) != 0 {
                return false
            }
        }
    }
    return true
}

/*
 * x0/y0/x1/y1 are offset from the character upper-left layout position, in pixels. Therefore x0/y0 are often fairly
 * close to zero. Not to be mistaken with texture coordinates, which are held by u0/v0/u1/v1 in normalized format
 * (0.0..1.0 on each texture axis).
 * - 'src' is not necessarily == 'this->Sources' because multiple source fonts+configs can be used to build one target
 *   font.
 */
/**
 * ImFontAtlasBakedAddFontGlyph: a glyph added to a baked font and its index.
 *
 * @param src The source it came from, which clamps and snaps its advance; null for a made-up glyph.
 * @return The added glyph, good until the next is added.
 */
im_font_atlas_baked_add_font_glyph :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked],
    src : ptr[ImFontConfig]?,
    in_glyph : ptr[ImFontGlyph]
) -> ptr[mut ImFontGlyph] {
    glyph_idx :: baked.glyphs.count
    runtime.array_add(&baked.glyphs, in_glyph^)
    assert(glyph_idx < baked.glyphs.count, "ImFontAtlasBakedAddFontGlyph: the glyph wasn't added")
    glyph :: &baked.glyphs[glyph_idx]
    assert(baked.glyphs.count < 0xFFFE, "ImFontAtlasBakedAddFontGlyph: too many glyphs") // index_lookup[] hold 16-bit values and -1/-2 are reserved.

    // Set UV from packed rectangle
    if glyph.pack_id != ImFontAtlasRectId_Invalid {
        r :: im_font_atlas_pack_get_rect(atlas, glyph.pack_id)
        assert(
            glyph.u0 == 0.0 && glyph.v0 == 0.0 && glyph.u1 == 0.0 && glyph.v1 == 0.0,
            "ImFontAtlasBakedAddFontGlyph: the glyph already has UVs"
        )
        glyph.u0 = cast[f32](r.x) * atlas.tex_uv_scale.x
        glyph.v0 = cast[f32](r.y) * atlas.tex_uv_scale.y
        glyph.u1 = cast[f32](r.x + r.w) * atlas.tex_uv_scale.x
        glyph.v1 = cast[f32](r.y + r.h) * atlas.tex_uv_scale.y
        baked.metrics_total_surface += cast[u32](r.w) * cast[u32](r.h)
    }

    match src {
        case Some(source) => {
            // Clamp & recenter if needed
            ref_size :: im_font_ref_size(font_baked_owner_font(baked))
            offsets_scale :: if ref_size != 0.0 { baked.size / ref_size } else { cast[f32](1.0) }
            advance_x := clamp(
                glyph.advance_x,
                source.glyph_min_advance_x * offsets_scale,
                source.glyph_max_advance_x * offsets_scale
            )
            if advance_x != glyph.advance_x {
                char_off_x :: if source.pixel_snap_h {
                    im_trunc((advance_x - glyph.advance_x) * 0.5)
                }
                else {
                    (advance_x - glyph.advance_x) * 0.5
                }
                glyph.x0 += char_off_x
                glyph.x1 += char_off_x
            }

            // Snap to pixel
            if source.pixel_snap_h {
                advance_x = im_round(advance_x)
            }

            // Bake spacing
            glyph.advance_x = advance_x + source.glyph_extra_advance_x
        }
        case None => {}
    }
    if glyph.colored != 0 {
        atlas.tex_pixels_use_colors = true
        im_font_atlas_get_tex_data(atlas).use_colors = true
    }

    // Update lookup tables
    codepoint :: glyph.codepoint
    im_font_baked_build_grow_index(baked, cast[i32](codepoint) + 1)
    at :: cast[usize](codepoint)
    assert(
        at < baked.index_advance_x.count && at < baked.index_lookup.count,
        "ImFontAtlasBakedAddFontGlyph: the index didn't grow"
    )
    baked.index_advance_x[at] = glyph.advance_x
    baked.index_lookup[at] = cast[u16](glyph_idx)
    page_n :: codepoint / 8192
    owner_font :: font_baked_owner_font(baked)
    page_at :: cast[usize](page_n >> 3)
    // Bounds: a code point is at most IM_UNICODE_CODEPOINT_MAX, whose page the map has room for
    assert(page_at < owner_font.used8k_pages_map.count, "ImFontAtlasBakedAddFontGlyph: a code point past the pages")
    owner_font.used8k_pages_map[page_at] |= cast[u8](1 << (page_n & 7))

    return glyph
}

// FIXME: Code is duplicated with code above.
im_font_atlas_baked_add_font_glyph_advanced_x :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked],
    src : ptr[ImFontConfig]?,
    codepoint : u32,
    advance_x_in : f32
) {
    advance_x := advance_x_in
    match src {
        case Some(source) => {
            // Clamp & recenter if needed
            ref_size :: im_font_ref_size(font_baked_owner_font(baked))
            offsets_scale :: if ref_size != 0.0 { baked.size / ref_size } else { cast[f32](1.0) }
            advance_x = clamp(
                advance_x,
                source.glyph_min_advance_x * offsets_scale,
                source.glyph_max_advance_x * offsets_scale
            )

            // Snap to pixel
            if source.pixel_snap_h {
                advance_x = im_round(advance_x)
            }

            // Bake spacing
            advance_x += source.glyph_extra_advance_x
        }
        case None => {}
    }

    im_font_baked_build_grow_index(baked, cast[i32](codepoint) + 1)
    at :: cast[usize](codepoint)
    assert(at < baked.index_advance_x.count, "ImFontAtlasBakedAddFontGlyphAdvancedX: the index didn't grow")
    baked.index_advance_x[at] = advance_x
}

/**
 * Copy to texture, post-process and queue update for backend
 *
 * @param r Where the glyph's packed, in the atlas's current texture.
 * @param src_pixels The glyph's pixels from its top left, rows src_pitch bytes apart, r.w by r.h of src_fmt.
 */
im_font_atlas_baked_set_font_glyph_bitmap :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked],
    src : ptr[mut ImFontConfig],
    glyph : ptr[mut ImFontGlyph],
    r : ptr[ImTextureRect],
    src_pixels : u8[],
    src_fmt : ImTextureFormat,
    src_pitch : i32
) {
    tex :: im_font_atlas_get_tex_data(atlas)
    x :: cast[i32](r.x)
    y :: cast[i32](r.y)
    w :: cast[i32](r.w)
    h :: cast[i32](r.h)
    assert(x + w <= tex.width && y + h <= tex.height, "ImFontAtlasBakedSetFontGlyphBitmap: past the texture")
    im_font_atlas_texture_block_convert(
        src_pixels,
        src_fmt,
        src_pitch,
        texture_data_get_pixels_at(tex, x, y),
        tex.format,
        texture_data_get_pitch(tex),
        w,
        h
    )
    pp_data := ImFontAtlasPostProcessData.{
        font_atlas = atlas,
        font = font_baked_owner_font(baked),
        font_src = src,
        font_baked = baked,
        glyph = glyph,
        pixels = texture_data_get_pixels_at(tex, x, y),
        format = tex.format,
        pitch = texture_data_get_pitch(tex),
        width = w,
        height = h,
    }
    im_font_atlas_texture_block_post_process(&pp_data)
    im_font_atlas_texture_block_queue_upload(atlas, tex, x, y, w, h)
}

/** The baked font's fallback glyph, which a FindGlyph() set up. */
font_baked_fallback_glyph :: fn(font_baked : ptr[mut ImFontBaked]) -> ptr[mut ImFontGlyph] {
    at :: cast[usize](font_baked.fallback_glyph_index)
    assert(font_baked.fallback_glyph_index >= 0 && at < font_baked.glyphs.count, "ImFontBaked: no fallback glyph")
    return &font_baked.glyphs[at]
}

// Find glyph, load if necessary, return fallback if missing
/**
 * ImFontBaked::FindGlyph: a character's glyph, loaded if it isn't yet, or the fallback's.
 *
 * @return The glyph, good until the next glyph is loaded (this frame's text may load some).
 */
font_baked_find_glyph :: fn(font_baked : ptr[mut ImFontBaked], c : u32) -> ptr[mut ImFontGlyph] {
    at :: cast[usize](c)
    if at < font_baked.index_lookup.count {
        i :: font_baked.index_lookup[at]
        if i == IM_FONTGLYPH_INDEX_NOT_FOUND {
            return font_baked_fallback_glyph(font_baked)
        }
        if i != IM_FONTGLYPH_INDEX_UNUSED {
            index :: cast[usize](i)
            assert(index < font_baked.glyphs.count, "ImFontBaked::FindGlyph: the index is past the glyphs")
            return &font_baked.glyphs[index]
        }
    }
    glyph :: im_font_baked_build_load_glyph(font_baked, c, null)
    return glyph or_else font_baked_fallback_glyph(font_baked)
}

// Attempt to load but when missing, return NULL instead of FallbackGlyph
/** ImFontBaked::FindGlyphNoFallback: a character's glyph, loaded if it isn't yet, or null when the font hasn't it. */
font_baked_find_glyph_no_fallback :: fn(font_baked : ptr[mut ImFontBaked], c : u32) -> ptr[mut ImFontGlyph]? {
    at :: cast[usize](c)
    if at < font_baked.index_lookup.count {
        i :: font_baked.index_lookup[at]
        if i == IM_FONTGLYPH_INDEX_NOT_FOUND {
            return null
        }
        if i != IM_FONTGLYPH_INDEX_UNUSED {
            index :: cast[usize](i)
            assert(index < font_baked.glyphs.count, "ImFontBaked::FindGlyphNoFallback: the index is past the glyphs")
            return &font_baked.glyphs[index]
        }
    }
    /*
     * This is actually a rare call, not done in hot-loop, so we prioritize not adding extra cruft to
     * im_font_baked_build_load_glyph() call sites.
     */
    font_baked.load_no_fallback = 1
    glyph :: im_font_baked_build_load_glyph(font_baked, c, null)
    font_baked.load_no_fallback = 0
    return glyph
}

font_baked_is_glyph_loaded :: fn(font_baked : ptr[ImFontBaked], c : u32) -> bool {
    at :: cast[usize](c)
    if at < font_baked.index_lookup.count {
        i :: font_baked.index_lookup[at]
        if i == IM_FONTGLYPH_INDEX_NOT_FOUND {
            return false
        }
        if i != IM_FONTGLYPH_INDEX_UNUSED {
            return true
        }
    }
    return false
}

// This is not fast query
font_is_glyph_in_font :: fn(font : ptr[mut ImFont], c : u32) -> bool {
    atlas :: font.owner_atlas or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "ImFont::IsGlyphInFont: the font has no atlas")
            intrinsics.trap()
        }
    src_codepoint := c
    src_font_idx := cast[i32](-1)
    src_glyph_idx := cast[i32](-1)
    im_font_atlas_font_hook_remap_codepoint(atlas, font, c, &src_codepoint, &src_font_idx, &src_glyph_idx)
    if src_font_idx != -1 {
        at :: cast[usize](src_font_idx)
        assert(at < font.sources.count, "ImFont::IsGlyphInFont: a remap to a source the font hasn't")
        src :: font.sources[at]
        loader :: im_font_atlas_get_source_loader(atlas, src)
        contains :: loader.font_src_contains_glyph or_return false
        return contains(atlas, src, src_glyph_idx)
    }
    for src in font.sources {
        loader :: im_font_atlas_get_source_loader(atlas, src)
        get_index :: loader.font_src_get_glyph_index_from_codepoint or_continue
        if get_index(atlas, src, c) != 0 {
            return true
        }
    }
    return false
}

/*
 * This is manually inlined in font_calc_text_size_a() and font_calc_word_wrap_position(), with a non-inline call to
 * build_load_glyph_get_advance_or_fallback().
 */
font_baked_get_char_advance :: fn(font_baked : ptr[mut ImFontBaked], c : u32) -> f32 {
    at :: cast[usize](c)
    if at < font_baked.index_advance_x.count {
        // Missing glyphs fitting inside index will have stored fallback_advance_x already.
        x :: font_baked.index_advance_x[at]
        if x >= 0.0 {
            return x
        }
    }
    return im_font_baked_build_load_glyph_advance_x(font_baked, c)
}

/** The ID of a font's bake at a size and density: a hash of the three as upstream lays them out, 12 bytes. */
im_font_atlas_baked_get_id :: fn(font_id : ImGuiID, baked_size : f32, rasterizer_density : f32) -> ImGuiID {
    // Upstream hashes a struct of the three; their bytes in the same order, little-endian as upstream's targets are
    hashed_data : u8[12]
    words :: u32.[font_id, bit_cast[u32](baked_size), bit_cast[u32](rasterizer_density)]
    for word, n in words {
        hashed_data[n * 4] = cast[u8](word & 0xFF)
        hashed_data[n * 4 + 1] = cast[u8]((word >> 8) & 0xFF)
        hashed_data[n * 4 + 2] = cast[u8]((word >> 16) & 0xFF)
        hashed_data[n * 4 + 3] = cast[u8]((word >> 24) & 0xFF)
    }
    return im_hash_data(hashed_data[0..<12], 0)
}

// ImFontBaked pointers are valid for the entire frame but shall never be kept between frames.
/**
 * ImFont::GetFontBaked: the font baked at a size, made if it isn't.
 *
 * @param size_in In pixels; rounded as GetRoundedFontSize() does.
 * @param density_in The rasterizer density; below 0 for the font's current one.
 * @return The baked font, good for the frame; null when the atlas is locked and has no size near.
 */
font_get_font_baked :: fn(font : ptr[mut ImFont], size_in : f32, density_in : f32 = -1.0) -> ptr[mut ImFontBaked]? {
    /*
     * Round font size
     * - push_font() will already round, but other paths calling font_get_font_baked() directly also needs it (e.g.
     *   ImFontAtlasBuildPreloadAllGlyphRanges)
     */
    size :: get_rounded_font_size(size_in)

    density :: if density_in < 0.0 { font.current_rasterizer_density } else { density_in }
    match font.last_baked {
        case Some(last) => {
            if last.size == size && last.rasterizer_density == density {
                return last
            }
        }
        case None => {}
    }

    atlas :: font.owner_atlas or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "ImFont::GetFontBaked: the font has no atlas")
            intrinsics.trap()
        }
    builder :: im_font_atlas_get_builder(atlas)
    baked :: im_font_atlas_baked_get_or_add(atlas, font, size, density) or_return null
    baked.last_used_frame = builder.frame_count
    font.last_baked = baked
    return baked
}

/** ImFontAtlasBakedGetOrAdd: a font's bake at a size, from the builder's map, or made. */
im_font_atlas_baked_get_or_add :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    font_size : f32,
    font_rasterizer_density : f32
) -> ptr[mut ImFontBaked]? {
    /*
     * FIXME-NEWATLAS: Design for picking a nearest size based on some criteria?
     * FIXME-NEWATLAS: Altering font density won't work right away.
     */
    assert(font_size > 0.0 && font_rasterizer_density > 0.0, "ImFontAtlasBakedGetOrAdd: a size or density not above 0")
    baked_id :: im_font_atlas_baked_get_id(font.font_id, font_size, font_rasterizer_density)
    builder :: im_font_atlas_get_builder(atlas)
    // Upstream keeps a reference into the map (GetVoidPtrRef); a lookup now and a SetVoidPtr after
    found :: storage_get_void_ptr(&builder.baked_map, baked_id)
    if found != null {
        baked :: cast[ptr[mut ImFontBaked]](found)
        assert(
            baked.size == font_size && baked.owner_font == font && baked.baked_id == baked_id,
            "ImFontAtlasBakedGetOrAdd: the map's entry is another font's"
        )
        return baked
    }

    /*
     * If atlas is locked, find closest match
     * FIXME-OPT: This is not an optimal query.
     */
    if (font.flags & ImFontFlags_LockBakedSizes) != 0 || atlas.locked {
        closest :: im_font_atlas_baked_get_closest_match(atlas, font, font_size, font_rasterizer_density)
        if closest is_some {
            return closest
        }
        if atlas.locked {
            // Locked because rendering backend does not support ImGuiBackendFlags_RendererHasTextures!
            assert(!atlas.locked, "Cannot use dynamic font size with a locked ImFontAtlas!")
            return null
        }
    }

    // Create new
    baked :: im_font_atlas_baked_add(atlas, font, font_size, font_rasterizer_density, baked_id)
    storage_set_void_ptr(&builder.baked_map, baked_id, cast[rawptr](baked))
    return baked
}

/** The byte at an offset of text, 0 past its end, as upstream's reads stop at text_end. */
im_text_byte_at :: fn(text : string, at : usize) -> u8 {
    bytes :: string_bytes(text)
    if at < bytes.count {
        return bytes[at]
    }
    return 0
}

/**
 * Decode the character at an offset of text.
 *
 * @param at An offset below text.count.
 * @return c The character, IM_UNICODE_CODEPOINT_INVALID for a bad sequence.
 * @return length The bytes it took, at least 1.
 */
im_text_decode_at :: fn(text : string, at : usize) -> (c : u32, length : usize) {
    first :: im_text_byte_at(text, at)
    if first < 0x80 {
        return cast[u32](first), 1
    }
    assert(at <= text.count, "a text offset past its end")
    c : u32 = 0
    length :: im_text_char_from_utf8(&c, text[min(at, text.count)..<text.count])
    return c, cast[usize](max(length, 1))
}

/**
 * ImTextCalcWordWrapNextLineStart as an offset: where the line after a wrap starts.
 *
 * @param s_in Where the wrap was, an offset of text.
 * @return Past the blanks after it (unless flags keep them) and one line break.
 */
im_text_calc_word_wrap_next_line_start_at :: fn(text : string, s_in : usize, flags : ImDrawTextFlags) -> usize {
    s := s_in
    if (flags & ImDrawTextFlags_WrapKeepBlanks) == 0 {
        loop {
            s += 1
        }
        while s < text.count && im_char_is_blank_a(im_text_byte_at(text, s))
    }
    if s < text.count && im_text_byte_at(text, s) == '\n' {
        s += 1
    }
    return s
}

// Trim trailing space and find beginning of next line
/**
 * trim trailing space and find beginning of next line
 *
 * @param text From the wrap.
 * @return The rest of text from the next line's start.
 */
im_text_calc_word_wrap_next_line_start :: fn(text : string, flags : ImDrawTextFlags = ImDrawTextFlags_None) -> string {
    s :: min(im_text_calc_word_wrap_next_line_start_at(text, 0, flags), text.count)
    return text[s..<text.count]
}

/**
 * ImTextClassifierClear: every character from codepoint_min up to codepoint_end in a class.
 *
 * @param bits 2 bits a character from codepoint_min, 16 characters a word.
 */
im_text_classifier_clear :: fn(bits : mut u32[], codepoint_min : u32, codepoint_end : u32, char_class : ImWcharClass) {
    for c in codepoint_min..<codepoint_end {
        im_text_classifier_set_char_class(bits, codepoint_min, codepoint_end, char_class, c)
    }
}

im_text_classifier_set_char_class :: fn(
    bits : mut u32[],
    codepoint_min : u32,
    codepoint_end : u32,
    char_class : ImWcharClass,
    c_in : u32
) {
    assert(c_in >= codepoint_min && c_in < codepoint_end, "ImTextClassifierSetCharClass: a character out of the range")
    c :: c_in - codepoint_min
    shift :: (c & 15) << 1
    at :: cast[usize](c >> 4)
    assert(at < bits.count, "ImTextClassifierSetCharClass: a character past the bits")
    bits[at] = (bits[at] & ~(cast[u32](0x03) << shift)) | (cast[u32](char_class) << shift)
}

im_text_classifier_set_char_class_from_str :: fn(
    bits : mut u32[],
    codepoint_min : u32,
    codepoint_end : u32,
    char_class : ImWcharClass,
    s : string
) {
    at := cast[usize](0)
    loop {
        c, length :: im_text_decode_at(s, at)
        at += length
        im_text_classifier_set_char_class(bits, codepoint_min, codepoint_end, char_class, c)
    }
    while at < s.count
}

/** ImTextClassifierGet: a character's class, from its offset from the table's first. */
im_text_classifier_get :: fn(bits : u32[], char_offset : u32) -> u32 {
    at :: cast[usize](char_offset >> 4)
    if at >= bits.count {
        return cast[u32](ImWcharClass.Other)
    }
    return (bits[at] >> ((char_offset & 15) << 1)) & 0x03
}

/*
 * 2-bit per character
 * Upstream's statics, filled by ImTextInitClassifiers(); constants here, which #run fills.
 */
im_text_make_classifier_0000_007f :: fn() -> u32[128 / 16] {
    bits : u32[128 / 16]
    /*
     * List of hardcoded separators: .,;!?'"
     * Making this dynamic given known ranges is trivial BUT requires us to standardize where you pass them as
     * parameters. (#3002, #8503)
     */
    im_text_classifier_clear(bits[0..<bits.count], 0, 128, .Other)
    im_text_classifier_set_char_class_from_str(bits[0..<bits.count], 0, 128, .Blank, " \t")
    im_text_classifier_set_char_class_from_str(bits[0..<bits.count], 0, 128, .Punct, ".,;!?\"")
    return bits
}

im_text_make_classifier_3000_300f :: fn() -> u32[16 / 16] {
    bits : u32[16 / 16]
    im_text_classifier_clear(bits[0..<bits.count], 0x3000, 0x300F, .Other)
    im_text_classifier_set_char_class(bits[0..<bits.count], 0x3000, 0x300F, .Blank, 0x3000)
    im_text_classifier_set_char_class(bits[0..<bits.count], 0x3000, 0x300F, .Punct, 0x3001)
    im_text_classifier_set_char_class(bits[0..<bits.count], 0x3000, 0x300F, .Punct, 0x3002)
    return bits
}

G_CHAR_CLASSIFIER_IS_SEPARATOR_0000_007F :: #run im_text_make_classifier_0000_007f()

G_CHAR_CLASSIFIER_IS_SEPARATOR_3000_300F :: #run im_text_make_classifier_3000_300f()

/** Upstream fills its statics here, once; they're constants already, so there's nothing to do. */
im_text_init_classifiers :: fn() {}

/*
 * Simple word-wrapping for English, not full-featured. Please submit failing cases!
 * This will return the next location to wrap from. If no wrapping if necessary, this will fast-forward to e.g.
 * text_end. Refer to imgui_test_suite's "drawlist_text_wordwrap_1" for tests.
 */
/**
 * ImFontCalcWordWrapPositionEx: where a line of text wraps.
 *
 * @param size The font size, in pixels.
 * @param text The text, up to upstream's text_end.
 * @param wrap_width_in In pixels.
 * @return The offset in text to wrap at: a line break's, the end of the last word that fits, or text.count.
 */
im_font_calc_word_wrap_position_ex :: fn(
    font : ptr[mut ImFont],
    size : f32,
    text : string,
    wrap_width_in : f32,
    flags : ImDrawTextFlags = ImDrawTextFlags_None
) -> usize {
    /*
     * For references, possible wrap point marked with ^
     *  "aaa bbb, ccc,ddd. eee   fff. ggg!"
     *      ^    ^    ^   ^   ^__    ^    ^
     *
     * Skip extra blanks after a line break (that includes not counting them in width computation)
     * e.g. "Hello    world" --> "Hello" "World"
     *
     * Cut words that cannot possibly fit within one line.
     * e.g.: "The tropical fish" with ~5 characters worth of width --> "The tr" "opical" "fish"
     */

    baked :: font_get_font_baked(font, size) or_return text.count
    scale :: size / baked.size

    line_width := cast[f32](0.0)
    blank_width := cast[f32](0.0)
    wrap_width :: wrap_width_in / scale // We work with unscaled widths to avoid scaling every characters

    s := cast[usize](0)

    prev_type := cast[u32](ImWcharClass.Other)
    keep_blanks :: (flags & ImDrawTextFlags_WrapKeepBlanks) != 0

    /*
     * Find next wrapping point
     * const char* span_begin = s;
     */
    span_end := s
    span_width := cast[f32](0.0)

    blank :: cast[u32](ImWcharClass.Blank)
    punct :: cast[u32](ImWcharClass.Punct)
    loop {
        c, length :: im_text_decode_at(text, s)
        next_s :: s + length

        if c < 32 {
            if c == cast[u32]('\n') {
                return s // Direct return, skip "Wrap_width is too small to fit anything" path.
            }
            if c == cast[u32]('\r') {
                s = next_s // Fast-skip
                continue
            }
        }

        // Optimized inline version of 'float char_width = GetCharAdvance((ImWchar)c);'
        char_width := if cast[usize](c) < baked.index_advance_x.count {
            baked.index_advance_x[cast[usize](c)]
        }
        else {
            cast[f32](-1.0)
        }
        if char_width < 0.0 {
            char_width = build_load_glyph_get_advance_or_fallback(baked, c)
        }

        // Classify current character
        curr_type :: if c < 128 {
            im_text_classifier_get(
                G_CHAR_CLASSIFIER_IS_SEPARATOR_0000_007F[0..<G_CHAR_CLASSIFIER_IS_SEPARATOR_0000_007F.count],
                c
            )
        }
        else if c >= 0x3000 && c < 0x3010 {
            im_text_classifier_get(
                G_CHAR_CLASSIFIER_IS_SEPARATOR_3000_300F[0..<G_CHAR_CLASSIFIER_IS_SEPARATOR_3000_300F.count],
                c & 15
            )
        }
        else {
            cast[u32](ImWcharClass.Other)
        }

        if curr_type == blank {
            // End span: 'A ' or '. '
            if prev_type != blank && !keep_blanks {
                span_end = s
                line_width += span_width
                span_width = 0.0
            }
            blank_width += char_width
        }
        else {
            /*
             * End span: '.X' unless X is a digit
             * FIXME: Digit checks might be removed if allow custom separators (#8503)
             */
            if prev_type == punct && curr_type != punct && !(c >= cast[u32]('0') && c <= cast[u32]('9')) {
                span_end = s
                line_width += span_width + blank_width
                span_width = 0.0
                blank_width = 0.0
            }
            else // End span: 'A ' or '. '
            if prev_type == blank && keep_blanks {
                span_end = s
                line_width += span_width + blank_width
                span_width = 0.0
                blank_width = 0.0
            }
            span_width += char_width
        }

        if span_width + blank_width + line_width > wrap_width {
            if span_width + blank_width > wrap_width {
                break
            }
            /*
             * FIXME: Narrow wrapping e.g. "A quick brown" -> "Quic|k br|own", would require knowing if span is going
             * to be longer than wrap_width. if (span_width > wrap_width && !is_blank && !was_blank) return s;
             */
            return span_end
        }

        prev_type = curr_type
        s = next_s
    }
    while s < text.count

    /*
     * Wrap_width is too small to fit anything. Force displaying 1 character to minimize the height discontinuity.
     * +1 may not be a character start point in UTF-8 but it's ok because caller loops use (text >= word_wrap_eol).
     */
    if s == 0 && text.count > 0 {
        _, length :: im_text_decode_at(text, 0)
        return min(length, text.count)
    }
    return min(s, text.count)
}

/**
 * Wrapping
 *
 * @return The offset in text to wrap at.
 */
font_calc_word_wrap_position :: fn(font : ptr[mut ImFont], size : f32, text : string, wrap_width : f32) -> usize {
    return im_font_calc_word_wrap_position_ex(font, size, text, wrap_width, ImDrawTextFlags_None)
}

/**
 * ImFontCalcTextSizeEx: how big text is at a size, wrapped and cut as asked.
 *
 * @param max_width In pixels: measuring stops before the character that would reach it.
 * @param wrap_width In pixels; 0 or less doesn't wrap.
 * @param text The whole text, which wrapping looks ahead in (upstream's text_begin to text_end).
 * @param text_end_display_in The offset to measure up to; upstream's NULL is text.count.
 * @param out_remaining Set to the offset measuring stopped at; null for none.
 * @param out_offset Set to where text after it would start, from text's top left; null for none.
 * @return The width of the widest line and the height of the lines, in pixels.
 */
im_font_calc_text_size_ex :: fn(
    font : ptr[mut ImFont],
    size : f32,
    max_width : f32,
    wrap_width : f32,
    text : string,
    text_end_display_in : usize,
    out_remaining : ptr[mut usize]?,
    out_offset : ptr[mut ImVec2]?,
    flags : ImDrawTextFlags
) -> ImVec2 {
    text_end_display :: min(text_end_display_in, text.count)

    line_height :: size
    text_size : ImVec2 = f32.[0, 0]
    line_width := cast[f32](0.0)
    s := cast[usize](0)

    match font_get_font_baked(font, size) {
        case Some(baked) => {
            scale :: line_height / baked.size

            word_wrap_enabled :: wrap_width > 0.0
            word_wrap_eol : usize? = null

            loop {
                // Word-wrapping
                if word_wrap_enabled {
                    /*
                     * Calculate how far we can render. Requires two passes on the string data but keeps the code simple
                     * and not intrusive for what's essentially an uncommon feature.
                     */
                    if word_wrap_eol is_none {
                        assert(s <= text.count, "ImFontCalcTextSizeEx: past the text")
                        word_wrap_eol = s
                            + im_font_calc_word_wrap_position_ex(
                                font,
                                size,
                                text[min(s, text.count)..<text.count],
                                wrap_width - line_width,
                                flags
                            )
                    }

                    if s >= (word_wrap_eol or_else 0) {
                        if text_size.x < line_width {
                            text_size.x = line_width
                        }
                        text_size.y += line_height
                        line_width = 0.0
                        s = im_text_calc_word_wrap_next_line_start_at(text, s, flags) // Wrapping skips upcoming blanks
                        if (flags & ImDrawTextFlags_StopOnNewLine) != 0 {
                            break
                        }
                        word_wrap_eol = null
                        continue
                    }
                }

                // Decode and advance source
                prev_s :: s
                c, length :: im_text_decode_at(text, s)
                s += length

                if c == cast[u32]('\n') {
                    text_size.x = max(text_size.x, line_width)
                    text_size.y += line_height
                    line_width = 0.0
                    if (flags & ImDrawTextFlags_StopOnNewLine) != 0 {
                        break
                    }
                    continue
                }
                if c == cast[u32]('\r') {
                    continue
                }

                // Optimized inline version of 'float char_width = GetCharAdvance((ImWchar)c);'
                char_width := if cast[usize](c) < baked.index_advance_x.count {
                    baked.index_advance_x[cast[usize](c)]
                }
                else {
                    cast[f32](-1.0)
                }
                if char_width < 0.0 {
                    char_width = build_load_glyph_get_advance_or_fallback(baked, c)
                }
                char_width *= scale

                if line_width + char_width >= max_width {
                    s = prev_s
                    break
                }

                line_width += char_width
            }
            while s < text_end_display
        }
        case None => {}
    }

    if text_size.x < line_width {
        text_size.x = line_width
    }

    match out_offset {
        case Some(offset) => offset^ = f32.[line_width, text_size.y + line_height] // offset allow for the possibility of sitting after a trailing \n
        case None => {}
    }

    if line_width > 0 || text_size.y == 0.0 {
        // whereas size.y will ignore the trailing \n
        text_size.y += line_height
    }

    match out_remaining {
        case Some(remaining) => remaining^ = s
        case None => {}
    }

    return text_size
}

/**
 * utf8
 *
 * @param size The font size, in pixels.
 * @param max_width In pixels: FLT_MAX for no limit.
 * @param wrap_width In pixels; 0 doesn't wrap.
 * @param text UTF-8.
 * @param out_remaining Set to the offset in text measuring stopped at; null for none.
 * @return The width of the widest line and the height of the lines, in pixels.
 */
font_calc_text_size_a :: fn(
    font : ptr[mut ImFont],
    size : f32,
    max_width : f32,
    wrap_width : f32,
    text : string,
    out_remaining : ptr[mut usize]? = null
) -> ImVec2 {
    return im_font_calc_text_size_ex(
        font,
        size,
        max_width,
        wrap_width,
        text,
        text.count,
        out_remaining,
        null,
        ImDrawTextFlags_None
    )
}

// Note: as with every ImDrawList drawing function, this expects that the font atlas texture is bound.
font_render_char :: fn(
    font : ptr[mut ImFont],
    draw_list : ptr[mut ImDrawList],
    size : f32,
    pos : ImVec2,
    col_in : u32,
    c : u32,
    cpu_fine_clip : ptr[ImVec4]? = null
) {
    baked :: font_get_font_baked(font, size) or_return void
    glyph :: font_baked_find_glyph(baked, c)
    if glyph.visible == 0 {
        return void
    }
    col := col_in
    if glyph.colored != 0 {
        col |= ~IM_COL32_A_MASK
    }
    scale :: if size >= 0.0 { size / baked.size } else { cast[f32](1.0) }
    x := pos.x
    y := pos.y
    if (draw_list.flags & ImDrawFlags_TextNoPixelSnap) == 0 {
        x = im_trunc(x)
        y = im_trunc(y)
    }

    x1 := x + glyph.x0 * scale
    x2 := x + glyph.x1 * scale
    match cpu_fine_clip {
        case Some(clip) => {
            if x1 > clip.z || x2 < clip.x {
                return void
            }
        }
        case None => {}
    }
    y1 := y + glyph.y0 * scale
    y2 := y + glyph.y1 * scale
    u1 := glyph.u0
    v1 := glyph.v0
    u2 := glyph.u1
    v2 := glyph.v1

    /*
     * Always CPU fine clip. Code extracted from font_render_text().
     * CPU side clipping used to fit text in their frame when the frame is too small. Only does clipping for axis
     * aligned quads.
     */
    match cpu_fine_clip {
        case Some(clip) => {
            if x1 < clip.x {
                u1 = u1 + (1.0 - (x2 - clip.x) / (x2 - x1)) * (u2 - u1)
                x1 = clip.x
            }
            if y1 < clip.y {
                v1 = v1 + (1.0 - (y2 - clip.y) / (y2 - y1)) * (v2 - v1)
                y1 = clip.y
            }
            if x2 > clip.z {
                u2 = u1 + ((clip.z - x1) / (x2 - x1)) * (u2 - u1)
                x2 = clip.z
            }
            if y2 > clip.w {
                v2 = v1 + ((clip.w - y1) / (y2 - y1)) * (v2 - v1)
                y2 = clip.w
            }
            if y1 >= y2 {
                return void
            }
        }
        case None => {}
    }
    draw_list_prim_reserve(draw_list, 6, 4)
    draw_list_prim_rect_uv(draw_list, f32.[x1, y1], f32.[x2, y2], f32.[u1, v1], f32.[u2, v2], col)
}

/** The offset of the next line break in text from an offset, or none: upstream's ImMemchr(s, '\n', text_end - s). */
im_text_find_line_end :: fn(text : string, from : usize) -> usize? {
    bytes :: string_bytes(text)
    for i in from..<bytes.count {
        if bytes[i] == '\n' {
            return i
        }
    }
    return null
}

/*
 * Note: as with every ImDrawList drawing function, this expects that the font atlas texture is bound.
 * DO NOT CALL DIRECTLY THIS WILL CHANGE WILDLY IN 2026. Use draw_list_add_text().
 */
/**
 * ImFont::RenderText: text's glyphs as textured quads into a draw list.
 *
 * @param size The font size, in pixels.
 * @param pos The first line's top left, in pixels; snapped to whole pixels unless the list's flags say not to.
 * @param clip_rect x1, y1, x2, y2: glyphs wholly outside it are skipped; with ImDrawTextFlags_CpuFineClip, those
 *     across it are cut.
 * @param text_in UTF-8, upstream's text_begin to text_end.
 * @param wrap_width In pixels; 0 or less doesn't wrap.
 * @param flags_in ImDrawTextFlags_; the draw list's flags are added.
 */
font_render_text :: fn(
    font : ptr[mut ImFont],
    draw_list : ptr[mut ImDrawList],
    size : f32,
    pos : ImVec2,
    col : u32,
    clip_rect : ImVec4,
    text_in : string,
    wrap_width : f32 = 0.0,
    flags_in : ImDrawTextFlags = ImDrawTextFlags_None
) {
    // Upstream's 'goto begin': a retry when loading glyphs changed the texture
    loop {
        // Align to be pixel perfect
        x := pos.x
        y := pos.y
        if y > clip_rect.w {
            return void
        }
        flags :: flags_in | cast[ImDrawTextFlags](draw_list.flags)
        if (flags & cast[ImDrawTextFlags](ImDrawFlags_TextNoPixelSnap)) == 0 {
            x = im_trunc(x)
            y = im_trunc(y)
        }

        text_end := text_in.count // ImGui:: functions generally already provides a valid text_end, so this is merely to handle direct calls.

        line_height :: size
        baked :: font_get_font_baked(font, size) or_return void

        scale :: size / baked.size
        origin_x :: x
        word_wrap_enabled :: wrap_width > 0.0

        // Fast-forward to first visible line
        s := cast[usize](0)
        if y + line_height < clip_rect.y {
            loop {
                line_end :: im_text_find_line_end(text_in, s)
                if word_wrap_enabled {
                    /*
                     * FIXME-OPT: This is not optimal as do first do a search for \n before calling
                     * CalcWordWrapPosition(). If the specs for CalcWordWrapPosition() were reworked to optionally
                     * return on \n we could combine both. However it is still better than nothing performing the
                     * fast-forward!
                     */
                    end :: min(line_end or_else text_end, text_end)
                    assert(s <= end, "ImFont::RenderText: past the text")
                    s = s
                        + im_font_calc_word_wrap_position_ex(font, size, text_in[min(s, end)..<end], wrap_width, flags)
                    s = im_text_calc_word_wrap_next_line_start_at(text_in, s, flags)
                }
                else {
                    match line_end {
                        case Some(at) => s = at + 1
                        case None => s = text_end
                    }
                }
                y += line_height
            }
            while y + line_height < clip_rect.y && s < text_end
        }

        /*
         * For large text, scan for the last visible line in order to avoid over-reserving in the call to
         * draw_list_prim_reserve() Note that very large horizontal line will still be affected by the issue (e.g. a one
         * megabyte string buffer without a newline will likely crash atm)
         */
        if text_end - min(s, text_end) > 10000 && !word_wrap_enabled {
            s_end := s
            y_end := y
            loop {
                match im_text_find_line_end(text_in, s_end) {
                    case Some(at) => s_end = at + 1
                    case None => s_end = text_end
                }
                y_end += line_height
            }
            while y_end < clip_rect.w && s_end < text_end
            text_end = s_end
        }
        if s >= text_end {
            return void
        }

        // Reserve vertices for remaining worse case (over-reserving is useful and easily amortized)
        vtx_count_max :: (text_end - s) * 4
        idx_count_max :: (text_end - s) * 6
        draw_list_prim_reserve(draw_list, cast[i32](idx_count_max), cast[i32](vtx_count_max))
        start_vtx :: draw_list.vtx_write_ptr
        start_idx :: draw_list.idx_write_ptr
        start_vtx_current_idx :: draw_list.vtx_current_idx
        cmd_count :: draw_list.cmd_buffer.count
        cpu_fine_clip :: (flags & ImDrawTextFlags_CpuFineClip) != 0

        col_untinted :: col | ~IM_COL32_A_MASK
        word_wrap_eol : usize? = null

        loop {
            if word_wrap_enabled {
                /*
                 * Calculate how far we can render. Requires two passes on the string data but keeps the code simple and
                 * not intrusive for what's essentially an uncommon feature.
                 */
                if word_wrap_eol is_none {
                    assert(s <= text_end, "ImFont::RenderText: past the text")
                    end :: min(text_end, text_in.count)
                    word_wrap_eol = s
                        + im_font_calc_word_wrap_position_ex(
                            font,
                            size,
                            text_in[min(s, end)..<end],
                            wrap_width - (x - origin_x),
                            flags
                        )
                }

                if s >= (word_wrap_eol or_else 0) {
                    x = origin_x
                    y += line_height
                    if y > clip_rect.w {
                        break // break out of main loop
                    }
                    word_wrap_eol = null
                    s = im_text_calc_word_wrap_next_line_start_at(text_in, s, flags) // Wrapping skips upcoming blanks
                    continue
                }
            }

            // Decode and advance source
            c, length :: im_text_decode_at(text_in, s)
            s += length

            if c < 32 {
                if c == cast[u32]('\n') {
                    x = origin_x
                    y += line_height
                    if y > clip_rect.w {
                        break // break out of main loop
                    }
                    continue
                }
                if c == cast[u32]('\r') {
                    continue
                }
            }

            glyph :: font_baked_find_glyph(baked, c)
            /*
             * if (glyph == NULL)
             *    continue;
             */

            char_width :: glyph.advance_x * scale
            if glyph.visible != 0 {
                /*
                 * We don't do a second finer clipping test on the Y axis as we've already skipped anything before
                 * clip_rect.y and exit once we pass clip_rect.w
                 */
                x1 := x + glyph.x0 * scale
                x2 := x + glyph.x1 * scale
                y1 := y + glyph.y0 * scale
                y2 := y + glyph.y1 * scale
                if x1 <= clip_rect.z && x2 >= clip_rect.x {
                    // Render a character
                    u1 := glyph.u0
                    v1 := glyph.v0
                    u2 := glyph.u1
                    v2 := glyph.v1

                    /*
                     * CPU side clipping used to fit text in their frame when the frame is too small. Only does clipping
                     * for axis aligned quads.
                     */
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

                    // Support for untinted glyphs
                    glyph_col :: if glyph.colored != 0 { col_untinted } else { col }

                    /*
                     * Upstream inlines draw_list_prim_rect_uv() here, writing through locals it commits at the end,
                     * for debug builds' sake; this calls it, which moves the draw list's write positions and
                     * vtx_current_idx as it goes, so the retry below puts vtx_current_idx back.
                     */
                    draw_list_prim_rect_uv(draw_list, f32.[x1, y1], f32.[x2, y2], f32.[u1, v1], f32.[u2, v2], glyph_col)
                }
            }
            x += char_width
        }
        while s < text_end

        idx_used :: min(draw_list.idx_write_ptr - start_idx, idx_count_max)
        vtx_used :: min(draw_list.vtx_write_ptr - start_vtx, vtx_count_max)

        /*
         * Edge case: calling font_render_text() with unloaded glyphs triggering texture change. It doesn't happen via
         * ImGui:: calls because CalcTextSize() is always used.
         */
        if cmd_count != draw_list.cmd_buffer.count {
            assert(
                runtime.peek(draw_list.cmd_buffer).elem_count == 0,
                "ImFont::RenderText: the new command has elements"
            )
            runtime.pop(&draw_list.cmd_buffer)
            draw_list_prim_unreserve(draw_list, cast[i32](idx_count_max), cast[i32](vtx_count_max))
            draw_list.vtx_current_idx = start_vtx_current_idx
            draw_list_add_draw_cmd(draw_list)
            // IMGUI_DEBUG_LOG("RenderText: cancel and retry to missing glyphs.\n"); // [DEBUG]
            continue
        }

        // Give back unused vertices (clipped ones, blanks) ~ this is essentially a PrimUnreserve() action.
        draw_list_prim_unreserve(draw_list, cast[i32](idx_count_max - idx_used), cast[i32](vtx_count_max - vtx_used))
        return void
    }
}
