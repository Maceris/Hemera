package imgui

import testing from "std:testing"

/*
 * The spike's tests: IDs hash as upstream's do, the draw list tessellates as upstream's does (vertex and index counts
 * for the shapes a window draws), and a frame of a window with Text and Button lays out, clicks and renders.
 */

/** A draw list with shared data set up as a context does without an atlas: a white pixel at UV 0 and AA on. */
DrawListFixture :: struct {
    data : ImDrawListSharedData,
    dl : ImDrawList,
}

/** A fixture on the heap, its draw list pointing at its shared data. */
new_fixture :: fn(flags : ImDrawFlags) -> ptr[mut DrawListFixture] {
    made :: new(DrawListFixture)
    made.data = make_draw_list_shared_data()
    draw_list_shared_data_set_circle_tessellation_max_error(&made.data, 0.30)
    made.data.initial_flags = flags
    made.data.clip_rect_fullscreen = f32.[0, 0, 1000, 1000]
    for i in 0..<DRAWLIST_TEX_LINES_COUNT {
        made.data.tex_uv_lines[i] = f32.[0, 1, 0.5, 1]
    }
    made.dl.data = &made.data
    draw_list_reset_for_new_frame(&made.dl)
    draw_list_push_clip_rect_full_screen(&made.dl)
    return made
}

free_fixture :: fn(fixture : ptr[mut DrawListFixture]) {
    free_draw_list(&fixture.dl)
    free_draw_list_shared_data(&fixture.data)
    free(fixture)
}

hashes_labels_as_upstream_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // CRC32c's check value: upstream hashes with CRC32c, so an ID with seed 0 is the plain checksum
    testing.expect_eq(t, im_hash_str("123456789", 0), 0xE3069283, "CRC32c of 123456789")
    testing.expect_eq(t, im_hash_str("Hello", 0), im_hash_str("Hello", 0), "the same label hashes the same")
    testing.expect(t, im_hash_str("Hello", 0) != im_hash_str("Hello", 1), "a different seed, a different ID")
    testing.expect_eq(t, im_hash_str("Label###id", 7), im_hash_str("Other###id", 7), "### restarts from the seed")
    testing.expect_eq(t, im_hash_str("###id", 7), im_hash_str("id", 7), "so ###id is id")
    testing.expect_eq(
        t,
        im_hash_data(string_bytes("abc"), 0),
        im_hash_str("abc", 0),
        "without ###, the same as the bytes"
    )
    return .Ok
}

fills_a_rectangle_with_two_triangles #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_AAFill | ImDrawFlags_AALines)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_add_rect_filled(dl, f32.[10, 10], f32.[50, 30], IM_COL32_WHITE)
    testing.expect_eq(t, dl.vtx_buffer.count, 4, "a whole-pixel rectangle is a quad")
    testing.expect_eq(t, dl.idx_buffer.count, 6, "of two triangles")
    testing.expect_eq(t, current_cmd(dl).elem_count, 6, "counted in the command")
    return .Ok
}

fills_a_rounded_rectangle #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_AAFill | ImDrawFlags_AALines)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_add_rect_filled(dl, f32.[10, 10], f32.[110, 40], IM_COL32_WHITE, 6.5)
    testing.expect(t, dl.vtx_buffer.count > 16, "rounded corners have more corners")
    testing.expect_eq(t, dl.idx_buffer.count % 3, 0, "whole triangles")
    testing.expect_eq(t, dl.path.count, 0, "the path's cleared after filling")
    for index in dl.idx_buffer {
        testing.require(t, cast[usize](index) < dl.vtx_buffer.count, "every index names a vertex")?
    }
    return .Ok
}

strokes_a_polyline #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_AAFill | ImDrawFlags_AALines | ImDrawFlags_AALineEnds)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    points :: ImVec2.[f32.[10, 10], f32.[100, 20], f32.[40, 90]]
    draw_list_add_polyline(dl, points, IM_COL32_WHITE, 2.0)
    testing.expect(t, dl.vtx_buffer.count > 0, "a stroke")
    testing.expect_eq(t, dl.idx_buffer.count % 3, 0, "whole triangles")
    testing.expect_eq(
        t,
        cast[usize](current_cmd(dl).elem_count),
        dl.idx_buffer.count,
        "the unused reservation given back"
    )
    for index in dl.idx_buffer {
        testing.require(t, cast[usize](index) < dl.vtx_buffer.count, "every index names a vertex")?
    }
    return .Ok
}

strokes_a_rectangle_border #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_AAFill | ImDrawFlags_AALines)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_add_rect(dl, f32.[10, 10], f32.[60, 40], IM_COL32_WHITE)
    testing.expect_eq(t, dl.vtx_buffer.count, 8, "a whole-pixel border is a frame of eight vertices")
    testing.expect_eq(t, dl.idx_buffer.count, 24, "and eight triangles")
    draw_list_add_rect(dl, f32.[10.5, 10], f32.[60, 40], IM_COL32_WHITE, 4)
    testing.expect(t, dl.vtx_buffer.count > 8, "a rounded one goes through the polyline")
    for index in dl.idx_buffer {
        testing.require(t, cast[usize](index) < dl.vtx_buffer.count, "every index names a vertex")?
    }
    return .Ok
}

SANS :: #file_data("../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")

bakes_an_atlas #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    atlas :: new(ImFontAtlas)
    defer {
        free_font_atlas(atlas)
        free(atlas)
    }
    testing.require(t, font_atlas_build(atlas, SANS[0..<SANS.count], 16), "Noto Sans bakes")?
    testing.expect_eq(t, atlas.width, ATLAS_WIDTH, "as wide as the atlas is")
    testing.expect(t, atlas.height > 16 && atlas.height < 512, "as tall as the glyphs need")
    testing.expect(t, !font_baked_find_glyph(atlas, 0x20).visible, "a space has no pixels")
    a :: font_baked_find_glyph(atlas, 0x41)
    testing.expect(t, a.visible && a.advance_x > 5 && a.advance_x < 16, "an A has pixels and an advance")
    // Some of A's texels are covered
    covered := 0
    for y in a.pack_y..<(a.pack_y + a.pack_h) {
        for x in a.pack_x..<(a.pack_x + a.pack_w) {
            at :: y * atlas.width + x
            if at < atlas.pixels.count && atlas.pixels[at] > 128 {
                covered += 1
            }
        }
    }
    testing.expect(t, covered > 10, "A is drawn in its place")
    // And its box's top left corner is empty: an A is narrow at the top
    corner :: a.pack_y * atlas.width + a.pack_x
    pixels :: atlas.pixels
    testing.require(t, corner < pixels.count, "its box is in the atlas")?
    testing.expect_eq(t, pixels[corner], 0, "around it, the atlas is clear")
    size :: font_calc_text_size_a(atlas, 16, string_bytes("Hello"))
    testing.expect(t, size.x > 20 && size.x < 60 && size.y == 16, "Hello measures a line")
    return .Ok
}

/** What a frame of the test window did. */
FrameResult :: struct {
    pressed : bool,
    button : ImRect,
}

/** A frame: the mouse where asked, a window with a line of text, a button and text after it on its line. */
run_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool) -> FrameResult {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    result := FrameResult.{}
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    if begin(g, "Spike") {
        text_unformatted(g, "Hello, Hemera")
        result.pressed = button(g, "Click me")
        result.button = g.last_item_data.rect
        same_line(g)
        text_unformatted(g, "after")
    }
    end(g)
    _ = render(g)
    return result
}

/** A context over a baked atlas, both on the heap. */
UiFixture :: struct {
    atlas : ImFontAtlas,
    g : ptr[mut ImGuiContext],
}

new_ui :: fn() -> ptr[mut UiFixture] {
    made :: new(UiFixture)
    _ = font_atlas_build(&made.atlas, SANS[0..<SANS.count], 16)
    made.g = create_context(&made.atlas)
    made.g.io.display_size = f32.[640, 480]
    return made
}

free_ui :: fn(ui : ptr[mut UiFixture]) {
    destroy_context(ui.g)
    free_font_atlas(&ui.atlas)
    free(ui)
}

lays_out_and_clicks_a_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    away :: f32.[600, 400]

    // The first frame measures, hidden; the second's drawn, fitted to what it holds
    _ = run_frame(g, away, false)
    testing.expect_eq(t, g.draw_data.cmd_lists.count, 0, "a new window's first frame isn't drawn")
    second :: run_frame(g, away, false)
    testing.expect_eq(t, g.draw_data.cmd_lists.count, 1, "then it is")
    testing.expect(t, g.draw_data.total_vtx_count > 0 && g.draw_data.total_idx_count % 3 == 0, "as whole triangles")
    window :: find_window_by_id(g, im_hash_str("Spike", 0)) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    testing.expect(t, window.ctx == g && g.io.ctx == g, "the window and the io point back at their context")
    testing.expect(t, window.pos.x == 20 && window.pos.y == 20, "where it was put")
    testing.expect(t, window.size.x > 100 && window.size.y > 60, "fitted to its contents")

    // The button's under the title bar and the line of text, a frame around its label
    b :: second.button
    title_and_text :: g.font_size
        + g.style.frame_padding.y * 2
        + g.style.window_padding.y
        + g.font_size
        + g.style.item_spacing.y
    testing.expect_eq(t, b.min.x, 20 + g.style.window_padding.x, "at the window's padding")
    testing.expect_eq(t, b.min.y, 20 + title_and_text, "below the text")
    testing.expect_eq(t, b.max.y - b.min.y, g.font_size + g.style.frame_padding.y * 2, "a line and its padding tall")

    // Pressed by a click let go over it
    centre :: (b.min + b.max) * 0.5
    hover :: run_frame(g, centre, false)
    testing.expect(t, !hover.pressed, "hovering doesn't press")
    testing.expect_eq(t, g.hovered_id, window_get_id(g, window, "Click me"), "but it is hovered")
    held :: run_frame(g, centre, true)
    testing.expect(t, !held.pressed, "nor does holding")
    testing.expect_eq(t, g.active_id, window_get_id(g, window, "Click me"), "it's active while held")
    released :: run_frame(g, centre, false)
    testing.expect(t, released.pressed, "letting go over it presses it")
    testing.expect_eq(t, g.active_id, 0, "and it's let go")

    // Not when let go elsewhere
    _ = run_frame(g, centre, true)
    moved :: run_frame(g, away, true)
    testing.expect(t, !moved.pressed, "dragged off")
    off :: run_frame(g, away, false)
    testing.expect(t, !off.pressed, "and let go elsewhere, it isn't pressed")
    return .Ok
}

drags_a_window_by_its_title #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = run_frame(g, f32.[600, 400], false)
    _ = run_frame(g, f32.[600, 400], false)
    title :: f32.[30, 25]
    _ = run_frame(g, title, false)
    _ = run_frame(g, title, true)
    testing.expect(t, g.moving_window != null, "a click on the title starts a drag")
    _ = run_frame(g, title + f32.[50, 30], true)
    window :: find_window_by_id(g, im_hash_str("Spike", 0)) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    testing.expect(t, window.pos.x == 70 && window.pos.y == 50, "the window follows the mouse")
    _ = run_frame(g, title + f32.[50, 30], false)
    testing.expect(t, g.moving_window == null, "until it's let go")
    return .Ok
}
