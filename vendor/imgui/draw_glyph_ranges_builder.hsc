package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontGlyphRangesBuilder
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_GLYPH_RANGES_BUILDER_PORTED :: false

// [SECTION] ImFontGlyphRangesBuilder

/** Add string (each character of the UTF-8 string are added) */
font_glyph_ranges_builder_add_text :: fn(font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder], text : string) {
    not_ported("ImFontGlyphRangesBuilder::AddText isn't ported")
}

/** Add ranges, e.g. builder.AddRanges(ImFontAtlas::GetGlyphRangesDefault()) to force add all of ASCII/Latin+Ext */
font_glyph_ranges_builder_add_ranges :: fn(
    font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder],
    ranges : ptr[u32]
) {
    not_ported("ImFontGlyphRangesBuilder::AddRanges isn't ported")
}

/** Output new ranges */
font_glyph_ranges_builder_build_ranges :: fn(
    font_glyph_ranges_builder : ptr[mut ImFontGlyphRangesBuilder],
    out_ranges : ptr[mut u32[..]]
) {
    not_ported("ImFontGlyphRangesBuilder::BuildRanges isn't ported")
}
