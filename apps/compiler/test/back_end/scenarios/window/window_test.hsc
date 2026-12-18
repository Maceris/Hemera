/*
 * std/window on Windows: a hidden window opens at the size asked for, with its native handles, and closes; messages
 * posted and sent to it come back as events, in order: keys with their repeats, typed text joined from surrogate pairs
 * with control characters left out, the pointer's moves signed outside the window, buttons, the wheel, minimizing and
 * restoring, resizing, a new scale and a close asked for; events sent between polls aren't lost.
 */

package window_test

import testing from "std:testing"
import window from "std:window"

USER32 :: #library("user32")

PostMessageW #foreign(USER32) : fn(handle : rawptr, message : u32, w : usize, l : int) -> i32 : ---
SendMessageW #foreign(USER32) : fn(handle : rawptr, message : u32, w : usize, l : int) -> int : ---

/** Open a hidden window for a test, ending the program if it can't. */
opened :: fn() -> ptr[mut window.Window] {
    match window.open(window.Options.{title = "window_test \u{1F3B2}", width = 320, height = 200, visible = false}) {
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

/** The events a poll gives, without focus changes, which a test can't control. */
polled :: fn(win : ptr[mut window.Window], into : ptr[mut window.Event[..]]) {
    array_reset(into)
    for event in window.poll_events(win) {
        match event {
            case FocusGained => {}
            case FocusLost => {}
            case _ => array_add(into, event)
        }
    }
}

opens_and_closes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    scale :: window.scale(win)
    size :: window.size(win)
    testing.expect(t, scale > 0, "a scale")
    testing.expect_eq(t, size.width, cast[u32](320.0 * scale), "the width asked for, scaled")
    testing.expect_eq(t, size.height, cast[u32](200.0 * scale), "the height asked for, scaled")
    testing.expect(t, handle_of(win) != null, "a window handle")
    testing.expect(t, !window.is_minimized(win), "not minimized")
    window.close(win)
    return .Ok
}

posted_messages_become_events #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    // A key down, then repeating (bit 30), then up: Left, which TranslateMessage doesn't type as text as it would A
    _ = PostMessageW(handle, 0x0100, 0x25, 0)
    _ = PostMessageW(handle, 0x0100, 0x25, 0x40000000)
    _ = PostMessageW(handle, 0x0101, 0x25, 0)
    // A die (U+1F3B2) as a surrogate pair, a backspace that's a key and not text, then an e with an acute
    _ = PostMessageW(handle, 0x0102, 0xD83C, 0)
    _ = PostMessageW(handle, 0x0102, 0xDFB2, 0)
    _ = PostMessageW(handle, 0x0102, 0x08, 0)
    _ = PostMessageW(handle, 0x0102, 0xE9, 0)
    // The pointer left of and above the window, (-5, -7), then a click and a notch of the wheel toward the user
    _ = PostMessageW(handle, 0x0200, 0, 0xFFF9FFFB)
    _ = PostMessageW(handle, 0x0201, 0, 0)
    _ = PostMessageW(handle, 0x0202, 0, 0)
    _ = PostMessageW(handle, 0x020A, 0xFF880000, 0)
    _ = PostMessageW(handle, 0x0010, 0, 0)
    polled(win, &events)
    expected :: window.Event.[
        .KeyDown(window.KeyPress.{key = .Left}),
        .KeyDown(window.KeyPress.{key = .Left, repeat = true}),
        .KeyUp(.Left),
        .Text(0x1F3B2),
        .Text(0xE9),
        .PointerMoved(window.Point.{x = -5, y = -7}),
        .ButtonDown(.Left),
        .ButtonUp(.Left),
        .Wheel(-1),
        .CloseRequested
    ]
    testing.expect_eq(t, events.count, expected.count, "an event for each message, but the backspace's text")
    if events.count != expected.count {
        return .Ok
    }
    for event, i in expected {
        if i >= events.count {
            break
        }
        got :: events[i]
        match got {
            case KeyDown(press) => {
                // Modifiers are the keyboard's, which the test can't control
                match event {
                    case KeyDown(wanted) => {
                        testing.expect_eq(t, press.key, wanted.key, "the key")
                        testing.expect_eq(t, press.repeat, wanted.repeat, "whether it repeats")
                    }
                    case _ => testing.expect(t, false, "a key down where another event was expected")
                }
            }
            case _ => testing.expect_eq(t, got, event, "the event, in order")
        }
    }
    return .Ok
}

sizes_become_events #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    // Sent, so handled now, outside a poll: the next poll still gives them
    _ = SendMessageW(handle, 0x0005, 1, 0)
    testing.expect(t, window.is_minimized(win), "minimized at once")
    _ = SendMessageW(handle, 0x0005, 0, (90 << 16) | 160)
    _ = SendMessageW(handle, 0x0005, 0, (90 << 16) | 160)
    polled(win, &events)
    expected :: window.Event.[.Minimized, .Restored, .Resized(window.Size.{width = 160, height = 90})]
    testing.expect_eq(t, events.count, expected.count, "minimized, restored, and resized once for the same size")
    if events.count == expected.count {
        for event, i in expected {
            if i < events.count {
                testing.expect_eq(t, events[i], event, "the event, in order")
            }
        }
    }
    size :: window.size(win)
    testing.expect_eq(t, size.width, 160, "the new width")
    testing.expect_eq(t, size.height, 90, "the new height")
    return .Ok
}

scale_changes_become_events #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    // 144 pixels an inch, 150%, and where Windows would suggest the window go
    suggested := u32.[10, 20, 490, 320]
    _ = SendMessageW(handle, 0x02E0, (144 << 16) | 144, cast[int](cast[usize](cast[rawptr](&suggested[0]))))
    polled(win, &events)
    testing.expect(t, events.count >= 1, "an event")
    if events.count >= 1 {
        testing.expect_eq(t, events[0], window.Event.ScaleChanged(1.5), "the new scale first")
    }
    testing.expect_eq(t, window.scale(win), 1.5, "the scale kept")
    return .Ok
}
