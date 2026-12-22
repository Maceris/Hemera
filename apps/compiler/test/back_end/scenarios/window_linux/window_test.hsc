/*
 * std/window on Linux, against an X server: a window opens where and as large as asked; keys, buttons and the wheel,
 * from the server's own test input, come as this package's events, in order; what's typed follows the layout, and dead
 * keys; places, sizes, titles, styles, order, focus and showing are what the server says of the window; pixels
 * presented read back; the capture is passed; and text is copied between two connections, whole and in parts.
 *
 * They pass with a window manager and without one, as under Xvfb. With no display, they're skipped.
 */

package window_linux_test

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import window from "std:window"

/**
 * Whether the desktop's for the tests alone, so they may change its keys and its clipboard: WINDOW_TEST_ALONE is set.
 */
is_nobodys :: fn() -> bool {
    set :: os.get_environment("WINDOW_TEST_ALONE") or_return false
    strings.free_string(set)
    return true
}

/** Where the tests put their windows, on the primary display, away from its corner. */
HOME :: window.Point.{x = 240, y = 280}

/** Whether there's a display to open windows on. */
has_display :: fn() -> bool {
    desktop := window.use_desktop() or_return false
    window.let_go(desktop)
    return true
}

/** This thread's connection, which a test with a window open has. */
desktop_here :: fn() -> ptr[mut window.Desktop] {
    match window.this_desktop() {
        case Some(desktop) => return desktop
        case None => context.assertion_handler(#source_location, "no connection")
    }
}

/** Open a window for a test, ending the program if it can't. */
opened_with :: fn(options : window.Options) -> ptr[mut window.Window] {
    match window.open(options) {
        case Ok(made) => return made
        case Error(error) => {
            code : u32 = 0
            match error {
                case System(why) => code = why
                case _ => {}
            }
            log_error("can't open a window: error %", code)
            context.assertion_handler(#source_location, "no window")
        }
    }
}

/** Open a window at a place, 320 by 200, with a style, its first events dropped once it's settled. */
opened :: fn(place := HOME, style := window.Style.{}, visible := true) -> ptr[mut window.Window] {
    win :: opened_with(
        window.Options.{
            title = "window_linux_test",
            width = 320,
            height = 200,
            visible = visible,
            position = place,
            style = style,
        }
    )
    settle(win)
    return win
}

/** The window's record. */
record_of :: fn(win : ptr[window.Window]) -> ptr[mut window.X11Window] {
    match window.record_of_window(desktop_here(), win) {
        case Some(record) => return record
        case None => context.assertion_handler(#source_location, "no record")
    }
}

/** Read events until a condition's true, for up to 5 seconds: whether it is. The events read are added to into. */
wait_for :: fn(
    win : ptr[mut window.Window],
    into : ptr[mut window.Event[..]],
    condition : (fn(win : ptr[mut window.Window], events : window.Event[]) -> bool)
) -> bool {
    until :: window.milliseconds() + 5000
    loop {
        for event in window.poll_events(win) {
            array_add(into, event)
        }
        if condition(win, into^) {
            return true
        }
        window.wait_desktop(desktop_here(), 20)
    }
    while window.milliseconds() < until
    return false
}

// What wait_for waits for
has_four :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = win
    return events.count >= 4
}

is_mapped :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = events
    return record_of(win).mapped
}

is_unfocused :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = events
    return !window.is_focused(win)
}

is_focused :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = events
    return window.is_focused(win)
}

is_minimized :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = events
    return window.is_minimized(win)
}

is_restored :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = events
    return !window.is_minimized(win)
}

has_moved :: fn(win : ptr[mut window.Window], events : window.Event[]) -> bool {
    _ = win
    for event in events {
        match event {
            case Moved(_) => return true
            case _ => {}
        }
    }
    return false
}

/** Memory for a number of bytes. */
bytes_for :: fn(count : usize) -> mut u8[] {
    made, error :: runtime.new_array(u8, count)
    if error is_some {
        context.assertion_handler(#source_location, "no memory")
    }
    return made
}

/** Have the server and the window manager do what they've been asked, and drop what they say of it. */
settle :: fn(win : ptr[mut window.Window]) {
    for step in 0..<3 {
        window.synchronize(desktop_here())
        _ = window.poll_events(win)
    }
    if window.is_managed(desktop_here()) {
        // It has no way to say it's done, so it's given until it's said nothing for a while
        last := window.milliseconds()
        loop {
            window.wait_desktop(desktop_here(), 60)
            if window.poll_events(win).count > 0 {
                last = window.milliseconds()
            }
        }
        while window.milliseconds() < last + 60
    }
}

/** The events of a test's input: all but focus changes, moves and the pointer leaving, which others can cause. */
polled :: fn(win : ptr[mut window.Window], into : ptr[mut window.Event[..]]) {
    array_reset(into)
    window.synchronize(desktop_here())
    for event in window.poll_events(win) {
        match event {
            case FocusGained => {}
            case FocusLost => {}
            case _ => array_add(into, event)
        }
    }
}

/** Expect events, in order. */
expect_events :: fn(
    t : ptr[mut testing.T],
    got : window.Event[],
    wanted : window.Event[],
    location := #caller_location
) {
    testing.expect_eq(t, got.count, wanted.count, "how many events", location)
    for event, i in wanted {
        if i < got.count {
            testing.expect_eq(t, got[i], event, "the event, in order", location)
        }
    }
}

// ---- Input as if from a person, through the server's XTEST extension

/** A key pressed (2) or let go of (3), a button (4 or 5), or the pointer moved (6), on the root window. */
fake_input :: fn(kind : u8, detail : u8, x : i32 = 0, y : i32 = 0) {
    desktop :: desktop_here()
    test, _ :: window.take_extension(desktop, window.ask_extension(desktop, "XTEST"))
    out :: &desktop.output
    start :: window.begin_request(desktop, test, 2)
    window.put8(out, kind)
    window.put8(out, detail)
    window.put16(out, 0)
    window.put32(out, 0)
    window.put32(out, desktop.setup.root)
    window.put32(out, 0)
    window.put32(out, 0)
    window.put_i16(out, x)
    window.put_i16(out, y)
    window.put32(out, 0)
    window.put32(out, 0)
    _ = window.end_request(desktop, start)
    window.synchronize(desktop)
}

/** Press a key, by Linux's code for its place. */
press :: fn(place : u8) {
    fake_input(2, place + 8)
}

/** Let go of a key. */
let_up :: fn(place : u8) {
    fake_input(3, place + 8)
}

/** Move the pointer to a place in a window's drawing area. */
point_at :: fn(win : ptr[window.Window], x : i32, y : i32) {
    origin :: window.screen_position(win)
    desktop :: desktop_here()
    fake_input(6, 0, origin.x + x + desktop.origin.x, origin.y + y + desktop.origin.y)
}

/** Put four keysyms on a key, the first group's two levels and the second's, as xmodmap does. */
put_on_key :: fn(place : u8, keysyms : u32[4]) {
    desktop :: desktop_here()
    start :: window.begin_request(desktop, 100, 1)
    window.put8(&desktop.output, place + 8)
    window.put8(&desktop.output, 4)
    window.put16(&desktop.output, 0)
    for keysym in keysyms {
        window.put32(&desktop.output, keysym)
    }
    _ = window.end_request(desktop, start)
    window.synchronize(desktop)
}

/** A KeyDown. */
down :: fn(key : window.Key, repeat := false, modifiers := window.Modifiers.{}) -> window.Event {
    return .KeyDown(window.KeyPress.{key = key, repeat = repeat, modifiers = modifiers})
}

opens_and_closes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    testing.expect(t, window.this_desktop() is_none, "no connection's left with no windows")
    win :: opened()
    scale :: window.scale(win)
    size :: window.size(win)
    testing.expect_eq(t, size.width, cast[u32](320 * scale), "the width asked for, scaled")
    testing.expect_eq(t, size.height, cast[u32](200 * scale), "the height")
    testing.expect_eq(t, window.screen_position(win), HOME, "its drawing area where asked")
    record :: record_of(win)
    testing.expect_eq(t, window.size_of_x_window(desktop_here(), record.id), size, "as the server has it")
    testing.expect_eq(t, window.place_of_x_window(desktop_here(), record.id), HOME, "where the server has it")
    match window.native_handle(win) {
        case X11(handle) => testing.expect(t, handle.window == record.id && handle.visual != 0, "its handles")
        case _ => testing.expect(t, false, "an X11 window's handles")
    }
    testing.expect(t, !window.is_minimized(win), "not minimized")
    second :: opened(window.Point.{x = 600, y = 100}, window.Style.{decorated = false}, false)
    window.close(win)
    testing.expect(t, window.this_desktop() is_some, "still connected, for the second")
    window.close(second)
    testing.expect(t, window.this_desktop() is_none, "and not after it")
    return .Ok
}

opening_is_not_news #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    for placed in bool.[true, false] {
        place : window.Point? = null
        if placed {
            place = HOME
        }
        win :: opened_with(window.Options.{title = "news", width = 300, height = 180, position = place})
        for step in 0..<10 {
            for event in window.poll_events(win) {
                match event {
                    case Moved(_), Resized(_) => testing.expect(t, false, "how it opened isn't an event")
                    case _ => {}
                }
            }
            window.wait_desktop(desktop_here(), 20)
        }
        window.close(win)
    }
    return .Ok
}

reads_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    if !window.focus(win) {
        return testing.skip(t, "the window manager won't give a window the keys")
    }
    events : window.Event[..]
    defer array_free(&events)
    settle(win)
    // Q, then with Shift, held until it repeats once more
    press(16)
    let_up(16)
    press(42)
    press(16)
    polled(win, &events)
    shift :: window.Modifiers.{shift = true}
    expect_events(
        t,
        events,
        window.Event.[
            down(.Q),
            .Text(0x71),
            .KeyUp(.Q),
            down(.LeftShift, false, shift),
            down(.Q, false, shift),
            .Text(0x51)
        ]
    )
    array_reset(&events)
    repeats :: wait_for(win, &events, has_four)
    testing.expect(t, repeats, "a held key repeats")
    if events.count >= 4 {
        expect_events(
            t,
            events[0..<4],
            window.Event.[down(.Q, true, shift), .Text(0x51), down(.Q, true, shift), .Text(0x51)]
        )
    }
    let_up(16)
    let_up(42)
    settle(win)
    // Control and A, an arrow, the keypad's 5, and Enter, none of which type but the 5 with Num Lock on
    press(29)
    press(30)
    let_up(30)
    let_up(29)
    press(103)
    let_up(103)
    press(28)
    let_up(28)
    polled(win, &events)
    control :: window.Modifiers.{control = true}
    expect_events(
        t,
        events,
        window.Event.[
            down(.LeftControl, false, control),
            down(.A, false, control),
            .KeyUp(.A),
            .KeyUp(.LeftControl),
            down(.Up),
            .KeyUp(.Up),
            down(.Enter),
            .KeyUp(.Enter)
        ]
    )
    return .Ok
}

types_by_the_layout #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    if window.is_managed(desktop_here()) && !is_nobodys() {
        return testing.skip(t, "it would change the user's own keys")
    }
    testing.expect(t, window.focus(win), "it has the keys")
    events : window.Event[..]
    defer array_free(&events)
    settle(win)
    // On F13 to F15's places: a dead acute, a Cyrillic letter, and Escape
    put_on_key(183, u32.[0xFE51, 0xFE57, 0, 0])
    put_on_key(184, u32.[0x6C6, 0x6E6, 0, 0])
    put_on_key(185, u32.[0xFF1B, 0xFF1B, 0, 0])
    defer {
        for place in u8.[183, 184, 185] {
            put_on_key(place, u32.[0, 0, 0, 0])
        }
    }
    text : u32[..]
    defer array_free(&text)
    // Acute and e; acute and q, which has none; acute twice; acute and a space; a Cyrillic letter; Escape
    for place in u8.[183, 18, 183, 16, 183, 183, 183, 57, 184, 185] {
        press(place)
        let_up(place)
    }
    polled(win, &events)
    escaped := false
    for event in events {
        match event {
            case Text(point) => array_add(&text, point)
            case KeyDown(pressed) => escaped = escaped || pressed.key == .Escape
            case _ => {}
        }
    }
    wanted :: u32.[0xE9, 0xB4, 0x71, 0xB4, 0xB4, 0x444]
    testing.expect_eq(t, text.count, wanted.count, "how many they type")
    for point, i in wanted {
        if i < text.count {
            testing.expect_eq(t, text[i], point, "what they type")
        }
    }
    testing.expect(t, escaped, "a key's what the layout makes it")
    return .Ok
}

reads_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    point_at(win, 600, 5)
    settle(win)
    point_at(win, 20, 30)
    point_at(win, 25, 30)
    fake_input(4, 1)
    fake_input(4, 3)
    // Out of the window, with both held, and let go of there
    point_at(win, -50, 40)
    fake_input(5, 1)
    polled(win, &events)
    expect_events(
        t,
        events,
        window.Event.[
            .PointerMoved(window.Point.{x = 20, y = 30}),
            .PointerMoved(window.Point.{x = 25, y = 30}),
            .ButtonDown(.Left),
            .ButtonDown(.Right),
            .PointerMoved(window.Point.{x = -50, y = 40}),
            .ButtonUp(.Left)
        ]
    )
    testing.expect(t, win.pointer_inside, "still its, while a button's held")
    fake_input(5, 3)
    polled(win, &events)
    expect_events(t, events, window.Event.[.ButtonUp(.Right), .PointerLeft])
    // In and out with nothing held, and the side buttons and the wheel's four ways
    point_at(win, 5, 5)
    for button in u8.[8, 9, 4, 5, 6, 7] {
        fake_input(4, button)
        fake_input(5, button)
    }
    point_at(win, 600, 5)
    polled(win, &events)
    expect_events(
        t,
        events,
        window.Event.[
            .PointerMoved(window.Point.{x = 5, y = 5}),
            .ButtonDown(.Back),
            .ButtonUp(.Back),
            .ButtonDown(.Forward),
            .ButtonUp(.Forward),
            .Wheel(1),
            .Wheel(-1),
            .HorizontalWheel(-1),
            .HorizontalWheel(1),
            .PointerLeft
        ]
    )
    return .Ok
}

/** Add one of XInput2's motions, at (3, 4) in a window, axis 2 being at a value. */
put_motion :: fn(out : ptr[mut u8[..]], id : u32, value : i32) {
    desktop :: desktop_here()
    window.put8(out, 35)
    window.put8(out, desktop.input_devices)
    window.put16(out, 0)
    window.put32(out, 16)
    window.put16(out, 6)
    window.put16(out, 2)
    put_words(out, u32.[0, 0, desktop.setup.root, id, 0, 3 << 16, 4 << 16, 3 << 16, 4 << 16, 1 | (1 << 16)])
    put_words(out, u32.[0, 0, 0, 0, 0, 0, 0])
    put_words(out, u32.[0, 0b100, bit_cast[u32](value), 0])
}

turns_less_than_a_notch #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    point_at(win, 600, 5)
    settle(win)
    desktop :: desktop_here()
    if desktop.input_devices == 0 {
        return testing.skip(t, "no XInput 2")
    }
    // A touchpad's axis, 120 a notch, at 1000
    array_reset(&desktop.axes)
    array_add(&desktop.axes, window.ScrollAxis.{number = 2, notch = 120, value = 1000})
    events : window.Event[..]
    motion : u8[..]
    defer array_free(&events)
    defer array_free(&motion)
    for value in i32.[1030, 970] {
        array_reset(&motion)
        put_motion(&motion, record_of(win).id, value)
        window.handle_event(desktop, motion)
    }
    for event in window.poll_events(win) {
        array_add(&events, event)
    }
    expect_events(t, events, window.Event.[.PointerMoved(window.Point.{x = 3, y = 4}), .Wheel(-0.25), .Wheel(0.5)])
    return .Ok
}

places_and_sizes_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    events : window.Event[..]
    defer array_free(&events)
    for style in window.Style.[window.Style.{}, window.Style.{decorated = false}] {
        win :: opened(HOME, style)
        defer window.close(win)
        id :: record_of(win).id
        for place in window.Point.[window.Point.{x = 300, y = 90}, window.Point.{x = 111, y = 222}, HOME] {
            window.set_screen_position(win, place)
            testing.expect_eq(t, window.screen_position(win), place, "at once")
            settle(win)
            testing.expect_eq(t, window.place_of_x_window(desktop_here(), id), place, "as the server has it")
            testing.expect_eq(t, window.screen_position(win), place, "and it stays")
        }
        for size in window.Size.[window.Size.{width = 401, height = 233}, window.Size.{width = 250, height = 260}] {
            window.set_size(win, size)
            testing.expect_eq(t, window.size(win), size, "at once")
            polled(win, &events)
            resized : usize = 0
            for event in events {
                match event {
                    case Resized(to) => {
                        resized += 1
                        testing.expect_eq(t, to, size, "to the size set")
                    }
                    case Moved(_) => testing.expect(t, false, "the program's own change isn't a move")
                    case _ => {}
                }
            }
            testing.expect_eq(t, resized, 1, "one Resized")
            settle(win)
            testing.expect_eq(t, window.size_of_x_window(desktop_here(), id), size, "as the server has it")
            testing.expect_eq(t, window.place_of_x_window(desktop_here(), id), HOME, "its top left where it was")
        }
        // Moved by something else, it's news
        desktop :: desktop_here()
        place :: window.Point.{x = 400, y = 150}
        _ = window.request_of(
            desktop,
            window.REQUEST_CONFIGURE_WINDOW,
            0,
            u32.[id, 3, bit_cast[u32](place.x + desktop.origin.x), bit_cast[u32](place.y + desktop.origin.y)]
        )
        array_reset(&events)
        moved :: wait_for(win, &events, has_moved)
        testing.expect(t, moved, "a Moved")
        testing.expect_eq(t, window.screen_position(win), place, "to there")
    }
    return .Ok
}

/** Expect a window's property to be some bytes. */
expect_property :: fn(
    t : ptr[mut testing.T],
    win : ptr[window.Window],
    property : u32,
    wanted : u8[],
    message : string,
    location := #caller_location
) {
    got : u8[..]
    defer array_free(&got)
    _ = window.read_property(desktop_here(), record_of(win).id, property, &got)
    testing.expect_eq(t, string_of_bytes(got), string_of_bytes(wanted), message, location)
}

tells_the_window_manager #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    owner :: opened(HOME, window.Style.{}, false)
    defer window.close(owner)
    win :: opened(HOME, window.Style.{}, false)
    defer window.close(win)
    desktop :: desktop_here()
    title :: window.atom_of(desktop, .NetWmName)
    window.set_title(win, "Größe 😀")
    expect_property(t, win, title, string_bytes("Größe 😀"), "the title")
    window.set_title(win, string_of_bytes(u8.[0x61, 0xFF, 0x62]))
    expect_property(t, win, title, string_bytes("a\u{FFFD}b"), "what isn't UTF-8 replaced")
    window.set_title(win, "")
    expect_property(t, win, title, u8.[], "none")
    window.set_style(
        win,
        window.Style.{decorated = false, taskbar = false, topmost = true, focus_on_click = false, owner = owner}
    )
    words : u8[..]
    defer array_free(&words)
    put_words(&words, u32.[2, 0, 0, 0, 0])
    expect_property(t, win, window.atom_of(desktop, .MotifWmHints), words, "no decorations")
    array_reset(&words)
    put_words(&words, u32.[record_of(owner).id])
    expect_property(t, win, window.WM_TRANSIENT_FOR, words, "its owner")
    array_reset(&words)
    put_words(&words, u32.[3, 0, 1, 0, 0, 0, 0, 0, 0])
    expect_property(t, win, window.WM_HINTS, words, "a click doesn't give it the keys")
    window.show(win, false)
    array_reset(&words)
    put_words(&words, u32.[0])
    expect_property(t, win, window.atom_of(desktop, .NetWmUserTime), words, "nor does showing it")
    if !window.is_managed(desktop) {
        array_reset(&words)
        put_words(
            &words,
            u32.[
                window.atom_of(desktop, .NetWmStateAbove),
                window.atom_of(desktop, .NetWmStateSkipTaskbar),
                window.atom_of(desktop, .NetWmStateSkipPager)
            ]
        )
        expect_property(t, win, window.atom_of(desktop, .NetWmState), words, "above, and not on the taskbar")
    }
    window.set_style(win, window.Style.{})
    expect_property(t, win, window.WM_TRANSIENT_FOR, u8.[], "no owner")
    window.set_alpha(win, 0.5)
    array_reset(&words)
    put_words(&words, u32.[0x80808080])
    expect_property(t, win, window.atom_of(desktop, .NetWmWindowOpacity), words, "half see-through")
    window.set_alpha(win, 1)
    expect_property(t, win, window.atom_of(desktop, .NetWmWindowOpacity), u8.[], "not at all")
    return .Ok
}

styles_keep_the_drawing_area #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    size :: window.size(win)
    events : window.Event[..]
    defer array_free(&events)
    for style in window.Style.[
        window.Style.{decorated = false},
        window.Style.{topmost = true},
        window.Style.{taskbar = false, pass_through = true},
        window.Style.{decorated = false, focus_on_click = false},
        window.Style.{}
    ] {
        window.set_style(win, style)
        until :: window.milliseconds() + 700
        array_reset(&events)
        loop {
            for event in window.poll_events(win) {
                match event {
                    case Moved(_), Resized(_) => array_add(&events, event)
                    case _ => {}
                }
            }
            if !window.is_managed(desktop_here()) {
                break
            }
            window.wait_desktop(desktop_here(), 50)
        }
        while window.milliseconds() < until
        id :: record_of(win).id
        testing.expect_eq(t, window.place_of_x_window(desktop_here(), id), HOME, "the drawing area where it was")
        testing.expect_eq(t, window.size_of_x_window(desktop_here(), id), size, "at its size")
        testing.expect_eq(t, events.count, 0, "no news of the program's own changes")
    }
    return .Ok
}

/** Expect which window's at a place. */
expect_at :: fn(
    t : ptr[mut testing.T],
    place : window.Point,
    wanted : ptr[mut window.Window]?,
    message : string,
    location := #caller_location
) {
    // A window manager takes its time to do what's been asked
    until :: window.milliseconds() + 2000
    found := window.window_at(place)
    loop {
        if found == wanted || !window.is_managed(desktop_here()) {
            break
        }
        window.wait_desktop(desktop_here(), 20)
        window.pump(desktop_here())
        found = window.window_at(place)
    }
    while window.milliseconds() < until
    testing.expect(t, found == wanted, message, location)
}

finds_windows_at_places #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    // The first owns the second, and the third's on its own, all over one place
    bare :: window.Style.{decorated = false}
    first :: opened(HOME, bare)
    defer window.close(first)
    place :: window.Point.{x = HOME.x + 60, y = HOME.y + 60}
    expect_at(t, place, first, "the only one there")
    expect_at(t, window.Point.{x = HOME.x - 5, y = HOME.y}, null, "none beside it")
    second :: opened(window.Point.{x = HOME.x + 40, y = HOME.y + 40}, window.Style.{decorated = false, owner = first})
    defer window.close(second)
    third :: opened(window.Point.{x = HOME.x + 20, y = HOME.y + 20}, bare)
    defer window.close(third)
    expect_at(t, place, third, "the last opened")
    if window.focus(first) {
        expect_at(t, place, second, "the first in front, and what it owns above it")
    }
    if window.focus(third) {
        expect_at(t, place, third, "the third in front again")
    }
    window.set_style(third, window.Style.{decorated = false, pass_through = true})
    expect_at(t, place, second, "through the third")
    window.set_style(third, bare)
    expect_at(t, place, third, "and not")
    window.set_alpha(third, 0)
    expect_at(t, place, second, "through an invisible one")
    window.set_alpha(third, 1)
    window.hide(third)
    expect_at(t, place, second, "without the hidden one")
    window.set_style(first, window.Style.{decorated = false, topmost = true})
    window.show(third, false)
    expect_at(t, place, second, "a topmost window's own are too")
    return .Ok
}

finds_windows_for_a_simulated_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    first :: opened(HOME, window.Style.{}, false)
    defer window.close(first)
    second :: opened(HOME, window.Style.{owner = first}, false)
    defer window.close(second)
    third :: opened(HOME, window.Style.{}, false)
    defer window.close(third)
    pointer :: runtime.new(window.SimulatedPointer)
    defer runtime.free(pointer)
    node := runtime.extension_node(pointer)
    push_context simulated (extensions = &node) {
        place :: window.Point.{x = HOME.x + 5, y = HOME.y + 5}
        testing.expect(t, window.window_at(place) == third, "the last opened, though hidden")
        window.set_style(third, window.Style.{pass_through = true})
        testing.expect(t, window.window_at(place) == second, "through it")
        window.set_style(third, window.Style.{})
        window.set_style(first, window.Style.{topmost = true})
        testing.expect(t, window.window_at(place) == second, "an owned one's as high as its owner")
        testing.expect(t, window.window_at(window.Point.{x = HOME.x - 1, y = HOME.y}) is_none, "none there")
    }
    return .Ok
}

shows_hides_and_focuses #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened(HOME, window.Style.{}, false)
    defer window.close(win)
    testing.expect(t, !window.focus(win), "a hidden window isn't given the keys")
    events : window.Event[..]
    defer array_free(&events)
    window.show(win, false)
    shown :: wait_for(win, &events, is_mapped)
    testing.expect(t, shown, "shown")
    settle(win)
    testing.expect(t, !window.is_focused(win), "without the keys")
    testing.expect_eq(t, window.screen_position(win), HOME, "where it was put")
    if !window.focus(win) {
        return testing.skip(t, "the window manager won't give a window the keys")
    }
    testing.expect(t, window.is_focused(win), "with the keys")
    array_reset(&events)
    window.hide(win)
    lost :: wait_for(win, &events, is_unfocused)
    testing.expect(t, lost, "without them, hidden")
    settle(win)
    testing.expect_eq(t, window.screen_position(win), HOME, "still where it was, hidden")
    window.show(win, true)
    _ = wait_for(win, &events, is_focused)
    testing.expect(t, window.is_focused(win), "shown again with them")
    settle(win)
    testing.expect_eq(t, window.screen_position(win), HOME, "where it was")
    // One that clicks don't give the keys is given them by the program
    window.set_style(win, window.Style.{focus_on_click = false})
    other :: opened(window.Point.{x = 700, y = 100})
    defer window.close(other)
    testing.expect(t, window.focus(other), "the other has them")
    testing.expect(t, !window.is_focused(win), "and it hasn't")
    testing.expect(t, window.focus(win), "until it's given them")
    return .Ok
}

minimizes_and_restores #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    desktop :: desktop_here()
    if !window.is_managed(desktop) {
        return testing.skip(t, "no window manager to minimize it")
    }
    size :: window.size(win)
    events : window.Event[..]
    defer array_free(&events)
    // WM_CHANGE_STATE, to iconic, as a title bar's button does
    change :: window.u32_at(window.wait_reply(desktop, window.ask_atom(desktop, "WM_CHANGE_STATE")), 8)
    window.send_message(desktop, desktop.setup.root, record_of(win).id, change, u32.[3])
    minimized :: wait_for(win, &events, is_minimized)
    testing.expect(t, minimized, "minimized")
    testing.expect(t, window.present(win, u8.[0, 0, 0, 0], 1, 1, 4), "drawn in all the same")
    array_reset(&events)
    _ = window.focus(win)
    restored :: wait_for(win, &events, is_restored)
    testing.expect(t, restored, "and back")
    settle(win)
    testing.expect_eq(t, window.size(win), size, "at its size")
    testing.expect_eq(t, window.screen_position(win), HOME, "where it was")
    return .Ok
}

answers_the_window_manager #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    desktop :: desktop_here()
    id :: record_of(win).id
    protocols :: window.atom_of(desktop, .WmProtocols)
    window.send_message(desktop, id, id, protocols, u32.[window.atom_of(desktop, .WmDeleteWindow), 0])
    // One about something this package doesn't know
    window.send_message(desktop, id, id, protocols, u32.[window.WM_NAME, 0])
    events : window.Event[..]
    defer array_free(&events)
    polled(win, &events)
    expect_events(t, events, window.Event.[.CloseRequested])
    return .Ok
}

/** The pixel at a place in a window, as the server has it: blue, green and red. */
pixel_at :: fn(win : ptr[window.Window], x : u32, y : u32) -> u32 {
    desktop :: desktop_here()
    // GetImage, whole pixels
    request :: window.request_of(desktop, 73, 2, u32.[record_of(win).id, x | (y << 16), 1 | (1 << 16), 0xFFFFFFFF])
    return window.u32_at(window.wait_reply(desktop, request), 32) & 0xFFFFFF
}

presents_pixels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened(HOME, window.Style.{decorated = false})
    defer window.close(win)
    desktop :: desktop_here()
    size :: window.size(win)
    // Every pixel its own, with a row's end that isn't shown
    stride :: cast[usize](size.width) * 4 + 12
    pixels :: bytes_for(stride * cast[usize](size.height))
    defer runtime.free_array(pixels)
    for i in 0..<pixels.count {
        at :: i % stride / 4
        y :: i / stride
        part :: i % 4
        value : u8 = 0xEE
        if part == 0 {
            value = cast[u8](at & 0xFF)
        }
        else if part == 1 {
            value = cast[u8](y & 0xFF)
        }
        else if part == 2 {
            value = cast[u8](at / 256 * 16 + 5)
        }
        pixels[i] = value
    }
    // Through shared memory, and then sent
    for sharing in bool.[true, false] {
        if !sharing {
            window.unshare_pixels(desktop)
            desktop.no_sharing = true
        }
        testing.expect(t, window.present(win, pixels, size.width, size.height, stride), "shown")
        testing.expect_eq(t, desktop.pixels.memory != null, sharing, "through memory the server has too, or not")
        for place in window.Point.[
            window.Point.{},
            window.Point.{x = 7, y = 100},
            window.Point.{x = 300, y = 199},
            window.Point.{x = 319, y = 0}
        ] {
            x :: cast[u32](place.x)
            y :: cast[u32](place.y)
            wanted :: (x & 0xFF) | (y << 8) | ((x / 256 * 16 + 5) << 16)
            testing.expect_eq(t, pixel_at(win, x, y), wanted, "the pixel there")
        }
        testing.expect(t, window.present(win, pixels, 100, 50, stride), "less than all of it")
        testing.expect_eq(t, pixel_at(win, 99, 49), 99 | (49 << 8) | (5 << 16), "its last pixel")
        testing.expect_eq(t, pixel_at(win, 100, 20), 0, "black right of it")
        testing.expect_eq(t, pixel_at(win, 20, 50), 0, "and below")
        testing.expect_eq(t, pixel_at(win, 319, 199), 0, "to the corner")
    }
    return .Ok
}

passes_the_capture #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    bare :: window.Style.{decorated = false}
    from :: opened(HOME, bare)
    to :: opened(window.Point.{x = 700, y = 100}, bare)
    defer window.close(to)
    events : window.Event[..]
    defer array_free(&events)
    point_at(from, 10, 10)
    testing.expect(t, !window.pass_pointer_capture(from, to), "there's none to pass")
    fake_input(4, 1)
    settle(from)
    settle(to)
    testing.expect(t, !window.pass_pointer_capture(from, from), "nor to itself")
    testing.expect(t, window.pass_pointer_capture(from, to), "passed")
    testing.expect(t, !window.pass_pointer_capture(from, to), "only once")
    // The first closes, and the drag goes on in the second
    window.close(from)
    fake_input(6, 0, 710 + desktop_here().origin.x, 90 + desktop_here().origin.y)
    fake_input(5, 1)
    polled(to, &events)
    expect_events(
        t,
        events,
        window.Event.[.PointerMoved(window.Point.{x = 10, y = -10}), .ButtonUp(.Left), .PointerLeft]
    )
    // And it's over
    fake_input(6, 0, 900 + desktop_here().origin.x, 600 + desktop_here().origin.y)
    polled(to, &events)
    expect_events(t, events, window.Event.[])
    return .Ok
}

shapes_and_moves_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened()
    defer window.close(win)
    desktop :: desktop_here()
    window.synchronize(desktop)
    desktop.refused = 0
    for i in 0..<window.SHAPE_COUNT {
        window.set_pointer_shape(win, cast[window.PointerShape](cast[u8](i)))
        window.synchronize(desktop)
        testing.expect_eq(t, desktop.refused, 0, "a shape the server takes")
        // And from the server's font, for a desktop with no theme
        _, _, glyph :: window.names_of_shape(cast[window.PointerShape](cast[u8](i)))
        _ = window.make_font_shape(desktop, glyph)
        window.synchronize(desktop)
        testing.expect_eq(t, desktop.refused, 0, "and one of its own")
    }
    if window.is_managed(desktop) {
        return .Ok
    }
    testing.expect(t, window.set_pointer_position(win, window.Point.{x = 12, y = 34}), "moved")
    testing.expect_eq(t, window.screen_pointer_position(), window.Point.{x = HOME.x + 12, y = HOME.y + 34}, "to there")
    testing.expect(t, window.set_pointer_position(win, window.Point.{x = -5000, y = 0}), "past the desktop's edge")
    testing.expect_eq(t, window.screen_pointer_position(), window.Point.{x = 0, y = HOME.y}, "as far as it goes")
    return .Ok
}

lists_displays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    // With no window open
    displays := window.monitors()
    defer array_free(&displays)
    testing.expect(t, displays.count > 0, "one at least")
    for display, i in displays {
        testing.expect_eq(t, display.primary, i == 0, "the primary first")
        testing.expect(t, display.size.width > 0 && display.scale > 0, "a size and a scale")
        testing.expect(
            t,
            display.work_size.width <= display.size.width && display.work_position.x >= display.position.x,
            "its work area in it"
        )
        if i == 0 {
            testing.expect_eq(t, display.position, window.Point.{}, "at the desktop's corner")
        }
    }
    testing.expect(t, window.screen_pointer_position() is_some, "and where the pointer is")
    return .Ok
}

/** What another connection, on a thread of its own, does with the clipboard, as another program would. */
Other :: struct {
    /** Set once it's ready, and once it's to stop. */
    ready : u32,
    done : u32,
    /** What it copies, or what it reads. */
    text : string,
    /** Whether it gives its text in parts. */
    in_parts : bool,
}

/** Copy text, and answer for it until it's to stop. */
copy_elsewhere :: fn(data : any) {
    other :: cast[ptr[mut Other]](context.user_data)
    desktop := window.use_desktop() or_return void
    defer window.let_go(desktop)
    if !other.in_parts {
        // A window of its own, as a clipboard with none is handed over
        win :: opened(window.Point.{x = 900, y = 500}, window.Style.{}, false)
        _ = window.set_clipboard_text(other.text)
        intrinsics.atomic_store_u32_release(&other.ready, 1)
        loop {
            window.wait_desktop(desktop, 5)
            _ = window.poll_events(win)
        }
        while intrinsics.atomic_load_u32_acquire(&other.done) == 0
        window.close(win)
        return void
    }
    // By hand: a program that gives a long text a part at a time, 1000 bytes each
    clipboard :: window.atom_of(desktop, .Clipboard)
    _ = window.request_of(
        desktop,
        window.REQUEST_SET_SELECTION_OWNER,
        0,
        u32.[desktop.helper, clipboard, window.server_time(desktop)]
    )
    window.synchronize(desktop)
    intrinsics.atomic_store_u32_release(&other.ready, 1)
    requestor : u32 = 0
    property : u32 = 0
    given : usize = 0
    loop {
        window.wait_desktop(desktop, 5)
        _ = window.receive(desktop, 0)
        loop {
            if !window.next_x_event(desktop) {
                break
            }
            event :: desktop.event
            kind :: window.byte_at(event, 0) & 0x7F
            if kind == window.EVENT_SELECTION_REQUEST {
                requestor = window.u32_at(event, 12)
                given = 0
                property = window.u32_at(event, 24)
                target :: window.u32_at(event, 20)
                // Told when the property's taken
                _ = window.request_of(
                    desktop,
                    window.REQUEST_CHANGE_WINDOW,
                    0,
                    u32.[requestor, window.ATTRIBUTE_EVENTS, window.EVENTS_PROPERTY]
                )
                incremental :: window.atom_of(desktop, .Incremental)
                window.set_property(desktop, requestor, property, incremental, u32.[1])
                start :: window.begin_request(desktop, window.REQUEST_SEND_EVENT)
                for value in u32.[
                    requestor, 0, window.EVENT_SELECTION_NOTIFY, 0, requestor, clipboard, target, property,
                    0, 0
                ] {
                    window.put32(&desktop.output, value)
                }
                _ = window.end_request(desktop, start)
            }
            else if kind == window.EVENT_PROPERTY
                && window.u32_at(event, 4) == requestor
                && window.byte_at(event, 16) == 1 {
                part :: window.bytes_from(string_bytes(other.text), given, 1000)
                window.set_text_property(desktop, requestor, property, window.atom_of(desktop, .Utf8), part)
                given += 1000
                if part.count == 0 {
                    requestor = 0
                }
            }
            window.flush(desktop)
        }
    }
    while intrinsics.atomic_load_u32_acquire(&other.done) == 0
}

/** Read the clipboard, and stop. */
read_elsewhere :: fn(data : any) {
    other :: cast[ptr[mut Other]](context.user_data)
    match window.clipboard_text(runtime.HOSTED_CONTEXT.allocator) {
        case Some(text) => other.text = text
        case None => other.text = ""
    }
    intrinsics.atomic_store_u32_release(&other.done, 1)
}

/** Start something on another thread, with what it's to do; the thread, to join. */
started :: fn(work : (fn(data : any)), other #escaping : ptr[mut Other]) -> ptr[mut runtime.Thread] {
    push_context elsewhere (user_data = other) {
        thread :: runtime.thread_create(work)
        if !runtime.thread_start(thread) {
            context.assertion_handler(#source_location, "no thread")
        }
        return thread
    }
}

/** Whether there's text, and it's this. */
is_text :: fn(got : string?, wanted : string) -> bool {
    match got {
        case Some(text) => return strings.equal(text, wanted)
        case None => return false
    }
}

/** A text of 300,000 bytes, more than the server takes at once, of two-byte characters after the first. */
long_text :: fn() -> string {
    bytes :: bytes_for(300_001)
    for i in 0..<bytes.count {
        bytes[i] = if i == 0 { 0x21 } else if i % 2 == 1 { 0xC3 } else { cast[u8](0x80 + i / 2 % 64) }
    }
    return string_of_bytes(bytes)
}

copies_between_programs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    long :: long_text()
    defer strings.free_string(long)
    win :: opened(HOME, window.Style.{}, false)
    defer window.close(win)
    if window.is_managed(desktop_here()) && !is_nobodys() {
        return testing.skip(t, "it would change the user's own clipboard")
    }
    other :: runtime.new(Other)
    defer runtime.free(other)
    for text in string.["", "one line\nand € and 😀", long] {
        // Copied there and read here, whole and in parts
        for in_parts in bool.[false, true] {
            other^ = Other.{text = text, in_parts = in_parts}
            thread :: started(copy_elsewhere, other)
            loop {
                intrinsics.spin_hint()
            }
            while intrinsics.atomic_load_u32_acquire(&other.ready) == 0
            got :: window.clipboard_text()
            intrinsics.atomic_store_u32_release(&other.done, 1)
            runtime.thread_join(thread)
            testing.expect(t, is_text(got, text), if in_parts { "all of it, in parts" } else { "all of it" })
            match got {
                case Some(read) => strings.free_string(read)
                case None => {}
            }
        }
        // And copied here, and read here and there
        before :: window.milliseconds()
        testing.expect(t, window.set_clipboard_text(text), "copied")
        // A few milliseconds; seconds, if the time grew with the square of the length
        testing.expect(t, window.milliseconds() - before < 1500, "without a wait anyone would see")
        own :: window.clipboard_text()
        testing.expect(t, is_text(own, text), "its own")
        match own {
            case Some(read) => strings.free_string(read)
            case None => {}
        }
        other^ = Other.{}
        thread :: started(read_elsewhere, other)
        loop {
            window.wait_desktop(desktop_here(), 5)
            _ = window.poll_events(win)
        }
        while intrinsics.atomic_load_u32_acquire(&other.done) == 0
        runtime.thread_join(thread)
        testing.expect(t, strings.equal(other.text, text), "the same there")
        strings.free_string(other.text, runtime.HOSTED_CONTEXT.allocator)
    }
    return .Ok
}

survives_the_server_going #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !has_display() {
        return testing.skip(t, "no display")
    }
    win :: opened(HOME, window.Style.{}, false)
    desktop :: desktop_here()
    // shutdown(2) both ways: as if the server had gone
    #if TARGET_ARCH == .x86_64 {
        _ = runtime.linux_syscall(48, desktop.socket, 2)
    }
    #else {
        _ = runtime.linux_syscall(210, desktop.socket, 2)
    }
    asked := false
    for event in window.wait_events(win) {
        match event {
            case CloseRequested => asked = true
            case _ => {}
        }
    }
    testing.expect(t, asked, "asked to close")
    testing.expect(t, !window.present(win, u8.[0, 0, 0, 0], 1, 1, 4), "nothing to draw in")
    window.set_size(win, window.Size.{width = 100, height = 100})
    window.set_title(win, "still here")
    testing.expect(t, !window.focus(win), "nor to focus")
    window.close(win)
    testing.expect(t, window.this_desktop() is_none, "and nothing left open")
    return .Ok
}
