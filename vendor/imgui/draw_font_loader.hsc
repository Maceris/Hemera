package imgui

import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontAtlas: backend for stb_truetype
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_FONT_LOADER_PORTED :: false

// [SECTION] ImFontAtlas: backend for stb_truetype

// One for each ConfigData
ImGui_ImplStbTrueType_FontSrcData :: struct {
    font_info : fonts.KeptFont,
    scale_factor : f32,
}

im_gui_impl_stb_true_type_font_src_init :: fn(
    g : ptr[mut ImGuiContext],
    a0 : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig]
) -> bool {
    not_ported("ImGui_ImplStbTrueType_FontSrcInit isn't ported")
}

im_gui_impl_stb_true_type_font_src_destroy :: fn(a0 : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) {
    not_ported("ImGui_ImplStbTrueType_FontSrcDestroy isn't ported")
}

im_gui_impl_stb_true_type_font_src_get_glyph_index_from_codepoint :: fn(
    a0 : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    codepoint : u32
) -> i32 {
    not_ported("ImGui_ImplStbTrueType_FontSrcGetGlyphIndexFromCodepoint isn't ported")
}

im_gui_impl_stb_true_type_font_src_contains_glyph :: fn(
    a0 : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    glyph_index : i32
) -> bool {
    not_ported("ImGui_ImplStbTrueType_FontSrcContainsGlyph isn't ported")
}

im_gui_impl_stb_true_type_font_baked_init :: fn(
    a0 : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    baked : ptr[mut ImFontBaked],
    a3 : rawptr
) -> bool {
    not_ported("ImGui_ImplStbTrueType_FontBakedInit isn't ported")
}

im_gui_impl_stb_true_type_font_baked_load_glyph :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig],
    baked : ptr[mut ImFontBaked],
    a3 : rawptr,
    glyph_index : i32,
    out_glyph : ptr[mut ImFontGlyph],
    out_advance_x : ptr[mut f32]
) -> bool {
    not_ported("ImGui_ImplStbTrueType_FontBakedLoadGlyph isn't ported")
}

im_font_atlas_get_font_loader_for_stb_truetype :: fn(g : ptr[mut ImGuiContext]) -> ptr[ImFontLoader]? {
    not_ported("ImFontAtlasGetFontLoaderForStbTruetype isn't ported")
}
