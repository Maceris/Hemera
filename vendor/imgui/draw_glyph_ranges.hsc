package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontAtlas: glyph ranges helpers.
 *
 * Only GetGlyphRangesDefault() is ported: the other GetGlyphRangesXXX() are obsolete since 1.92, whose atlas loads
 * glyphs as they're used.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_GLYPH_RANGES_PORTED :: true

// [SECTION] ImFontAtlas: glyph ranges helpers

/** Upstream's static ranges[]: Basic Latin + Latin Supplement, zero-terminated. */
IM_GLYPH_RANGES_DEFAULT :: u32.[
    0x0020, 0x00FF, // Basic Latin + Latin Supplement
    0
]

// Retrieve list of range (2 int per range, values are inclusive)
/**
 * Basic Latin, Extended Latin
 *
 * @return Pairs of first and last code points, zero-terminated; a constant.
 */
font_atlas_get_glyph_ranges_default :: fn(font_atlas : ptr[ImFontAtlas]) -> u32[] {
    return IM_GLYPH_RANGES_DEFAULT[0..<IM_GLYPH_RANGES_DEFAULT.count]
}
