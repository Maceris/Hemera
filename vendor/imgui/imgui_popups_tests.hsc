package imgui

import testing from "std:testing"

/*
 * Tests of the POPUPS and TOOLTIPS sections and of ImGuiListClipper, upstream's behavior as the expectation. Each runs
 * frames of test_fixtures.hsc's UiFixture, with windows_tests.hsc's NOWHERE where the mouse touches nothing.
 */

/** What popup_frame asks of a frame, and what it saw. */
PopupFrame :: struct {
    /** Call open_popup("P") in the window first */
    open : bool,
    /** Call close_current_popup inside the popup */
    close : bool,
    /** Begin "P" as a modal rather than a popup */
    modal : bool,
    /** What begin_popup or begin_popup_modal returned */
    began : bool,
    /** The popup's window, when it began */
    popup : ptr[mut ImGuiWindow]?,
    /** The window "W" the popup is opened from */
    window : ptr[mut ImGuiWindow]?,
}

/** A frame with the mouse where asked: a window "W" at (20, 20), 200 by 150, and the popup "P" begun in it. */
popup_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut PopupFrame], mouse : ImVec2, down : bool) {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[200, 150], ImGuiCond.FirstUseEver)
    _ = begin(g, "W")
    frame.window = get_current_window(g)
    text_unformatted(g, "Window")
    if frame.open {
        _ = open_popup(g, "P")
    }
    frame.began = if frame.modal { begin_popup_modal(g, "P") } else { begin_popup(g, "P") }
    frame.popup = null
    if frame.began {
        frame.popup = get_current_window(g)
        text_unformatted(g, "Inside")
        if frame.close {
            close_current_popup(g)
        }
        end_popup(g)
    }
    end(g)
    render(g)
}

opens_a_popup_and_closes_it_from_inside #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := PopupFrame.{}
    popup_frame(g, &frame, NOWHERE, false)
    testing.expect(t, !frame.began, "not open before open_popup")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "nothing on the stack")

    frame.open = true
    popup_frame(g, &frame, NOWHERE, false)
    frame.open = false
    testing.expect(t, frame.began, "begin_popup after open_popup the same frame begins it")
    testing.expect_eq(t, g.open_popup_stack.count, 1, "one popup open")
    first :: frame.popup or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the popup's window")
        }
    testing.expect(t, (first.flags & ImGuiWindowFlags_Popup) != 0, "a popup window")
    testing.expect(t, first.hidden, "hidden while it measures, as any new auto-resizing window")

    popup_frame(g, &frame, NOWHERE, false)
    testing.expect(t, frame.began && frame.popup == first, "the next frame begins it again")
    testing.expect(t, !first.hidden && first.active, "and shows it")
    testing.expect(t, is_popup_open_id(g, first.popup_id, ImGuiPopupFlags_AnyPopupLevel), "open at any level by its ID")
    testing.expect(t, g.nav_window == first, "focused")

    frame.close = true
    popup_frame(g, &frame, NOWHERE, false)
    frame.close = false
    testing.expect_eq(t, g.open_popup_stack.count, 0, "close_current_popup closes it")
    testing.expect(t, g.nav_window == frame.window, "focus goes back to the window it was opened from")
    popup_frame(g, &frame, NOWHERE, false)
    testing.expect(t, !frame.began, "and it isn't begun again")
    return .Ok
}

opening_every_frame_keeps_the_popup #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := PopupFrame.{open = true}
    popup_frame(g, &frame, NOWHERE, false)
    opened_frame :: g.frame_count
    popup_frame(g, &frame, NOWHERE, false)
    popup_frame(g, &frame, NOWHERE, false)
    testing.expect_eq(t, g.open_popup_stack.count, 1, "still one popup")
    testing.expect(t, frame.began, "begun")
    popup :: frame.popup or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the popup's window")
        }
    testing.expect(t, !popup.hidden, "shown, not reopened (and so hidden to measure) each frame")
    open_frame_count :: if g.open_popup_stack.count == 1 { g.open_popup_stack[0].open_frame_count } else { -1 }
    testing.expect(t, open_frame_count > opened_frame, "the open frame follows the calls")
    return .Ok
}

a_click_outside_closes_a_popup #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := PopupFrame.{open = true}
    popup_frame(g, &frame, NOWHERE, false)
    frame.open = false
    popup_frame(g, &frame, NOWHERE, false)
    testing.expect_eq(t, g.open_popup_stack.count, 1, "open")

    // NOWHERE is under the popup, which opens at the mouse
    outside :: f32.[400, 300]
    popup :: frame.popup or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the popup's window")
        }
    testing.expect(t, !rect_contains(window_rect(popup), outside), "the click misses the popup")
    popup_frame(g, &frame, outside, true)
    popup_frame(g, &frame, outside, false)
    testing.expect_eq(t, g.open_popup_stack.count, 0, "a click on nothing closes it")
    testing.expect(t, !frame.began, "and it isn't begun again")

    // A click in the window it was opened from closes it too, as focusing that window does
    frame.open = true
    popup_frame(g, &frame, NOWHERE, false)
    frame.open = false
    popup_frame(g, &frame, NOWHERE, false)
    testing.expect_eq(t, g.open_popup_stack.count, 1, "open again")
    reopened :: frame.popup or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the popup's window")
        }
    in_window :: f32.[30, 160]
    testing.expect(t, !rect_contains(window_rect(reopened), in_window), "the click misses the popup")
    popup_frame(g, &frame, in_window, true)
    popup_frame(g, &frame, in_window, false)
    testing.expect_eq(t, g.open_popup_stack.count, 0, "a click in the parent window closes it")
    return .Ok
}

a_modal_blocks_the_windows_behind_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := PopupFrame.{open = true, modal = true}
    popup_frame(g, &frame, NOWHERE, false)
    frame.open = false
    popup_frame(g, &frame, NOWHERE, false)
    popup_frame(g, &frame, NOWHERE, false)
    modal :: frame.popup or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the modal's window")
        }
    testing.expect(t, (modal.flags & ImGuiWindowFlags_Modal) != 0, "a modal window")
    testing.expect(t, get_top_most_popup_modal(g) == modal, "the top-most modal")
    testing.expect(t, get_top_most_and_visible_popup_modal(g) == modal, "and visible")
    viewport_center :: viewport_get_center(get_main_viewport(g) or_else compute[ptr[mut ImGuiViewport]] {
            return testing.require(t, false, "a main viewport")
        })
    modal_center :: modal.pos + modal.size * 0.5
    testing.expect(
        t,
        abs(modal_center.x - viewport_center.x) <= 1 && abs(modal_center.y - viewport_center.y) <= 1,
        "centered in the viewport"
    )

    // Over the window behind: nothing is hovered, and a click there doesn't close the modal
    in_window :: f32.[30, 160]
    testing.expect(t, !rect_contains(window_rect(modal), in_window), "the window shows outside the modal")
    popup_frame(g, &frame, in_window, false)
    testing.expect(t, g.hovered_window == null, "the window behind isn't hovered")
    popup_frame(g, &frame, in_window, true)
    popup_frame(g, &frame, in_window, false)
    testing.expect_eq(t, g.open_popup_stack.count, 1, "a click behind it leaves it open")
    testing.expect(t, g.nav_window == modal, "and focused")

    // Over the modal itself it is
    popup_frame(g, &frame, modal_center, false)
    testing.expect(t, g.hovered_window == modal, "the modal is hovered")
    testing.expect(t, find_blocking_modal(g, frame.window) == modal, "the modal blocks the window it was opened from")

    frame.close = true
    popup_frame(g, &frame, NOWHERE, false)
    testing.expect_eq(t, g.open_popup_stack.count, 0, "close_current_popup closes a modal")
    testing.expect(t, get_top_most_popup_modal(g) == null, "and none is left")
    return .Ok
}

a_modal_closed_by_p_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    is_open := true
    for frame in 0..<3 {
        g.io.mouse_pos = NOWHERE
        new_frame(g)
        _ = begin(g, "W")
        if frame == 0 {
            _ = open_popup(g, "M")
        }
        if frame == 2 {
            is_open = false
        }
        if begin_popup_modal(g, "M", &is_open) {
            end_popup(g)
        }
        end(g)
        render(g)
    }
    testing.expect_eq(t, g.open_popup_stack.count, 0, "clearing p_open closes the modal")
    is_open = true
    new_frame(g)
    _ = begin(g, "W")
    testing.expect(t, !begin_popup_modal(g, "M", &is_open), "closed")
    testing.expect(t, !is_open, "and a closed modal clears p_open")
    end(g)
    render(g)
    return .Ok
}

/** A frame with a tooltip begun at the mouse; its window. */
tooltip_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2) -> ptr[mut ImGuiWindow] {
    g.io.mouse_pos = mouse
    new_frame(g)
    _ = begin_tooltip(g)
    text_unformatted(g, "Tip")
    tooltip :: get_current_window(g)
    end_tooltip(g)
    render(g)
    return tooltip
}

a_tooltip_follows_the_mouse #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    first :: tooltip_frame(g, f32.[100, 100])
    testing.expect(t, (first.flags & ImGuiWindowFlags_Tooltip) != 0, "a tooltip window")
    testing.expect_eq(t, window_name(first), "##Tooltip_00", "named for its override count")
    tooltip :: tooltip_frame(g, f32.[100, 100])
    testing.expect(t, tooltip == first, "the same window each frame")
    testing.expect(t, !tooltip.hidden, "shown once measured")
    /*
     * Right of the mouse, past the cursor's rectangle (the mouse's x + 1, + 24 * mouse_cursor_scale), and
     * TOOLTIP_DEFAULT_OFFSET_MOUSE's 10 below it
     */
    testing.expect(t, tooltip.pos.x == 125 && tooltip.pos.y == 110, "beside the mouse")
    _ = tooltip_frame(g, f32.[200, 150])
    testing.expect(t, tooltip.pos.x == 225 && tooltip.pos.y == 160, "and follows it")

    /*
     * Near the right edge, with no room on the right, it goes below the cursor's rectangle (the mouse's y + 24), kept
     * within the display less display_safe_area_padding
     */
    _ = tooltip_frame(g, f32.[630, 150])
    testing.expect_eq(t, tooltip.pos.y, 174, "below the cursor")
    testing.expect_eq(t, tooltip.pos.x + tooltip.size.x, 640 - g.style.display_safe_area_padding.x, "on the screen")
    return .Ok
}

find_best_window_pos_for_popup_ex_takes_a_side_with_room #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    outer :: ImRect.{min = f32.[0, 0], max = f32.[400, 300]}
    avoid :: ImRect.{min = f32.[100, 100], max = f32.[150, 120]}
    dir := ImGuiDir.None
    pos := find_best_window_pos_for_popup_ex(f32.[100, 100], f32.[50, 40], &dir, outer, avoid, .Default)
    testing.expect(t, dir == .Right && pos.x == 150 && pos.y == 100, "right first")
    dir = .None
    pos = find_best_window_pos_for_popup_ex(f32.[100, 100], f32.[300, 40], &dir, outer, avoid, .Default)
    testing.expect(t, dir == .Down && pos.x == 100 && pos.y == 120, "below when it's too wide for the right")
    dir = .None
    pos = find_best_window_pos_for_popup_ex(f32.[100, 100], f32.[50, 40], &dir, outer, avoid, .ComboBox)
    testing.expect(t, dir == .Down && pos.x == 100 && pos.y == 120, "a combo's below")
    dir = .None
    pos = find_best_window_pos_for_popup_ex(f32.[100, 100], f32.[500, 400], &dir, outer, avoid, .Default)
    testing.expect(t, dir == .None && pos.x == 0 && pos.y == 0, "too big for any side: kept on the screen")
    return .Ok
}

/** What a clipper stepped: each step's range, up to 8. */
ClipperSteps :: struct {
    starts : i32[8],
    ends : i32[8],
    /** The cursor's y at each step's start */
    cursor_y : f32[8],
    count : i32,
    /** The cursor's y when Begin was called, and after the last step */
    begin_y : f32,
    end_y : f32,
    /** The window's clip rectangle */
    clip : ImRect,
}

/** A frame stepping a clipper over items_count items in window "L", 200 by 200. */
clip_frame :: fn(
    g : ptr[mut ImGuiContext],
    items_count : i32,
    items_height : f32,
    include_begin : i32 = 0,
    include_end : i32 = 0
) -> ClipperSteps {
    steps := ClipperSteps.{}
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    set_next_window_pos(g, f32.[10, 10])
    set_next_window_size(g, f32.[200, 200])
    // Until Widgets: Main is ported (scrollbar)
    _ = begin(g, "L", null, if WIDGETS_MAIN_PORTED { ImGuiWindowFlags_None } else { ImGuiWindowFlags_NoScrollbar })
    window :: get_current_window(g)
    steps.clip = window.clip_rect
    steps.begin_y = window.dc.cursor_pos.y
    clipper := ImGuiListClipper.{}
    list_clipper_begin(g, &clipper, items_count, items_height)
    if include_begin < include_end {
        list_clipper_include_items_by_index(&clipper, include_begin, include_end)
    }
    loop {
        if !list_clipper_step(g, &clipper) {
            break
        }
        n :: steps.count
        if n >= 0 && n < 8 {
            steps.starts[n] = clipper.display_start
            steps.ends[n] = clipper.display_end
            steps.cursor_y[n] = window.dc.cursor_pos.y
        }
        steps.count += 1
        for i in clipper.display_start..<clipper.display_end {
            text_unformatted(g, "Item")
        }
    }
    steps.end_y = window.dc.cursor_pos.y
    free_list_clipper(g, &clipper)
    end(g)
    render(g)
    return steps
}

the_clipper_steps_the_visible_range #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = clip_frame(g, 1000, 20)
    steps :: clip_frame(g, 1000, 20)
    // As upstream works it out: the items from the cursor down to the bottom of the clip rectangle, rounded up
    visible :: cast[i32]((steps.clip.max.y - steps.begin_y) / 20 + 0.999999)
    testing.expect_eq(t, steps.count, 1, "one range")
    testing.expect_eq(t, steps.starts[0], 0, "from the first item")
    testing.expect_eq(t, steps.ends[0], visible, "to the last one visible")
    testing.expect(t, visible > 5 && visible < 12, "about the window's height of them")
    testing.expect_eq(t, steps.end_y, steps.begin_y + 1000 * 20, "the cursor is past all of them at the end")
    testing.expect_eq(t, g.clipper_temp_data_stacked, 0, "and the clipper's data is given back")

    few :: clip_frame(g, 3, 20)
    testing.expect(t, few.count == 1 && few.starts[0] == 0 && few.ends[0] == 3, "all of a list shorter than the window")
    none :: clip_frame(g, 0, 20)
    testing.expect_eq(t, none.count, 0, "nothing of an empty list")
    return .Ok
}

the_clipper_includes_items_asked_for #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = clip_frame(g, 1000, 20)
    steps :: clip_frame(g, 1000, 20, 500, 503)
    visible :: cast[i32]((steps.clip.max.y - steps.begin_y) / 20 + 0.999999)
    testing.expect_eq(t, steps.count, 2, "two ranges")
    testing.expect(t, steps.starts[0] == 0 && steps.ends[0] == visible, "the visible ones first")
    testing.expect(t, steps.starts[1] == 500 && steps.ends[1] == 503, "then the ones asked for")
    testing.expect_eq(t, steps.cursor_y[1], steps.begin_y + 500 * 20, "with the cursor seeked to them")
    testing.expect_eq(t, steps.end_y, steps.begin_y + 1000 * 20, "and past all of them at the end")

    // A range that overlaps the visible one is fused with it
    fused :: clip_frame(g, 1000, 20, 2, visible + 2)
    testing.expect_eq(t, fused.count, 1, "one range")
    testing.expect(t, fused.starts[0] == 0 && fused.ends[0] == visible + 2, "covering both")
    return .Ok
}

the_clipper_measures_the_first_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = clip_frame(g, 1000, -1)
    steps :: clip_frame(g, 1000, -1)
    line :: g.font_size + g.style.item_spacing.y
    visible :: cast[i32]((steps.clip.max.y - steps.begin_y) / line + 0.999999)
    testing.expect_eq(t, steps.count, 2, "the first item, then the rest visible")
    testing.expect(t, steps.starts[0] == 0 && steps.ends[0] == 1, "the first item alone to measure")
    testing.expect(t, steps.starts[1] == 1 && steps.ends[1] == visible, "then the rest of the visible ones")
    testing.expect(t, abs(steps.end_y - (steps.begin_y + 1000 * line)) < 0.01, "past all of them at the end")
    return .Ok
}

calc_clip_rect_visible_items_y_rounds_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    start : i32
    end_ : i32
    calc_clip_rect_visible_items_y(ImRect.{min = f32.[0, 45], max = f32.[100, 105]}, f32.[0, 0], 10, &start, &end_)
    testing.expect(t, start == 4 && end_ == 11, "the items the rectangle touches")
    calc_clip_rect_visible_items_y(ImRect.{min = f32.[0, 0], max = f32.[100, 20]}, f32.[0, 50], 10, &start, &end_)
    testing.expect(t, start == 0 && end_ == 0, "none above the list")
    return .Ok
}
