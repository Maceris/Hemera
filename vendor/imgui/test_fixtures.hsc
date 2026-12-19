package imgui

import intrinsics from "base:intrinsics"
import testing from "std:testing"

/*
 * The fixtures the package's tests share: contexts, fonts, a draw list, and the checks more than one file uses. Each
 * file's own frame helpers stay with it.
 */

/** A context with Noto Sans at 16 pixels in its own atlas, as a backend with RendererHasTextures sets it up. */
UiFixture :: struct {
    g : ptr[mut ImGuiContext],
}

new_ui :: fn() -> ptr[mut UiFixture] {
    made :: new(UiFixture)
    made.g = create_context()
    // No imgui.ini read or written beside the tests: each starts from no settings
    made.g.io.ini_filename = ""
    made.g.io.display_size = f32.[640, 480]
    made.g.io.backend_flags |= ImGuiBackendFlags_RendererHasTextures
    atlas :: made.g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "the context has an atlas")
            intrinsics.trap()
        }
    cfg := ImFontConfig.{}
    cfg.font_data_owned_by_atlas = false
    _ = font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg)
    return made
}

free_ui :: fn(ui : ptr[mut UiFixture]) {
    destroy_context(ui.g)
    free(ui)
}

SANS :: #file_data("../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")

/** An atlas on the heap with Noto Sans at 16 pixels, built as a backend with RendererHasTextures has it built. */
new_atlas :: fn() -> (atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont]?) {
    atlas :: new(ImFontAtlas)
    atlas^ = make_font_atlas()
    cfg := ImFontConfig.{}
    cfg.font_data_owned_by_atlas = false
    font :: font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg)
    im_font_atlas_update_new_frame(atlas, 1, true)
    return atlas, font
}

free_atlas :: fn(atlas : ptr[mut ImFontAtlas]) {
    free_font_atlas(atlas)
    free(atlas)
}

/** A draw list with shared data set up as a context does without an atlas: a white pixel at UV 0 and AA on. */
DrawListFixture :: struct {
    data : ImDrawListSharedData,
    dl : ImDrawList,
    /** The line UVs the shared data points at, as it does at an atlas's */
    tex_uv_lines : ImVec4[DRAWLIST_TEX_LINES_COUNT],
}

/** A fixture on the heap, its draw list pointing at its shared data. */
new_fixture :: fn(flags : ImDrawFlags) -> ptr[mut DrawListFixture] {
    made :: new(DrawListFixture)
    made.data = make_draw_list_shared_data()
    draw_list_shared_data_set_circle_tessellation_max_error(&made.data, 0.30)
    made.data.initial_draw_flags = flags
    made.data.clip_rect_fullscreen = f32.[0, 0, 1000, 1000]
    made.data.font_size = 16
    for i in 0..<DRAWLIST_TEX_LINES_COUNT {
        made.tex_uv_lines[i] = f32.[0, 1, 0.5, 1]
    }
    made.data.tex_uv_lines = &made.tex_uv_lines
    make_draw_list(&made.dl, &made.data)
    draw_list_reset_for_new_frame(&made.dl)
    // As a window's is set each frame: a new list's fringe is 0, as upstream's memset leaves it
    draw_list_set_pixel_density(&made.dl, 1)
    draw_list_push_clip_rect_full_screen(&made.dl)
    return made
}

free_fixture :: fn(fixture : ptr[mut DrawListFixture]) {
    free_draw_list(&fixture.dl)
    free_draw_list_shared_data(&fixture.data)
    free(fixture)
}

/** A context with only what the helpers use: a temp buffer of temp_size bytes. Free it with free_helpers_context. */
new_helpers_context :: fn(temp_size : usize = 3 * 1024 + 1) -> ptr[mut ImGuiContext] {
    g :: new(ImGuiContext)
    array_resize(&g.temp_buffer, temp_size)
    return g
}

free_helpers_context :: fn(g : ptr[mut ImGuiContext]) {
    array_free(&g.temp_buffer)
    free(g)
}

/** Whether a float is within 0.0001 of what's expected. */
expect_near :: fn(t : ptr[mut testing.T], actual : f32, expected : f32, message : string) -> bool {
    return testing.expect_within(t, actual, expected - 0.0001, expected + 0.0001, message)
}
