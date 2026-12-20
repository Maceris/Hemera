/*
 * std/window's input given by the program itself, as tests and scripts give it: events posted to a window come back
 * from poll_events in order among the system's, as they were posted, without changing what std/window keeps of the
 * window; and a SimulatedPointer, in the context, is where screen_pointer_position says the pointer is, is what
 * set_pointer_position moves, and has window_at answer from the program's windows, hidden ones included, topmost
 * first, past those that pass the pointer through, are invisible or minimized, until it's out of the context.
 */

package window_test

import runtime from "base:runtime"
import testing from "std:testing"
import window from "std:window"

posts_events_among_the_systems #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    size :: window.size(win)
    origin :: window.screen_position(win)

    // Posted, then one from the system (WM_CLOSE, sent so it's handled now), then posted again
    window.post_event(win, .ButtonDown(.Left))
    window.post_event(win, .PointerMoved(window.Point.{x = -40, y = 9000}))
    _ = SendMessageW(handle, 0x0010, 0, 0)
    window.post_event(win, .Resized(window.Size.{width = 7, height = 5}))
    window.post_event(win, .Minimized)
    window.post_event(win, .ScaleChanged(3))
    window.post_event(win, .Moved(window.Point.{x = -1000, y = -1000}))
    window.post_event(win, .FocusGained)
    window.post_event(win, .KeyDown(window.KeyPress.{key = .LeftShift}))
    polled(win, &events)
    expected :: window.Event.[
        .ButtonDown(.Left),
        .PointerMoved(window.Point.{x = -40, y = 9000}),
        .CloseRequested,
        .Resized(window.Size.{width = 7, height = 5}),
        .Minimized,
        .ScaleChanged(3),
        .Moved(window.Point.{x = -1000, y = -1000}),
        .KeyDown(window.KeyPress.{key = .LeftShift})
    ]
    // FocusGained is left out by polled, as the system's come when they will
    testing.expect_eq(t, events.count, expected.count, "each event posted, and the system's, as they came")
    if events.count == expected.count {
        for event, i in expected {
            if i < events.count {
                testing.expect_eq(t, events[i], event, "the event, in order")
            }
        }
    }

    // Given as they are: what std/window keeps of the window is still the system's
    testing.expect_eq(t, window.size(win), size, "a posted Resized doesn't resize it")
    testing.expect_eq(t, window.screen_position(win), origin, "nor a Moved move it")
    testing.expect(t, !window.is_minimized(win), "nor a Minimized minimize it")
    testing.expect(t, window.scale(win) != 3, "nor a ScaleChanged rescale it")
    testing.expect(t, !window.is_focused(win), "nor a FocusGained give it the keys, hidden")
    testing.expect_eq(t, win.buttons_held, 0, "nor a ButtonDown hold a button")
    testing.expect(t, GetCapture() != handle, "or capture the pointer")
    testing.expect_eq(t, win.modifiers_held, 0, "and a Shift posted gets no KeyUp made for it")
    polled(win, &events)
    testing.expect_eq(t, events.count, 0, "nothing more")

    // wait_events gives what's posted without waiting
    window.post_event(win, .Text(0x41))
    waited :: window.wait_events(win)
    testing.expect_eq(t, waited.count, 1, "wait_events gives the posted event")
    if waited.count == 1 {
        testing.expect_eq(t, waited[0], window.Event.Text(0x41), "as it was posted")
    }
    return .Ok
}

/** A window's drawing area's place on the desktop, moved by an offset. */
offset_from :: fn(win : ptr[window.Window], x : i32, y : i32) -> window.Point {
    origin :: window.screen_position(win)
    return window.Point.{x = origin.x + x, y = origin.y + y}
}

/** The tests of a SimulatedPointer in the context, given it: pointer is the one the context has. */
with_simulated_pointer :: fn(t : ptr[mut testing.T], pointer : ptr[mut window.SimulatedPointer]) -> testing.Outcome {
    // Where the pointer is, by the program's say
    testing.expect(t, window.screen_pointer_position() == null, "nowhere, as set")
    pointer.position = window.Point.{x = -12345, y = 678}
    testing.expect_eq(
        t,
        window.screen_pointer_position(),
        window.Point.{x = -12345, y = 678},
        "where it's set, on a display or not"
    )

    // Hidden windows overlapping, the one opened later over the other
    under :: opened_at_home(window.Style.{decorated = false})
    defer window.close(under)
    over :: opened_at_home(window.Style.{decorated = false})
    defer window.close(over)
    window.set_screen_position(over, offset_from(under, 100, 0))
    testing.expect(t, window.window_at(offset_from(under, 10, 10)) == under, "the hidden window where only it is")
    testing.expect(t, window.window_at(offset_from(under, 110, 10)) == over, "the one opened later where both are")
    testing.expect(t, window.window_at(offset_from(under, -1, 10)) == null, "none left of them")
    size :: window.size(under)
    testing.expect(
        t,
        window.window_at(offset_from(under, 10, cast[i32](size.height))) == null,
        "none just below the drawing area"
    )

    // Moved with set_pointer_position, the system's pointer left where it is
    before : window.Point
    had_before :: GetCursorPos(&before) != 0
    testing.expect(t, window.set_pointer_position(under, window.Point.{x = 3, y = 4}), "moved")
    testing.expect_eq(t, window.screen_pointer_position(), offset_from(under, 3, 4), "to the place in the window")
    testing.expect_eq(t, pointer.position, offset_from(under, 3, 4), "which is the pointer's position")
    after : window.Point
    if had_before && GetCursorPos(&after) != 0 {
        testing.expect_eq(t, after, before, "the system's pointer didn't move")
    }
    _ = window.poll_events(under)
    testing.expect(t, !has_event(under, .PointerMoved(window.Point.{x = 3, y = 4})), "and no event came of it")

    // Past one that passes the pointer through, is invisible or minimized; hidden ones count
    both :: offset_from(under, 110, 10)
    window.set_style(over, window.Style.{decorated = false, pass_through = true})
    testing.expect(t, window.window_at(both) == under, "the one under one the pointer passes through")
    window.set_style(over, window.Style.{decorated = false})
    window.set_alpha(over, 0)
    testing.expect(t, window.window_at(both) == under, "the one under an invisible one")
    window.set_alpha(over, 0.5)
    testing.expect(t, window.window_at(both) == over, "but not under a half see-through one")
    window.set_alpha(over, 1)
    _ = ShowWindow(handle_of(over), 7)
    testing.expect(t, window.is_minimized(over), "minimized")
    testing.expect(t, window.window_at(both) == under, "the one under a minimized one")
    // Hidden again (SW_HIDE) before it closes
    _ = ShowWindow(handle_of(over), 0)
    return .Ok
}

simulates_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // A context's data can't point into the stack
    pointer :: runtime.new(window.SimulatedPointer)
    defer runtime.free(pointer)
    node := runtime.extension_node(pointer)
    outcome := testing.Outcome.Ok
    push_context simulated (extensions = &node) {
        outcome = with_simulated_pointer(t, pointer)
    }
    if outcome != .Ok {
        return outcome
    }

    // Out of the context, the system's pointer and windows again: a hidden window isn't found
    win :: opened_at_home(window.Style.{decorated = false})
    defer window.close(win)
    center :: center_of(win)
    testing.expect(t, window.window_at(center) != win, "a hidden window isn't the system's")
    system : window.Point
    if GetCursorPos(&system) != 0 {
        testing.expect_eq(t, window.screen_pointer_position(), system, "the pointer is the system's")
    }
    return .Ok
}
