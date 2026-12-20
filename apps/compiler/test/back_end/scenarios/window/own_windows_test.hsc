/*
 * std/window's own windows on Windows: a window opens where it's asked to, its position and size round trip, and it's
 * moved without a Moved while another's move gives one, and none while it's minimized; its title is set; its style's
 * changes keep the drawing area in place, and set the Win32 styles, owner, activation and hit test they stand for; it's
 * shown with or without the keys (an owned one over its owner and the others), hidden, and focused when Windows
 * allows; it's made see-through; the displays are listed, the primary one first; the pointer's found on one; and
 * window_at finds a window at its own center, but not one that's hidden, invisible or passes the pointer through,
 * finding the window under it instead; and the pointer's capture, taken by a button going down, is passed to another
 * window, where the button coming up releases it.
 */

package window_test

import testing from "std:testing"
import time from "std:time"
import window from "std:window"

GetWindowTextW #foreign(USER32) : fn(handle : rawptr, text : ptr[mut u16], count : i32) -> i32 : ---
GetWindowLongPtrW #foreign(USER32) : fn(handle : rawptr, index : i32) -> int : ---
GetLayeredWindowAttributes #foreign(USER32) : fn(
    handle : rawptr,
    key : ptr[mut u32],
    alpha : ptr[mut u8],
    flags : ptr[mut u32]
) -> i32 : ---
GetWindow #foreign(USER32)           : fn(handle : rawptr, command : u32) -> rawptr : ---
IsWindowVisible #foreign(USER32)     : fn(handle : rawptr) -> i32                   : ---
ShowWindow #foreign(USER32)          : fn(handle : rawptr, command : i32) -> i32    : ---
GetCursorPos #foreign(USER32)        : fn(point : ptr[mut window.Point]) -> i32     : ---
GetForegroundWindow #foreign(USER32) : fn() -> rawptr                               : ---
GetWindowThreadProcessId #foreign(USER32) : fn(handle : rawptr, process : ptr[mut u32]) -> u32 : ---
GetCapture #foreign(USER32) : fn() -> rawptr : ---
ReleaseCapture #foreign(USER32) : fn() -> i32 : ---
KERNEL32 :: #library("kernel32")
GetCurrentProcessId #foreign(KERNEL32) : fn() -> u32 : ---

GWL_STYLE        : i32 : -16
GWL_EXSTYLE      : i32 : -20
WS_POPUP         : u32 : 0x80000000
WS_CAPTION       : u32 : 0x00C00000
WS_VISIBLE       : u32 : 0x10000000
WS_EX_TOPMOST    : u32 : 0x00000008
WS_EX_TOOLWINDOW : u32 : 0x00000080
WS_EX_LAYERED    : u32 : 0x00080000
/** GetWindow's command for a window's owner. */
GW_OWNER : u32 : 4
WM_LBUTTONDOWN : u32 : 0x0201
WM_LBUTTONUP : u32 : 0x0202
/** WM_LBUTTONDOWN's w with the left button held. */
MK_LBUTTON : usize : 0x0001

/** Where the tests put their windows, on the primary display, away from its corner. */
HOME :: window.Point.{x = 120, y = 140}

/** Open a window for a test, ending the program if it can't. */
opened_with :: fn(options : window.Options) -> ptr[mut window.Window] {
    match window.open(options) {
        case Ok(made) => return made
        case Error(error) => {
            log_error("can't open a window: %", error)
            context.assertion_handler(#source_location, "no window")
        }
    }
}

/** Open a hidden window at HOME, 320 by 200 at 100%, with a style. */
opened_at_home :: fn(style : window.Style) -> ptr[mut window.Window] {
    return opened_with(
        window.Options.{
            title = "own_windows_test",
            width = 320,
            height = 200,
            visible = false,
            position = HOME,
            style = style,
        }
    )
}

/** A window's Win32 style, GWL_STYLE. */
style_of :: fn(win : ptr[window.Window]) -> u32 {
    return cast[u32](GetWindowLongPtrW(handle_of(win), GWL_STYLE))
}

/** A window's Win32 extended style, GWL_EXSTYLE. */
extended_style_of :: fn(win : ptr[window.Window]) -> u32 {
    return cast[u32](GetWindowLongPtrW(handle_of(win), GWL_EXSTYLE))
}

/** How many Moved events a poll gives, and the last one's place in last. */
moves_polled :: fn(win : ptr[mut window.Window], last : ptr[mut window.Point]) -> usize {
    count : usize = 0
    for event in window.poll_events(win) {
        match event {
            case Moved(place) => {
                count += 1
                last^ = place
            }
            case _ => {}
        }
    }
    return count
}

/** Whether a place is inside a monitor's whole area. */
inside :: fn(place : window.Point, monitor : window.Monitor) -> bool {
    return place.x >= monitor.position.x
        && place.y >= monitor.position.y
        && place.x < monitor.position.x + cast[i32](monitor.size.width)
        && place.y < monitor.position.y + cast[i32](monitor.size.height)
}

/** A window's drawing area's center on the desktop. */
center_of :: fn(win : ptr[window.Window]) -> window.Point {
    origin :: window.screen_position(win)
    size :: window.size(win)
    return window.Point.{x = origin.x + cast[i32](size.width / 2), y = origin.y + cast[i32](size.height / 2)}
}

/** Whether the foreground window is one of this program's, so Windows lets it take the front and be topmost. */
program_in_front :: fn() -> bool {
    process : u32 = 0
    front :: GetForegroundWindow()
    if front == null {
        return false
    }
    _ = GetWindowThreadProcessId(front, &process)
    return process == GetCurrentProcessId()
}

opens_where_asked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    decorated :: opened_at_home(window.Style.{})
    defer window.close(decorated)
    testing.expect_eq(t, window.screen_position(decorated), HOME, "a decorated window's drawing area where asked")
    undecorated :: opened_at_home(window.Style.{decorated = false})
    defer window.close(undecorated)
    testing.expect_eq(t, window.screen_position(undecorated), HOME, "an undecorated one's too")
    testing.expect_eq(t, window.size(undecorated), window.size(decorated), "at the same size")
    testing.expect(t, (style_of(undecorated) & WS_POPUP) != 0, "without a frame")
    testing.expect(t, (style_of(decorated) & WS_CAPTION) == WS_CAPTION, "with a title bar")
    return .Ok
}

positions_and_sizes_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened_at_home(window.Style.{})
    defer window.close(win)
    last : window.Point
    _ = moves_polled(win, &last)
    places :: window.Point.[
        window.Point.{x = 200, y = 150},
        window.Point.{x = 0, y = 0},
        window.Point.{x = 333, y = 277}
    ]
    for place in places {
        window.set_screen_position(win, place)
        testing.expect_eq(t, window.screen_position(win), place, "the drawing area where it was put")
    }
    testing.expect_eq(t, moves_polled(win, &last), 0, "no Moved for the program's own moves")
    before :: window.screen_position(win)
    sizes :: window.Size.[window.Size.{width = 250, height = 150}, window.Size.{width = 401, height = 333}]
    for wanted in sizes {
        window.set_size(win, wanted)
        resized := false
        moved := false
        for event in window.poll_events(win) {
            match event {
                case Resized(size) => resized = size == wanted
                case Moved(_) => moved = true
                case _ => {}
            }
        }
        testing.expect_eq(t, window.size(win), wanted, "the size set")
        testing.expect(t, resized, "a Resized for it")
        testing.expect(t, !moved, "no Moved")
        testing.expect_eq(t, window.screen_position(win), before, "its top left where it was")
    }
    return .Ok
}

moves_by_others_become_events #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened_at_home(window.Style.{})
    defer window.close(win)
    handle :: handle_of(win)
    last : window.Point
    _ = moves_polled(win, &last)
    // Its frame moved to the desktop's origin, as another program could (SWP_NOSIZE, SWP_NOZORDER, SWP_NOACTIVATE)
    origin :: window.screen_position(win)
    _ = SetWindowPos(handle, null, 0, 0, 0, 0, 0x0001 | 0x0004 | 0x0010)
    moved_to :: window.screen_position(win)
    testing.expect_eq(t, moves_polled(win, &last), 1, "a Moved")
    testing.expect_eq(t, last, moved_to, "where screen_position says")
    testing.expect(t, moved_to != origin, "somewhere else")
    // Minimized and restored without being activated (SW_SHOWMINNOACTIVE, SW_SHOWNOACTIVATE): no Moved for either
    _ = ShowWindow(handle, 7)
    testing.expect(t, window.is_minimized(win), "minimized")
    testing.expect_eq(t, window.screen_position(win), moved_to, "minimized, where it was before")
    _ = ShowWindow(handle, 4)
    testing.expect(t, !window.is_minimized(win), "restored")
    testing.expect_eq(t, moves_polled(win, &last), 0, "no Moved for minimizing and restoring")
    testing.expect_eq(t, window.screen_position(win), moved_to, "back where it was")
    return .Ok
}

sets_the_title #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened_at_home(window.Style.{})
    defer window.close(win)
    window.set_title(win, "t\u{E9}st \u{1F3B2}")
    text : u16[16]
    length :: GetWindowTextW(handle_of(win), &text[0], 16)
    wanted :: u16.[0x74, 0xE9, 0x73, 0x74, 0x20, 0xD83C, 0xDFB2]
    testing.expect_eq(t, length, cast[i32](wanted.count), "the title's length in UTF-16")
    for unit, i in wanted {
        testing.expect_eq(t, text[i], unit, "the title's units")
    }
    window.set_title(win, "")
    testing.expect_eq(t, GetWindowTextW(handle_of(win), &text[0], 16), 0, "an empty title")
    return .Ok
}

style_changes_keep_the_drawing_area #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened_at_home(window.Style.{})
    defer window.close(win)
    owner :: opened_at_home(window.Style.{})
    defer window.close(owner)
    size :: window.size(win)
    last : window.Point
    _ = moves_polled(win, &last)
    styles :: window.Style.[
        window.Style.{decorated = false},
        window.Style.{decorated = false, taskbar = false, topmost = true},
        window.Style.{taskbar = false},
        window.Style.{owner = owner},
        window.Style.{}
    ]
    for style in styles {
        window.set_style(win, style)
        testing.expect_eq(t, window.screen_position(win), HOME, "the drawing area where it was")
        testing.expect_eq(t, window.size(win), size, "at its size")
        testing.expect_eq(t, (style_of(win) & WS_POPUP) != 0, !style.decorated, "a frame or not")
        testing.expect_eq(t, (style_of(win) & WS_VISIBLE) != 0, false, "still hidden")
        extended :: extended_style_of(win)
        testing.expect_eq(t, (extended & WS_EX_TOOLWINDOW) != 0, !style.taskbar, "on the taskbar or not")
        topmost :: (extended & WS_EX_TOPMOST) != 0
        if style.topmost && !topmost {
            // Windows refuses it to a program that isn't in front
            testing.expect(t, !program_in_front(), "topmost, when the program's in front")
        }
        else {
            testing.expect_eq(t, topmost, style.topmost, "topmost or not")
        }
        wanted_owner : rawptr = if style.owner is_some { handle_of(owner) } else { null }
        testing.expect(t, GetWindow(handle_of(win), GW_OWNER) == wanted_owner, "owned or not")
    }
    testing.expect_eq(t, moves_polled(win, &last), 0, "no Moved for the program's own changes")
    // Activation and hit test, as Windows asks the window procedure (WM_MOUSEACTIVATE, WM_NCHITTEST at its center)
    center :: center_of(win)
    at :: (cast[int](center.y) << 16) | (cast[int](center.x) & 0xFFFF)
    testing.expect(t, SendMessageW(handle_of(win), 0x0021, 0, 0) != 3, "a click activates it")
    testing.expect_eq(t, SendMessageW(handle_of(win), 0x0084, 0, at), 1, "the pointer hits its drawing area")
    window.set_style(win, window.Style.{focus_on_click = false, pass_through = true})
    testing.expect_eq(t, SendMessageW(handle_of(win), 0x0021, 0, 0), 3, "a click doesn't (MA_NOACTIVATE)")
    testing.expect_eq(t, SendMessageW(handle_of(win), 0x0084, 0, at), -1, "the pointer passes (HTTRANSPARENT)")
    return .Ok
}

shows_hides_and_focuses #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened_at_home(window.Style.{topmost = true})
    defer window.close(win)
    handle :: handle_of(win)
    testing.expect(t, !window.focus(win), "a hidden window isn't focused")
    window.show(win, false)
    testing.expect(t, IsWindowVisible(handle) != 0, "shown")
    testing.expect(t, !window.is_focused(win), "without the keys")
    window.hide(win)
    testing.expect(t, IsWindowVisible(handle) == 0, "hidden")
    window.show(win, true)
    testing.expect(t, IsWindowVisible(handle) != 0, "shown again")
    window.show(win, true)
    testing.expect(t, IsWindowVisible(handle) != 0, "and still, shown twice")
    /*
     * Windows gives the keys only to a program allowed the foreground: one the user started, or gave input to last. A
     * test run in the background may not be, so it checks what focus says against what the events say.
     */
    focused :: window.focus(win)
    gained := false
    start :: time.monotonic()
    loop {
        for event in window.poll_events(win) {
            match event {
                case FocusGained => gained = true
                case FocusLost => gained = false
                case _ => {}
            }
        }
    }
    while focused && !gained && time.since(start).seconds < 5
    testing.expect_eq(t, window.is_focused(win), focused, "is_focused as focus said")
    if focused {
        testing.expect(t, gained, "a FocusGained")
        window.hide(win)
        _ = window.poll_events(win)
        testing.expect(t, !window.is_focused(win), "hiding it takes the keys")
    }
    else {
        testing.note(t, "Windows didn't give this program the foreground, so focus was refused")
    }
    return .Ok
}

/** GetWindow's command for the window above one in the order. */
GW_HWNDPREV : u32 : 3

/** Whether a window is above another in the order, both of them top-level. */
above :: fn(upper : rawptr, lower : rawptr) -> bool {
    at := GetWindow(lower, GW_HWNDPREV)
    loop {
        if at == upper {
            return true
        }
        at = GetWindow(at, GW_HWNDPREV)
    }
    while at != null
    return false
}

/**
 * Showing an owned window puts it over the program's other windows and over its owner; without the keys its owner
 * stays where it is in the order, so a window shown over the owner stays over it. (Given the keys, Windows brings the
 * owner up with it, just below it.)
 */
shows_an_owned_window_over_the_others #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    owner :: opened_at_home(window.Style.{})
    defer window.close(owner)
    window.show(owner, false)
    for focus in bool.[false, true] {
        other :: opened_at_home(window.Style.{})
        defer window.close(other)
        window.show(other, false)
        testing.require(t, above(handle_of(other), handle_of(owner)), "the other window over the owner")?
        owned :: opened_at_home(window.Style.{owner = owner})
        defer window.close(owned)
        window.show(owned, focus)
        testing.note(t, "shown with the keys: %", focus)
        testing.expect(t, IsWindowVisible(handle_of(owned)) != 0, "the owned window shown")
        testing.expect(t, above(handle_of(owned), handle_of(owner)), "over its owner")
        testing.expect(t, above(handle_of(owned), handle_of(other)), "and over the other window")
        if !focus {
            testing.expect(t, above(handle_of(other), handle_of(owner)), "the other window still over the owner")
        }
        testing.end_note(t)
    }
    return .Ok
}

makes_see_through #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened_at_home(window.Style.{})
    defer window.close(win)
    handle :: handle_of(win)
    alphas :: f32.[0.5, 0, -2, 0.25]
    wanted :: u8.[128, 0, 0, 64]
    for alpha, i in alphas {
        window.set_alpha(win, alpha)
        testing.expect(t, (extended_style_of(win) & WS_EX_LAYERED) != 0, "layered")
        key : u32 = 0
        got : u8 = 0
        flags : u32 = 0
        testing.expect(t, GetLayeredWindowAttributes(handle, &key, &got, &flags) != 0, "its attributes read back")
        testing.expect_eq(t, got, wanted[i], "the alpha, clamped, in 256 steps")
        testing.expect_eq(t, flags, 2, "by alpha (LWA_ALPHA)")
    }
    window.set_style(win, window.Style.{decorated = false})
    testing.expect(t, (extended_style_of(win) & WS_EX_LAYERED) != 0, "still layered after a style change")
    window.set_alpha(win, 3)
    testing.expect(t, (extended_style_of(win) & WS_EX_LAYERED) == 0, "opaque, not layered")
    return .Ok
}

lists_the_displays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    displays := window.monitors()
    defer array_free(&displays)
    testing.expect(t, displays.count >= 1, "a display at least")
    if displays.count == 0 {
        return .Ok
    }
    first :: displays[0]
    testing.expect(t, first.primary, "the primary one first")
    testing.expect_eq(t, first.position, window.Point.{x = 0, y = 0}, "at the desktop's origin")
    for display, i in displays {
        testing.expect_eq(t, display.primary, i == 0, "only one primary")
        testing.expect(t, display.size.width > 0 && display.size.height > 0, "a size")
        testing.expect(t, display.scale > 0, "a scale")
        testing.expect(t, display.native != null, "a handle")
        work_end_x :: display.work_position.x + cast[i32](display.work_size.width)
        work_end_y :: display.work_position.y + cast[i32](display.work_size.height)
        testing.expect(
            t,
            display.work_position.x >= display.position.x
                && display.work_position.y >= display.position.y
                && work_end_x <= display.position.x + cast[i32](display.size.width)
                && work_end_y <= display.position.y + cast[i32](display.size.height),
            "the work area inside it"
        )
    }
    // A window's DisplaysChanged, as Windows sends it all of them (WM_DISPLAYCHANGE)
    win :: opened_at_home(window.Style.{})
    defer window.close(win)
    _ = window.poll_events(win)
    _ = SendMessageW(handle_of(win), 0x007E, 32, 0)
    changed := false
    for event in window.poll_events(win) {
        match event {
            case DisplaysChanged => changed = true
            case _ => {}
        }
    }
    testing.expect(t, changed, "a DisplaysChanged")
    return .Ok
}

finds_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    match window.screen_pointer_position() {
        case Some(place) => {
            displays := window.monitors()
            defer array_free(&displays)
            on_one := false
            for display in displays {
                on_one |= inside(place, display)
            }
            testing.expect(t, on_one, "on a display")
            system : window.Point
            if GetCursorPos(&system) != 0 {
                testing.expect_eq(t, place, system, "where Windows says")
            }
        }
        case None => testing.note(t, "Windows won't say where the pointer is: another desktop has the input")
    }
    return .Ok
}

finds_windows_at_places #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Topmost and shown without the keys, so nothing covers them and nothing's taken from the user
    under :: opened_at_home(window.Style.{topmost = true, decorated = false})
    defer window.close(under)
    over :: opened_at_home(window.Style.{topmost = true, decorated = false})
    defer window.close(over)
    center :: center_of(under)
    testing.expect(t, window.window_at(center) == null, "none where both are hidden")
    window.show(under, false)
    testing.expect(t, window.window_at(center) == under, "the window at its own center")
    window.show(over, false)
    testing.expect(t, window.window_at(center) == over, "the one shown over it")
    window.set_style(over, window.Style.{topmost = true, decorated = false, pass_through = true})
    testing.expect(t, window.window_at(center) == under, "the one under one the pointer passes through")
    window.set_alpha(under, 0.5)
    testing.expect(t, window.window_at(center) == under, "a window half see-through")
    window.set_alpha(under, 0)
    invisible :: window.window_at(center)
    testing.expect(t, invisible != under && invisible != over, "neither, once the one under's invisible")
    window.set_alpha(under, 1)
    testing.expect(t, window.window_at(center) == under, "the one under, opaque again")
    window.hide(under)
    hidden :: window.window_at(center)
    testing.expect(t, hidden != under && hidden != over, "neither, once the one under's hidden")
    return .Ok
}

/** Whether a window's events since the last poll have one equal to an event. */
has_event :: fn(win : ptr[mut window.Window], wanted : window.Event) -> bool {
    found := false
    for event in window.poll_events(win) {
        found |= event == wanted
    }
    return found
}

passes_the_pointer_capture #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    from :: opened_at_home(window.Style.{})
    defer window.close(from)
    to :: opened_at_home(window.Style.{})
    defer window.close(to)
    // Whatever's checked below, the test leaves the pointer free
    defer {
        _ = ReleaseCapture()
    }
    testing.expect(t, !window.pass_pointer_capture(from, to), "nothing to pass before a button's held")

    // A button down in the first captures the pointer for it
    _ = SendMessageW(handle_of(from), WM_LBUTTONDOWN, MK_LBUTTON, 0)
    testing.expect(t, GetCapture() == handle_of(from), "the first has the capture")
    testing.expect(t, !window.pass_pointer_capture(from, from), "not passed to itself")
    testing.expect(t, GetCapture() == handle_of(from), "which keeps it")
    testing.expect(t, window.pass_pointer_capture(from, to), "passed")
    testing.expect(t, GetCapture() == handle_of(to), "to the other")
    testing.expect(t, !window.pass_pointer_capture(from, to), "not again, as the first hasn't it")

    // The button coming up in the other releases it, as if it had gone down there
    _ = SendMessageW(handle_of(to), WM_LBUTTONUP, 0, 0)
    testing.expect(t, GetCapture() == null, "released by the button coming up")
    testing.expect(t, has_event(to, .ButtonUp(.Left)), "the other has the ButtonUp")
    testing.expect(t, !has_event(from, .ButtonUp(.Left)), "the first hasn't")

    // The first holds no button now, so one going down in it captures again
    _ = SendMessageW(handle_of(from), WM_LBUTTONDOWN, MK_LBUTTON, 0)
    testing.expect(t, GetCapture() == handle_of(from), "captured again by a button in the first")
    _ = SendMessageW(handle_of(from), WM_LBUTTONUP, 0, 0)
    testing.expect(t, GetCapture() == null, "and released as it comes up")
    return .Ok
}
