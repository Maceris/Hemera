package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontAtlas: glyph ranges helpers
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_GLYPH_RANGES_PORTED :: false

// [SECTION] ImFontAtlas: glyph ranges helpers

// Retrieve list of range (2 int per range, values are inclusive)
/** Basic Latin, Extended Latin */
font_atlas_get_glyph_ranges_default :: fn(font_atlas : ptr[mut ImFontAtlas]) -> ptr[u32]? {
    not_ported("ImFontAtlas::GetGlyphRangesDefault isn't ported")
}
