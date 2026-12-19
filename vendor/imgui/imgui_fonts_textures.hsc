package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section FONTS, TEXTURES
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_FONTS_TEXTURES_PORTED :: false

// [SECTION] FONTS, TEXTURES

update_textures_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateTexturesNewFrame isn't ported")
}

// Build a single texture list
update_textures_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateTexturesEndFrame isn't ported")
}

update_fonts_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateFontsNewFrame isn't ported")
}

update_fonts_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateFontsEndFrame isn't ported")
}

get_default_font :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImFont]? {
    not_ported("GetDefaultFont isn't ported")
}

/*
 * EXPERIMENTAL. Use ImTextureDataQueueUpload() to queue updates. Textures logic will be automatically be updated in
 * NewFrame().
 */
register_user_texture :: fn(g : ptr[mut ImGuiContext], tex : ptr[mut ImTextureData]) {
    not_ported("RegisterUserTexture isn't ported")
}

unregister_user_texture :: fn(g : ptr[mut ImGuiContext], tex : ptr[mut ImTextureData]) {
    not_ported("UnregisterUserTexture isn't ported")
}

register_font_atlas :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("RegisterFontAtlas isn't ported")
}

unregister_font_atlas :: fn(g : ptr[mut ImGuiContext], atlas : ptr[mut ImFontAtlas]) {
    not_ported("UnregisterFontAtlas isn't ported")
}

/*
 * Use ImDrawList::_SetTexture(), making our shared g.FontStack[] authoritative against window-local ImDrawList.
 * - Whereas ImDrawList::PushTexture()/PopTexture() is not to be used across Begin() calls.
 * - Note that we don't propagate current texture id when e.g. Begin()-ing into a new window, we never really did...
 * - Some code paths never really fully worked with multiple atlas textures.
 * - The right-ish solution may be to remove _SetTexture() and make AddText/RenderText lazily call
 *   PushTexture()/PopTexture()
 * the same way AddImage() does, but then all other primitives would also need to? I don't think we should tackle this
 * problem because we have a concrete need and a test bed for multiple atlas textures.
 * FIXME-NEWATLAS-V2: perhaps we can now leverage ImFontAtlasUpdateDrawListsTextures() ?
 */
set_current_font :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    font_size_before_scaling : f32,
    font_size_after_scaling : f32
) {
    not_ported("SetCurrentFont isn't ported")
}

update_current_font_size :: fn(g : ptr[mut ImGuiContext], restore_font_size_after_scaling : f32) {
    not_ported("UpdateCurrentFontSize isn't ported")
}

/*
 * Exposed in case user may want to override setting density.
 * IMPORTANT: Begin()/End() is overriding density. Be considerate of this you change it.
 */
set_pixel_density :: fn(g : ptr[mut ImGuiContext], pixel_density : f32) {
    not_ported("SetPixelDensity isn't ported")
}

// If you want to scale an existing font size! Read comments in imgui.h!
push_font :: fn(g : ptr[mut ImGuiContext], font : ptr[mut ImFont]?, font_size_base : f32) {
    not_ported("PushFont isn't ported")
}

pop_font :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopFont isn't ported")
}
