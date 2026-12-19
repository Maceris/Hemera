package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontGlyphRangesBuilder.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_GLYPH_RANGES_BUILDER_PORTED :: true

// [SECTION] ImFontGlyphRangesBuilder

/** Add string (each character of the UTF-8 string are added) */
font_glyph_ranges_builder_add_text :: fn(font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder], text : string) {
    at := cast[usize](0)
    loop {
        c, c_len :: im_text_decode_at(text, at)
        at += c_len
        font_glyph_ranges_builder_add_char(font_glyph_ranges_builder, c)
    }
    while at < text.count
}

/**
 * A pair of a zero-terminated list of ranges, as upstream walks them: ranges[n] and ranges[n + 1].
 *
 * @return first The first code point; 0 when there's no pair.
 * @return last The last, included; 0 when there's no pair.
 * @return ok False at the list's 0, or past its end.
 */
im_glyph_ranges_pair_at :: fn(ranges : u32[], n : usize) -> (first : u32, last : u32, ok : bool) {
    if ranges.count >= 2 && n <= ranges.count - 2 {
        if ranges[n] == 0 {
            return 0, 0, false
        }
        return ranges[n], ranges[n + 1], true
    }
    return 0, 0, false
}

/**
 * Add ranges, e.g. builder.AddRanges(ImFontAtlas::GetGlyphRangesDefault()) to force add all of ASCII/Latin+Ext
 *
 * @param ranges Pairs of first and last code points, zero-terminated.
 */
font_glyph_ranges_builder_add_ranges :: fn(
    font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder],
    ranges : u32[]
) {
    n := cast[usize](0)
    loop {
        first, last, ok :: im_glyph_ranges_pair_at(ranges, n)
        if !ok {
            break
        }
        c := first
        loop {
            font_glyph_ranges_builder_add_char(font_glyph_ranges_builder, c)
            c += 1
        }
        while c <= last && c <= IM_UNICODE_CODEPOINT_MAX // -V560
        n += 2
    }
}

/**
 * Output new ranges
 *
 * @param out_ranges Appended to: pairs of first and last code points of the characters added, then a 0.
 */
font_glyph_ranges_builder_build_ranges :: fn(
    font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder],
    out_ranges : ptr[mut u32[..]]
) {
    max_codepoint :: IM_UNICODE_CODEPOINT_MAX
    // Hemera: a generic bound to u32[..] and to ImGuiID[..] collides, so u32[..] goes as the alias's
    out :: cast[ptr[mut ImGuiID[..]]](out_ranges)
    n := cast[u32](0)
    loop {
        if font_glyph_ranges_builder_get_bit(font_glyph_ranges_builder, cast[usize](n)) {
            runtime.array_add(out, n)
            loop {
                n += 1
            }
            while n < max_codepoint && font_glyph_ranges_builder_get_bit(font_glyph_ranges_builder, cast[usize](n + 1))
            runtime.array_add(out, n)
        }
        n += 1
    }
    while n <= max_codepoint
    runtime.array_add(out, cast[u32](0))
}
