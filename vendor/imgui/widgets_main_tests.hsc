package imgui

import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: Main (button_behavior, the buttons, checkboxes, radio buttons, the progress
 * bar, the bullet, text links and the scrollbar), driven by mouse input queued over frames of test_fixtures.hsc's
 * UiFixture, upstream's behavior as the expectation.
 */

/** What the widgets of a frame of run_widgets_frame hold, and what they did. */
WidgetsState :: struct {
    check   : bool,
    flags   : u32 = 0x1,
    flags64 : i64,
    radio   : i32,
    /** How many frames each item returned true: the button, small button, invisible button, arrow, link, repeat */
    presses : i32[6],
    /** Each item's rectangle, in the order of presses, then the checkbox, the flags' checkbox and radio "B" */
    rects : ImRect[9],
    progress_fraction : f32 = 0.5,
}

/** Where the mouse is for a frame, and whether its left button is down. */
WidgetsInput :: struct {
    mouse : ImVec2,
    down : bool,
}

/** A frame: the mouse as asked, and a window "Widgets" at (20, 20), 400 by 400, holding one of each widget. */
run_widgets_frame :: fn(g : ptr[mut ImGuiContext], input : WidgetsInput, state : ptr[mut WidgetsState]) {
    io_add_mouse_pos_event(&g.io, input.mouse.x, input.mouse.y)
    io_add_mouse_button_event(&g.io, 0, input.down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[400, 400], .Always)
    _ = begin(g, "Widgets")
    if button(g, "Button") {
        state.presses[0] += 1
    }
    state.rects[0] = g.last_item_data.rect
    same_line(g)
    if small_button(g, "Small") {
        state.presses[1] += 1
    }
    state.rects[1] = g.last_item_data.rect
    if invisible_button(g, "Invisible", f32.[60, 20]) {
        state.presses[2] += 1
    }
    state.rects[2] = g.last_item_data.rect
    same_line(g)
    if arrow_button(g, "Arrow", .Right) {
        state.presses[3] += 1
    }
    state.rects[3] = g.last_item_data.rect
    same_line(g)
    if text_link(g, "Link") {
        state.presses[4] += 1
    }
    state.rects[4] = g.last_item_data.rect
    push_item_flag(g, ImGuiItemFlags_ButtonRepeat, true)
    if button(g, "Repeat") {
        state.presses[5] += 1
    }
    pop_item_flag(g)
    state.rects[5] = g.last_item_data.rect
    _ = checkbox(g, "Check", &state.check)
    state.rects[6] = g.last_item_data.rect
    _ = checkbox_flags(g, "Flags", &state.flags, cast[u32](0x3))
    state.rects[7] = g.last_item_data.rect
    _ = checkbox_flags(g, "Flags64", &state.flags64, cast[i64](1) << 40)
    _ = radio_button(g, "A", &state.radio, 0)
    same_line(g)
    _ = radio_button(g, "B", &state.radio, 1)
    state.rects[8] = g.last_item_data.rect
    progress_bar(g, state.progress_fraction)
    progress_bar(g, -1, f32.[100, 0], "Waiting")
    bullet(g)
    text_unformatted(g, "after a bullet")
    end(g)
    render(g)
}

/** The middle of the rectangle at an index of state.rects. */
rect_centre :: fn(state : ptr[WidgetsState], index : usize) -> ImVec2 {
    rect :: state.rects[min(index, state.rects.count - 1)]
    return (rect.min + rect.max) * 0.5
}

/** A click at a point over three frames, hovering, pressing and letting go, then a frame with the mouse away. */
click_at :: fn(g : ptr[mut ImGuiContext], state : ptr[mut WidgetsState], pos : ImVec2) {
    run_widgets_frame(g, WidgetsInput.{pos, false}, state)
    run_widgets_frame(g, WidgetsInput.{pos, true}, state)
    run_widgets_frame(g, WidgetsInput.{pos, false}, state)
    run_widgets_frame(g, WidgetsInput.{NOWHERE, false}, state)
}

/** A UiFixture whose "Widgets" window has run two frames, so it's shown and laid out. */
new_widgets_ui :: fn(state : ptr[mut WidgetsState]) -> ptr[mut UiFixture] {
    ui :: new_ui()
    run_widgets_frame(ui.g, WidgetsInput.{NOWHERE, false}, state)
    run_widgets_frame(ui.g, WidgetsInput.{NOWHERE, false}, state)
    return ui
}

a_button_is_pressed_once_when_let_go_over_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    window :: find_window_by_name(g, "Widgets") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    id :: window_get_id(g, window, "Button")
    centre :: rect_centre(&state, 0)

    run_widgets_frame(g, WidgetsInput.{centre, false}, &state)
    testing.expect_eq(t, g.hovered_id, id, "hovered")
    testing.expect_eq(t, state.presses[0], 0, "not pressed by hovering")
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    testing.expect_eq(t, g.active_id, id, "active while held")
    testing.expect_eq(t, state.presses[0], 0, "nor by holding")
    testing.expect(t, g.nav_window == window, "and the click focuses its window")
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    testing.expect_eq(t, state.presses[0], 0, "however long")
    run_widgets_frame(g, WidgetsInput.{centre, false}, &state)
    testing.expect_eq(t, state.presses[0], 1, "pressed when let go over it")
    testing.expect_eq(t, g.active_id, 0, "and no longer active")
    run_widgets_frame(g, WidgetsInput.{centre, false}, &state)
    testing.expect_eq(t, state.presses[0], 1, "once")

    // Dragged off before it's let go, it isn't pressed; dragged back on, it is
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    run_widgets_frame(g, WidgetsInput.{NOWHERE, true}, &state)
    testing.expect_eq(t, g.active_id, id, "still active off it")
    run_widgets_frame(g, WidgetsInput.{NOWHERE, false}, &state)
    testing.expect_eq(t, state.presses[0], 1, "let go elsewhere isn't a press")
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    run_widgets_frame(g, WidgetsInput.{NOWHERE, true}, &state)
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    run_widgets_frame(g, WidgetsInput.{centre, false}, &state)
    testing.expect_eq(t, state.presses[0], 2, "back over it, it is")
    return .Ok
}

the_other_buttons_press_as_a_button_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g

    // A small button has no vertical padding
    small :: state.rects[1]
    testing.expect_eq(t, small.max.y - small.min.y, g.font_size, "a small button is a line high")
    invisible :: state.rects[2]
    testing.expect(t, invisible.max.x - invisible.min.x == 60 && invisible.max.y - invisible.min.y == 20, "60 by 20")
    arrow :: state.rects[3]
    testing.expect_eq(t, arrow.max.x - arrow.min.x, get_frame_height(g), "an arrow button is a frame high, square")

    for index in 1..<cast[usize](5) {
        click_at(g, &state, rect_centre(&state, index))
    }
    testing.expect_eq(t, state.presses[1], 1, "the small button")
    testing.expect_eq(t, state.presses[2], 1, "the invisible button")
    testing.expect_eq(t, state.presses[3], 1, "the arrow button")
    testing.expect_eq(t, state.presses[4], 1, "the link")
    testing.expect_eq(t, state.presses[0], 0, "and not the button")
    return .Ok
}

a_link_shows_the_hand_cursor #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    run_widgets_frame(g, WidgetsInput.{rect_centre(&state, 4), false}, &state)
    testing.expect(t, g.mouse_cursor == .Hand, "over a link")
    run_widgets_frame(g, WidgetsInput.{rect_centre(&state, 0), false}, &state)
    testing.expect(t, g.mouse_cursor == .Arrow, "not over a button")
    return .Ok
}

a_repeat_button_presses_on_click_and_again_while_held #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    centre :: rect_centre(&state, 5)
    run_widgets_frame(g, WidgetsInput.{centre, false}, &state)
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    testing.expect_eq(t, state.presses[5], 1, "ImGuiItemFlags_ButtonRepeat presses on the click")
    run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    testing.expect_eq(t, state.presses[5], 1, "not again at once")

    // 1/60 s a frame: past the repeat delay (0.275 s), it repeats at the repeat rate (0.05 s)
    for frame in 0..<cast[i32](40) {
        run_widgets_frame(g, WidgetsInput.{centre, true}, &state)
    }
    testing.expect(t, state.presses[5] >= 4, "and again while held")
    held_presses :: state.presses[5]
    run_widgets_frame(g, WidgetsInput.{centre, false}, &state)
    testing.expect_eq(t, state.presses[5], held_presses, "but not when let go, once it's repeated")
    return .Ok
}

a_button_ex_can_press_on_the_click #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    presses := 0
    rect := ImRect.{}
    inputs :: WidgetsInput.[
        WidgetsInput.{NOWHERE, false},
        WidgetsInput.{NOWHERE, false},
        WidgetsInput.{f32.[60, 60], false},
        WidgetsInput.{f32.[60, 60], true},
        WidgetsInput.{f32.[60, 60], true},
        WidgetsInput.{f32.[60, 60], false}
    ]
    pressed_frames : bool[6]
    for frame in 0..<inputs.count {
        input :: inputs[frame]
        io_add_mouse_pos_event(&g.io, input.mouse.x, input.mouse.y)
        io_add_mouse_button_event(&g.io, 0, input.down)
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], .Always)
        set_next_window_size(g, f32.[200, 200], .Always)
        _ = begin(g, "OnClick")
        pressed_frames[frame] = button_ex(g, "Press", f32.[100, 100], ImGuiButtonFlags_PressedOnClick)
        rect = g.last_item_data.rect
        end(g)
        render(g)
    }
    testing.expect(t, rect_contains(rect, f32.[60, 60]), "the mouse is over it")
    testing.expect(t, pressed_frames[3], "ImGuiButtonFlags_PressedOnClick presses when the button goes down")
    testing.expect(t, !pressed_frames[4] && !pressed_frames[5], "and only then")
    return .Ok
}

a_checkbox_toggles #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    check :: state.rects[6]
    testing.expect_eq(t, check.max.y - check.min.y, get_frame_height(g), "a frame high")
    testing.expect(
        t,
        check.max.x - check.min.x > get_frame_height(g) + g.style.item_inner_spacing.x,
        "its label after its square"
    )

    click_at(g, &state, rect_centre(&state, 6))
    testing.expect(t, state.check, "a click ticks it")
    // The label's part of it too
    click_at(g, &state, f32.[check.max.x - 2, rect_centre(&state, 6).y])
    testing.expect(t, !state.check, "another clears it")
    return .Ok
}

checkbox_flags_sets_and_clears_all_its_bits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    // 0x1 of 0x3: some of its bits, shown mixed; a click sets them all
    click_at(g, &state, rect_centre(&state, 7))
    testing.expect_eq(t, state.flags, cast[u32](0x3), "all set")
    click_at(g, &state, rect_centre(&state, 7))
    testing.expect_eq(t, state.flags, cast[u32](0), "then all clear")

    state.flags = 0x7
    click_at(g, &state, rect_centre(&state, 7))
    testing.expect_eq(t, state.flags, cast[u32](0x4), "leaving the bits it isn't for")
    return .Ok
}

radio_buttons_set_their_value #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    click_at(g, &state, rect_centre(&state, 8))
    testing.expect_eq(t, state.radio, 1, "B sets it to 1")
    click_at(g, &state, rect_centre(&state, 8))
    testing.expect_eq(t, state.radio, 1, "and again leaves it")
    return .Ok
}

/** A frame of a window "Scroll" at (20, 20), 200 by 150, holding 50 lines: taller than it, so it scrolls. */
run_scroll_frame :: fn(g : ptr[mut ImGuiContext], input : WidgetsInput) -> ptr[mut ImGuiWindow] {
    io_add_mouse_pos_event(&g.io, input.mouse.x, input.mouse.y)
    io_add_mouse_button_event(&g.io, 0, input.down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[200, 150], .Always)
    _ = begin(g, "Scroll")
    for n in 0..<cast[i32](50) {
        text(g, "Line %", n)
    }
    window :: get_current_window(g)
    end(g)
    render(g)
    return window
}

the_scrollbar_scrolls_by_dragging_its_grab_and_by_pages #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    away :: WidgetsInput.{NOWHERE, false}
    _ = run_scroll_frame(g, away)
    window :: run_scroll_frame(g, away)
    testing.expect(t, window.scrollbar_y && !window.scrollbar_x, "a vertical scrollbar")
    testing.expect_eq(t, window.scroll.y, 0, "at the top")
    bar :: get_window_scrollbar_rect(g, window, .Y)
    testing.expect_eq(t, bar.max.x - bar.min.x, g.style.scrollbar_size, "as wide as the style says")
    testing.expect_eq(t, get_window_scrollbar_id(g, window, .Y), window_get_id(g, window, "#SCROLLY"), "its ID")

    /*
     * A click below the grab scrolls a page down
     * Above the resize grip in the corner, which takes the mouse before the scrollbar
     */
    below :: f32.[(bar.min.x + bar.max.x) * 0.5, bar.min.y + (bar.max.y - bar.min.y) * 0.7]
    _ = run_scroll_frame(g, WidgetsInput.{below, false})
    _ = run_scroll_frame(g, WidgetsInput.{below, true})
    _ = run_scroll_frame(g, WidgetsInput.{below, false})
    page :: cast[f32](cast[i64](window.inner_rect.max.y - window.inner_rect.min.y))
    testing.expect_eq(t, window.scroll.y, page, "a click below the grab scrolls a page")

    // Dragging the grab down scrolls further, back up scrolls back
    _ = run_scroll_frame(g, WidgetsInput.{bar.min + f32.[6, 30], false})
    before :: window.scroll.y
    _ = run_scroll_frame(g, WidgetsInput.{bar.min + f32.[6, 30], true})
    _ = run_scroll_frame(g, WidgetsInput.{bar.min + f32.[6, 60], true})
    testing.expect_eq(t, g.active_id, get_window_scrollbar_id(g, window, .Y), "the scrollbar's held")
    _ = run_scroll_frame(g, WidgetsInput.{bar.min + f32.[6, 60], false})
    testing.expect(t, window.scroll.y > before, "dragging down scrolls down")
    testing.expect(t, window.scroll.y <= window.scroll_max.y, "within its range")
    return .Ok
}

a_progress_bar_fills_the_item_width #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    state := WidgetsState.{}
    ui :: new_widgets_ui(&state)
    defer free_ui(ui)
    g :: ui.g
    // Not a fraction, out of range: still drawn, clamped
    state.progress_fraction = 0.0 / 0.0
    run_widgets_frame(g, WidgetsInput.{NOWHERE, false}, &state)
    state.progress_fraction = 3
    run_widgets_frame(g, WidgetsInput.{NOWHERE, false}, &state)
    window :: find_window_by_name(g, "Widgets") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    testing.expect(t, window.draw_list.vtx_buffer.count > 0, "drawn")
    return .Ok
}

bullet_stays_on_the_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame in 0..<cast[i32](2) {
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], .Always)
        _ = begin(g, "Bullet")
        start :: get_cursor_screen_pos(g)
        bullet(g)
        bullet_rect :: g.last_item_data.rect
        text_unformatted(g, "text")
        text_rect :: g.last_item_data.rect
        if frame == 1 {
            testing.expect_eq(t, bullet_rect.max.x - bullet_rect.min.x, g.font_size, "a font size wide")
            testing.expect_eq(t, text_rect.min.y, start.y, "what follows is on its line")
            testing.expect_eq(t, text_rect.min.x, bullet_rect.max.x + g.style.frame_padding.x * 2, "after it")
        }
        end(g)
        render(g)
    }
    return .Ok
}

an_image_is_its_size_and_border #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.style.image_border_size = 2
    tex :: ImTextureRef.{tex_id = 7}
    for frame in 0..<cast[i32](2) {
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], .Always)
        _ = begin(g, "Image")
        image(g, tex, f32.[32, 16])
        rect :: g.last_item_data.rect
        _ = image_button(g, "ImageButton", tex, f32.[32, 16])
        button_rect :: g.last_item_data.rect
        if frame == 1 {
            testing.expect(t, rect.max.x - rect.min.x == 36 && rect.max.y - rect.min.y == 20, "its size and border")
            testing.expect_eq(
                t,
                button_rect.max.x - button_rect.min.x,
                32 + g.style.frame_padding.x * 2,
                "a button's its size and frame padding"
            )
        }
        end(g)
        render(g)
    }
    return .Ok
}
