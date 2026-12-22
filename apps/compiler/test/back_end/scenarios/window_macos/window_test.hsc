/*
 * std/window on macOS: a window opens at the size and place asked for, with its native handles, and only on the
 * program's first thread; events made as AppKit makes them, posted or sent to it, come back as this package's, in
 * order; text typed plainly or composed by an input method; its place, size, title, style, order, focus and alpha are
 * what AppKit says of it; the displays and the pointer; windows found at places, by the system's order and by a
 * SimulatedPointer's; the capture passed to another window; pixels presented read back; and text on a pasteboard of the
 * test's own, not the user's.
 */

package window_macos_test

import runtime from "base:runtime"
import testing from "std:testing"
import time from "std:time"
import window from "std:window"

/** Where the tests put their windows, on the primary display, away from its corner. */
HOME :: window.Point.{x = 240, y = 280}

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

/** Open a hidden window at HOME, 320 by 200 points, with a style. */
opened :: fn(style := window.Style.{}) -> ptr[mut window.Window] {
    return opened_with(
        window.Options.{
            title = "window_macos_test",
            width = 320,
            height = 200,
            visible = false,
            position = HOME,
            style = style,
        }
    )
}

/** The window's NSWindow. */
handle_of :: fn(win : ptr[window.Window]) -> rawptr {
    match window.native_handle(win) {
        case AppKit(handles) => return handles.window
        case _ => return null
    }
}

/** The window's NSView. */
view_of_window :: fn(win : ptr[window.Window]) -> rawptr {
    match window.native_handle(win) {
        case AppKit(handles) => return handles.view
        case _ => return null
    }
}

/** The events a poll gives, without focus changes or the pointer leaving, which a test can't control. */
polled :: fn(win : ptr[mut window.Window], into : ptr[mut window.Event[..]]) {
    array_reset(into)
    for event in window.poll_events(win) {
        match event {
            case FocusGained => {}
            case FocusLost => {}
            case PointerLeft => {}
            case _ => array_add(into, event)
        }
    }
}

/** The event at a place among some, CloseRequested past their end. */
event_at :: fn(events : window.Event[], at : usize) -> window.Event {
    return if at < events.count { events[at] } else { .CloseRequested }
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

/** Wait until a condition's true of a window, reading its events, for up to 5 seconds: whether it is. */
wait_for :: fn(win : ptr[mut window.Window], condition : (fn(win : ptr[mut window.Window]) -> bool)) -> bool {
    start :: time.monotonic()
    loop {
        _ = window.poll_events(win)
        if condition(win) {
            return true
        }
    }
    while time.since(start).seconds < 5
    return false
}

SendKey :: alias fn(
    class : rawptr,
    selector : rawptr,
    type : usize,
    place : window.Place,
    flags : usize,
    at : f64,
    number : int,
    graphics : rawptr,
    characters : rawptr,
    plain : rawptr,
    repeat : bool,
    code : u16
) -> rawptr #calling_convention(.c) #no_context
SendMouse :: alias fn(
    class : rawptr,
    selector : rawptr,
    type : usize,
    place : window.Place,
    flags : usize,
    at : f64,
    number : int,
    graphics : rawptr,
    event : int,
    clicks : int,
    pressure : f32
) -> rawptr #calling_convention(.c) #no_context

/** NSEvent's types for keys. */
KEY_DOWN : usize : 10
KEY_UP : usize : 11
FLAGS_CHANGED : usize : 12

/** Send a window a key's event, as AppKit does the key window. */
send_key :: fn(
    win : ptr[window.Window],
    type : usize,
    code : u16,
    characters : string = "",
    flags : usize = 0,
    repeat := false
) {
    text :: window.ns_string(characters)
    event :: window.message[SendKey]()(
        window.objc_getClass("NSEvent"),
        window.sel_registerName(
            "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:"
        ),
        type,
        window.Place.{},
        flags,
        0,
        window.give_int(handle_of(win), "windowNumber"),
        null,
        text,
        text,
        repeat,
        code
    )
    _ = window.send_object(handle_of(win), "sendEvent:", event)
}

/** Make a pointer's event in a window, at a place in its drawing area, in points from its top left. */
mouse_event :: fn(win : ptr[window.Window], type : int, x : f64, y : f64) -> rawptr {
    height :: window.content_of(handle_of(win)).height
    return window.message[SendMouse]()(
        window.objc_getClass("NSEvent"),
        window.sel_registerName(
            "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:"
        ),
        cast[usize](type),
        window.Place.{x = x, y = height - y},
        0,
        0,
        window.give_int(handle_of(win), "windowNumber"),
        null,
        0,
        1,
        1
    )
}

/** Post an event to the program, after those already waiting. */
post :: fn(event #escaping : rawptr) {
    Post :: alias fn(
        object : rawptr,
        selector : rawptr,
        event #escaping : rawptr,
        first : bool
    ) #calling_convention(.c) #no_context
    window.message[Post]()(window.application(), window.sel_registerName("postEvent:atStart:"), event, false)
}

/** A place in a window's drawing area, in its pixels, from one in points. */
in_pixels :: fn(win : ptr[window.Window], x : i32, y : i32) -> window.Point {
    scale :: cast[i32](window.scale(win))
    return window.Point.{x = x * scale, y = y * scale}
}

opens_and_closes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for decorated in bool.[true, false] {
        testing.note(t, "decorated: %", decorated)
        win :: opened(window.Style.{decorated = decorated})
        scale :: window.scale(win)
        testing.expect(t, scale == 1 || scale == 2, "a scale")
        size :: window.size(win)
        testing.expect_eq(t, size.width, cast[u32](320 * scale), "the width asked for, scaled")
        testing.expect_eq(t, size.height, cast[u32](200 * scale), "the height asked for, scaled")
        testing.expect_eq(t, window.screen_position(win), HOME, "its drawing area where asked")
        testing.expect(t, handle_of(win) != null && view_of_window(win) != null, "its native handles")
        testing.expect(t, !window.is_minimized(win) && !window.is_focused(win), "neither minimized nor focused")
        testing.expect_eq(t, window.poll_events(win).count, 0, "opening it isn't news")
        window.close(win)
        testing.end_note(t)
    }
    testing.expect_eq(t, window.window_count(), 0, "none left open")
    return .Ok
}

/** What opening a window on another thread gave, for the thread to say. */
Tried :: struct {
    refused : bool,
}

/** Try to open a window, on a thread whose context has a Tried. */
try_to_open :: fn(argument : any) {
    tried :: cast[ptr[mut Tried]](context.user_data)
    match window.open(window.Options.{title = "never", visible = false}) {
        case Ok(win) => window.close(win)
        case Error(error) => tried.refused = error == .System(window.ERROR_NOT_FIRST_THREAD)
    }
}

/** Whether a window's focused, for wait_for. */
is_focused :: fn(win : ptr[mut window.Window]) -> bool {
    return window.is_focused(win)
}

/** Whether a window's minimized, for wait_for. */
is_minimized :: fn(win : ptr[mut window.Window]) -> bool {
    return window.is_minimized(win)
}

/** Whether a window isn't minimized, for wait_for. */
is_restored :: fn(win : ptr[mut window.Window]) -> bool {
    return !window.is_minimized(win)
}

opens_on_the_first_thread_only #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    tried :: runtime.new(Tried)
    defer runtime.free(tried)
    push_context with_tried (user_data = cast[rawptr](tried)) {
        thread :: runtime.thread_create(try_to_open)
        testing.require(t, runtime.thread_start(thread), "a thread")?
        runtime.thread_join(thread)
    }
    testing.expect(t, tried.refused, "refused, by its code")
    return .Ok
}

reads_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    // Left, held; then A typed, and an e with an acute and a die as one key could type them
    send_key(win, KEY_DOWN, 0x7B, "\u{F702}")
    send_key(win, KEY_DOWN, 0x7B, "\u{F702}", repeat = true)
    send_key(win, KEY_UP, 0x7B, "\u{F702}")
    send_key(win, KEY_DOWN, 0x31, " ")
    send_key(win, KEY_UP, 0x31, " ")
    send_key(win, KEY_DOWN, 0x33, "\u{7F}")
    send_key(win, KEY_DOWN, 0x24, "\r")
    // The modifiers, by side: Shift left down, right down, left up, right up; Caps Lock on
    send_key(win, FLAGS_CHANGED, 0x38, flags = 0x20002)
    send_key(win, FLAGS_CHANGED, 0x3C, flags = 0x20006)
    send_key(win, FLAGS_CHANGED, 0x38, flags = 0x20004)
    send_key(win, FLAGS_CHANGED, 0x3C)
    send_key(win, FLAGS_CHANGED, 0x39, flags = 0x10000)
    // A shortcut types nothing
    send_key(win, FLAGS_CHANGED, 0x37, flags = 0x100008)
    send_key(win, KEY_DOWN, 0x12, "1", flags = 0x100008)
    polled(win, &events)
    shift :: window.Modifiers.{shift = true}
    command :: window.Modifiers.{super = true}
    expect_events(
        t,
        events,
        window.Event.[
            .KeyDown(window.KeyPress.{key = .Left}),
            .KeyDown(window.KeyPress.{key = .Left, repeat = true}),
            .KeyUp(.Left),
            .KeyDown(window.KeyPress.{key = .Space}),
            .Text(0x20),
            .KeyUp(.Space),
            .KeyDown(window.KeyPress.{key = .Backspace}),
            .KeyDown(window.KeyPress.{key = .Enter}),
            .KeyDown(window.KeyPress.{key = .LeftShift, modifiers = shift}),
            .KeyDown(window.KeyPress.{key = .RightShift, modifiers = shift}),
            .KeyUp(.LeftShift),
            .KeyUp(.RightShift),
            .KeyDown(window.KeyPress.{key = .CapsLock}),
            .KeyUp(.CapsLock),
            .KeyDown(window.KeyPress.{key = .LeftSuper, modifiers = command}),
            .KeyDown(window.KeyPress.{key = .Digit1, modifiers = command})
        ]
    )
    return .Ok
}

/** A key coming up while Command's held, which NSApplication would keep, posted as the system posts it. */
reads_keys_up_with_command #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    text :: window.ns_string("1")
    post(
        window.message[SendKey]()(
            window.objc_getClass("NSEvent"),
            window.sel_registerName(
                "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:"
            ),
            KEY_UP,
            window.Place.{},
            0x100008,
            0,
            window.give_int(handle_of(win), "windowNumber"),
            null,
            text,
            text,
            false,
            0x12
        )
    )
    polled(win, &events)
    expect_events(t, events, window.Event.[.KeyUp(.Digit1)])
    return .Ok
}

InsertText :: alias fn(
    view : rawptr,
    selector : rawptr,
    text : rawptr,
    replaced : window.TextRange
) #calling_convention(.c) #no_context
MarkText :: alias fn(
    view : rawptr,
    selector : rawptr,
    text : rawptr,
    selected : window.TextRange,
    replaced : window.TextRange
) #calling_convention(.c) #no_context

composes_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    view :: view_of_window(win)
    nowhere :: window.TextRange.{location = window.NOT_FOUND}
    // An input method composing: nothing's typed, and keys are the composition's
    window.message[MarkText]()(
        view,
        window.sel_registerName("setMarkedText:selectedRange:replacementRange:"),
        window.ns_string("ni"),
        window.TextRange.{location = 2},
        nowhere
    )
    testing.expect(t, window.give_bool(view, "hasMarkedText"), "composing")
    send_key(win, KEY_DOWN, 0x7B, "\u{F702}")
    polled(win, &events)
    testing.expect(t, events.count >= 1, "a key")
    if events.count >= 1 {
        testing.expect_eq(t, events[0], window.Event.KeyDown(window.KeyPress.{key = .Unknown}), "without a name")
    }
    // Then what's chosen: in the first plane and out of it, with a control character and a function key's left out
    insert :: window.message[InsertText]()
    insert(
        view,
        window.sel_registerName("insertText:replacementRange:"),
        window.ns_string("\u{4F60}\u{1F3B2}\u{8}\u{F702}\u{E9}"),
        nowhere
    )
    testing.expect(t, !window.give_bool(view, "hasMarkedText"), "composed")
    polled(win, &events)
    expect_events(t, events, window.Event.[.Text(0x4F60), .Text(0x1F3B2), .Text(0xE9)])
    return .Ok
}

reads_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Shown, as AppKit gives a hidden window none of the pointer's events
    win :: opened(window.Style.{decorated = false})
    defer window.close(win)
    window.show(win, false)
    events : window.Event[..]
    defer array_free(&events)
    // Posted, so they go through AppKit's queue and its choice of view
    post(mouse_event(win, window.EVENT_LEFT_DOWN, 10, 20))
    post(mouse_event(win, window.EVENT_LEFT_DRAGGED, 11, 20))
    post(mouse_event(win, window.EVENT_LEFT_DRAGGED, -5, -7))
    post(mouse_event(win, window.EVENT_LEFT_UP, -5, -7))
    polled(win, &events)
    expect_events(
        t,
        events,
        window.Event.[
            .PointerMoved(in_pixels(win, 10, 20)),
            .ButtonDown(.Left),
            .PointerMoved(in_pixels(win, 11, 20)),
            .PointerMoved(in_pixels(win, -5, -7)),
            .ButtonUp(.Left)
        ]
    )
    testing.expect(t, !win.pointer_inside, "let go of outside, it's left")
    testing.expect_eq(t, win.buttons_held, 0, "nothing held")
    post(mouse_event(win, window.EVENT_RIGHT_DOWN, 10, 20))
    post(mouse_event(win, window.EVENT_RIGHT_UP, 10, 20))
    polled(win, &events)
    expect_events(
        t,
        events,
        window.Event.[.PointerMoved(in_pixels(win, 10, 20)), .ButtonDown(.Right), .ButtonUp(.Right)]
    )
    // The others by their numbers, which only CoreGraphics' events can be given, and those are of no window
    make :: window.appkit_function("CGEventCreateMouseEvent")
    testing.require(t, make != null, "a way to make a button's event")?
    content :: window.content_of(handle_of(win))
    place :: window.Place.{x = content.x + 30, y = window.primary_height() - (content.y + content.height) + 40}
    for button in u32.[2, 3, 4, 5] {
        for type in u32.[25, 26] {
            made :: cast[MouseEvent](make)(null, type, place, button)
            event :: window.send_object(window.objc_getClass("NSEvent"), "eventWithCGEvent:", made)
            _ = window.send_object(
                view_of_window(win),
                if type == 25 { "otherMouseDown:" } else { "otherMouseUp:" },
                event
            )
            cast[window.CFRelease](window.appkit_function("CFRelease"))(made)
        }
    }
    polled(win, &events)
    expect_events(
        t,
        events,
        window.Event.[
            .PointerMoved(in_pixels(win, 30, 40)),
            .ButtonDown(.Middle),
            .ButtonUp(.Middle),
            .ButtonDown(.Back),
            .ButtonUp(.Back),
            .ButtonDown(.Forward),
            .ButtonUp(.Forward)
        ]
    )
    return .Ok
}

MouseEvent :: alias fn(
    source : rawptr,
    type : u32,
    place : window.Place,
    button : u32
) -> rawptr #calling_convention(.c) #no_context
ScrollEvent :: alias fn(
    source : rawptr,
    unit : u32,
    wheels : u32,
    y : i32,
    x : i32,
    z : i32
) -> rawptr #calling_convention(.c) #no_context

reads_the_wheel #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    make :: window.appkit_function("CGEventCreateScrollWheelEvent2")
    testing.require(t, make != null, "a way to make a wheel's event")?
    // Two notches away and one to the left, in lines; then 100 points toward and 25 to the right, in pixels
    for unit in u32.[1, 0] {
        lines :: unit == 1
        made :: cast[ScrollEvent](make)(null, unit, 2, if lines { 2 } else { -100 }, if lines { 1 } else { -25 }, 0)
        event :: window.send_object(window.objc_getClass("NSEvent"), "eventWithCGEvent:", made)
        _ = window.send_object(view_of_window(win), "scrollWheel:", event)
        cast[window.CFRelease](window.appkit_function("CFRelease"))(made)
    }
    polled(win, &events)
    testing.expect_eq(t, events.count, 4, "each way, each time")
    if events.count == 4 {
        // Lines are the system's to accelerate, so only their directions are known
        match event_at(events, 0) {
            case Wheel(notches) => testing.expect(t, notches > 0, "away is positive")
            case _ => testing.expect(t, false, "the wheel first")
        }
        match event_at(events, 1) {
            case HorizontalWheel(notches) => testing.expect(t, notches < 0, "left is negative")
            case _ => testing.expect(t, false, "then the horizontal one")
        }
        testing.expect_eq(t, event_at(events, 2), window.Event.Wheel(-2), "100 points toward are two notches")
        testing.expect_eq(t, event_at(events, 3), window.Event.HorizontalWheel(0.5), "25 to the right are half a one")
    }
    return .Ok
}

asks_to_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    other :: opened(window.Style.{decorated = false})
    defer window.close(other)
    events : window.Event[..]
    defer array_free(&events)
    _ = window.send_object(handle_of(win), "performClose:", null)
    polled(win, &events)
    expect_events(t, events, window.Event.[.CloseRequested])
    // Quitting asks them all, and doesn't end the program
    _ = window.send_object(window.application(), "terminate:", null)
    polled(win, &events)
    expect_events(t, events, window.Event.[.CloseRequested])
    polled(other, &events)
    expect_events(t, events, window.Event.[.CloseRequested])
    return .Ok
}

places_and_sizes_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    // Even numbers, as a point's two pixels on a Retina display and windows go at whole points
    for place in window.Point.[
        window.Point.{x = 400, y = 300},
        window.Point.{x = 0, y = 0},
        window.Point.{x = 666, y = 554},
        window.Point.{x = -200, y = 100}
    ] {
        window.set_screen_position(win, place)
        testing.expect_eq(t, window.screen_position(win), place, "the drawing area where it was put")
    }
    polled(win, &events)
    testing.expect_eq(t, events.count, 0, "no Moved for the program's own moves")
    window.set_screen_position(win, HOME)
    for size in window.Size.[window.Size.{width = 500, height = 300}, window.Size.{width = 802, height = 666}] {
        window.set_size(win, size)
        testing.expect_eq(t, window.size(win), size, "the size set")
        testing.expect_eq(t, window.screen_position(win), HOME, "its top left where it was")
        polled(win, &events)
        expect_events(t, events, window.Event.[.Resized(size)])
    }
    // Moved by another, as the user drags it
    _ = window.message[window.SendFrameBool]()(
        handle_of(win),
        window.sel_registerName("setFrame:display:"),
        window.Frame.{x = 100, y = 100, width = 300, height = 200},
        false
    )
    moved :: window.screen_position(win)
    size :: window.size(win)
    testing.expect(t, moved != HOME, "elsewhere")
    polled(win, &events)
    expect_events(t, events, window.Event.[.Moved(moved), .Resized(size)])
    return .Ok
}

/*
 * A layer that's not the view's own, as vendor:vulkan/window gives it a CAMetalLayer, follows the display's scale.
 * There may be only one display, so the window's told of a change from a scale it's never had.
 */
rescales_a_layer_given_to_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    view :: view_of_window(win)
    layer :: window.send(window.objc_getClass("CAMetalLayer"), "layer")
    testing.require(t, layer != null, "a layer of another kind")?
    _ = window.send_object(view, "setLayer:", layer)
    window.send_bool(view, "setWantsLayer:", true)
    testing.require(t, window.send(view, "layer") == layer, "the view has it")?
    scale :: window.scale(win)
    win.scale = scale + 1
    _ = window.message[window.SendDouble]()(layer, window.sel_registerName("setContentsScale:"), cast[f64](scale) + 1)
    _ = window.send_object(handle_of(win), "windowDidChangeBackingProperties:", null)
    testing.expect_eq(t, window.scale(win), scale, "the window's scale again")
    testing.expect_eq(t, window.give_double(layer, "contentsScale"), cast[f64](scale), "and the layer's")
    return .Ok
}

sets_the_title #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    for title in string.["t\u{E9}st \u{1F3B2}", ""] {
        window.set_title(win, title)
        got :: window.text_of_ns_string(window.send(handle_of(win), "title"), context.allocator)
        testing.expect_eq(t, got, title, "the title")
        match got {
            case Some(text) => {
                if text.count > 0 {
                    runtime.free_array(bit_cast[u8[]](text), context.allocator)
                }
            }
            case None => {}
        }
    }
    return .Ok
}

style_changes_keep_the_drawing_area #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    owner :: opened(window.Style.{topmost = true})
    defer window.close(owner)
    win :: opened()
    defer window.close(win)
    handle :: handle_of(win)
    size :: window.size(win)
    events : window.Event[..]
    defer array_free(&events)
    styles :: window.Style.[
        window.Style.{decorated = false},
        window.Style.{decorated = false, taskbar = false, topmost = true},
        window.Style.{taskbar = false, pass_through = true},
        window.Style.{owner = owner},
        window.Style.{}
    ]
    for style in styles {
        window.set_style(win, style)
        testing.expect_eq(t, window.screen_position(win), HOME, "the drawing area where it was")
        testing.expect_eq(t, window.size(win), size, "at its size")
        testing.expect_eq(t, (window.give_int(handle, "styleMask") & 1) != 0, style.decorated, "a title bar or not")
        testing.expect(t, !window.give_bool(handle, "isVisible"), "still hidden")
        testing.expect_eq(t, window.give_bool(handle, "isExcludedFromWindowsMenu"), !style.taskbar, "listed or not")
        testing.expect_eq(t, window.give_bool(handle, "ignoresMouseEvents"), style.pass_through, "passed through")
        // One a topmost window owns is as high
        high :: style.topmost || style.owner is_some
        testing.expect_eq(t, window.give_int(handle, "level"), if high { 3 } else { 0 }, "its level")
        testing.expect(t, window.send(handle, "firstResponder") == view_of_window(win), "its view still has the keys")
    }
    polled(win, &events)
    testing.expect_eq(t, events.count, 0, "no news of the program's own changes")
    testing.expect(t, window.give_bool(handle, "canBecomeKeyWindow"), "a click gives it the keys")
    window.set_style(win, window.Style.{focus_on_click = false})
    testing.expect(t, !window.give_bool(handle, "canBecomeKeyWindow"), "or not")
    return .Ok
}

shows_hides_and_focuses #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // One a click doesn't focus is still focused by the program
    win :: opened(window.Style.{topmost = true, focus_on_click = false})
    defer window.close(win)
    handle :: handle_of(win)
    testing.expect(t, !window.focus(win), "a hidden window isn't focused")
    window.show(win, false)
    testing.expect(t, window.give_bool(handle, "isVisible"), "shown")
    testing.expect(t, !window.is_focused(win), "without the keys")
    window.hide(win)
    testing.expect(t, !window.give_bool(handle, "isVisible"), "hidden")
    window.show(win, true)
    window.show(win, true)
    testing.expect(t, window.give_bool(handle, "isVisible"), "shown again, twice")
    _ = window.focus(win)
    // The system gives a program the front a moment after it asks, or not at all while another's being used
    focused :: wait_for(win, is_focused)
    if focused {
        testing.expect(t, window.focus(win), "focus says so")
        window.hide(win)
        _ = window.poll_events(win)
        testing.expect(t, !window.is_focused(win), "hiding it takes the keys")
    }
    else {
        testing.note(t, "macOS didn't bring this program to the front")
    }
    return .Ok
}

/** Whether a window is above another among the program's shown ones, as the system orders them. */
above :: fn(upper : ptr[window.Window], lower : ptr[window.Window]) -> bool {
    ordered :: window.send(window.application(), "orderedWindows")
    count :: window.give_int(ordered, "count")
    for i in 0..<count {
        at :: window.send_int(ordered, "objectAtIndex:", i)
        if at == handle_of(upper) {
            return true
        }
        if at == handle_of(lower) {
            return false
        }
    }
    return false
}

keeps_owned_windows_above #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    owner :: opened()
    defer window.close(owner)
    window.show(owner, false)
    owned :: opened(window.Style.{owner = owner})
    defer window.close(owned)
    window.show(owned, false)
    other :: opened()
    defer window.close(other)
    window.show(other, false)
    testing.expect(t, above(owned, owner), "over its owner")
    testing.expect(t, above(other, owned), "one shown later over both")
    // A click brings the owner up, and it with it
    _ = window.send(handle_of(owner), "orderFrontRegardless")
    post(mouse_event(owner, window.EVENT_LEFT_DOWN, 10, 10))
    post(mouse_event(owner, window.EVENT_LEFT_UP, 10, 10))
    _ = window.poll_events(owner)
    testing.expect(t, above(owned, owner), "still over its owner")
    testing.expect(t, above(owner, other), "which is over the other")
    // Moved on its own
    before :: window.screen_position(owned)
    window.set_screen_position(owner, window.Point.{x = 300, y = 300})
    testing.expect_eq(t, window.screen_position(owned), before, "not moved with its owner")
    return .Ok
}

minimizes_with_what_it_owns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    owner :: opened()
    defer window.close(owner)
    window.show(owner, false)
    owned :: opened(window.Style.{owner = owner})
    defer window.close(owned)
    window.show(owned, false)
    hidden :: opened(window.Style.{owner = owner})
    defer window.close(hidden)
    place :: window.screen_position(owner)
    _ = window.send_object(handle_of(owner), "miniaturize:", null)
    minimized :: wait_for(owner, is_minimized)
    testing.require(t, minimized, "minimized")?
    testing.expect_eq(t, window.screen_position(owner), place, "minimized, where it was")
    testing.expect(t, !window.give_bool(handle_of(owned), "isVisible"), "what it owns hidden")
    _ = window.send_object(handle_of(owner), "deminiaturize:", null)
    restored :: wait_for(owner, is_restored)
    testing.require(t, restored, "restored")?
    testing.expect(t, window.give_bool(handle_of(owned), "isVisible"), "what it owns shown again")
    testing.expect(t, !window.give_bool(handle_of(hidden), "isVisible"), "but not what was hidden before")
    testing.expect_eq(t, window.screen_position(owner), place, "back where it was")
    return .Ok
}

makes_see_through #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    alphas :: f32.[0.5, 0, -2, 0.25, 3]
    wanted :: f64.[128, 0, 0, 64, 255]
    for alpha, i in alphas {
        window.set_alpha(win, alpha)
        got :: window.give_double(handle_of(win), "alphaValue") * 255
        testing.expect(t, got > wanted[i] - 0.01 && got < wanted[i] + 0.01, "the alpha, clamped, in 256 steps")
        through :: window.give_bool(handle_of(win), "ignoresMouseEvents")
        testing.expect_eq(t, through, wanted[i] == 0, "passed through when it's invisible")
    }
    return .Ok
}

lists_the_displays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    displays := window.monitors()
    defer array_free(&displays)
    testing.expect(t, displays.count >= 1, "a display at least")
    for display, i in displays {
        testing.expect_eq(t, display.primary, i == 0, "the primary one first, and only it")
        testing.expect(t, display.size.width > 0 && display.size.height > 0, "a size")
        testing.expect(t, display.scale > 0 && display.native != null, "a scale and a handle")
        testing.expect(
            t,
            display.work_position.x >= display.position.x
                && display.work_position.y >= display.position.y
                && display.work_position.x + cast[i32](display.work_size.width)
                    <= display.position.x + cast[i32](display.size.width)
                && display.work_position.y + cast[i32](display.work_size.height)
                    <= display.position.y + cast[i32](display.size.height),
            "the work area inside it"
        )
        if i == 0 {
            testing.expect_eq(t, display.position, window.Point.{}, "the primary at the desktop's origin")
            testing.expect(t, display.work_position.y > 0, "its work area under the menu bar")
        }
    }
    win :: opened()
    defer window.close(win)
    events : window.Event[..]
    defer array_free(&events)
    _ = window.message[window.SendObjects]()(
        window.send(window.objc_getClass("NSNotificationCenter"), "defaultCenter"),
        window.sel_registerName("postNotificationName:object:"),
        window.ns_string("NSApplicationDidChangeScreenParametersNotification"),
        window.application()
    )
    polled(win, &events)
    expect_events(t, events, window.Event.[.DisplaysChanged])
    return .Ok
}

moves_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    was :: window.screen_pointer_position()
    testing.require(t, was is_some, "the pointer's somewhere")?
    if !window.set_pointer_position(win, window.Point.{x = 10, y = 20}) {
        return testing.skip(t, "the system won't move the pointer")
    }
    now :: window.screen_pointer_position()
    // Back where the user had it, as an offset from the window
    match was {
        case Some(place) => {
            _ = window.set_pointer_position(win, window.Point.{x = place.x - HOME.x, y = place.y - HOME.y})
        }
        case None => {}
    }
    testing.expect_eq(t, now, window.Point.{x = HOME.x + 10, y = HOME.y + 20}, "at the place in the drawing area")
    return .Ok
}

shapes_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    arrow :: window.cursor_for(.Arrow)
    for index in cast[u8](0)..=cast[u8](window.PointerShape.Hidden) {
        shape :: cast[window.PointerShape](index)
        cursor :: window.cursor_for(shape)
        testing.note(t, "shape %", index)
        testing.expect(t, cursor != null, "a cursor for it")
        testing.expect_eq(t, cursor == arrow, shape == .Arrow, "and one of its own")
        testing.end_note(t)
        window.set_pointer_shape(win, shape)
    }
    return .Ok
}

/** A place in a window's drawing area on the desktop, from its top left in pixels. */
offset_from :: fn(win : ptr[window.Window], x : i32, y : i32) -> window.Point {
    origin :: window.screen_position(win)
    return window.Point.{x = origin.x + x, y = origin.y + y}
}

/** Whether the user's screen is locked, the lock screen over every window. */
screen_is_locked :: fn() -> bool {
    copy :: window.appkit_function("CGSessionCopyCurrentDictionary")
    if copy == null {
        return false
    }
    session :: cast[CopySession](copy)()
    if session == null {
        return true
    }
    defer _ = window.send(session, "release")
    locked :: window.send_object(session, "objectForKey:", window.ns_string("CGSSessionScreenIsLocked"))
    return locked != null && window.give_bool(locked, "boolValue")
}

/**
 * Whether a window, or none, is found at a place, within 5 seconds: the system's told of what's shown, hidden and
 * restyled as win's events are polled, and takes a moment over it.
 */
comes_to_find :: fn(win : ptr[mut window.Window], place : window.Point, expected : ptr[mut window.Window]?) -> bool {
    start :: time.monotonic()
    loop {
        _ = window.poll_events(win)
        if window.window_at(place) == expected {
            return true
        }
    }
    while time.since(start).seconds < 5
    return false
}

finds_windows_at_places #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    style :: window.Style.{topmost = true, decorated = false}
    under :: opened(style)
    defer window.close(under)
    over :: opened(style)
    defer window.close(over)
    center :: offset_from(under, 100, 100)
    testing.expect(t, window.window_at(center) == null, "none where both are hidden")
    if screen_is_locked() {
        return testing.skip(t, "the screen's locked, which covers every window")
    }
    window.show(under, false)
    testing.expect(t, comes_to_find(under, center, under), "the window at its own center")
    window.show(over, false)
    testing.expect(t, comes_to_find(under, center, over), "the one shown over it")
    window.set_style(over, window.Style.{topmost = true, decorated = false, pass_through = true})
    testing.expect(t, comes_to_find(under, center, under), "the one under one the pointer passes through")
    window.set_alpha(under, 0.5)
    testing.expect(t, comes_to_find(under, center, under), "a window half see-through")
    window.set_alpha(under, 0)
    testing.expect(t, comes_to_find(under, center, null), "neither, once the one under's invisible")
    window.set_alpha(under, 1)
    testing.expect(t, comes_to_find(under, center, under), "seen again")
    window.hide(under)
    testing.expect(t, comes_to_find(under, center, null), "neither, once the one under's hidden")
    return .Ok
}

/** The tests of a SimulatedPointer in the context, given it. */
with_simulated_pointer :: fn(t : ptr[mut testing.T], pointer : ptr[mut window.SimulatedPointer]) -> testing.Outcome {
    pointer.position = window.Point.{x = -12345, y = 678}
    testing.expect_eq(t, window.screen_pointer_position(), window.Point.{x = -12345, y = 678}, "where it's set")
    style :: window.Style.{decorated = false}
    under :: opened(style)
    defer window.close(under)
    over :: opened(style)
    defer window.close(over)
    window.set_screen_position(over, offset_from(under, 100, 0))
    both :: offset_from(under, 110, 10)
    testing.expect(t, window.window_at(offset_from(under, 10, 10)) == under, "the hidden window where only it is")
    testing.expect(t, window.window_at(both) == over, "the one opened later where both are")
    testing.expect(t, window.window_at(offset_from(under, -1, 10)) == null, "none left of them")
    size :: window.size(under)
    below :: offset_from(under, 10, cast[i32](size.height))
    testing.expect(t, window.window_at(below) == null, "none just below the drawing area")
    testing.expect(t, window.set_pointer_position(under, window.Point.{x = 3, y = 4}), "moved")
    testing.expect_eq(t, pointer.position, offset_from(under, 3, 4), "to the place in the window")
    window.set_alpha(over, 0)
    testing.expect(t, window.window_at(both) == under, "the one under an invisible one")
    window.set_alpha(over, 1)
    window.set_style(under, window.Style.{decorated = false, topmost = true})
    testing.expect(t, window.window_at(both) == under, "a topmost one over a later one")
    window.set_style(under, style)
    window.set_style(under, window.Style.{decorated = false, owner = over})
    testing.expect(t, window.window_at(both) == under, "one over the window that owns it")
    return .Ok
}

simulates_the_pointer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    pointer :: runtime.new(window.SimulatedPointer)
    defer runtime.free(pointer)
    node := runtime.extension_node(pointer)
    outcome := testing.Outcome.Ok
    push_context simulated (extensions = &node) {
        outcome = with_simulated_pointer(t, pointer)
    }
    return outcome
}

/**
 * As polled, but polling until an event has come, or for 5 seconds: with windows on the screen, AppKit may have nothing
 * to give at first though an event's been posted.
 *
 * @param polling The window polled, and win the one whose events are kept, up to last.
 */
polled_until :: fn(
    polling : ptr[mut window.Window],
    win : ptr[mut window.Window],
    into : ptr[mut window.Event[..]],
    last : window.Event
) {
    kept : window.Event[..]
    defer array_free(&kept)
    array_reset(into)
    start :: time.monotonic()
    loop {
        if polling != win {
            _ = window.poll_events(polling)
        }
        polled(win, &kept)
        for event in kept {
            array_add(into, event)
            if event == last {
                return void
            }
        }
    }
    while time.since(start).seconds < 5
}

passes_the_pointer_capture #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    from :: opened(window.Style.{decorated = false})
    defer window.close(from)
    to :: opened(window.Style.{decorated = false})
    defer window.close(to)
    // Away from HOME, where moves_the_pointer leaves the system's pointer, whose own events a shown window has too
    window.set_screen_position(from, offset_from(from, 800, 500))
    window.set_screen_position(to, offset_from(from, 100, 0))
    window.show(from, false)
    window.show(to, false)
    events : window.Event[..]
    defer array_free(&events)
    testing.expect(t, !window.pass_pointer_capture(from, to), "nothing to pass before a button's held")
    post(mouse_event(from, window.EVENT_LEFT_DOWN, 10, 20))
    polled_until(from, from, &events, .ButtonDown(.Left))
    testing.expect(t, !window.pass_pointer_capture(from, from), "not passed to itself")
    testing.expect(t, window.pass_pointer_capture(from, to), "passed")
    testing.expect(t, !window.pass_pointer_capture(from, to), "not again, as the first hasn't it")
    // Still sent for the first, as AppKit does until the button's up, and still told by the other, from its own corner
    post(mouse_event(from, window.EVENT_LEFT_DRAGGED, 200, 20))
    post(mouse_event(from, window.EVENT_LEFT_UP, 200, 20))
    polled_until(from, to, &events, .ButtonUp(.Left))
    scale :: cast[i32](window.scale(to))
    expect_events(
        t,
        events,
        window.Event.[.PointerMoved(window.Point.{x = 200 * scale - 100, y = 20 * scale}), .ButtonUp(.Left)]
    )
    testing.expect(t, window.captured() == null, "released by the button coming up")
    polled(from, &events)
    testing.expect_eq(t, events.count, 0, "the first has nothing more")
    // Passed to one that closes, it's gone, and what's still sent is the first's
    post(mouse_event(from, window.EVENT_LEFT_DOWN, 10, 20))
    polled_until(from, from, &events, .ButtonDown(.Left))
    third :: opened()
    testing.expect(t, window.pass_pointer_capture(from, third), "passed to a third")
    window.close(third)
    testing.expect(t, window.captured() == null, "which closed")
    post(mouse_event(from, window.EVENT_LEFT_UP, 10, 20))
    polled_until(from, from, &events, .ButtonUp(.Left))
    expect_events(t, events, window.Event.[.ButtonUp(.Left)])
    return .Ok
}

/** The test pattern's width in pixels, its height in rows, and its bytes from a row to the next: 4 pixels past it. */
WIDTH :: 24
HEIGHT :: 16
STRIDE :: 28 * 4

/** The pattern's pixel at a place, 0x00RRGGBB. */
pattern_at :: fn(x : usize, y : usize) -> u32 {
    red :: cast[u32]((x * 5 + y * 11 + 0x40) & 0xFF)
    green :: cast[u32]((y * 29 + 3) & 0xFF)
    blue :: cast[u32]((x * 13 + 7) & 0xFF)
    return (red << 16) | (green << 8) | blue
}

CopySession :: alias fn() -> rawptr #calling_convention(.c) #no_context
GetNumber :: alias fn(image : rawptr) -> usize #calling_convention(.c) #no_context
GetObject :: alias fn(image : rawptr) -> rawptr #calling_convention(.c) #no_context

presents_pixels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    win :: opened()
    defer window.close(win)
    pixels : u8[STRIDE * HEIGHT]
    for y in cast[usize](0)..<HEIGHT {
        for x in cast[usize](0)..<28 {
            colour :: if x < WIDTH { pattern_at(x, y) } else { 0xFFFFFF }
            at :: y * STRIDE + x * 4
            if at + 3 < pixels.count {
                pixels[at] = cast[u8](colour & 0xFF)
                pixels[at + 1] = cast[u8]((colour >> 8) & 0xFF)
                pixels[at + 2] = cast[u8]((colour >> 16) & 0xFF)
                pixels[at + 3] = 0x12
            }
        }
    }
    view : u8[] = pixels
    testing.expect(t, !window.present(win, view, WIDTH, HEIGHT + 1, STRIDE), "nothing for too few pixels")
    testing.expect(t, window.present(win, view, WIDTH, HEIGHT, STRIDE), "drawn")
    // What the window's layer has: an image of exactly its drawing area's pixels
    layer :: window.send(view_of_window(win), "layer")
    image :: window.send(layer, "contents")
    testing.require(t, image != null, "the layer's contents")?
    size :: window.size(win)
    width :: cast[GetNumber](window.appkit_function("CGImageGetWidth"))(image)
    height :: cast[GetNumber](window.appkit_function("CGImageGetHeight"))(image)
    testing.expect_eq(t, width, cast[usize](size.width), "as wide as the window")
    testing.expect_eq(t, height, cast[usize](size.height), "as high")
    testing.expect_eq(t, window.give_double(layer, "contentsScale"), cast[f64](window.scale(win)), "a pixel to a pixel")
    /*
     * Read through NSBitmapImageRep, which reads the image's samples as they are: red, green, blue at each place, the
     * pattern's and black past its edges
     */
    bitmap :: window.send(
        window.send_object(window.send(window.objc_getClass("NSBitmapImageRep"), "alloc"), "initWithCGImage:", image),
        "autorelease"
    )
    GetPixel :: alias fn(
        object : rawptr,
        selector : rawptr,
        into : ptr[mut usize],
        x : int,
        y : int
    ) #calling_convention(.c) #no_context
    for place in window.Point.[
        window.Point.{x = 0, y = 0},
        window.Point.{x = 23, y = 0},
        window.Point.{x = 0, y = 15},
        window.Point.{x = 23, y = 15},
        window.Point.{x = 11, y = 6},
        window.Point.{x = 24, y = 5},
        window.Point.{x = 5, y = 16},
        window.Point.{x = 300, y = 199}
    ] {
        samples : usize[4]
        window.message[GetPixel]()(bitmap, window.sel_registerName("getPixel:atX:y:"), &samples[0], place.x, place.y)
        inside :: place.x < WIDTH && place.y < HEIGHT
        wanted :: if inside { pattern_at(cast[usize](place.x), cast[usize](place.y)) } else { 0 }
        // The ignored byte is first, as the image has it, or left out, as AppKit chooses
        first :: if window.give_int(bitmap, "samplesPerPixel") == 4
            && (window.give_int(bitmap, "bitmapFormat") & 1) != 0 {
            cast[usize](1)
        }
        else {
            0
        }
        got : u32 = 0
        for i in cast[usize](0)..<3 {
            if first + i < samples.count {
                got = (got << 8) | cast[u32](samples[first + i] & 0xFF)
            }
        }
        testing.expect_eq(t, got, wanted, "the pixel")
    }
    return .Ok
}

/** std/window's clipboard, on a pasteboard made for the test and released after, not the user's. */
copies_and_pastes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    pool :: window.objc_autoreleasePoolPush()
    defer window.objc_autoreleasePoolPop(pool)
    testing.require(t, window.load_appkit(), "AppKit")?
    pasteboard :: window.send(window.objc_getClass("NSPasteboard"), "pasteboardWithUniqueName")
    defer _ = window.send(pasteboard, "releaseGlobally")
    testing.expect(t, window.pasteboard_text(pasteboard, context.allocator) is_none, "nothing there")
    for text in string.["Hello", "", "caf\u{E9} \u{1F3B2}\ntwo\tlines", "a"] {
        testing.expect(t, window.set_pasteboard_text(pasteboard, text), "put there")
        got :: window.pasteboard_text(pasteboard, context.allocator)
        testing.expect_eq(t, got, text, "and back")
        match got {
            case Some(back) => {
                if back.count > 0 {
                    runtime.free_array(bit_cast[u8[]](back), context.allocator)
                }
            }
            case None => {}
        }
    }
    return .Ok
}
