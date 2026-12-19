package imgui

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * The spike's tests: IDs hash as upstream's do, the draw list tessellates as upstream's does (vertex and index counts
 * for the shapes a window draws), and a frame of a window with Text and Button lays out, clicks and renders.
 */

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

/** Whether every index of a draw list names one of its vertices. */
indexes_name_vertices :: fn(dl : ptr[ImDrawList]) -> bool {
    for index in dl.idx_buffer {
        if cast[usize](index) >= dl.vtx_buffer.count {
            return false
        }
    }
    return true
}

/** A draw list's vertex at an index, or a zero one past its end. */
vtx_at :: fn(dl : ptr[ImDrawList], i : int) -> ImDrawVert {
    if i < 0 || cast[usize](i) >= dl.vtx_buffer.count {
        return ImDrawVert.{}
    }
    return dl.vtx_buffer[cast[usize](i)]
}

/** The vertex a draw list's index at i names, or a zero one past either's end. */
vtx_of_idx :: fn(dl : ptr[ImDrawList], i : int) -> ImDrawVert {
    if i < 0 || cast[usize](i) >= dl.idx_buffer.count {
        return ImDrawVert.{}
    }
    return vtx_at(dl, cast[int](dl.idx_buffer[cast[usize](i)]))
}

/** A draw list's command at an index, or a zero one past its end. */
cmd_at :: fn(dl : ptr[ImDrawList], i : int) -> ImDrawCmd {
    if i < 0 || cast[usize](i) >= dl.cmd_buffer.count {
        return ImDrawCmd.{}
    }
    return dl.cmd_buffer[cast[usize](i)]
}

/** A draw list's path point at an index, or the origin past its end. */
path_at :: fn(dl : ptr[ImDrawList], i : int) -> ImVec2 {
    if i < 0 || cast[usize](i) >= dl.path.count {
        return f32.[0, 0]
    }
    return dl.path[cast[usize](i)]
}

fills_a_circle_with_its_segments #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_add_circle_filled(dl, f32.[50, 50], 20, IM_COL32_WHITE, 12)
    testing.expect_eq(t, dl.vtx_buffer.count, 12, "without AA, a vertex for each segment")
    testing.expect_eq(t, dl.idx_buffer.count, 30, "and a fan of 10 triangles")
    testing.expect_eq(t, dl.path.count, 0, "the path's cleared after filling")
    draw_list_add_circle_filled(dl, f32.[50, 50], 20, IM_COL32_WHITE)
    testing.expect(t, dl.vtx_buffer.count > 12 + 8, "a radius's own count, from the arc table")
    testing.expect(t, indexes_name_vertices(dl), "every index names a vertex")
    return .Ok
}

strokes_circles_and_ngons_inside #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_AAFill | ImDrawFlags_AALines)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_add_circle(dl, f32.[50, 50], 20, IM_COL32_WHITE, 0, 2)
    testing.expect(t, dl.vtx_buffer.count > 0, "a ring")
    // A stroke inside the circle stays within its radius but for the fringe: the fixture's line UVs make it a pixel
    for vtx in dl.vtx_buffer {
        dx :: vtx.pos.x - 50
        dy :: vtx.pos.y - 50
        testing.require(t, dx * dx + dy * dy <= 21.5 * 21.5, "inside the circle")?
    }
    count :: dl.vtx_buffer.count
    draw_list_add_ngon(dl, f32.[50, 50], 20, IM_COL32_WHITE, 6, 1)
    testing.expect(t, dl.vtx_buffer.count > count, "a hexagon")
    draw_list_add_ngon(dl, f32.[50, 50], 1, IM_COL32_WHITE, 6, 4)
    testing.expect(t, indexes_name_vertices(dl), "every index names a vertex")
    testing.expect_eq(t, dl.path.count, 0, "the path's cleared")
    return .Ok
}

draws_arcs_through_the_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    // A quarter turn from east to south, clockwise as the y axis points down
    draw_list_path_arc_to(dl, f32.[0, 0], 10, 0, IM_PI * 0.5)
    testing.require(t, dl.path.count >= 2, "at least the ends")?
    first :: path_at(dl, 0)
    testing.expect(t, abs(first.x - 10) < 0.001 && abs(first.y) < 0.001, "it starts east")
    last :: runtime.peek(dl.path)
    testing.expect(t, abs(last.x) < 0.001 && abs(last.y - 10) < 0.001, "and ends south")
    draw_list_path_clear(dl)
    draw_list_path_arc_to(dl, f32.[0, 0], 10, 0, IM_PI, 4)
    testing.expect_eq(t, dl.path.count, 5, "4 segments, a point at both ends")
    draw_list_path_clear(dl)
    draw_list_path_arc_to_fast(dl, f32.[0, 0], 10, 0, 12)
    testing.expect(t, dl.path.count > 8, "a whole turn from the table")
    draw_list_path_clear(dl)
    draw_list_path_arc_to_fast(dl, f32.[5, 5], 0, 0, 3)
    testing.expect_eq(t, dl.path.count, 1, "without a radius, just the center")
    return .Ok
}

fills_a_concave_polygon #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // An L, which a convex fill would get wrong
    points :: ImVec2.[f32.[0, 0], f32.[40, 0], f32.[40, 10], f32.[10, 10], f32.[10, 40], f32.[0, 40]]
    {
        fixture :: new_fixture(ImDrawFlags_None)
        defer free_fixture(fixture)
        dl :: &fixture.dl
        draw_list_add_concave_poly_filled(dl, points, IM_COL32_WHITE)
        testing.expect_eq(t, dl.vtx_buffer.count, 6, "without AA, the corners")
        testing.expect_eq(t, dl.idx_buffer.count, 12, "and 4 triangles")
        testing.expect(t, indexes_name_vertices(dl), "every index names a vertex")
        // Each triangle is inside the L: its center isn't in the notch
        for i in 0..<4 {
            a :: vtx_of_idx(dl, i * 3).pos
            b :: vtx_of_idx(dl, i * 3 + 1).pos
            c :: vtx_of_idx(dl, i * 3 + 2).pos
            cx :: (a.x + b.x + c.x) / 3
            cy :: (a.y + b.y + c.y) / 3
            testing.require(t, !(cx > 10 && cy > 10), "a triangle in the notch")?
        }
    }
    {
        fixture :: new_fixture(ImDrawFlags_AAFill)
        defer free_fixture(fixture)
        dl :: &fixture.dl
        draw_list_add_concave_poly_filled(dl, points, IM_COL32_WHITE)
        testing.expect_eq(t, dl.vtx_buffer.count, 12, "with AA, an inner and outer vertex for each corner")
        testing.expect_eq(t, dl.idx_buffer.count, 12 + 36, "the fill, and two triangles of fringe for each edge")
        testing.expect_eq(t, cast[usize](dl.vtx_current_idx), dl.vtx_buffer.count, "every vertex counted")
        testing.expect(t, indexes_name_vertices(dl), "every index names a vertex")
    }
    return .Ok
}

splits_and_merges_channels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_channels_split(dl, 2)
    draw_list_channels_set_current(dl, 1)
    draw_list_add_rect_filled(dl, f32.[0, 0], f32.[10, 10], IM_COL32_WHITE) // In front
    draw_list_channels_set_current(dl, 0)
    draw_list_add_rect_filled(dl, f32.[20, 20], f32.[30, 30], IM_COL32_BLACK) // Behind
    draw_list_channels_merge(dl)
    testing.expect_eq(t, dl.splitter.count, 1, "one channel again")
    testing.expect_eq(t, dl.idx_buffer.count, 12, "both rectangles' indexes")
    testing.expect_eq(t, dl.idx_write_ptr, dl.idx_buffer.count, "written up to the end")
    testing.expect_eq(t, dl.cmd_buffer.count, 1, "alike, the commands merge")
    testing.expect_eq(t, cmd_at(dl, 0).elem_count, 12, "into one of both")
    // Channel 0's rectangle comes first: its first index names a black vertex
    first :: vtx_of_idx(dl, 0)
    testing.expect_eq(t, first.col, IM_COL32_BLACK, "channel 0 is drawn first")
    last :: vtx_of_idx(dl, 11)
    testing.expect_eq(t, last.col, IM_COL32_WHITE, "then channel 1")
    draw_list_splitter_clear_free_memory(&dl.splitter)
    testing.expect_eq(t, dl.splitter.channels.count, 0, "the channels given back")
    return .Ok
}

starts_a_command_for_each_texture #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_push_texture(dl, ImTextureRef.{tex_id = 1})
    draw_list_add_rect_filled(dl, f32.[0, 0], f32.[10, 10], IM_COL32_WHITE)
    draw_list_add_image(dl, ImTextureRef.{tex_id = 2}, f32.[0, 0], f32.[10, 10])
    testing.expect_eq(t, dl.cmd_buffer.count, 3, "a command for the image's texture, and one after")
    testing.expect_eq(t, cmd_at(dl, 1).tex_ref.tex_id, 2, "the image's")
    testing.expect_eq(t, cmd_at(dl, 1).elem_count, 6, "a quad")
    draw_list_add_rect_filled(dl, f32.[20, 0], f32.[30, 10], IM_COL32_WHITE)
    testing.expect_eq(t, current_cmd(dl).tex_ref.tex_id, 1, "back to the pushed texture")
    draw_list_push_texture(dl, ImTextureRef.{tex_id = 1})
    draw_list_pop_texture(dl)
    testing.expect_eq(t, dl.cmd_buffer.count, 3, "pushing the same texture starts nothing")
    draw_list_pop_texture(dl)
    testing.expect_eq(t, dl.texture_stack.count, 0, "popped")
    return .Ok
}

noop_draw_callback :: fn(parent_list : ptr[ImDrawList], cmd : ptr[ImDrawCmd]) {}

copies_callback_data_and_resolves_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    value :: new(u32)
    defer free(value)
    value^ = 0xABCD1234
    draw_list_add_rect_filled(dl, f32.[0, 0], f32.[10, 10], IM_COL32_WHITE)
    draw_list_add_callback(dl, noop_draw_callback, value, size_of(u32))
    value^ = 0
    testing.expect_eq(t, dl.cmd_buffer.count, 3, "the rectangle's, the callback's, and one after")
    testing.expect_eq(t, dl.callbacks_data_buf.count, size_of(u32), "the data copied")

    draw_data := ImDrawData.{}
    defer array_free(&draw_data.cmd_lists)
    draw_data_add_draw_list(&draw_data, dl)
    testing.require_eq(t, draw_data.cmd_lists.count, 1, "the list added")?
    testing.expect_eq(t, dl.cmd_buffer.count, 2, "the unused last command dropped")
    testing.expect_eq(t, draw_data.total_vtx_count, 4, "its vertices counted")
    testing.expect_eq(t, draw_data.total_idx_count, 6, "and its indexes")
    data :: cmd_at(dl, 1).user_callback_data
    testing.require(t, data != null, "the callback's data resolved")?
    testing.expect_eq(t, cast[ptr[u32]](data)^, 0xABCD1234, "to the copy")

    empty_fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(empty_fixture)
    draw_data_add_draw_list(&draw_data, &empty_fixture.dl)
    testing.expect_eq(t, draw_data.cmd_lists.count, 1, "an empty list isn't added")
    draw_data_clear(&draw_data)
    testing.expect_eq(t, draw_data.cmd_lists.count, 0, "cleared")
    return .Ok
}

shades_vertices #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    draw_list_add_rect_filled(dl, f32.[0, 0], f32.[10, 20], IM_COL32_WHITE)
    shade_verts_linear_uv(dl, 0, 4, f32.[0, 0], f32.[10, 20], f32.[0, 0], f32.[1, 1], false)
    testing.expect_eq(t, vtx_at(dl, 2).uv, f32.[1, 1], "the far corner's UV")
    shade_verts_linear_uv(dl, 0, 4, f32.[0, 0], f32.[5, 10], f32.[0, 0], f32.[1, 1], true)
    testing.expect_eq(t, vtx_at(dl, 2).uv, f32.[1, 1], "clamped")
    shade_verts_linear_color_gradient_keep_alpha(dl, 0, 4, f32.[0, 0], f32.[10, 0], IM_COL32_BLACK, IM_COL32_WHITE)
    testing.expect_eq(t, vtx_at(dl, 0).col, IM_COL32_BLACK, "black at the gradient's start")
    testing.expect_eq(t, vtx_at(dl, 1).col, IM_COL32_WHITE, "white at its end")
    shade_verts_transform_pos(dl, 0, 4, f32.[0, 0], 0, 1, f32.[100, 100])
    testing.expect_eq(t, vtx_at(dl, 1).pos, f32.[100, 110], "turned a quarter and moved")
    shade_verts_transform_pos(dl, 2, 99, f32.[0, 0], 1, 0, f32.[0, 0])
    return .Ok
}

renders_symbols #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    fixture :: new_fixture(ImDrawFlags_None)
    defer free_fixture(fixture)
    dl :: &fixture.dl
    render_arrow_ex(dl, f32.[0, 0], IM_COL32_WHITE, 1, 0, 1, f32.[0.72, 0.40], 0)
    testing.expect_eq(t, dl.vtx_buffer.count, 3, "a filled arrow is a triangle")
    for vtx in dl.vtx_buffer {
        testing.require(t, im_is_truncated(vtx.pos.x) && im_is_truncated(vtx.pos.y), "pixel aligned")?
    }
    render_check_mark(dl, f32.[0, 0], IM_COL32_WHITE, 12)
    render_bullet(dl, f32.[20, 20], IM_COL32_WHITE)
    render_rect_filled_in_range_h(dl, ImRect.{min = f32.[0, 0], max = f32.[100, 20]}, IM_COL32_WHITE, 2, 50, 6)
    render_color_rect_with_alpha_checkerboard(
        dl,
        f32.[0, 0],
        f32.[40, 40],
        im_col32(255, 0, 0, 128),
        1,
        10,
        f32.[0, 0],
        0,
        ImDrawFlags_None
    )
    testing.expect(t, indexes_name_vertices(dl), "every index names a vertex")
    flags :: calc_rounding_flags_for_rect_in_rect(
        ImRect.{min = f32.[0, 0], max = f32.[10, 10]},
        ImRect.{min = f32.[0, 0], max = f32.[100, 10]},
        1
    )
    testing.expect_eq(
        t,
        flags,
        ImDrawFlags_RoundNone | ImDrawFlags_RoundTopLeft | ImDrawFlags_RoundBottomLeft,
        "the left corners"
    )
    return .Ok
}

sets_style_colors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    style := make_style()
    text :: cast[usize](ImGuiCol.Text)
    testing.expect_eq(t, style.colors[text], f32.[1, 1, 1, 1], "dark by default: white text")
    style_colors_light(&style)
    testing.expect_eq(t, style.colors[text], f32.[0, 0, 0, 1], "light: black text")
    testing.expect_eq(
        t,
        style.colors[cast[usize](ImGuiCol.NavCursor)],
        style.colors[cast[usize](ImGuiCol.HeaderHovered)],
        "the nav cursor as a hovered header"
    )
    style_colors_classic(&style)
    testing.expect_eq(t, style.colors[text], f32.[0.90, 0.90, 0.90, 1.00], "classic: grey text")
    style_colors_dark(&style)
    testing.expect_eq(
        t,
        style.colors[cast[usize](ImGuiCol.Separator)],
        style.colors[cast[usize](ImGuiCol.Border)],
        "dark: separators as borders"
    )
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
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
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
    render(g)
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
    first_draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    testing.expect_eq(t, first_draw_data.cmd_lists.count, 0, "a new window's first frame isn't drawn")
    second :: run_frame(g, away, false)
    draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    testing.expect_eq(t, draw_data.cmd_lists.count, 1, "then it is")

    testing.expect(t, draw_data.total_vtx_count > 0 && draw_data.total_idx_count % 3 == 0, "as whole triangles")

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
    // Clear of the collapse button, at the title bar's left
    title :: f32.[100, 25]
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
