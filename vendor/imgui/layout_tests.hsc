package imgui

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of the ID STACK, ITEM SUBMISSION, LAYOUT, SCROLLING, STYLING and RENDER HELPERS sections, and of the item
 * functions of MAIN CODE ported with them, upstream's behavior as the expectation. Each runs inside a window of a frame
 * of test_fixtures.hsc's UiFixture.
 */

/** A frame begun, with a window "Layout", 300 by 200 at (20, 20), begun in it; end it with end_layout_frame. */
begin_layout_frame :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow] {
    io_add_mouse_pos_event(&g.io, 600, 400)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "Layout")
    return get_current_window(g)
}

/** The window begin_layout_frame began ended, and the frame rendered. */
end_layout_frame :: fn(g : ptr[mut ImGuiContext]) {
    end(g)
    render(g)
}

ids_hash_with_the_id_stack_top_as_seed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    testing.expect_eq(t, get_id(g, "a"), im_hash_str("a", window.id), "seeded with the window's ID")
    push_id(g, "group")
    group :: im_hash_str("group", window.id)
    testing.expect_eq(t, get_id(g, "a"), im_hash_str("a", group), "within a pushed ID, seeded with it")
    testing.expect_eq(t, get_id_with_seed(g, "a", group), get_id(g, "a"), "as get_id_with_seed with it")
    pop_id(g)
    testing.expect_eq(t, get_id(g, "a"), im_hash_str("a", window.id), "popped, the window's again")

    push_id_int(g, 7)
    seven :: runtime_peek_id(window)
    pop_id(g)
    testing.expect_eq(t, seven, get_id_int(g, 7), "push_id_int pushes get_id_int's ID")
    testing.expect_eq(t, get_id_int(g, 7), get_id_with_seed_int(g, 7, window.id), "the int's 4 bytes, hashed")
    testing.expect(t, get_id_int(g, 7) != get_id_int(g, 8), "different ints, different IDs")
    testing.expect(t, get_id_ptr(g, ui) != get_id_ptr(g, g), "different pointers, different IDs")
    push_override_id(g, 1234)
    testing.expect_eq(t, runtime_peek_id(window), 1234, "an override is pushed as it is")
    pop_id(g)
    end_layout_frame(g)
    return .Ok
}

/** The window's ID stack's top. */
runtime_peek_id :: fn(window : ptr[ImGuiWindow]) -> ImGuiID {
    return runtime.peek(window.id_stack[..])
}

item_size_moves_the_cursor_to_the_next_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    spacing :: g.style.item_spacing
    start :: get_cursor_screen_pos(g)
    testing.expect_eq(t, get_cursor_pos(g), start - window.pos, "the cursor's window-local position")
    item_size(g, f32.[50, 10])
    testing.expect_eq(t, get_cursor_screen_pos(g), start + f32.[0, 10 + spacing.y], "below it, the item spacing on")
    testing.expect_eq(t, window.dc.cursor_max_pos, start + f32.[50, 10], "the contents grown to hold it")

    same_line(g)
    testing.expect_eq(t, get_cursor_screen_pos(g), start + f32.[50 + spacing.x, 0], "same_line: after it, on its line")
    item_size(g, f32.[20, 30])
    testing.expect_eq(
        t,
        get_cursor_pos_y(g),
        start.y - window.pos.y + 30 + spacing.y,
        "the line as tall as its tallest"
    )

    same_line(g, 100)
    testing.expect_eq(t, get_cursor_pos_x(g), 100, "same_line at an offset from the window's left")
    item_size(g, f32.[5, 5])

    indent(g)
    testing.expect_eq(t, get_cursor_screen_pos(g).x, start.x + g.style.indent_spacing, "indent: the style's spacing")
    indent(g, 3)
    unindent(g, 3)
    unindent(g)
    testing.expect_eq(t, get_cursor_screen_pos(g).x, start.x, "unindented back")

    set_cursor_pos(g, f32.[40, 60])
    testing.expect_eq(t, get_cursor_screen_pos(g), window.pos + f32.[40, 60], "set_cursor_pos is window-local")
    set_cursor_pos_x(g, 12)
    set_cursor_pos_y(g, 34)
    testing.expect_eq(t, get_cursor_pos(g), f32.[12, 34], "each axis on its own")
    testing.expect(t, window.dc.is_set_pos, "and it's marked set")
    testing.expect_eq(t, get_cursor_start_pos(g), window.dc.cursor_start_pos - window.pos, "where the first item went")
    end_layout_frame(g)
    return .Ok
}

item_widths_push_and_split #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    push_item_width(g, 120)
    testing.expect_eq(t, calc_item_width(g), 120, "a pushed width")
    set_next_item_width(g, 33.7)
    testing.expect_eq(t, calc_item_width(g), 33, "the next item's, in whole pixels")
    _ = item_add(g, ImRect.{f32.[0, 0], f32.[1, 1]}, 0)
    testing.expect_eq(t, calc_item_width(g), 120, "item_add uses it up")
    pop_item_width(g)

    // Three items across 100 pixels, the style's inner spacing (4 by default) between them
    push_multi_items_widths(g, 3, 100)
    inner :: g.style.item_inner_spacing.x
    w_items :: 100 - inner * 2
    first :: calc_item_width(g)
    pop_item_width(g)
    second :: calc_item_width(g)
    pop_item_width(g)
    third :: calc_item_width(g)
    pop_item_width(g)
    testing.expect_eq(t, first + second + third, w_items, "the widths add up to the width less the gaps")
    testing.expect_eq(t, third, w_items - im_trunc(w_items * 2 / 3), "the last takes what's left")
    testing.expect_eq(t, window.dc.item_width_stack.count, 0, "all popped")

    avail :: get_content_region_avail(g)
    testing.expect(t, avail.x > 100, "room to the right of the cursor")
    testing.expect_eq(t, calc_item_size(g, f32.[-10, 0], 5, 6), f32.[avail.x - 10, 6], "-10: up to 10 from the right")
    testing.expect_eq(t, calc_item_size(g, f32.[0, 0], 5, 6), f32.[5, 6], "0: the default size")
    testing.expect_eq(t, calc_item_size(g, f32.[-100000, 0], 5, 6).x, 4, "never below 4 pixels")
    testing.expect_eq(t, get_frame_height(g), g.font_size + g.style.frame_padding.y * 2, "a frame's height")
    testing.expect_eq(t, get_text_line_height_with_spacing(g), g.font_size + g.style.item_spacing.y, "a line's")
    end_layout_frame(g)
    return .Ok
}

item_add_clips_and_keeps_the_last_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    inside :: ImRect.{window.clip_rect.min, window.clip_rect.min + f32.[10, 10]}
    testing.expect(t, item_add(g, inside, 55), "an item inside the clip rectangle is added")
    testing.expect_eq(t, g.last_item_data.id, 55, "and is the last item")
    testing.expect(t, is_item_visible(g), "visible")
    testing.expect_eq(t, g.last_item_data.rect, inside, "its rectangle kept")
    testing.expect(t, !is_clipped_ex(g, inside, 0), "not clipped")

    outside :: ImRect.{f32.[-100, -100], f32.[-90, -90]}
    testing.expect(t, !item_add(g, outside, 56), "one outside is clipped")
    testing.expect_eq(t, get_item_id(g), 56, "but still the last item")
    testing.expect(t, is_clipped_ex(g, outside, 0), "is_clipped_ex agrees")
    g.active_id = 57
    testing.expect(t, item_add(g, outside, 57), "unless it's active")
    g.active_id = 0
    end_layout_frame(g)
    return .Ok
}

item_queries_read_the_last_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    away :: f32.[600, 400]
    _ = run_frame(g, away, false)
    second :: run_frame(g, away, false)
    centre :: (second.button.min + second.button.max) * 0.5

    // Hovering the button: its frame's queries, asked right after it
    io_add_mouse_pos_event(&g.io, centre.x, centre.y)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    _ = begin(g, "Spike")
    text_unformatted(g, "Hello, Hemera")
    _ = button(g, "Click me")
    testing.expect(t, is_item_hovered(g), "the button's hovered")
    testing.expect(t, !is_item_active(g), "not active")
    testing.expect(t, is_any_item_hovered(g), "so an item is")
    testing.expect_eq(t, get_hovered_id(g), get_item_id(g), "the hovered ID is the button's")
    text_unformatted(g, "after")
    testing.expect(t, !is_item_hovered(g), "the text after it isn't")
    end(g)
    render(g)
    return .Ok
}

groups_are_one_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    spacing :: g.style.item_spacing
    start :: get_cursor_screen_pos(g)
    /*
     * Begin leaves its title bar the last item, and EndGroup takes the last item's rectangle in (#7543): an empty item
     * at the cursor first, so the group is only what it holds.
     */
    _ = item_add(g, ImRect.{start, start}, 0)
    begin_group(g)
    item_size(g, f32.[40, 10])
    item_size(g, f32.[25, 10])
    end_group(g)
    testing.expect_eq(t, g.last_item_data.rect.min, start, "the group starts where the cursor was")
    testing.expect_eq(t, g.last_item_data.rect.max, start + f32.[40, 20 + spacing.y], "and holds both items")
    same_line(g)
    testing.expect_eq(t, get_cursor_screen_pos(g), start + f32.[40 + spacing.x, 0], "same_line goes after the group")
    begin_group(g)
    item_size(g, f32.[5, 5])
    testing.expect_eq(
        t,
        window.dc.indent.x,
        start.x + 40 + spacing.x - window.pos.x,
        "a group indents to where it began"
    )
    end_group(g)
    testing.expect_eq(t, window.dc.indent.x, g.style.window_padding.x, "and puts the indent back")
    testing.expect_eq(t, g.group_stack.count, 0, "none open")
    /*
     * item_size adds no item, so the last item is still the first group, whose bottom upstream's EndGroup takes in
     * (LastItemData.Rect.Max, its workaround for #7543): the second group is as tall as the first.
     */
    testing.expect_eq(t, get_item_rect_size(g), f32.[5, 20 + spacing.y], "get_item_rect_size: the last item's")
    end_layout_frame(g)
    return .Ok
}

scroll_targets_are_set_for_next_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    set_scroll_y(g, 30)
    testing.expect_eq(t, window.scroll_target.y, 30, "set_scroll_y sets the target")
    testing.expect_eq(t, window.scroll_target_center_ratio.y, 0, "at the top")
    set_scroll_from_pos_x(g, 50, 0.25)
    testing.expect_eq(
        t,
        window.scroll_target.x,
        im_trunc(50 - window.deco_outer_size_x1 - window.deco_inner_size_x1 + window.scroll.x),
        "a local position as a scroll offset"
    )
    testing.expect_eq(t, window.scroll_target_center_ratio.x, 0.25, "with its ratio")
    testing.expect_eq(t, get_scroll_x(g), window.scroll.x, "get_scroll_x reads the scroll")
    testing.expect_eq(t, calc_scroll_edge_snap(5, 0, 100, 10, 0.5), 2.5, "near the start, snapped toward it")
    testing.expect_eq(t, calc_scroll_edge_snap(95, 0, 100, 10, 0.5), 97.5, "near the end, toward it")
    testing.expect_eq(t, calc_scroll_edge_snap(50, 0, 100, 10, 0.5), 50, "in between, as it is")
    end_layout_frame(g)
    return .Ok
}

style_vars_and_colors_push_and_pop #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    alpha :: g.style.alpha
    padding :: g.style.frame_padding
    push_style_var_float(g, .Alpha, 0.5)
    push_style_var(g, .FramePadding, f32.[9, 8])
    push_style_var_x(g, .ItemSpacing, 21)
    testing.expect_eq(t, g.style.alpha, 0.5, "a float pushed")
    testing.expect_eq(t, g.style.frame_padding, f32.[9, 8], "an ImVec2 pushed")
    testing.expect_eq(t, get_style(g).item_spacing.x, 21, "one axis pushed")
    testing.expect_eq(t, get_color_u32_u32(g, 0xFF00FF00), 0x7F00FF00, "a packed colour's alpha times the style's")
    pop_style_var(g, 3)
    testing.expect_eq(t, g.style.alpha, alpha, "popped back")
    testing.expect_eq(t, g.style.frame_padding, padding, "both of them")
    testing.expect_eq(t, g.style_var_stack.count, 0, "none left")
    testing.expect_eq(t, get_color_u32_u32(g, 0x80123456), 0x80123456, "at full alpha, as it is")

    text :: get_style_color_vec4(g, .Text)
    push_style_color_u32(g, .Text, IM_COL32_WHITE)
    push_style_color(g, .Button, f32.[1, 0, 0, 1])
    testing.expect_eq(t, get_style_color_vec4(g, .Button), f32.[1, 0, 0, 1], "a colour pushed")
    testing.expect_eq(t, get_color_u32(g, .Text), IM_COL32_WHITE, "a packed one")
    pop_style_color(g, 2)
    testing.expect_eq(t, get_style_color_vec4(g, .Text), text, "popped back")
    testing.expect_eq(t, get_style_color_name(.Text), "Text", "a colour's name")
    testing.expect_eq(t, get_style_color_name(.ModalWindowDimBg), "ModalWindowDimBg", "the last one's")
    testing.expect_eq(t, get_style_var_info(.WindowPadding).count, 2, "WindowPadding is an ImVec2")
    return .Ok
}

finds_where_a_label_is_shown_to #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, find_rendered_text_end(string_bytes("Label##id")), 5, "up to the ##")
    testing.expect_eq(t, find_rendered_text_end(string_bytes("Plain")), 5, "all of it without")
    testing.expect_eq(t, find_rendered_text_end(string_bytes("##hidden")), 0, "none of it")
    testing.expect_eq(t, find_rendered_text_end(string_bytes("a#b")), 3, "one # is shown")
    testing.expect_eq(t, find_rendered_text_end(string_bytes("")), 0, "empty")
    return .Ok
}

measures_wrapped_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = begin_layout_frame(g)
    text :: "a few words, wrapped at a narrow width"
    one_line :: calc_text_size(g, text)
    wrapped :: calc_text_size(g, text, false, 60)
    testing.expect_eq(t, one_line.y, g.font_size, "unwrapped, one line")
    testing.expect(t, wrapped.y >= g.font_size * 3, "wrapped at 60 pixels, several")
    testing.expect(t, wrapped.x <= 60 && wrapped.x < one_line.x, "none wider than the wrap width")
    testing.expect_eq(t, one_line.x, im_ceil_fast(one_line.x), "widths are rounded up to whole pixels")
    end_layout_frame(g)
    return .Ok
}

render_text_wrapped_and_with_an_ellipsis #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    draw_list :: window.draw_list
    pos :: get_cursor_screen_pos(g)
    text :: "Some text to cut"

    before_full :: draw_list.vtx_buffer.count
    render_text_ellipsis(g, draw_list, pos, pos + f32.[1000, 20], 1000, text)
    full :: draw_list.vtx_buffer.count - before_full

    before_cut :: draw_list.vtx_buffer.count
    render_text_ellipsis(g, draw_list, pos, pos + f32.[40, 20], 40, text)
    cut :: draw_list.vtx_buffer.count - before_cut
    testing.expect(t, cut > 0 && cut < full, "cut short where it doesn't fit, the ellipsis after what's left")

    before_wrapped :: draw_list.vtx_buffer.count
    render_text_wrapped(g, pos, text, 30)
    testing.expect_eq(t, draw_list.vtx_buffer.count - before_wrapped, full, "wrapped, every glyph still drawn")
    before_empty :: draw_list.vtx_buffer.count
    render_text_wrapped(g, pos, "", 30)
    testing.expect_eq(t, draw_list.vtx_buffer.count, before_empty, "nothing for no text")
    end_layout_frame(g)
    return .Ok
}

a_button_aligns_to_the_text_baseline_only_when_asked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = begin_layout_frame(g)
    push_style_var(g, .FramePadding, f32.[4, 10])
    _ = button(g, "Tall")
    tall :: g.last_item_data.rect
    pop_style_var(g)
    push_style_var(g, .FramePadding, f32.[4, 0])
    same_line(g)
    _ = button(g, "Plain")
    testing.expect_eq(t, g.last_item_data.rect.min.y, tall.min.y, "Button passes no flags: at the line's top")
    same_line(g)
    _ = button_ex(g, "Aligned", f32.[0, 0], ImGuiButtonFlags_AlignTextBaseLine)
    testing.expect_eq(t, g.last_item_data.rect.min.y, tall.min.y + 10, "with AlignTextBaseLine, down to its baseline")
    pop_style_var(g)
    end_layout_frame(g)
    return .Ok
}
