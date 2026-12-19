package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import canvas from "std:canvas"
import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section ImFontAtlas, ImFontAtlasBuilder
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_FONT_ATLAS_PORTED :: false

// [SECTION] ImFontAtlas, ImFontAtlasBuilder

/** Actual texture will be 2 times that + 1 spacing. */
FONT_ATLAS_DEFAULT_TEX_DATA_W : i32 : 122

FONT_ATLAS_DEFAULT_TEX_DATA_H : i32 : 27

/*
 * Upstream's static: static const char FONT_ATLAS_DEFAULT_TEX_DATA_PIXELS[FONT_ATLAS_DEFAULT_TEX_DATA_W *
 * FONT_ATLAS_DEFA
 */

// Upstream's static: static const ImVec2 FONT_ATLAS_DEFAULT_TEX_CURSOR_DATA[ImGuiMouseCursor_COUNT][3] =

/*
 * You probably should not call this directly. It is not well specified.
 * If you want to replace all your fonts mid-frame, most likely you should instead call ClearFonts() then load the new
 * fonts. Calling this mid-frame will discard the CPU-side copy of the texture data which is generally unreliable as you
 * may have textures queued for creation or updates.
 */
/** Clear everything (fonts + textures). Don't call mid-frame! */
font_atlas_clear :: fn(g : ptr[mut ImGuiContext], font_atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlas::Clear isn't ported")
}

/** Clear input+output font data/glyphs. New fonts and textures will be recreated afterwards. */
font_atlas_clear_fonts :: fn(g : ptr[mut ImGuiContext], font_atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlas::ClearFonts isn't ported")
}

/**
 * [OBSOLETE] Clear input data (all ImFontConfig structures including sizes, TTF data, glyph ranges, etc.) = all the
 * data used to build the texture and fonts.
 */
font_atlas_clear_input_data :: fn(g : ptr[mut ImGuiContext], font_atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlas::ClearInputData isn't ported")
}

// Clear CPU-side copy of the texture data.
/**
 * [OBSOLETE] Clear CPU-side copy of the texture data. Saves RAM once the texture has been copied to graphics memory.
 */
font_atlas_clear_tex_data :: fn(g : ptr[mut ImGuiContext], font_atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlas::ClearTexData isn't ported")
}

/** Compact cached glyphs and texture. */
font_atlas_compact_cache :: fn(g : ptr[mut ImGuiContext], font_atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlas::CompactCache isn't ported")
}

/** Change font loader at runtime. */
font_atlas_set_font_loader :: fn(font_atlas : ptr[mut ImFontAtlas], font_loader : ptr[ImFontLoader]) {
    not_ported("ImFontAtlas::SetFontLoader isn't ported")
}

im_font_atlas_build_update_renderer_has_textures_from_context :: fn(atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildUpdateRendererHasTexturesFromContext isn't ported")
}

/*
 * Called by NewFrame() for atlases owned by a context.
 * If you manually manage font atlases, you'll need to call this yourself.
 * - 'frame_count' needs to be provided because we can gc/prioritize baked fonts based on their age.
 * - 'frame_count' may not match those of all imgui contexts using this atlas, as contexts may be updated at different
 *   frequencies. But generally you can use ImGui::GetFrameCount() on one of your contexts.
 */
im_font_atlas_update_new_frame :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    frame_count : i32,
    renderer_has_textures : bool
) {
    not_ported("ImFontAtlasUpdateNewFrame isn't ported")
}

im_texture_data_update_new_frame :: fn(tex : ptr[mut ImTextureData]) -> bool {
    not_ported("ImTextureDataUpdateNewFrame isn't ported")
}

im_font_atlas_texture_block_convert :: fn(
    src_pixels : ptr[u8],
    src_fmt : ImTextureFormat,
    src_pitch : i32,
    dst_pixels : ptr[mut u8],
    dst_fmt : ImTextureFormat,
    dst_pitch : i32,
    w : i32,
    h : i32
) {
    not_ported("ImFontAtlasTextureBlockConvert isn't ported")
}

/*
 * Source buffer may be written to (used for in-place mods).
 * Post-process hooks may eventually be added here.
 */
im_font_atlas_texture_block_post_process :: fn(data : ptr[mut ImFontAtlasPostProcessData]) {
    not_ported("ImFontAtlasTextureBlockPostProcess isn't ported")
}

im_font_atlas_texture_block_post_process_multiply :: fn(
    data : ptr[mut ImFontAtlasPostProcessData],
    multiply_factor : f32
) {
    not_ported("ImFontAtlasTextureBlockPostProcessMultiply isn't ported")
}

// Fill with single color. We don't use this directly but it is convenient for anyone working on uploading custom rects.
im_font_atlas_texture_block_fill :: fn(
    dst_tex : ptr[mut ImTextureData],
    dst_x : i32,
    dst_y : i32,
    w : i32,
    h : i32,
    col : u32
) {
    not_ported("ImFontAtlasTextureBlockFill isn't ported")
}

// Copy block from one texture to another
im_font_atlas_texture_block_copy :: fn(
    src_tex : ptr[mut ImTextureData],
    src_x : i32,
    src_y : i32,
    dst_tex : ptr[mut ImTextureData],
    dst_x : i32,
    dst_y : i32,
    w : i32,
    h : i32
) {
    not_ported("ImFontAtlasTextureBlockCopy isn't ported")
}

im_font_atlas_texture_block_queue_upload :: fn(
    atlas : ptr[mut ImFontAtlas],
    tex : ptr[mut ImTextureData],
    x : i32,
    y : i32,
    w : i32,
    h : i32
) {
    not_ported("ImFontAtlasTextureBlockQueueUpload isn't ported")
}

// Queue texture block update for renderer backend
im_texture_data_queue_upload :: fn(tex : ptr[mut ImTextureData], x : i32, y : i32, w : i32, h : i32) {
    not_ported("ImTextureDataQueueUpload isn't ported")
}

font_atlas_add_font :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    font_cfg : ptr[ImFontConfig]
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFont isn't ported")
}

decode85_byte :: fn(c : u8) -> u32 {
    not_ported("Decode85Byte isn't ported")
}

decode85 :: fn(src : ptr[u8], dst : ptr[mut u8]) {
    not_ported("Decode85 isn't ported")
}

/*
 * This duplicates some of the logic in UpdateFontsNewFrame() which is a bit chicken-and-eggy/tricky to extract due to
 * variety of codepaths and possible initialization ordering. Note how multi-viewports w/ io.ConfigDpiScaleFonts=true
 * will alter style.FontScaleDpi
 */
im_font_atlas_heuristic_should_use_default_vector_font :: fn(atlas : ptr[mut ImFontAtlas]) -> bool {
    not_ported("ImFontAtlasHeuristicShouldUseDefaultVectorFont isn't ported")
}

/*
 * Legacy function with heuristic to select Pixel or Vector font.
 * The selection is based on (style.FontSizeBase * style.FontScaleMain * style.FontScaleDpi *
 * io.DisplayFramebufferScale) reaching a small threshold at the time of adding the default font. Prefer calling
 * AddFontDefaultVector() or AddFontDefaultBitmap() based on your own logic.
 */
/** Selects between AddFontDefaultVector() and AddFontDefaultBitmap(). */
font_atlas_add_font_default :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    font_cfg : ptr[ImFontConfig]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontDefault isn't ported")
}

/*
 * Load embedded ProggyClean.ttf. Default size 13, disable oversampling.
 * If you want a similar font which may be better scaled, consider using AddFontDefaultVector().
 */
/** Embedded classic pixel-clean font. Recommended at Size 13px with no scaling. */
font_atlas_add_font_default_bitmap :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    font_cfg : ptr[ImFontConfig]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontDefaultBitmap isn't ported")
}

/*
 * Load a minimal version of ProggyForever, designed to match our good old ProggyClean, but nicely scalable.
 * (See build script in https://github.com/ocornut/proggyforever for details)
 */
/** Embedded scalable font. Recommended at any higher size. */
font_atlas_add_font_default_vector :: fn(
    font_atlas : ptr[mut ImFontAtlas],
    font_cfg : ptr[ImFontConfig]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontDefaultVector isn't ported")
}

font_atlas_add_font_from_file_ttf :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    filename : string,
    size_pixels : f32 = 0.0,
    font_cfg : ptr[ImFontConfig]? = null,
    glyph_ranges : ptr[u32]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontFromFileTTF isn't ported")
}

/*
 * NB: Transfer ownership of 'font_data' to ImFontAtlas, unless font_cfg_template->FontDataOwnedByAtlas == false. Owned
 * TTF buffer will be deleted after Build().
 */
/**
 * Note: Transfer ownership of 'ttf_data' to ImFontAtlas! Will be deleted after destruction of the atlas. Set
 * font_cfg->FontDataOwnedByAtlas=false to keep ownership of your data and it won't be freed.
 */
font_atlas_add_font_from_memory_ttf :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    font_data : rawptr,
    font_data_size : i32,
    size_pixels : f32 = 0.0,
    font_cfg : ptr[ImFontConfig]? = null,
    glyph_ranges : ptr[u32]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontFromMemoryTTF isn't ported")
}

/** 'compressed_font_data' still owned by caller. Compress with binary_to_compressed_c.cpp. */
font_atlas_add_font_from_memory_compressed_ttf :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    compressed_font_data : rawptr,
    compressed_font_data_size : i32,
    size_pixels : f32 = 0.0,
    font_cfg : ptr[ImFontConfig]? = null,
    glyph_ranges : ptr[u32]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontFromMemoryCompressedTTF isn't ported")
}

/**
 * 'compressed_font_data_base85' still owned by caller. Compress with binary_to_compressed_c.cpp with -base85 parameter.
 */
font_atlas_add_font_from_memory_compressed_base85_ttf :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    compressed_font_data_base85 : string,
    size_pixels : f32 = 0.0,
    font_cfg : ptr[ImFontConfig]? = null,
    glyph_ranges : ptr[u32]? = null
) -> ptr[mut ImFont]? {
    not_ported("ImFontAtlas::AddFontFromMemoryCompressedBase85TTF isn't ported")
}

/*
 * On font removal we need to remove references (otherwise we could queue removal?)
 * We allow old_font == new_font which forces updating all values (e.g. sizes)
 */
im_font_atlas_build_notify_set_font :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    old_font : ptr[mut ImFont],
    new_font : ptr[mut ImFont]
) {
    not_ported("ImFontAtlasBuildNotifySetFont isn't ported")
}

/** Remove a font */
font_atlas_remove_font :: fn(g : ptr[mut ImGuiContext], font_atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) {
    not_ported("ImFontAtlas::RemoveFont isn't ported")
}

/*
 * At it is common to do an AddCustomRect() followed by a GetCustomRect(), we provide an optional 'ImFontAtlasRect*
 * out_r = NULL' argument to retrieve the info straight away.
 */
/** Register a rectangle. Return -1 (ImFontAtlasRectId_Invalid) on error. */
font_atlas_add_custom_rect :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    width : i32,
    height : i32,
    out_r : ptr[mut ImFontAtlasRect]? = null
) -> ImFontAtlasRectId {
    not_ported("ImFontAtlas::AddCustomRect isn't ported")
}

/** Unregister a rectangle. Existing pixels will stay in texture until resized / garbage collected. */
font_atlas_remove_custom_rect :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[mut ImFontAtlas],
    id : ImFontAtlasRectId
) {
    not_ported("ImFontAtlas::RemoveCustomRect isn't ported")
}

/** Get rectangle coordinates for current texture. Valid immediately, never store this (read above)! */
font_atlas_get_custom_rect :: fn(
    g : ptr[mut ImGuiContext],
    font_atlas : ptr[ImFontAtlas],
    id : ImFontAtlasRectId,
    out_r : ptr[mut ImFontAtlasRect]
) -> bool {
    not_ported("ImFontAtlas::GetCustomRect isn't ported")
}

im_font_atlas_get_mouse_cursor_tex_data :: fn(
    atlas : ptr[mut ImFontAtlas],
    cursor_type : ImGuiMouseCursor,
    out_offset : ptr[mut ImVec2],
    out_size : ptr[mut ImVec2],
    out_uv_border : ptr[mut ImVec2[2]],
    out_uv_fill : ptr[mut ImVec2[2]]
) -> bool {
    not_ported("ImFontAtlasGetMouseCursorTexData isn't ported")
}

// When atlas->RendererHasTextures = true, this is only called if no font were loaded.
im_font_atlas_build_main :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildMain isn't ported")
}

im_font_atlas_build_get_oversample_factors :: fn(
    src : ptr[mut ImFontConfig],
    baked : ptr[mut ImFontBaked],
    out_oversample_h : ptr[mut i32],
    out_oversample_v : ptr[mut i32]
) {
    not_ported("ImFontAtlasBuildGetOversampleFactors isn't ported")
}

/*
 * Setup main font loader for the atlas
 * Every font source (ImFontConfig) will use this unless ImFontConfig::FontLoader specify a custom loader.
 */
im_font_atlas_build_setup_font_loader :: fn(atlas : ptr[mut ImFontAtlas], font_loader : ptr[ImFontLoader]) {
    not_ported("ImFontAtlasBuildSetupFontLoader isn't ported")
}

/*
 * Preload all glyph ranges for legacy backends.
 * This may lead to multiple texture creation which might be a little slower than before.
 */
/** Legacy */
im_font_atlas_build_legacy_preload_all_glyph_ranges :: fn(atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildLegacyPreloadAllGlyphRanges isn't ported")
}

// FIXME: May make ImFont::Sources a ImSpan<> and move ownership to ImFontAtlas
im_font_atlas_build_update_pointers :: fn(atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildUpdatePointers isn't ported")
}

// Render a white-colored bitmap encoded in a string
im_font_atlas_build_render_bitmap_from_string :: fn(
    atlas : ptr[mut ImFontAtlas],
    x : i32,
    y : i32,
    w : i32,
    h : i32,
    in_str : string,
    in_marker_char : u8
) {
    not_ported("ImFontAtlasBuildRenderBitmapFromString isn't ported")
}

im_font_atlas_build_update_tex_data_basic :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildUpdateTexDataBasic isn't ported")
}

init_corner_geometry :: fn(
    cx : f32,
    cy : f32,
    rounding : f32,
    circle_segment_max_error : f32,
    line_normals : ptr[mut ImVec2],
    line_distances : ptr[mut f32]
) -> i32 {
    not_ported("InitCornerGeometry isn't ported")
}

// Returns distance to convex shape limited by lines.
sample_convex :: fn(x : f32, y : f32, line_normals : ptr[ImVec2], line_distances : ptr[f32], num_lines : i32) -> f32 {
    not_ported("SampleConvex isn't ported")
}

sample_corner_fill_or_stroke :: fn(
    x : f32,
    y : f32,
    thickness : f32,
    line_normals : ptr[ImVec2],
    line_distances : ptr[f32],
    num_lines : i32
) -> u8 {
    not_ported("SampleCornerFillOrStroke isn't ported")
}

im_font_atlas_build_update_tex_data_corners :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildUpdateTexDataCorners isn't ported")
}

/** ImFontAtlasBuildUpdateLinesTexData: each width's row of the line texture, and its UVs. */
im_font_atlas_build_update_tex_data_lines :: fn(atlas : ptr[mut ImFontAtlas], r : PackRect, uv_scale : ImVec2) {
    // Rows 0 to WIDTH_MAX: a line of n solid texels between empty ones
    for n in cast[usize](0)..<(IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1) {
        y :: n
        line_width :: n
        pad_left :: (r.w - line_width) / 2
        for i in 0..<r.w {
            set_texel(atlas, r.x + i, r.y + y, if i >= pad_left && i < pad_left + line_width { 0xFF } else { 0x00 })
        }
        uv0 :: f32.[cast[f32](r.x + pad_left) - 0.5, cast[f32](r.y + y)] * uv_scale
        uv1 :: f32.[cast[f32](r.x + pad_left + line_width) + 0.5, cast[f32](r.y + y + 1)] * uv_scale
        half_v :: (uv0.y + uv1.y) * 0.5
        inv_line_width :: if line_width > 0 { 1.0 / cast[f32](line_width) } else { cast[f32](0) }
        atlas.tex_uv_lines[n] = f32.[uv0.x, uv1.x, half_v, inv_line_width]
    }
    // The detailed rows: thin widths super sampled, a ramp either side
    ramp : u8[IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT]
    for n in cast[usize](0)..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT {
        ramp[n] = cast[u8]((cast[f32](n) / cast[f32](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT)) * 255.0)
    }
    for n in cast[usize](0)..<IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT {
        y :: IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + n
        line_width :: 1 + n
        idx := cast[usize](0)
        for i in 0..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT {
            set_texel(atlas, r.x + idx, r.y + y, ramp[i])
            idx += 1
        }
        for solid in 0..<line_width {
            set_texel(atlas, r.x + idx, r.y + y, 0xFF)
            idx += 1
        }
        for i in 0..<IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT #reverse {
            set_texel(atlas, r.x + idx, r.y + y, ramp[i])
            idx += 1
        }
        loop {
            set_texel(atlas, r.x + idx, r.y + y, 0)
            idx += 1
        }
        while idx < r.w
        uv0 :: f32.[cast[f32](r.x) + 0.5, cast[f32](r.y + y)] * uv_scale
        uv1 :: f32.[cast[f32](r.x + IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT * 2 + line_width) - 0.5, cast[f32](r.y + y + 1)]
            * uv_scale
        half_v :: (uv0.y + uv1.y) * 0.5
        inv_line_width :: 1.0 / (1.0 + cast[f32](n) / cast[f32](IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT))
        atlas.tex_uv_lines[IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + n] = f32.[uv0.x, uv1.x, half_v, inv_line_width]
    }
}

/*
 * Was tempted to lazily init FontSrc but wouldn't save much + makes it more complicated to detect invalid data at
 * AddFont()
 */
/** Using FontDestroyOutput/FontInitOutput sequence useful notably if font loader params have changed */
im_font_atlas_font_init_output :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) -> bool {
    not_ported("ImFontAtlasFontInitOutput isn't ported")
}

// Keep source/input FontData
im_font_atlas_font_destroy_output :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) {
    not_ported("ImFontAtlasFontDestroyOutput isn't ported")
}

im_font_atlas_font_rebuild_output :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]) {
    not_ported("ImFontAtlasFontRebuildOutput isn't ported")
}

im_font_atlas_font_source_init :: fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) -> bool {
    not_ported("ImFontAtlasFontSourceInit isn't ported")
}

im_font_atlas_font_source_add_to_font :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    src : ptr[mut ImFontConfig]
) {
    not_ported("ImFontAtlasFontSourceAddToFont isn't ported")
}

im_font_atlas_font_destroy_source_data :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    src : ptr[mut ImFontConfig]
) {
    not_ported("ImFontAtlasFontDestroySourceData isn't ported")
}

/*
 * Create a compact, baked "..." if it doesn't exist, by using the ".".
 * This may seem overly complicated right now but the point is to exercise and improve a technique which should be
 * increasingly used. FIXME-NEWATLAS: This borrows too much from FontLoader's FontLoadGlyph() handlers and suggest that
 * we should add further helpers.
 */
im_font_atlas_build_setup_font_baked_ellipsis :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    baked : ptr[mut ImFontBaked]
) -> ptr[mut ImFontGlyph]? {
    not_ported("ImFontAtlasBuildSetupFontBakedEllipsis isn't ported")
}

/*
 * Load fallback in order to obtain its index
 * (this is called from in hot-path so we avoid extraneous parameters to minimize impact on code size)
 */
im_font_atlas_build_setup_font_baked_fallback :: fn(baked : ptr[mut ImFontBaked]) {
    not_ported("ImFontAtlasBuildSetupFontBakedFallback isn't ported")
}

im_font_atlas_build_setup_font_baked_blanks :: fn(atlas : ptr[mut ImFontAtlas], baked : ptr[mut ImFontBaked]) {
    not_ported("ImFontAtlasBuildSetupFontBakedBlanks isn't ported")
}

/*
 * Load/identify special glyphs
 * (note that this is called again for fonts with MergeMode)
 */
im_font_atlas_build_setup_font_special_glyphs :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    src : ptr[mut ImFontConfig]
) {
    not_ported("ImFontAtlasBuildSetupFontSpecialGlyphs isn't ported")
}

im_font_atlas_baked_discard_font_glyph :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    baked : ptr[mut ImFontBaked],
    glyph : ptr[mut ImFontGlyph]
) {
    not_ported("ImFontAtlasBakedDiscardFontGlyph isn't ported")
}

im_font_atlas_baked_add :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    font_size : f32,
    font_rasterizer_density : f32,
    baked_id : ImGuiID
) -> ptr[mut ImFontBaked]? {
    not_ported("ImFontAtlasBakedAdd isn't ported")
}

/*
 * FIXME-OPT: This is not a fast query. Adding a BakedCount field in Font might allow to take a shortcut for the most
 * common case.
 */
im_font_atlas_baked_get_closest_match :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    font_size : f32,
    font_rasterizer_density : f32
) -> ptr[mut ImFontBaked]? {
    not_ported("ImFontAtlasBakedGetClosestMatch isn't ported")
}

im_font_atlas_baked_discard :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    baked : ptr[mut ImFontBaked]
) {
    not_ported("ImFontAtlasBakedDiscard isn't ported")
}

// use unused_frames==0 to discard everything.
im_font_atlas_font_discard_bakes :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    unused_frames : i32
) {
    not_ported("ImFontAtlasFontDiscardBakes isn't ported")
}

// use unused_frames==0 to discard everything.
im_font_atlas_build_discard_bakes :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas], unused_frames : i32) {
    not_ported("ImFontAtlasBuildDiscardBakes isn't ported")
}

/*
 * Those functions are designed to facilitate changing the underlying structures for ImFontAtlas to store an array of
 * ImDrawListSharedData*
 */
im_font_atlas_add_draw_list_shared_data :: fn(atlas : ptr[mut ImFontAtlas], data : ptr[mut ImDrawListSharedData]) {
    not_ported("ImFontAtlasAddDrawListSharedData isn't ported")
}

im_font_atlas_remove_draw_list_shared_data :: fn(atlas : ptr[mut ImFontAtlas], data : ptr[mut ImDrawListSharedData]) {
    not_ported("ImFontAtlasRemoveDrawListSharedData isn't ported")
}

// Update texture identifier in all active draw lists
im_font_atlas_update_draw_lists_textures :: fn(
    atlas : ptr[mut ImFontAtlas],
    old_tex : ImTextureRef,
    new_tex : ImTextureRef
) {
    not_ported("ImFontAtlasUpdateDrawListsTextures isn't ported")
}

/*
 * Update texture coordinates in all draw list shared context
 * FIXME-NEWATLAS FIXME-OPT: Doesn't seem necessary to update for all, only one bound to current context?
 */
im_font_atlas_update_draw_lists_shared_data :: fn(atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasUpdateDrawListsSharedData isn't ported")
}

// Set current texture. This is mostly called from AddTexture() + to handle a failed resize.
im_font_atlas_build_set_texture :: fn(atlas : ptr[mut ImFontAtlas], tex : ptr[mut ImTextureData]) {
    not_ported("ImFontAtlasBuildSetTexture isn't ported")
}

im_font_atlas_build_update_tex_data :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildUpdateTexData isn't ported")
}

// Create a new texture, discard previous one
im_font_atlas_texture_add :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    w : i32,
    h : i32
) -> ptr[mut ImTextureData]? {
    not_ported("ImFontAtlasTextureAdd isn't ported")
}

im_font_atlas_texture_repack :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas], w : i32, h : i32) {
    not_ported("ImFontAtlasTextureRepack isn't ported")
}

im_font_atlas_texture_grow :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    old_w : i32 = -1,
    old_h : i32 = -1
) {
    not_ported("ImFontAtlasTextureGrow isn't ported")
}

im_font_atlas_texture_make_space :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasTextureMakeSpace isn't ported")
}

im_font_atlas_texture_get_size_estimate :: fn(atlas : ptr[mut ImFontAtlas]) -> ImVec2i {
    not_ported("ImFontAtlasTextureGetSizeEstimate isn't ported")
}

// Clear all output. Invalidates all AddCustomRect() return values!
/** Clear output and custom rects */
im_font_atlas_build_clear :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildClear isn't ported")
}

/*
 * You should not need to call this manually!
 * If you think you do, let us know and we can advise about policies auto-compact.
 */
im_font_atlas_texture_compact :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasTextureCompact isn't ported")
}

// Start packing over current empty texture
im_font_atlas_build_init :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildInit isn't ported")
}

// Destroy builder and all cached glyphs. Do not destroy actual fonts.
im_font_atlas_build_destroy :: fn(atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasBuildDestroy isn't ported")
}

im_font_atlas_pack_init :: fn(atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasPackInit isn't ported")
}

// This is essentially a free-list pattern, it may be nice to wrap it into a dedicated type.
im_font_atlas_pack_alloc_rect_entry :: fn(atlas : ptr[mut ImFontAtlas], rect_idx : i32) -> ImFontAtlasRectId {
    not_ported("ImFontAtlasPackAllocRectEntry isn't ported")
}

// Overwrite existing entry
im_font_atlas_pack_reuse_rect_entry :: fn(
    atlas : ptr[mut ImFontAtlas],
    index_entry : ptr[mut ImFontAtlasRectEntry]
) -> ImFontAtlasRectId {
    not_ported("ImFontAtlasPackReuseRectEntry isn't ported")
}

// This is expected to be called in batches and followed by a repack
im_font_atlas_pack_discard_rect :: fn(atlas : ptr[mut ImFontAtlas], id : ImFontAtlasRectId) {
    not_ported("ImFontAtlasPackDiscardRect isn't ported")
}

/*
 * Important: Calling this may recreate a new texture and therefore change atlas->TexData
 * FIXME-NEWFONTS: Expose other glyph padding settings for custom alteration (e.g. drop shadows). See #7962
 */
im_font_atlas_pack_add_rect :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    w : i32,
    h : i32,
    overwrite_entry : ptr[mut ImFontAtlasRectEntry]? = null
) -> ImFontAtlasRectId {
    not_ported("ImFontAtlasPackAddRect isn't ported")
}

// Generally for non-user facing functions: assert on invalid ID.
im_font_atlas_pack_get_rect :: fn(atlas : ptr[mut ImFontAtlas], id : ImFontAtlasRectId) -> ptr[mut ImTextureRect]? {
    not_ported("ImFontAtlasPackGetRect isn't ported")
}

/*
 * For user-facing functions: return NULL on invalid ID.
 * Important: return pointer is valid until next call to AddRect(), e.g. FindGlyph(), CalcTextSize() can all potentially
 * invalidate previous pointers.
 */
im_font_atlas_pack_get_rect_safe :: fn(
    g : ptr[mut ImGuiContext],
    atlas : ptr[mut ImFontAtlas],
    id : ImFontAtlasRectId
) -> ptr[mut ImTextureRect]? {
    not_ported("ImFontAtlasPackGetRectSafe isn't ported")
}

/*
 * Important! This assume by ImFontConfig::GlyphExcludeRanges[] is a SMALL ARRAY (e.g. <10 entries)
 * Use "Input Glyphs Overlap Detection Tool" to display a list of glyphs provided by multiple sources in order to set
 * this array up.
 */
im_font_atlas_build_accept_codepoint_for_source :: fn(src : ptr[mut ImFontConfig], codepoint : u32) -> bool {
    not_ported("ImFontAtlasBuildAcceptCodepointForSource isn't ported")
}

im_font_baked_build_grow_index :: fn(baked : ptr[mut ImFontBaked], new_size : i32) {
    not_ported("ImFontBaked_BuildGrowIndex isn't ported")
}

// Remap a codepoint to another codepoint
/** Makes 'from_codepoint' character points to 'to_codepoint' glyph. */
font_add_remap_codepoint :: fn(font : ptr[mut ImFont], from_codepoint : u32, to_codepoint : u32) {
    not_ported("ImFont::AddRemapCodepoint isn't ported")
}

IMFONT_REMAPVALUE_GLYPHIDX_SHIFT : i32 : 0

IMFONT_REMAPVALUE_GLYPHIDX_MASK : i32 : 0xFFFF

IMFONT_REMAPVALUE_FONTSRCIDX_SHIFT : i32 : 16

IMFONT_REMAPVALUE_FONTSRCIDX_MASK : i32 : 0xFF0000

/*
 * Remap a codepoint to a raw glyph index inside the font. Allows accessing glyphs which are not mapped to codepoints.
 * (#9559) font_src_idx = index in font->Sources[], or -1 for last added source.
 * glyph_idx    = index in TTF or OTF file.
 */
font_add_remap_codepoint_to_glyph_index :: fn(
    font : ptr[mut ImFont],
    from_codepoint : u32,
    font_src_idx : i32,
    glyph_idx : i32
) {
    not_ported("ImFont::AddRemapCodepointToGlyphIndex isn't ported")
}

im_font_atlas_font_hook_remap_codepoint :: fn(
    atlas : ptr[mut ImFontAtlas],
    font : ptr[mut ImFont],
    codepoint : u32,
    out_codepoint : ptr[mut u32],
    out_font_src_idx : ptr[mut i32],
    out_glyph_idx : ptr[mut i32]
) {
    not_ported("ImFontAtlas_FontHookRemapCodepoint isn't ported")
}

im_font_baked_build_load_glyph :: fn(
    g : ptr[mut ImGuiContext],
    baked : ptr[mut ImFontBaked],
    codepoint : u32,
    only_load_advance_x : ptr[mut f32]
) -> ptr[mut ImFontGlyph]? {
    not_ported("ImFontBaked_BuildLoadGlyph isn't ported")
}

im_font_baked_build_load_glyph_advance_x :: fn(
    g : ptr[mut ImGuiContext],
    baked : ptr[mut ImFontBaked],
    codepoint : u32
) -> f32 {
    not_ported("ImFontBaked_BuildLoadGlyphAdvanceX isn't ported")
}

build_load_glyph_get_advance_or_fallback :: fn(
    g : ptr[mut ImGuiContext],
    baked : ptr[mut ImFontBaked],
    codepoint : u32
) -> f32 {
    not_ported("BuildLoadGlyphGetAdvanceOrFallback isn't ported")
}

im_font_atlas_debug_log_texture_requests :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("ImFontAtlasDebugLogTextureRequests isn't ported")
}

/** Give back an atlas's texture. */
free_font_atlas :: fn(atlas : ptr[mut ImFontAtlas]) {
    runtime.array_free(&atlas.pixels)
}

/** The first and last character baked: printable ASCII. */
FIRST_CHAR : u32 : 32

LAST_CHAR : u32 : 126

GLYPH_COUNT :: LAST_CHAR - FIRST_CHAR + 1

/** The character drawn for any not baked. */
FALLBACK_CHAR : u32 : 0x3F

/** The atlas's width, in pixels; its height is what the glyphs need. */
ATLAS_WIDTH :: 512

/** Empty pixels around each glyph, so bilinear sampling doesn't bleed. */
GLYPH_PADDING :: 1

/** A rectangle the atlas packs: the line texture, the white pixel. */
PackRect :: struct {
    x : usize,
    y : usize,
    w : usize,
    h : usize,
}

/** The rows a shelf packer has filled, and where the next rectangle goes. */
Packer :: struct {
    x : usize,
    y : usize,
    row_height : usize,
}

/** Place a rectangle: on the current row if it fits, else on a new one. */
pack :: fn(packer : ptr[mut Packer], w : usize, h : usize) -> PackRect {
    if packer.x + w > ATLAS_WIDTH {
        packer.x = 0
        packer.y += packer.row_height + 1
        packer.row_height = 0
    }
    placed :: PackRect.{x = packer.x, y = packer.y, w = w, h = h}
    packer.x += w + 1
    packer.row_height = max(packer.row_height, h)
    return placed
}

/**
 * Bake a font into an atlas: its printable ASCII glyphs at a size, the white pixel and the line texture.
 *
 * @param atlas Filled in; its texture's on the context allocator, free_font_atlas gives it back.
 * @param font_data A TrueType font's bytes, read only while baking.
 * @param size A line's height in pixels, as upstream's font size: the font's ascender to descender, scaled to it.
 * @return False when the bytes aren't a font std/fonts reads, or the size isn't from 1 to 256.
 */
font_atlas_build :: fn(atlas : ptr[mut ImFontAtlas], font_data : u8[], size : f32) -> bool {
    if !(size >= 1 && size <= 256) {
        return false
    }
    font :: fonts.open(font_data) or_else compute[fonts.Font] {
            return false
        }
    // As stb_truetype's ScaleForPixelHeight, as upstream sizes fonts
    units_tall :: font.ascender - font.descender
    if units_tall <= 0 {
        return false
    }
    scale :: size / cast[f32](units_tall)
    atlas.font_size = size
    atlas.ascent = intrinsics.ceil(cast[f32](font.ascender) * scale)
    atlas.descent = intrinsics.floor(cast[f32](font.descender) * scale)

    // Pack: the line texture, the white pixel, then each glyph by its outline's bounds
    packer := Packer.{}
    lines :: pack(
        &packer,
        IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 2,
        IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT
    )
    white :: pack(&packer, 2, 2)
    outline := fonts.Outline.{}
    defer fonts.free_outline(&outline)
    for i in 0..<GLYPH_COUNT {
        glyph :: &atlas.glyphs[i]
        index :: fonts.glyph_index(&font, cast[u32](FIRST_CHAR + i))
        glyph^ = ImFontGlyph.{advance_x = cast[f32](fonts.advance(&font, index)) * scale}
        fonts.clear(&outline)
        if !fonts.glyph_outline(&font, index, &outline) || outline.points.count == 0 {
            continue
        }
        // The outline's bounds in pixels, y down from the baseline; its control points bound its curves
        x_min := FLT_MAX
        y_min := FLT_MAX
        x_max := -FLT_MAX
        y_max := -FLT_MAX
        for point in outline.points {
            x_min = min(x_min, point.x * scale)
            x_max = max(x_max, point.x * scale)
            y_min = min(y_min, -point.y * scale)
            y_max = max(y_max, -point.y * scale)
        }
        left :: intrinsics.floor(x_min) - GLYPH_PADDING
        top :: intrinsics.floor(y_min) - GLYPH_PADDING
        w :: cast[usize](intrinsics.ceil(x_max) + GLYPH_PADDING - left)
        h :: cast[usize](intrinsics.ceil(y_max) + GLYPH_PADDING - top)
        if w > ATLAS_WIDTH {
            continue
        }
        placed :: pack(&packer, w, h)
        glyph.visible = true
        glyph.x0 = left
        glyph.y0 = top + atlas.ascent
        glyph.x1 = left + cast[f32](w)
        glyph.y1 = top + atlas.ascent + cast[f32](h)
        glyph.pack_x = placed.x
        glyph.pack_y = placed.y
        glyph.pack_w = w
        glyph.pack_h = h
    }
    atlas.width = ATLAS_WIDTH
    atlas.height = packer.y + packer.row_height
    uv_scale :: f32.[1.0 / cast[f32](atlas.width), 1.0 / cast[f32](atlas.height)]

    // Rasterize: each glyph filled white into a BGRA image, its alpha kept
    texels :: atlas.width * atlas.height
    bgra : u8[..]
    defer runtime.array_free(&bgra)
    runtime.array_resize(&bgra, texels * 4)
    painter :: new(canvas.Canvas)
    defer {
        canvas.free_canvas(painter)
        free(painter)
    }
    painter^ = canvas.make(
        canvas.Image.{
            pixels = bgra[0..<bgra.count],
            width = atlas.width,
            height = atlas.height,
            stride = atlas.width * 4,
        }
    )
    // Color.{} is opaque black: alpha defaults to 1
    canvas.clear(painter, canvas.Color.{a = 0})
    path := canvas.Path.{}
    defer canvas.free_path(&path)
    for i in 0..<GLYPH_COUNT {
        glyph :: &atlas.glyphs[i]
        if !glyph.visible {
            continue
        }
        index :: fonts.glyph_index(&font, cast[u32](FIRST_CHAR + i))
        fonts.clear(&outline)
        _ = fonts.glyph_outline(&font, index, &outline)
        canvas.reset(&path)
        // The pen where the glyph's left and top land in its place
        pen_x :: cast[f32](glyph.pack_x) - glyph.x0
        baseline :: cast[f32](glyph.pack_y) - (glyph.y0 - atlas.ascent)
        canvas.add_outline(&path, &outline, scale, pen_x, baseline)
        canvas.fill(painter, &path, canvas.Paint.Solid(canvas.Color.{r = 1, g = 1, b = 1, a = 1}))
        glyph.u0 = cast[f32](glyph.pack_x) * uv_scale.x
        glyph.v0 = cast[f32](glyph.pack_y) * uv_scale.y
        glyph.u1 = cast[f32](glyph.pack_x + glyph.pack_w) * uv_scale.x
        glyph.v1 = cast[f32](glyph.pack_y + glyph.pack_h) * uv_scale.y
    }
    runtime.array_reset(&atlas.pixels)
    runtime.array_resize(&atlas.pixels, texels)
    for at in 0..<texels {
        alpha :: at * 4 + 3
        if alpha < bgra.count && at < atlas.pixels.count {
            atlas.pixels[at] = bgra[alpha]
        }
    }

    // The white pixel: a 2x2 block, sampled in its middle
    for y in cast[usize](0)..<2 {
        for x in cast[usize](0)..<2 {
            set_texel(atlas, white.x + x, white.y + y, 0xFF)
        }
    }
    atlas.tex_uv_white_pixel = f32.[(cast[f32](white.x) + 0.5) * uv_scale.x, (cast[f32](white.y) + 0.5) * uv_scale.y]

    im_font_atlas_build_update_tex_data_lines(atlas, lines, uv_scale)

    // The fallback's advance, as FindGlyph falls back
    fallback :: atlas.glyphs[FALLBACK_CHAR - FIRST_CHAR]
    atlas.fallback_advance_x = fallback.advance_x
    return true
}

/** One texel, when it's in the texture. */
set_texel :: fn(atlas : ptr[mut ImFontAtlas], x : usize, y : usize, value : u8) {
    at :: y * atlas.width + x
    if x < atlas.width && at < atlas.pixels.count {
        atlas.pixels[at] = value
    }
}
