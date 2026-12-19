package imgui

import testing from "std:testing"
import text_buffer from "std:text_buffer"

/*
 * Tests of imgui_widgets.cpp's Widgets: Text, etc., over frames of test_fixtures.hsc's UiFixture, upstream's behavior
 * as the expectation.
 */

/** What a frame of run_text_frame's items took up, each its rectangle. */
TextRects :: struct {
    unformatted : ImRect,
    formatted   : ImRect,
    wrapped     : ImRect,
    label       : ImRect,
    bullet      : ImRect,
    long        : ImRect,
}

/** Text that wraps in a 200 pixel window. */
WRAPPED_TEXT :: "The quick brown fox jumps over the lazy dog, and then it jumps over the lazy dog again."

/** 100 lines of 30 bytes, "line 00" to "line 99" padded with dots: 3000 bytes, past TextEx's 2000 for long text. */
long_text :: fn(bytes : mut u8[]) -> string {
    text := text_buffer.make(bytes)
    for n in 0..<cast[i32](100) {
        text_buffer.append_format(&text, "line %{02} ......................\n", n)
    }
    return text_buffer.as_string(&text)
}

/** A frame: a window "Text" at (20, 20), 200 by 300, holding one of each kind of text. */
run_text_frame :: fn(g : ptr[mut ImGuiContext], long : string) -> TextRects {
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[200, 300], .Always)
    _ = begin(g, "Text")
    rects := TextRects.{}
    text_unformatted(g, "Plain##kept")
    rects.unformatted = g.last_item_data.rect
    text(g, "% and %{.1}", 42, 2.5)
    rects.formatted = g.last_item_data.rect
    text_colored(g, f32.[1, 0, 0, 1], "red")
    text_disabled(g, "disabled")
    text_wrapped(g, "%", WRAPPED_TEXT)
    rects.wrapped = g.last_item_data.rect
    label_text(g, "Label##id", "value %", 7)
    rects.label = g.last_item_data.rect
    bullet_text(g, "Bullet %", 1)
    rects.bullet = g.last_item_data.rect
    text_aligned(g, 0.5, -FLT_MIN, "centred")
    text_unformatted(g, long)
    rects.long = g.last_item_data.rect
    end(g)
    render(g)
    return rects
}

lays_out_text_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    bytes : u8[3200]
    long :: long_text(bytes[0..<bytes.count])
    testing.expect(t, string_bytes(long).count > 2000, "long enough to be clipped a line at a time")
    _ = run_text_frame(g, long)
    rects :: run_text_frame(g, long)
    line_height :: get_text_line_height(g)

    // TextUnformatted and Text don't hide what follows "##"
    testing.expect_eq(
        t,
        rects.unformatted.max.x - rects.unformatted.min.x,
        calc_text_size(g, "Plain##kept").x,
        "TextUnformatted shows all of it"
    )
    testing.expect_eq(t, rects.unformatted.max.y - rects.unformatted.min.y, line_height, "a line high")
    testing.expect_eq(
        t,
        rects.formatted.max.x - rects.formatted.min.x,
        calc_text_size(g, "42 and 2.5").x,
        "Text formats its values"
    )

    // TextWrapped wraps at the window's right edge
    window :: find_window_by_name(g, "Text") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    wrap_width :: window.work_rect.max.x - rects.wrapped.min.x
    wrapped_size :: calc_text_size(g, WRAPPED_TEXT, false, wrap_width)
    testing.expect(t, wrapped_size.y >= line_height * 3, "it takes several lines")
    testing.expect_eq(t, rects.wrapped.max.y - rects.wrapped.min.y, wrapped_size.y, "as many as wrapping makes")
    testing.expect(t, rects.wrapped.max.x <= window.work_rect.max.x, "within the window")
    testing.expect_eq(t, window.dc.text_wrap_pos, -1, "and the wrap position is popped after")

    // LabelText: the value in the item width, then the label without its "##"
    testing.expect_eq(
        t,
        rects.label.max.x - rects.label.min.x,
        im_trunc(window.dc.item_width) + g.style.item_inner_spacing.x + calc_text_size(g, "Label").x,
        "LabelText is the item width and its label"
    )
    testing.expect_eq(t, rects.label.max.y - rects.label.min.y, get_frame_height(g), "a frame high")

    // BulletText: a bullet a font size wide, the frame padding either side of the text
    testing.expect_eq(
        t,
        rects.bullet.max.x - rects.bullet.min.x,
        g.font_size + calc_text_size(g, "Bullet 1").x + g.style.frame_padding.x * 2,
        "BulletText is its bullet, padding and text"
    )

    // Long text, clipped a line at a time, still takes the room of all its lines
    testing.expect_eq(t, rects.long.max.y - rects.long.min.y, 100 * line_height, "a hundred lines high")
    testing.expect_eq(
        t,
        rects.long.max.x - rects.long.min.x,
        calc_text_size(g, "line 00 ......................").x,
        "as wide as its lines that are drawn"
    )
    return .Ok
}

/** A frame of a window "Long", 300 by 200, holding text: how many vertices the text drew. */
window_vertices :: fn(g : ptr[mut ImGuiContext], text : string) -> i32 {
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[300, 200], .Always)
    _ = begin(g, "Long")
    before :: current_window_must(g).draw_list.vtx_buffer.count
    text_unformatted(g, text)
    drawn :: current_window_must(g).draw_list.vtx_buffer.count - before
    end(g)
    render(g)
    return cast[i32](drawn)
}

long_text_draws_only_its_visible_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    bytes : u8[3200]
    long :: long_text(bytes[0..<bytes.count])
    _ = window_vertices(g, long)
    all_lines :: window_vertices(g, long)
    // The first ten lines, under 2000 bytes, are drawn as they are
    some_lines :: window_vertices(g, string_of_bytes(bytes[0..<300]))
    testing.expect(t, all_lines > 0, "the visible lines are drawn")
    testing.expect(t, all_lines < some_lines * 3, "but not the hundred lines the window can't show")
    return .Ok
}
