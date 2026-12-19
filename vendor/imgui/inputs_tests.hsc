package imgui

import testing from "std:testing"

/*
 * Tests of the INPUTS and WINDOW FOCUS sections, and the input queue of the USER FACING STRUCTURES section's ImGuiIO:
 * events queued through io_add_*_event as a backend gives them, and what new_frame makes of them, upstream's behavior
 * as the expectation. Each runs on test_fixtures.hsc's UiFixture.
 */

/** A frame with no windows: begun, checked by the caller, then ended with render. */
begin_input_frame :: fn(g : ptr[mut ImGuiContext]) {
    new_frame(g)
}

/** The frame begin_input_frame began, rendered. */
end_input_frame :: fn(g : ptr[mut ImGuiContext]) {
    render(g)
}

/** A whole frame with no windows. */
input_frame :: fn(g : ptr[mut ImGuiContext]) {
    begin_input_frame(g)
    end_input_frame(g)
}

presses_repeats_and_releases_a_key #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.delta_time = 0.1

    io_add_key_event(&g.io, .A, true)
    begin_input_frame(g)
    testing.expect(t, is_key_down(g, .A), "down once its event's taken in")
    testing.expect(t, is_key_pressed(g, .A), "pressed the frame it went down")
    testing.expect_eq(t, get_key_data(g, .A).down_duration, 0, "down for no time yet")
    end_input_frame(g)

    // Held: key_repeat_delay is 0.275 seconds, so the first repeat is in the frame that passes it, at 0.3
    begin_input_frame(g)
    testing.expect(t, !is_key_pressed(g, .A), "not pressed again 0.1 seconds on")
    end_input_frame(g)
    input_frame(g)
    begin_input_frame(g)
    testing.expect(t, is_key_pressed(g, .A), "repeated past the delay")
    testing.expect(t, !is_key_pressed(g, .A, false), "unless repeats aren't asked for")
    end_input_frame(g)

    io_add_key_event(&g.io, .A, false)
    begin_input_frame(g)
    testing.expect(t, !is_key_down(g, .A), "up once its event's taken in")
    testing.expect(t, is_key_released(g, .A), "released that frame")
    end_input_frame(g)
    begin_input_frame(g)
    testing.expect(t, !is_key_released(g, .A), "and only that frame")
    end_input_frame(g)
    return .Ok
}

filters_events_that_change_nothing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g

    io_add_mouse_pos_event(&g.io, 10, 20)
    io_add_mouse_pos_event(&g.io, 10, 20)
    testing.expect_eq(t, g.input_events_queue.count, 1, "a position the same as the last queued isn't queued")
    io_add_mouse_button_event(&g.io, 0, false)
    testing.expect_eq(t, g.input_events_queue.count, 1, "nor a button already up")
    io_add_key_event(&g.io, .B, false)
    testing.expect_eq(t, g.input_events_queue.count, 1, "nor a key already up")
    io_add_mouse_pos_event(&g.io, 10.75, 20.25)
    testing.expect_eq(t, g.input_events_queue.count, 1, "positions are floored, so a fraction off is the same")

    begin_input_frame(g)
    testing.expect(t, g.io.mouse_pos.x == 10 && g.io.mouse_pos.y == 20, "the position's taken in")
    testing.expect_eq(t, g.input_events_queue.count, 0, "and the queue's empty")
    testing.expect_eq(t, g.input_events_trail.count, 1, "the frame's events kept in the trail")
    end_input_frame(g)
    return .Ok
}

trickles_a_fast_click_over_frames #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g

    // Down and up in one frame's events: trickled, the click's seen, then its release
    io_add_mouse_pos_event(&g.io, 100, 100)
    io_add_mouse_button_event(&g.io, 0, true)
    io_add_mouse_button_event(&g.io, 0, false)
    begin_input_frame(g)
    testing.expect(t, is_mouse_clicked(g, .Left), "clicked the first frame")
    testing.expect(t, is_mouse_down(g, .Left), "and down")
    testing.expect_eq(t, g.input_events_queue.count, 1, "the release left for the next frame")
    end_input_frame(g)
    begin_input_frame(g)
    testing.expect(t, is_mouse_released(g, .Left), "released the next")
    end_input_frame(g)

    // Not trickled, the frame sees only where it ended: up, so no click at all
    g.io.config_input_trickle_event_queue = false
    io_add_mouse_button_event(&g.io, 1, true)
    io_add_mouse_button_event(&g.io, 1, false)
    begin_input_frame(g)
    testing.expect(t, !is_mouse_clicked(g, .Right), "a click lost when not trickled")
    testing.expect_eq(t, g.input_events_queue.count, 0, "all its events taken in at once")
    end_input_frame(g)
    return .Ok
}

counts_clicks_and_drags #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.delta_time = 0.05

    io_add_mouse_pos_event(&g.io, 200, 200)
    input_frame(g)
    io_add_mouse_button_event(&g.io, 0, true)
    input_frame(g)
    io_add_mouse_button_event(&g.io, 0, false)
    input_frame(g)
    io_add_mouse_button_event(&g.io, 0, true)
    begin_input_frame(g)
    testing.expect_eq(t, get_mouse_clicked_count(g, .Left), 2, "a second click soon after, in place, is a double click")
    testing.expect(t, is_mouse_double_clicked(g, .Left), "so it says")
    end_input_frame(g)

    // Held and moved: a drag once it's past io.mouse_drag_threshold
    io_add_mouse_pos_event(&g.io, 202, 200)
    begin_input_frame(g)
    testing.expect(t, !is_mouse_dragging(g, .Left), "2 pixels isn't a drag")
    testing.expect(t, g.io.mouse_delta.x == 2 && g.io.mouse_delta.y == 0, "the frame's movement")
    end_input_frame(g)
    io_add_mouse_pos_event(&g.io, 230, 210)
    begin_input_frame(g)
    testing.expect(t, is_mouse_dragging(g, .Left), "30 is")
    delta :: get_mouse_drag_delta(g)
    testing.expect(t, delta.x == 30 && delta.y == 10, "from where it was clicked")
    end_input_frame(g)
    return .Ok
}

sums_the_wheel_for_a_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g

    io_add_mouse_wheel_event(&g.io, 0, 1)
    io_add_mouse_wheel_event(&g.io, 0, 0.5)
    begin_input_frame(g)
    testing.expect_eq(t, g.io.mouse_wheel, 1.5, "a frame's wheel events add up")
    testing.expect(t, is_key_down(g, .MouseWheelY), "and its alias key's down")
    end_input_frame(g)
    begin_input_frame(g)
    testing.expect_eq(t, g.io.mouse_wheel, 0, "cleared after the frame")
    end_input_frame(g)
    return .Ok
}

reads_mods_and_names_chords #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    // Ctrl as Ctrl: on macOS upstream swaps it with Super by default
    g.io.config_mac_osx_behaviors = false

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), true)
    io_add_key_event(&g.io, .S, true)
    begin_input_frame(g)
    testing.expect(t, g.io.key_ctrl && !g.io.key_shift, "Ctrl's held")
    testing.expect_eq(t, g.io.key_mods, ImGuiMod_Ctrl, "as io.key_mods says")
    testing.expect(t, is_key_chord_pressed(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.S)), "Ctrl+S is pressed")
    testing.expect(t, !is_key_chord_pressed(g, cast[ImGuiKeyChord](ImGuiKey.S)), "S without mods isn't")
    end_input_frame(g)

    testing.expect_eq(
        t,
        get_key_chord_name(g, ImGuiMod_Ctrl | ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.A)),
        "Ctrl+Shift+A",
        "a chord's name"
    )
    testing.expect_eq(t, get_key_chord_name(g, ImGuiMod_Ctrl | ImGuiMod_Alt), "Ctrl+Alt", "mods alone, no trailing +")
    testing.expect_eq(
        t,
        get_key_chord_name(g, ImGuiMod_Ctrl | ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.LeftShift)),
        "Ctrl+LeftShift",
        "a mod key's own mod isn't named twice"
    )
    testing.expect_eq(t, get_key_chord_name(g, ImGuiMod_None), "None", "no chord")
    testing.expect_eq(t, GKeyNames.count, ImGuiKey_NamedKey_COUNT, "a name for each named key")
    testing.expect_eq(t, get_key_name(.GamepadStart), "GamepadStart", "a key's name")
    testing.expect_eq(t, get_key_name(cast[ImGuiKey](ImGuiMod_Super)), "ModSuper", "a mod's")
    return .Ok
}

joins_utf16_surrogates #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g

    io_add_input_character_utf16(&g.io, 0xD83D)
    testing.expect_eq(t, g.input_events_queue.count, 0, "a high surrogate waits for its low one")
    io_add_input_character_utf16(&g.io, 0xDE00)
    io_add_input_character_utf16(&g.io, 0xDE00)
    io_add_input_character(&g.io, 0x41)
    if g.input_events_queue.count != 3 {
        return testing.require(t, false, "then the pair is one character")
    }
    first :: g.input_events_queue[0].text.char
    second :: g.input_events_queue[1].text.char
    testing.expect_eq(t, first, 0x1F600, "U+1F600")
    testing.expect_eq(t, second, 0xDE00, "a lone low surrogate passed on as it is, as upstream does")

    begin_input_frame(g)
    if g.io.input_queue_characters.count != 3 {
        return testing.require(t, false, "the frame's characters")
    }
    testing.expect_eq(t, g.io.input_queue_characters[2], 0x41, "in order")
    end_input_frame(g)
    testing.expect_eq(t, g.io.input_queue_characters.count, 0, "cleared after the frame")
    return .Ok
}

owns_and_locks_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    OWNER :: cast[ImGuiID](0x1234)
    OTHER :: cast[ImGuiID](0x5678)

    io_add_key_event(&g.io, .Enter, true)
    begin_input_frame(g)
    testing.expect(t, test_key_owner(g, .Enter, OTHER), "a key no one owns is anyone's")
    set_key_owner(g, .Enter, OWNER)
    testing.expect_eq(t, get_key_owner(g, .Enter), OWNER, "owned at once")
    testing.expect(t, is_key_pressed_input_flags(g, .Enter, ImGuiInputFlags_None, OWNER), "pressed for its owner")
    testing.expect(t, !is_key_pressed_input_flags(g, .Enter, ImGuiInputFlags_None, OTHER), "not for another")
    testing.expect(t, is_key_pressed(g, .Enter), "but for any, as code that doesn't know owners asks")
    end_input_frame(g)

    // Held, it stays owned; let go, it's owned the frame it's let go, and no one's after
    begin_input_frame(g)
    testing.expect_eq(t, get_key_owner(g, .Enter), OWNER, "still owned while held")
    end_input_frame(g)
    io_add_key_event(&g.io, .Enter, false)
    begin_input_frame(g)
    testing.expect_eq(t, get_key_owner(g, .Enter), OWNER, "owned the frame it's let go")
    end_input_frame(g)
    begin_input_frame(g)
    testing.expect_eq(t, get_key_owner(g, .Enter), ImGuiKeyOwner_NoOwner, "no one's after")
    end_input_frame(g)

    // Locked this frame: hidden even from code asking for any owner
    io_add_key_event(&g.io, .Tab, true)
    begin_input_frame(g)
    set_key_owner(g, .Tab, ImGuiKeyOwner_Any, ImGuiInputFlags_LockThisFrame)
    testing.expect(t, !is_key_pressed(g, .Tab), "a locked key isn't seen")
    end_input_frame(g)
    return .Ok
}

routes_shortcuts_to_the_best_owner #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    // Ctrl as Ctrl: on macOS upstream swaps it with Super by default
    g.io.config_mac_osx_behaviors = false
    FIRST :: cast[ImGuiID](0x1111)
    SECOND :: cast[ImGuiID](0x2222)
    ctrl_s :: ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.S)

    // A route asked for is given the next frame: SECOND's over-focused global route scores higher than FIRST's
    begin_input_frame(g)
    testing.expect(t, !shortcut_id(g, ctrl_s, ImGuiInputFlags_RouteGlobal, FIRST), "no route the first frame")
    testing.expect(
        t,
        !shortcut_id(g, ctrl_s, ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverFocused, SECOND),
        "for either"
    )
    end_input_frame(g)

    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), true)
    io_add_key_event(&g.io, .S, true)
    begin_input_frame(g)
    testing.expect(t, !shortcut_id(g, ctrl_s, ImGuiInputFlags_RouteGlobal, FIRST), "the lower score doesn't get it")
    testing.expect(
        t,
        shortcut_id(g, ctrl_s, ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverFocused, SECOND),
        "the higher does, pressed"
    )
    testing.expect(t, test_shortcut_routing(g, ctrl_s, SECOND), "as its route says")
    testing.expect_eq(t, get_key_owner(g, .S), SECOND, "the route made it the key's owner")
    end_input_frame(g)

    begin_input_frame(g)
    testing.expect(
        t,
        !shortcut_id(g, ctrl_s, ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverFocused, SECOND),
        "held, it isn't pressed again"
    )
    end_input_frame(g)
    return .Ok
}

forgets_held_keys_when_focus_is_lost #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g

    io_add_key_event(&g.io, .LeftAlt, true)
    io_add_mouse_button_event(&g.io, 0, true)
    input_frame(g)
    io_add_focus_event(&g.io, false)
    begin_input_frame(g)
    testing.expect(t, g.io.app_focus_lost, "the application lost focus")
    testing.expect(t, !is_key_down(g, .LeftAlt), "so held keys are let go")
    testing.expect(t, !g.io.mouse_down[0], "and buttons")
    end_input_frame(g)
    testing.expect(t, !g.io.app_focus_lost, "only for that frame")
    return .Ok
}

/** The window at an index of a list of them; none past its end. */
window_at :: fn(windows : ptr[mut ImGuiWindow][..], n : usize) -> ptr[mut ImGuiWindow]? {
    if n >= windows.count {
        return null
    }
    return windows[n]
}

/** A frame with two windows begun, "One" and "Two", in that order. */
two_windows_frame :: fn(g : ptr[mut ImGuiContext]) {
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    _ = begin(g, "One")
    text_unformatted(g, "one")
    end(g)
    set_next_window_pos(g, f32.[300, 20], ImGuiCond.FirstUseEver)
    _ = begin(g, "Two")
    text_unformatted(g, "two")
    end(g)
    render(g)
}

focuses_windows_in_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    io_add_mouse_pos_event(&g.io, 600, 400)
    two_windows_frame(g)
    two_windows_frame(g)

    one :: find_window_by_name(g, "One") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "One exists")
        }
    two :: find_window_by_name(g, "Two") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "Two exists")
        }
    // The implicit "Debug##Default" window new_frame Begins is first in the focus order, as the first window made
    testing.require_eq(t, g.windows_focus_order.count, 3, "both in the focus order, after the implicit window")?
    testing.expect(
        t,
        is_window(window_at(g.windows_focus_order, 1), one) && is_window(window_at(g.windows_focus_order, 2), two),
        "in the order they were made"
    )
    testing.expect(t, one.focus_order == 1 && two.focus_order == 2, "as each knows")

    focus_window(g, one)
    testing.expect(t, is_window(g.nav_window, one), "One has focus")
    testing.expect(
        t,
        is_window(window_at(g.windows_focus_order, 2), one) && one.focus_order == 2,
        "at the front of the focus order"
    )
    testing.expect(t, is_window(window_at(g.windows, g.windows.count - 1), one), "and of the display order")
    testing.expect_eq(t, find_window_display_index(g, two), 1, "Two behind it")

    // Focus goes to the top-most window under one that's going away
    two_windows_frame(g)
    focus_top_most_window_under_one(g, one, one, null, ImGuiFocusRequestFlags_None)
    testing.expect(t, is_window(g.nav_window, two), "Two, under One")

    focus_window(g, null)
    testing.expect(t, g.nav_window == null, "no window has focus")
    testing.expect(t, is_window(window_at(g.windows_focus_order, 2), two), "the order as it was")

    // A click on a window's title bar, past its collapse button, focuses it, and brings it to the front
    io_add_mouse_pos_event(&g.io, 50, 25)
    io_add_mouse_button_event(&g.io, 0, true)
    two_windows_frame(g)
    testing.expect(t, is_window(g.nav_window, one), "One clicked, so focused")
    testing.expect(t, is_window(window_at(g.windows, g.windows.count - 1), one), "in front")
    return .Ok
}
