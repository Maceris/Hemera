package imgui

import testing from "std:testing"

/*
 * Tests of the KEYBOARD/GAMEPAD NAVIGATION section, upstream's behavior as the expectation: arrow moves and their
 * scoring, tabbing, activation, entering and leaving a child, the menu layer, paging, and Ctrl+Tab. Each runs frames
 * of test_fixtures.hsc's UiFixture with keyboard navigation on, the mouse at windows_tests.hsc's NOWHERE.
 */

/** Which items nav_frame lays out. */
NavLayout :: enum #backed_by(u32) {
    /** Buttons A, B and C, one under the other, in window "W" */
    Column,
    /** Buttons A and B on a line, C and D on the next, in window "W" */
    Grid,
    /** Button "Before", a bordered child "C" with In1 and In2, then button "After", in window "W" */
    Child,
    /** Windows "W1" and "W2", a button in each */
    TwoWindows,
    /** NAV_TEST_ITEMS buttons, one under the other, in window "W", which scrolls */
    Long,
}

/** How many items nav_frame records, the most of a layout. */
NAV_TEST_ITEMS : usize : 40

/** What nav_frame asks of a frame, and what it saw. */
NavFrame :: struct {
    layout : NavLayout,
    /** The items' IDs, in the order they're submitted */
    ids : ImGuiID[NAV_TEST_ITEMS],
    /** How many times each item's button returned true, in submission order */
    presses : i32[NAV_TEST_ITEMS],
    /** The window "W", or "W1" for TwoWindows */
    window : ptr[mut ImGuiWindow]?,
    /** The child "C", or the window "W2" for TwoWindows */
    other : ptr[mut ImGuiWindow]?,
    /** The child's ID as an item of "W", for Child */
    child_id : ImGuiID,
}

/** One button of nav_frame's, its ID and presses recorded at index. */
nav_button :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut NavFrame], label : string, index : usize) {
    pressed :: button(g, label)
    // Bounds: index is one of nav_frame's, under NAV_TEST_ITEMS
    if index < NAV_TEST_ITEMS {
        frame.ids[index] = g.last_item_data.id
        if pressed {
            frame.presses[index] += 1
        }
    }
}

/** A frame of frame.layout, the mouse out of the way. */
nav_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut NavFrame]) {
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    if frame.layout == .TwoWindows {
        set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
        set_next_window_size(g, f32.[150, 100], ImGuiCond.FirstUseEver)
        _ = begin(g, "W1")
        frame.window = get_current_window(g)
        nav_button(g, frame, "One", 0)
        end(g)
        set_next_window_pos(g, f32.[250, 20], ImGuiCond.FirstUseEver)
        set_next_window_size(g, f32.[150, 100], ImGuiCond.FirstUseEver)
        _ = begin(g, "W2")
        frame.other = get_current_window(g)
        nav_button(g, frame, "Two", 1)
        end(g)
        render(g)
        return void
    }

    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 250], ImGuiCond.FirstUseEver)
    _ = begin(g, "W")
    frame.window = get_current_window(g)
    match frame.layout {
        case .Column => {
            nav_button(g, frame, "A", 0)
            nav_button(g, frame, "B", 1)
            nav_button(g, frame, "C", 2)
        }
        case .Grid => {
            nav_button(g, frame, "A", 0)
            same_line(g)
            nav_button(g, frame, "B", 1)
            nav_button(g, frame, "C", 2)
            same_line(g)
            nav_button(g, frame, "D", 3)
        }
        case .Child => {
            nav_button(g, frame, "Before", 0)
            _ = begin_child(g, "C", f32.[200, 80], ImGuiChildFlags_Borders)
            frame.other = get_current_window(g)
            nav_button(g, frame, "In1", 1)
            nav_button(g, frame, "In2", 2)
            end_child(g)
            frame.child_id = g.last_item_data.id
            nav_button(g, frame, "After", 3)
        }
        case .Long => {
            for i in 0..<NAV_TEST_ITEMS {
                push_id_int(g, cast[i32](i))
                nav_button(g, frame, "Item", i)
                pop_id(g)
            }
        }
        case .TwoWindows => {}
    }
    end(g)
    render(g)
}

/** A frame with the key going down, then one with it going up. */
nav_press :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut NavFrame], key : ImGuiKey) {
    io_add_key_event(&g.io, key, true)
    nav_frame(g, frame)
    io_add_key_event(&g.io, key, false)
    nav_frame(g, frame)
}

/** A context with keyboard navigation on, run for three frames of the layout so its window is up and focused. */
new_nav_ui :: fn(frame : ptr[mut NavFrame]) -> ptr[mut UiFixture] {
    ui :: new_ui()
    ui.g.io.config_flags |= ImGuiConfigFlags_NavEnableKeyboard
    ui.g.io.config_mac_osx_behaviors = false
    for i in 0..<3 {
        nav_frame(ui.g, frame)
    }
    return ui
}

/** The ID at index of the frame's items, through a helper since the checks forget what a call knew. */
nav_id_of :: fn(frame : ptr[NavFrame], index : usize) -> ImGuiID {
    return if index < NAV_TEST_ITEMS { frame.ids[index] } else { 0 }
}

/** The index of the frame's item the navigation is on, or -1. */
nav_index :: fn(g : ptr[mut ImGuiContext], frame : ptr[NavFrame]) -> i32 {
    for i in 0..<NAV_TEST_ITEMS {
        if nav_id_of(frame, i) == g.nav_id {
            return cast[i32](i)
        }
    }
    return -1
}

a_window_appearing_navigates_to_its_first_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    testing.expect(t, g.nav_window == frame.window, "the new window is the navigation's")
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "its init request landed on A")
    testing.expect(t, !g.nav_cursor_visible, "without showing the cursor, as no key moved it")
    return .Ok
}

arrows_move_between_items_in_a_column #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g

    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "Down from A lands on B")
    testing.expect(t, g.nav_cursor_visible, "and shows the cursor")
    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "Down again lands on C")
    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "Down from the last item stays, a window doesn't wrap")
    nav_press(g, &frame, .UpArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "Up lands on B")
    nav_press(g, &frame, .LeftArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "nothing to the left, so it stays")
    return .Ok
}

arrows_score_across_columns_and_keep_the_column #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Grid}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "on A")

    nav_press(g, &frame, .RightArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "Right from A lands on B, beside it")
    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 3), "Down from B lands on D, in its column, not on C")
    nav_press(g, &frame, .LeftArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "Left from D lands on C")
    nav_press(g, &frame, .UpArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "Up from C lands on A")
    return .Ok
}

tab_and_shift_tab_go_through_the_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g

    // With no cursor shown and nothing active, the first Tab lands on the current item (tabbing direction 0)
    nav_press(g, &frame, .Tab)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "the first Tab stays on A")
    testing.expect(t, g.nav_cursor_visible, "and shows the cursor")
    nav_press(g, &frame, .Tab)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "Tab goes on to B")
    nav_press(g, &frame, .Tab)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "and to C")
    nav_press(g, &frame, .Tab)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "and wraps around to A")

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Shift), true)
    io_add_key_event(&g.io, .LeftShift, true)
    nav_press(g, &frame, .Tab)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "Shift+Tab from A wraps back to C")
    nav_press(g, &frame, .Tab)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "and goes back to B")
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Shift), false)
    io_add_key_event(&g.io, .LeftShift, false)
    nav_frame(g, &frame)
    testing.expect_eq(
        t,
        frame.presses[0] + frame.presses[1] + frame.presses[2],
        0,
        "tabbing to a button presses nothing"
    )
    return .Ok
}

space_and_enter_activate_the_navigated_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g

    // Space needs the cursor shown: a first move shows it
    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "on B")

    io_add_key_event(&g.io, .Space, true)
    nav_frame(g, &frame)
    testing.expect_eq(t, g.nav_activate_pressed_id, nav_id_of(&frame, 1), "Space pressed B")
    testing.expect_eq(t, g.nav_highlight_activated_id, nav_id_of(&frame, 1), "and highlights it as activated")
    io_add_key_event(&g.io, .Space, false)
    nav_frame(g, &frame)
    testing.expect_eq(t, frame.presses[1], 1, "B was pressed once")
    testing.expect_eq(t, frame.presses[0] + frame.presses[2], 0, "and nothing else")

    nav_press(g, &frame, .Enter)
    testing.expect_eq(t, frame.presses[1], 2, "Enter pressed it again")
    nav_press(g, &frame, .DownArrow)
    nav_press(g, &frame, .KeypadEnter)
    testing.expect_eq(t, frame.presses[2], 1, "the keypad's Enter pressed C")
    return .Ok
}

no_activation_while_the_cursor_is_hidden #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    testing.expect(t, !g.nav_cursor_visible, "the cursor is hidden after the window's init")
    nav_press(g, &frame, .Space)
    testing.expect_eq(t, frame.presses[0], 0, "so Space doesn't press A")
    return .Ok
}

enters_a_child_with_enter_and_leaves_it_with_escape #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Child}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "on Before")

    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, frame.child_id, "Down lands on the child, an item of its parent")
    testing.expect(t, g.nav_window == frame.window, "still in the parent")

    nav_press(g, &frame, .Enter)
    nav_frame(g, &frame)
    testing.expect(t, g.nav_window == frame.other, "Enter on the child goes into it")
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 1), "onto its first item")
    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "where the arrows move")

    nav_press(g, &frame, .Escape)
    testing.expect(t, g.nav_window == frame.window, "Escape goes back out to the parent")
    testing.expect_eq(t, g.nav_id, frame.child_id, "onto the child")
    nav_press(g, &frame, .DownArrow)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 3), "and Down goes on to After")
    return .Ok
}

escape_clears_the_navigated_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    nav_press(g, &frame, .DownArrow)
    nav_press(g, &frame, .Escape)
    testing.expect_eq(t, g.nav_id, 0, "io.config_nav_escape_clear_focus_item clears it")
    testing.expect(t, g.nav_window == frame.window, "the window keeps the focus")
    return .Ok
}

ctrl_tab_focuses_the_other_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .TwoWindows}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    testing.expect(t, g.nav_window == frame.other, "W2, made last, has the focus")

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), true)
    io_add_key_event(&g.io, .LeftCtrl, true)
    nav_press(g, &frame, .Tab)
    testing.expect(t, g.nav_windowing_target == frame.window, "Ctrl+Tab picks W1 while Ctrl is held")
    testing.expect(t, g.nav_window == frame.other, "but doesn't focus it yet")

    // Held past NAV_WINDOWING_LIST_APPEAR_DELAY, the list shows
    for i in 0..<12 {
        nav_frame(g, &frame)
    }
    overlay :: find_window_by_name(g, "##NavWindowingOverlay") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the Ctrl+Tab list's window")
        }
    testing.expect(t, overlay.active && g.nav_windowing_list_window == overlay, "the list is up")

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), false)
    io_add_key_event(&g.io, .LeftCtrl, false)
    nav_frame(g, &frame)
    testing.expect(t, g.nav_windowing_target == null, "letting go of Ctrl ends it")
    testing.expect(t, g.nav_window == frame.window, "and focuses W1")
    // W1 was never navigated (W2 took the focus the frame they appeared), so it gets an init request
    testing.expect(t, g.nav_init_request || g.nav_init_result.id != 0, "which asks for its first item")
    nav_frame(g, &frame)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "and lands on its button the next frame")
    testing.expect(t, !overlay.active, "the list is gone")
    return .Ok
}

home_and_end_go_to_the_first_and_last_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    nav_press(g, &frame, .End)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "End lands on C")
    nav_press(g, &frame, .Home)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "Home lands on A")
    nav_press(g, &frame, .PageDown)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 2), "PageDown, with the column all in view, lands on the last")
    nav_press(g, &frame, .PageUp)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "and PageUp on the first")
    return .Ok
}

page_down_and_page_up_move_a_page_and_scroll #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Long}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    window :: frame.window or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window")
        }
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "on the first item")
    testing.expect(t, window.scroll_max.y > 0, "the window scrolls")

    nav_press(g, &frame, .PageDown)
    nav_frame(g, &frame)
    first_page :: nav_index(g, &frame)
    // From the top, with the item in view: the bottom-most item mostly visible
    testing.expect(t, first_page > 1 && first_page < 15, "PageDown lands on the last visible item")
    testing.expect_eq(t, window.scroll.y, 0, "without scrolling, as it's in view")
    nav_press(g, &frame, .PageDown)
    nav_frame(g, &frame)
    second_page :: nav_index(g, &frame)
    testing.expect(t, second_page > first_page, "a second PageDown goes a page further")
    testing.expect(t, window.scroll.y > 0, "and scrolls")
    scroll_after_down :: window.scroll.y
    /*
     * PageUp off the top-most visible item first goes to it, scrolling at most what brings it wholly into view, with
     * the window's padding
     */
    nav_press(g, &frame, .PageUp)
    nav_frame(g, &frame)
    third :: nav_index(g, &frame)
    testing.expect(t, third < second_page && third >= first_page, "PageUp goes to the top-most visible item")
    testing.expect(t, scroll_after_down - window.scroll.y < 20, "scrolling no more than a part of a line")
    nav_press(g, &frame, .PageUp)
    nav_frame(g, &frame)
    testing.expect(t, nav_index(g, &frame) < third, "a second PageUp goes up a page")
    testing.expect(t, window.scroll.y < scroll_after_down - 20, "and scrolls")
    nav_press(g, &frame, .Home)
    nav_frame(g, &frame)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "Home goes back to the first item")
    testing.expect_eq(t, window.scroll.y, 0, "scrolled back to the top")
    nav_press(g, &frame, .End)
    nav_frame(g, &frame)
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, NAV_TEST_ITEMS - 1), "End goes to the last")
    testing.expect_eq(t, window.scroll.y, window.scroll_max.y, "scrolled to the bottom")
    return .Ok
}

alt_toggles_the_menu_layer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    frame := NavFrame.{layout = .Column}
    ui :: new_nav_ui(&frame)
    defer free_ui(ui)
    g :: ui.g
    window :: frame.window or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window")
        }

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Alt), true)
    io_add_key_event(&g.io, .LeftAlt, true)
    nav_frame(g, &frame)
    testing.expect(t, g.nav_windowing_toggle_layer, "Alt down starts a layer toggle")
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Alt), false)
    io_add_key_event(&g.io, .LeftAlt, false)
    nav_frame(g, &frame)
    testing.expect_eq(t, g.nav_layer, ImGuiNavLayer.Menu, "and letting go of it goes to the menu layer")
    nav_frame(g, &frame)
    testing.expect_eq(t, g.nav_id, window_get_id(g, window, "#COLLAPSE"), "onto the title bar's collapse button")

    nav_press(g, &frame, .Escape)
    testing.expect_eq(t, g.nav_layer, ImGuiNavLayer.Main, "Escape goes back to the main layer")
    testing.expect_eq(t, g.nav_id, nav_id_of(&frame, 0), "onto the item it left")
    return .Ok
}
