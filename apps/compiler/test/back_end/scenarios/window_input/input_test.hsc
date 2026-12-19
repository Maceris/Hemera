/*
 * std/window's newer input on Windows: left and right modifiers, the keypad, punctuation by scan code, Print Screen's
 * lone going up, the horizontal wheel and the pointer leaving, from messages posted to a hidden window; the pointer's
 * shape kept, and the pointer moved to a place in the drawing area.
 */

package input_test

import testing from "std:testing"
import window from "std:window"

USER32 :: #library("user32")

PostMessageW #foreign(USER32) : fn(handle : rawptr, message : u32, w : usize, l : int) -> i32 : ---
GetCursorPos #foreign(USER32) : fn(point : ptr[mut window.Point]) -> i32 : ---
ClientToScreen #foreign(USER32) : fn(handle : rawptr, point : ptr[mut window.Point]) -> i32 : ---
SetCursorPos #foreign(USER32) : fn(x : i32, y : i32) -> i32 : ---

/** Open a hidden window for a test, ending the program if it can't. */
opened :: fn() -> ptr[mut window.Window] {
    match window.open(window.Options.{title = "input_test", width = 320, height = 200, visible = false}) {
        case Ok(made) => return made
        case Error(error) => {
            log_error("can't open a window: %", error)
            context.assertion_handler(#source_location, "no window")
        }
    }
}

/** The window's HWND. */
handle_of :: fn(win : ptr[window.Window]) -> rawptr {
    match window.native_handle(win) {
        case Win32(handles) => return handles.window
        case _ => return null
    }
}

/**
 * The events a poll gives, without focus changes, which a test can't control, nor the text TranslateMessage types
 * for the keypad's and punctuation's keys; KeyDowns' modifiers, the keyboard's, zeroed.
 */
polled :: fn(win : ptr[mut window.Window], into : ptr[mut window.Event[..]]) {
    array_reset(into)
    for event in window.poll_events(win) {
        match event {
            case FocusGained => {}
            case FocusLost => {}
            case Text(_) => {}
            case KeyDown(press) => {
                array_add(into, window.Event.KeyDown(window.KeyPress.{key = press.key, repeat = press.repeat}))
            }
            case _ => array_add(into, event)
        }
    }
}

/** A key message's l: its scan code, and the extended bit if it's said. */
key_l :: fn(scan_code : int, extended : bool) -> int {
    return (scan_code << 16) | (if extended { 0x01000000 } else { 0 })
}

posted_input_becomes_events #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    // VK_SHIFT with the right Shift's scan code, then VK_CONTROL and VK_MENU, extended for the right ones
    _ = PostMessageW(handle, 0x0100, 0x10, key_l(0x36, false))
    _ = PostMessageW(handle, 0x0101, 0x10, key_l(0x36, false))
    _ = PostMessageW(handle, 0x0100, 0x11, key_l(0x1D, true))
    _ = PostMessageW(handle, 0x0101, 0x11, key_l(0x1D, false))
    _ = PostMessageW(handle, 0x0104, 0x12, key_l(0x38, true))
    // The keypad's Enter (VK_RETURN, extended), 5 and /; F13; VK_OEM_MINUS by its scan code, and the ISO key's
    _ = PostMessageW(handle, 0x0100, 0x0D, key_l(0x1C, true))
    _ = PostMessageW(handle, 0x0100, 0x65, key_l(0x4C, false))
    _ = PostMessageW(handle, 0x0100, 0x6F, key_l(0x35, true))
    _ = PostMessageW(handle, 0x0100, 0x7C, key_l(0x64, false))
    _ = PostMessageW(handle, 0x0100, 0xBD, key_l(0x0C, false))
    _ = PostMessageW(handle, 0x0100, 0xE2, key_l(0x56, false))
    // Print Screen, going up alone
    _ = PostMessageW(handle, 0x0101, 0x2C, key_l(0x37, true))
    // The wheel tilted right a notch, then half a notch left; the pointer leaving
    _ = PostMessageW(handle, 0x020E, 0x00780000, 0)
    _ = PostMessageW(handle, 0x020E, 0xFFC40000, 0)
    _ = PostMessageW(handle, 0x02A3, 0, 0)
    polled(win, &events)
    expected :: window.Event.[
        .KeyDown(window.KeyPress.{key = .RightShift}),
        .KeyUp(.RightShift),
        .KeyDown(window.KeyPress.{key = .RightControl}),
        .KeyUp(.LeftControl),
        .KeyDown(window.KeyPress.{key = .RightAlt}),
        .KeyDown(window.KeyPress.{key = .KeypadEnter}),
        .KeyDown(window.KeyPress.{key = .Keypad5}),
        .KeyDown(window.KeyPress.{key = .KeypadDivide}),
        .KeyDown(window.KeyPress.{key = .F13}),
        .KeyDown(window.KeyPress.{key = .Minus}),
        .KeyDown(window.KeyPress.{key = .IntlBackslash}),
        .KeyDown(window.KeyPress.{key = .PrintScreen}),
        .KeyUp(.PrintScreen),
        .HorizontalWheel(1),
        .HorizontalWheel(-0.5),
        .PointerLeft
    ]
    testing.expect_eq(t, events.count, expected.count, "an event for each message, and Print Screen's KeyDown")
    for event, i in expected {
        if i < events.count {
            testing.expect_eq(t, events[i], event, "the event, in order")
        }
    }
    return .Ok
}

shifts_let_go_unreported_come_up #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    // Both Shifts down, as posted, and neither really held: the pump finds them up, with no WM_KEYUP having come
    _ = PostMessageW(handle, 0x0100, 0x10, key_l(0x2A, false))
    _ = PostMessageW(handle, 0x0100, 0x10, key_l(0x36, false))
    _ = PostMessageW(handle, 0x0100, 0x5B, key_l(0x5B, true))
    polled(win, &events)
    expected :: window.Event.[
        .KeyDown(window.KeyPress.{key = .LeftShift}),
        .KeyDown(window.KeyPress.{key = .RightShift}),
        .KeyDown(window.KeyPress.{key = .LeftSuper}),
        .KeyUp(.LeftShift),
        .KeyUp(.RightShift),
        .KeyUp(.LeftSuper)
    ]
    testing.expect_eq(t, events.count, expected.count, "each down, then each found up")
    for event, i in expected {
        if i < events.count {
            testing.expect_eq(t, events[i], event, "the event, in order")
        }
    }
    polled(win, &events)
    testing.expect_eq(t, events.count, 0, "and only once")
    return .Ok
}

sets_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.Arrow, "an arrow until it's set")
    window.set_pointer_shape(win, .Text)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.Text, "kept for WM_SETCURSOR")
    window.set_pointer_shape(win, .Arrow)

    was : window.Point
    if GetCursorPos(&was) == 0 {
        return testing.skip(t, "no pointer to move")
    }
    defer _ = SetCursorPos(was.x, was.y)
    if !window.set_pointer_position(win, window.Point.{x = 10, y = 20}) {
        return testing.skip(t, "the system won't move the pointer, as when the desktop's locked")
    }
    wanted := window.Point.{x = 10, y = 20}
    _ = ClientToScreen(handle_of(win), &wanted)
    now : window.Point
    _ = GetCursorPos(&now)
    testing.expect_eq(t, now, wanted, "the pointer's at the place in the drawing area, on the screen")
    return .Ok
}
