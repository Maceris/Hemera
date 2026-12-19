package imgui

import testing from "std:testing"

/*
 * Tests of the Widgets: Low-level Layout helpers section, upstream's behavior as the expectation. Each runs inside
 * layout_tests.hsc's window, or drives frames of test_fixtures.hsc's UiFixture.
 */

spacing_dummy_and_new_line_move_the_cursor #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    item_spacing :: g.style.item_spacing
    start :: get_cursor_screen_pos(g)

    spacing(g)
    testing.expect_eq(t, get_cursor_screen_pos(g), start + f32.[0, item_spacing.y], "spacing: down by the item spacing")

    at :: get_cursor_screen_pos(g)
    dummy(g, f32.[40, 25])
    testing.expect_eq(t, g.last_item_data.rect, ImRect.{at, at + f32.[40, 25]}, "dummy: an item of its size")
    testing.expect_eq(t, g.last_item_data.id, 0, "with no ID")
    testing.expect_eq(t, get_cursor_screen_pos(g), at + f32.[0, 25 + item_spacing.y], "below it")
    testing.expect_eq(t, window.dc.cursor_max_pos, at + f32.[40, 25], "the contents grown to hold it")

    // On an empty line, new_line moves down by a line of text
    empty :: get_cursor_screen_pos(g)
    new_line(g)
    testing.expect_eq(t, get_cursor_screen_pos(g), empty + f32.[0, g.font_size + item_spacing.y], "a line of text")

    // After a small item on the line, by that line's height, the item's
    line :: get_cursor_screen_pos(g)
    dummy(g, f32.[10, 6])
    same_line(g)
    new_line(g)
    testing.expect_eq(t, get_cursor_screen_pos(g), line + f32.[0, 6 + item_spacing.y], "the line's own height kept")

    // In a horizontal layout too, it goes down a line, and leaves the layout as it was
    window.dc.layout_type = .Horizontal
    across :: get_cursor_screen_pos(g)
    new_line(g)
    testing.expect_eq(t, get_cursor_screen_pos(g).y, across.y + g.font_size + item_spacing.y, "down a line")
    testing.expect(t, window.dc.layout_type == .Horizontal, "the layout restored")
    window.dc.layout_type = .Vertical
    end_layout_frame(g)
    return .Ok
}

align_text_to_frame_padding_makes_the_line_a_frames_height #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    item_spacing :: g.style.item_spacing
    start :: get_cursor_screen_pos(g)
    align_text_to_frame_padding(g)
    testing.expect_eq(t, window.dc.curr_line_size.y, get_frame_height(g), "the line a frame tall")
    testing.expect_eq(t, window.dc.curr_line_text_base_offset, g.style.frame_padding.y, "its text down by the padding")
    text_unformatted(g, "label")
    testing.expect_eq(
        t,
        get_cursor_screen_pos(g).y,
        start.y + get_frame_height(g) + item_spacing.y,
        "the text's line as tall as a frame"
    )
    end_layout_frame(g)
    return .Ok
}

separators_take_their_thickness #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    item_spacing :: g.style.item_spacing
    start :: get_cursor_screen_pos(g)

    separator(g)
    testing.expect_eq(
        t,
        g.last_item_data.rect,
        ImRect.{start, f32.[window.work_rect.max.x, start.y + 1]},
        "horizontal: across the work rectangle, separator_size (1) high"
    )
    testing.expect_eq(t, get_cursor_screen_pos(g), start + f32.[0, 1 + item_spacing.y], "the cursor below it")

    at :: get_cursor_screen_pos(g)
    separator_ex(g, ImGuiSeparatorFlags_Horizontal, 4)
    testing.expect_eq(t, rect_get_height(&g.last_item_data.rect), 4, "a thicker one as thick")
    testing.expect_eq(t, get_cursor_screen_pos(g), at + f32.[0, 4 + item_spacing.y], "and as tall in the layout")

    // In a horizontal layout, as in a menu bar: a vertical line the line's height, as wide as it's thick
    dummy(g, f32.[10, 20])
    same_line(g)
    window.dc.layout_type = .Horizontal
    line :: get_cursor_screen_pos(g)
    separator(g)
    testing.expect_eq(
        t,
        g.last_item_data.rect,
        ImRect.{line, line + f32.[1, 20]},
        "vertical: as tall as the line so far"
    )
    window.dc.layout_type = .Vertical
    end_layout_frame(g)
    return .Ok
}

separator_text_holds_its_label #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: begin_layout_frame(g)
    style :: &g.style
    start :: get_cursor_screen_pos(g)
    label_size :: calc_text_size(g, "Section", false)

    separator_text(g, "Section##hidden")
    height :: max(label_size.y + style.separator_text_padding.y * 2, style.separator_text_border_size)
    testing.expect_eq(
        t,
        g.last_item_data.rect,
        ImRect.{start, f32.[window.work_rect.max.x, start.y + height]},
        "across the work rectangle, the label and its padding high, \"##\" and after left out"
    )
    testing.expect_eq(t, get_cursor_screen_pos(g).y, start.y + height + style.item_spacing.y, "the cursor below it")
    // The label's at the left (separator_text_align.x is 0), after the padding
    testing.expect_eq(
        t,
        window.dc.cursor_pos_prev_line.x,
        start.x + style.separator_text_padding.x + label_size.x,
        "same_line goes after the label"
    )
    end_layout_frame(g)
    return .Ok
}

/** Two panes' sizes a splitter moves, kept across frames. */
SplitterPanes :: struct {
    size1 : f32 = 100,
    size2 : f32 = 100,
    held  : bool,
    bar   : ImRect,
}

/** A frame of a window "Split" holding a vertical splitter bar between two panes, the mouse where asked. */
run_splitter_frame :: fn(g : ptr[mut ImGuiContext], panes : ptr[mut SplitterPanes], mouse : ImVec2, down : bool) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "Split")
    window :: get_current_window(g)
    at :: window.dc.cursor_pos + f32.[panes.size1, 0]
    panes.bar = ImRect.{at, at + f32.[4, 50]}
    panes.held = splitter_behavior(
        g,
        panes.bar,
        window_get_id(g, window, "##Splitter"),
        .X,
        &panes.size1,
        &panes.size2,
        20,
        30
    )
    end(g)
    render(g)
}

splitter_behavior_moves_room_between_panes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    panes := SplitterPanes.{}
    run_splitter_frame(g, &panes, NOWHERE, false)
    run_splitter_frame(g, &panes, NOWHERE, false)
    grab :: panes.bar.min + f32.[1, 10]
    run_splitter_frame(g, &panes, grab, false)
    run_splitter_frame(g, &panes, grab, true)
    testing.expect(t, panes.held, "clicked, it's held")
    testing.expect_eq(t, panes.size1, 100, "not moved yet")

    run_splitter_frame(g, &panes, grab + f32.[30, 5], true)
    testing.expect(t, panes.held, "still held while dragged")
    testing.expect_eq(t, panes.size1, 130, "dragged right 30: the first pane 30 wider")
    testing.expect_eq(t, panes.size2, 70, "the second 30 narrower")
    testing.expect_eq(t, panes.bar.min.x + 1, grab.x, "laid out where it was, before the drag")

    // Dragged far right: the second pane's kept at its least, 30
    run_splitter_frame(g, &panes, grab + f32.[200, 0], true)
    testing.expect_eq(t, panes.size2, 30, "the second pane at its least")
    testing.expect_eq(t, panes.size1, 170, "the first given only what the second had to spare")

    // And far left: the first at its least, 20
    run_splitter_frame(g, &panes, grab + f32.[-300, 0], true)
    testing.expect_eq(t, panes.size1, 20, "the first pane at its least")
    testing.expect_eq(t, panes.size2, 180, "the second given it all")

    run_splitter_frame(g, &panes, grab, false)
    testing.expect(t, !panes.held, "let go, it isn't held")
    return .Ok
}

/** An item for shrink_widths, wide as it was first. */
shrink_item :: fn(index : i32, width : f32) -> ImGuiShrinkWidthItem {
    return ImGuiShrinkWidthItem.{index = index, width = width, initial_width = width}
}

shrink_widths_takes_from_the_widest_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // 60 off 100, 50 and 80: 20 off the widest, down to 80, then 20 off each of the two at 80
    items : ImGuiShrinkWidthItem[3] = ImGuiShrinkWidthItem.[shrink_item(0, 100), shrink_item(1, 50), shrink_item(2, 80)]
    shrink_widths(items, 60, 10)
    first :: items[0]
    second :: items[1]
    third :: items[2]
    testing.expect(t, first.index == 0 && first.width == 60, "sorted widest first: the widest, down to 60")
    testing.expect(t, second.index == 2 && second.width == 60, "the next, down to 60")
    testing.expect(t, third.index == 1 && third.width == 50, "the narrowest, untouched")

    // 10 off four of 100: 2.5 each, then rounded down and the 2 pixels given back to the first two
    even : ImGuiShrinkWidthItem[4] = ImGuiShrinkWidthItem.[
        shrink_item(0, 100),
        shrink_item(1, 100),
        shrink_item(2, 100),
        shrink_item(3, 100)
    ]
    shrink_widths(even, 10, 0)
    e0 :: even[0]
    e1 :: even[1]
    e2 :: even[2]
    e3 :: even[3]
    testing.expect(
        t,
        e0.index == 3 && e1.index == 2 && e2.index == 1 && e3.index == 0,
        "equal widths, highest index first"
    )
    testing.expect(t, e0.width == 98 && e1.width == 98, "the first two, 97.5 rounded down and a pixel back")
    testing.expect(t, e2.width == 97 && e3.width == 97, "the others, rounded down")

    // Not below width_min
    floor : ImGuiShrinkWidthItem[2] = ImGuiShrinkWidthItem.[shrink_item(0, 50), shrink_item(1, 40)]
    shrink_widths(floor, 100, 30)
    f0 :: floor[0]
    f1 :: floor[1]
    testing.expect(t, f0.width == 30 && f1.width == 30, "both at width_min")

    // One item: shrunk on its own, not below width_min, and not at all when its width is -1
    one : ImGuiShrinkWidthItem[1] = ImGuiShrinkWidthItem.[shrink_item(0, 50)]
    shrink_widths(one, 20, 40)
    o0 :: one[0]
    testing.expect_eq(t, o0.width, 40, "one item, down to width_min")
    one[0].width = -1
    shrink_widths(one, 20, 0)
    o1 :: one[0]
    testing.expect_eq(t, o1.width, -1, "a width of -1 isn't shrunk")
    return .Ok
}
