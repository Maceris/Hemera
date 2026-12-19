package window

/*
 * The window's API, the same on every system: each system's file gives system_open, system_close, system_pump,
 * system_wait and system_present, and unsupported.hsc gives them where there's no backend yet.
 *
 *     win := window.open(window.Options.{title = "Hello"})?
 *     defer window.close(win)
 *     loop {
 *         for event in window.poll_events(win) {
 *             match event {
 *                 case CloseRequested => return
 *                 case _ => {}
 *             }
 *         }
 *         // draw a frame
 *     }
 */

import runtime from "base:runtime"

/** How a window's opened. */
Options :: struct {
    /** Its title, UTF-8, shown in its title bar. */
    title : string,
    /** Its drawing area's width, in pixels at 100% scale: on a display scaled to 150%, it's 1.5 times as many. */
    width : u32 = 1280,
    /** Its drawing area's height, the same way. */
    height : u32 = 720,
    /** Whether the user can resize and maximize it. */
    resizable : bool = true,
    /** Whether it's shown once it's opened; a hidden one still gets events posted to it, as tests do. */
    visible : bool = true,
}

/** A size in pixels. */
Size :: struct {
    width : u32,
    height : u32,
}

/** Why a window didn't open. */
WindowError :: union {
    /** There's no window on this system, or no backend for it yet. */
    Unsupported,
    /** Memory ran out. */
    OutOfMemory,
    /** The system refused, with its own error code (on Windows, GetLastError's). */
    System(u32),
}

/**
 * A window's native handles, for a graphics API to make its surface from (on Vulkan, vkCreateWin32SurfaceKHR), or for
 * calls this package doesn't make.
 */
NativeHandle :: union {
    /** No window. */
    None,
    /** A Win32 window: the module that made it (HINSTANCE) and the window (HWND). */
    Win32(Win32Handle),
}

/** A Win32 window's handles. */
Win32Handle :: struct {
    /** The module whose window class it is, the program's own (HINSTANCE). */
    instance : rawptr,
    /** The window (HWND). */
    window : rawptr,
}

/**
 * A key, by what the keyboard's layout makes it: on a French layout the key right of Tab is A, not Q. Keys without a
 * name here are Unknown.
 */
Key :: enum #backed_by(u8) {
    Unknown   = 0,
    A         = 1,
    B         = 2,
    C         = 3,
    D         = 4,
    E         = 5,
    F         = 6,
    G         = 7,
    H         = 8,
    I         = 9,
    J         = 10,
    K         = 11,
    L         = 12,
    M         = 13,
    N         = 14,
    O         = 15,
    P         = 16,
    Q         = 17,
    R         = 18,
    S         = 19,
    T         = 20,
    U         = 21,
    V         = 22,
    W         = 23,
    X         = 24,
    Y         = 25,
    Z         = 26,
    Digit0    = 27,
    Digit1    = 28,
    Digit2    = 29,
    Digit3    = 30,
    Digit4    = 31,
    Digit5    = 32,
    Digit6    = 33,
    Digit7    = 34,
    Digit8    = 35,
    Digit9    = 36,
    F1        = 37,
    F2        = 38,
    F3        = 39,
    F4        = 40,
    F5        = 41,
    F6        = 42,
    F7        = 43,
    F8        = 44,
    F9        = 45,
    F10       = 46,
    F11       = 47,
    F12       = 48,
    Left      = 49,
    Right     = 50,
    Up        = 51,
    Down      = 52,
    Enter     = 53,
    Escape    = 54,
    Space     = 55,
    Tab       = 56,
    Backspace = 57,
    Delete    = 58,
    Insert    = 59,
    Home      = 60,
    End       = 61,
    PageUp    = 62,
    PageDown  = 63,
    /** Either Shift. */
    Shift = 64,
    /** Either Control. */
    Control = 65,
    /** Either Alt (Option on a Mac). */
    Alt = 66,
    /** Either Windows key (Command on a Mac). */
    Super = 67,
}

/** The modifier keys held as a key went down. */
Modifiers :: struct {
    shift   : bool,
    control : bool,
    alt     : bool,
    super   : bool,
}

/** A key going down, or repeating while it's held. */
KeyPress :: struct {
    key : Key,
    /** Whether it's the system repeating a key held down, rather than a new press. */
    repeat : bool,
    modifiers : Modifiers,
}

/** A pointer's button. */
Button :: enum #backed_by(u8) {
    Left = 1,
    Right = 2,
    Middle = 3,
    /** The first side button, usually back. */
    Back = 4,
    /** The second side button, usually forward. */
    Forward = 5,
}

/** A place in the window's drawing area, in pixels from its top left; outside it while a button's held. */
Point :: struct {
    x : i32,
    y : i32,
}

/** Something that happened to a window, in the order it happened. */
Event :: union {
    /** The drawing area's size changed, not to nothing: a swapchain is made again at the new size. */
    Resized(Size),
    /** It was minimized, so there's nothing to draw until it's Restored. */
    Minimized,
    /** It came back from being minimized, at its size before. */
    Restored,
    /** The user asked to close it (its close button, Alt+F4); it stays open until it's closed. */
    CloseRequested,
    /** It became the window keys go to. */
    FocusGained,
    /** It stopped being the window keys go to: keys held are let go of without a KeyUp. */
    FocusLost,
    /** A key went down, or repeated. */
    KeyDown(KeyPress),
    /** A key came up. */
    KeyUp(Key),
    /** A character was typed, as a Unicode code point: printable ones only, never a control character. */
    Text(u32),
    /** The pointer moved within the drawing area, or anywhere while a button's held. */
    PointerMoved(Point),
    /** A button went down. */
    ButtonDown(Button),
    /** A button came up. */
    ButtonUp(Button),
    /** The wheel turned, in notches, positive away from the user; touchpads give fractions of one. */
    Wheel(f32),
    /** The display's scale changed, as when the window moves to another display: 1 is 100%, 1.5 150%. */
    ScaleChanged(f32),
}

/**
 * An open window: its events since they were last read, and what's known of its state.
 *
 * It's made by open, and only used through this package's functions until close. One thread uses it, the one that
 * opened it, since a window's events go to the thread that made it.
 */
Window :: struct {
    /** The native window. */
    native : NativeHandle,
    /** Where the window and its events' memory come from, as open was given. */
    allocator : runtime.Allocator,
    /**
     * Its events, oldest first, growing with its allocator: the first returned of them those the last poll_events or
     * wait_events gave, and the rest those since, which the system's callbacks may add outside either.
     */
    events : Event[..],
    /** How many of events the last poll_events or wait_events gave, which the next drops. */
    returned : usize,
    /** The drawing area's size, the last that's not nothing. */
    size : Size,
    /** The display's scale, 1 for 100%. */
    scale : f32,
    /** Whether it's minimized. */
    minimized : bool,
    /** The first half of a character typed as a UTF-16 surrogate pair, until its second comes; 0 when there's none. */
    high_surrogate : u16,
    /** Which buttons are held, a bit for each by its Button value, so the pointer's captured while any is. */
    buttons_held : u8,
}

/**
 * Open a window, focused, and shown unless options say not to.
 *
 * @param options How: its title and size.
 * @param allocator Where the window and its events come from, until close.
 * @return The window, which close closes; or why it couldn't open.
 */
open :: fn(options : Options, allocator := context.allocator) -> Result[ptr[mut Window], WindowError] {
    made, error :: runtime.new_aligned(Window, align_of(Window), allocator)
    if error is_some {
        return .Error(.OutOfMemory)
    }
    window :: made
    window.allocator = allocator
    // The events grow from it too, not from the context of whatever call the system's callbacks come inside
    runtime.resizable(&window.events).allocator = allocator
    window.scale = 1
    match system_open(window, options) {
        case Some(failed) => {
            runtime.array_free(&window.events)
            runtime.free(window, allocator)
            return .Error(failed)
        }
        case None => return .Ok(window)
    }
}

/**
 * Close a window, and give back its memory.
 *
 * @param window What open gave, which mustn't be used after.
 */
close :: fn(window : ptr[mut Window]) {
    system_close(window)
    allocator :: window.allocator
    runtime.array_free(&window.events)
    runtime.free(window, allocator)
}

/**
 * Read a window's events since the last call, without waiting for any.
 *
 * Call it once a frame. While the user drags the window's border or title bar, Windows runs its own loop, and this
 * returns once they let go, with the events from meanwhile.
 *
 * @param window The window.
 * @return The events, oldest first; good until the next poll_events or wait_events.
 */
poll_events :: fn(window : ptr[mut Window]) -> Event[] {
    drop_returned(window)
    system_pump(window)
    window.returned = window.events.count
    return window.events
}

/**
 * Read a window's events since the last call, waiting until there's at least one: for while it's minimized, with
 * nothing to draw.
 *
 * @param window The window.
 * @return The events, oldest first, at least one; good until the next poll_events or wait_events.
 */
wait_events :: fn(window : ptr[mut Window]) -> Event[] {
    drop_returned(window)
    system_pump(window)
    loop {
        system_wait()
        system_pump(window)
    }
    while window.events.count == 0
    window.returned = window.events.count
    return window.events
}

/**
 * Drop the events the last poll_events or wait_events gave, keeping those since.
 *
 * @param window The window.
 */
drop_returned :: fn(window : ptr[mut Window]) {
    if window.returned <= window.events.count {
        runtime.array_remove_range(&window.events, 0, window.returned)
    }
    window.returned = 0
}

/**
 * Give a window's drawing area's size.
 *
 * @param window The window.
 * @return Its size in pixels, as last Resized; while it's minimized, its size before.
 */
size :: fn(window : ptr[Window]) -> Size {
    return window.size
}

/**
 * Give a window's display's scale.
 *
 * @param window The window.
 * @return 1 for 100%, 1.5 for 150%.
 */
scale :: fn(window : ptr[Window]) -> f32 {
    return window.scale
}

/**
 * Tell whether a window's minimized, with nothing to draw.
 *
 * @param window The window.
 * @return True from its Minimized until its Restored.
 */
is_minimized :: fn(window : ptr[Window]) -> bool {
    return window.minimized
}

/**
 * Give a window's native handles, for a graphics API to draw into it.
 *
 * @param window The window.
 * @return Its handles, good until it's closed.
 */
native_handle :: fn(window : ptr[Window]) -> NativeHandle {
    return window.native
}

/**
 * Show pixels in a window's drawing area, as a program without a graphics API does each frame: drawn at their size,
 * one pixel to a pixel of the display and not scaled, with their top left at the drawing area's; what's past their
 * right or bottom edge is made black, and what's past the drawing area's isn't shown. They're copied before it returns,
 * and stay shown until the next present, or until the window's resized or minimized, which may leave the area as the
 * system makes it: present again after a Resized or Restored. To fill the whole area, draw at its size.
 *
 * @param window The window, from open; while it's minimized, or hidden, nothing's seen, but it still returns true.
 * @param pixels The pixels, a row of them after another, top row first: each 4 bytes, blue, green, red, then a fourth
 *     that's ignored, so they're shown opaque. Read only, and not kept. At least stride × height bytes.
 * @param width How many pixels across, at most 2³¹ - 1.
 * @param height How many rows, at most 2³¹ - 1.
 * @param stride How many bytes from a row's start to the next's: at least width × 4, a multiple of 4, and at most
 *     (2³¹ - 1) × 4.
 * @return Whether they were shown: false, leaving the window as it was, for a width or height of 0, a stride or pixels
 *     too small or too large as above, a system std/window has no backend on (where open has failed), or the system
 *     refusing to draw.
 */
present :: fn(window : ptr[mut Window], pixels : u8[], width : u32, height : u32, stride : usize) -> bool {
    LARGEST :: cast[u32](0x7FFFFFFF)
    if width == 0 || height == 0 || width > LARGEST || height > LARGEST {
        return false
    }
    if stride % 4 != 0 || stride / 4 < cast[usize](width) || stride / 4 > cast[usize](LARGEST) {
        return false
    }
    // stride × height bytes, without the product overflowing
    if pixels.count / stride < cast[usize](height) {
        return false
    }
    return system_present(window, pixels, width, height, stride)
}

/**
 * Add an event to a window's.
 *
 * @param window The window.
 * @param event What happened.
 */
add_event :: fn(window : ptr[mut Window], event : Event) {
    runtime.array_add(&window.events, event)
}
