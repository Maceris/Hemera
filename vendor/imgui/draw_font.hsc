package imgui

import unicode from "std:unicode"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontBaked, ImFont
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_FONT_PORTED :: false

// [SECTION] ImFontBaked, ImFont

font_baked_clear_output_data :: fn(g : ptr[mut ImGuiContext], font_baked : ptr[mut ImFontBaked]) {
    not_ported("ImFontBaked::ClearOutputData isn't ported")
}

font_clear_output_data :: fn(g : ptr[mut ImGuiContext], font : ptr[mut ImFont]) {
    not_ported("ImFont::ClearOutputData isn't ported")
}

/*
 * API is designed this way to avoid exposing the 8K page size
 * e.g. use with IsGlyphRangeUnused(0, 255)
 */
font_is_glyph_range_unused :: fn(font : ptr[mut ImFont], c_begin : u32, c_last : u32) -> bool {
    not_ported("ImFont::IsGlyphRangeUnused isn't ported")
}

/*
 * x0/y0/x1/y1 are offset from the character upper-left layout position, in pixels. Therefore x0/y0 are often fairly
 * close to zero. Not to be mistaken with texture coordinates, which are held by u0/v0/u1/v1 in normalized format
 * (0.0..1.0 on each texture axis).
 * - 'src' is not necessarily == 'this->Sources' because multiple source fonts+configs can be used to build one target
 *   font.
 */
im_font_atlas_baked_add_font_glyph :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked],
    src : ptr[mut ImFontConfig],
    in_glyph : ptr[ImFontGlyph]
) -> ptr[mut ImFontGlyph]? {
    not_ported("ImFontAtlasBakedAddFontGlyph isn't ported")
}

// FIXME: Code is duplicated with code above.
im_font_atlas_baked_add_font_glyph_advanced_x :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked],
    src : ptr[mut ImFontConfig],
    codepoint : u32,
    advance_x : f32
) {
    not_ported("ImFontAtlasBakedAddFontGlyphAdvancedX isn't ported")
}

// Copy to texture, post-process and queue update for backend
im_font_atlas_baked_set_font_glyph_bitmap :: fn(
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked],
    src : ptr[mut ImFontConfig],
    glyph : ptr[mut ImFontGlyph],
    r : ptr[mut ImTextureRect],
    src_pixels : ptr[u8],
    src_fmt : ImTextureFormat,
    src_pitch : i32
) {
    not_ported("ImFontAtlasBakedSetFontGlyphBitmap isn't ported")
}

// Find glyph, load if necessary, return fallback if missing
/** ImFontBaked::FindGlyph: a character's glyph, or the fallback's. */
font_baked_find_glyph :: fn(atlas : ptr[ImFontAtlas], c : u32) -> ptr[ImFontGlyph] {
    if c >= FIRST_CHAR && c <= LAST_CHAR {
        return &atlas.glyphs[c - FIRST_CHAR]
    }
    return &atlas.glyphs[FALLBACK_CHAR - FIRST_CHAR]
}

// Attempt to load but when missing, return NULL instead of FallbackGlyph
/** Return NULL if glyph doesn't exist */
font_baked_find_glyph_no_fallback :: fn(
    g : ptr[mut ImGuiContext],
    font_baked : ptr[mut ImFontBaked],
    c : u32
) -> ptr[mut ImFontGlyph]? {
    not_ported("ImFontBaked::FindGlyphNoFallback isn't ported")
}

font_baked_is_glyph_loaded :: fn(font_baked : ptr[mut ImFontBaked], c : u32) -> bool {
    not_ported("ImFontBaked::IsGlyphLoaded isn't ported")
}

// This is not fast query
font_is_glyph_in_font :: fn(font : ptr[mut ImFont], c : u32) -> bool {
    not_ported("ImFont::IsGlyphInFont isn't ported")
}

font_baked_get_char_advance :: fn(g : ptr[mut ImGuiContext], font_baked : ptr[mut ImFontBaked], c : u32) -> f32 {
    not_ported("ImFontBaked::GetCharAdvance isn't ported")
}

im_font_atlas_baked_get_id :: fn(font_id : ImGuiID, baked_size : f32, rasterizer_density : f32) -> ImGuiID {
    not_ported("ImFontAtlasBakedGetId isn't ported")
}

// ImFontBaked pointers are valid for the entire frame but shall never be kept between frames.
/** Get or create baked data for given size */
font_get_font_baked :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    font_size : f32,
    density : f32 = -1.0
) -> ptr[mut ImFontBaked]? {
    not_ported("ImFont::GetFontBaked isn't ported")
}

im_font_atlas_baked_get_or_add :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    font_size : f32,
    font_rasterizer_density : f32
) -> ptr[mut ImFontBaked]? {
    not_ported("ImFontAtlasBakedGetOrAdd isn't ported")
}

// Trim trailing space and find beginning of next line
/** trim trailing space and find beginning of next line */
im_text_calc_word_wrap_next_line_start :: fn(text : string, flags : ImDrawTextFlags = ImDrawTextFlags_None) -> string {
    not_ported("ImTextCalcWordWrapNextLineStart isn't ported")
}

im_text_classifier_clear :: fn(
    bits : ptr[mut u32],
    codepoint_min : u32,
    codepoint_end : u32,
    char_class : ImWcharClass
) {
    not_ported("ImTextClassifierClear isn't ported")
}

im_text_classifier_set_char_class :: fn(
    bits : ptr[mut u32],
    codepoint_min : u32,
    codepoint_end : u32,
    char_class : ImWcharClass,
    c : u32
) {
    not_ported("ImTextClassifierSetCharClass isn't ported")
}

im_text_classifier_set_char_class_from_str :: fn(
    bits : ptr[mut u32],
    codepoint_min : u32,
    codepoint_end : u32,
    char_class : ImWcharClass,
    s : string
) {
    not_ported("ImTextClassifierSetCharClassFromStr isn't ported")
}

// Upstream's static: static ImU32 g_CharClassifierIsSeparator_0000_007f[128 / 16] = {}

// Upstream's static: static ImU32 g_CharClassifierIsSeparator_3000_300f[ 16 / 16] = {}

im_text_init_classifiers :: fn() {
    not_ported("ImTextInitClassifiers isn't ported")
}

/*
 * Simple word-wrapping for English, not full-featured. Please submit failing cases!
 * This will return the next location to wrap from. If no wrapping if necessary, this will fast-forward to e.g.
 * text_end. Refer to imgui_test_suite's "drawlist_text_wordwrap_1" for tests.
 */
im_font_calc_word_wrap_position_ex :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    size : f32,
    text : string,
    wrap_width : f32,
    flags : ImDrawTextFlags = ImDrawTextFlags_None
) -> string {
    not_ported("ImFontCalcWordWrapPositionEx isn't ported")
}

font_calc_word_wrap_position :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    size : f32,
    text : string,
    wrap_width : f32
) -> string {
    not_ported("ImFont::CalcWordWrapPosition isn't ported")
}

im_font_calc_text_size_ex :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    size : f32,
    max_width : f32,
    wrap_width : f32,
    text_begin : string,
    text_end_display : string,
    out_remaining : string[],
    out_offset : ptr[mut ImVec2],
    flags : ImDrawTextFlags
) -> ImVec2 {
    not_ported("ImFontCalcTextSizeEx isn't ported")
}

// Upstream's default, not translated: out_remaining = NULL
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

// Note: as with every ImDrawList drawing function, this expects that the font atlas texture is bound.
font_render_char :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    draw_list : ptr[mut ImDrawList],
    size : f32,
    pos : ImVec2,
    col : u32,
    c : u32,
    cpu_fine_clip : ptr[ImVec4]? = null
) {
    not_ported("ImFont::RenderChar isn't ported")
}

/*
 * Note: as with every ImDrawList drawing function, this expects that the font atlas texture is bound.
 * DO NOT CALL DIRECTLY THIS WILL CHANGE WILDLY IN 2026. Use ImDrawList::AddText().
 */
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
    draw_list_prim_reserve(dl, cast[i32](idx_count_max), cast[i32](vtx_count_max))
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
        cast[i32](idx_count_max - min(idx_used, idx_count_max)),
        cast[i32](vtx_count_max - min(vtx_used, vtx_count_max))
    )
}
