package window

/*
 * The window's API, the same on every system: each system's file gives system_open, system_close, system_pump,
 * system_wait, system_present, system_set_pointer_shape, system_set_pointer_position, system_pass_pointer_capture, and
 * the system_ functions of a program's own windows below (system_screen_position to system_simulated_window_at), and
 * unsupported.hsc gives them where there's no backend yet.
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
    /**
     * Where its drawing area's top left goes on the desktop, in pixels (see screen_position); None for where the
     * system puts a new window, which on Windows is (0, 0) for one that isn't decorated, on macOS the screen's
     * middle, and on Linux wherever the window manager likes.
     */
    position : Point? = null,
    /** How it looks, and where it stands among the other windows: set_style changes it later. */
    style : Style = Style.{},
    /**
     * Whether showing it, once it's opened or by show, makes it the window keys go to. A tooltip or a popup another
     * window owns isn't, so its owner keeps the keys.
     */
    focus_on_show : bool = true,
}

/**
 * How a window looks, and where it stands among the others: what a program that makes windows of its own, like a
 * toolbox torn out of its main window, chooses for each. Changed after it's open with set_style.
 */
Style :: struct {
    /** Whether it has a title bar and border; without, its whole area is its drawing area. */
    decorated : bool = true,
    /**
     * Whether it's on the taskbar, with a button of its own; on macOS, in the menu's list of windows, and whether
     * showing it puts the program in the Dock.
     */
    taskbar : bool = true,
    /** Whether it stays above windows that aren't, even when another has the keys. */
    topmost : bool = false,
    /** Whether a click activates it, giving it the keys; false keeps them where they were. */
    focus_on_click : bool = true,
    /**
     * Whether the pointer's events go through it, to whatever's under it: for a window only shown, like a drag's
     * preview.
     */
    pass_through : bool = false,
    /**
     * The window that owns it: it's always above its owner, and minimized, restored and closed with it. None for a
     * window on its own. The owner mustn't be closed first.
     */
    owner : ptr[Window]? = null,
}

/** A display, as monitors gives it, in the desktop's pixels (see screen_position). */
Monitor :: struct {
    /** Its top left on the desktop: the primary display's is (0, 0), and others' can be negative. */
    position : Point,
    /** Its whole size. */
    size : Size,
    /** Where windows go without covering the taskbar and docked bars: its top left. */
    work_position : Point,
    /** That area's size. */
    work_size : Size,
    /** Its scale, as Window's: 1 for 100%. */
    scale : f32,
    /** Whether it's the primary display. */
    primary : bool,
    /**
     * The system's handle for it, good until the displays change: on Windows, an HMONITOR; on macOS, an NSScreen; on
     * Linux, its first RandR output's number, null when it has none.
     */
    native : rawptr,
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
    /**
     * The system refused, with its own error code: on Windows, GetLastError's; on macOS, ERROR_NOT_FIRST_THREAD or
     * ERROR_APPKIT; on Linux, ERROR_NO_DISPLAY when there's no X server to be found, ERROR_REFUSED when it won't have
     * the program, or ERROR_NO_VISUAL when it has no plain 24-bit colour.
     */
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
    /** An AppKit window, on macOS: its NSWindow and its content view. */
    AppKit(AppKitHandle),
    /** An X11 window, on Linux: its number, which is the X server's own, so any connection to it can use it. */
    X11(X11Handle),
}

/** A Win32 window's handles. */
Win32Handle :: struct {
    /** The module whose window class it is, the program's own (HINSTANCE). */
    instance : rawptr,
    /** The window (HWND). */
    window : rawptr,
}

/**
 * An X11 window's numbers. This package speaks to the server itself, so there's no Display or xcb_connection_t of its:
 * a graphics API is given one the program opens, to the same display (DISPLAY's).
 */
X11Handle :: struct {
    /** The window (Window, or xcb_window_t), good until it's closed. */
    window : u32,
    /** Its visual's id (VisualID): 8 bits each of blue, green and red, and 8 that are ignored. */
    visual : u32,
}

/** An AppKit window's objects, both good until it's closed. */
AppKitHandle :: struct {
    /** The NSWindow, which is its own delegate. */
    window : rawptr,
    /** Its content view, an NSView whose layer present draws in. */
    view : rawptr,
}

/**
 * A key, by what the keyboard's layout makes it: on a French layout the key right of Tab is A, not Q. The punctuation
 * keys the layout doesn't name a key for, from Apostrophe to IntlBackslash, are by where they are instead: each is
 * named for what it types on a US layout, wherever the layout moves that. Keys without a name here are Unknown.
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
    /** The left Shift; Modifiers.shift says whether either is held. */
    LeftShift = 64,
    /** The left Control. */
    LeftControl = 65,
    /** The left Alt (Option on a Mac). */
    LeftAlt = 66,
    /** The left Windows key (Command on a Mac). */
    LeftSuper = 67,
    /** The right Shift. */
    RightShift = 68,
    /** The right Control. */
    RightControl = 69,
    /** The right Alt, AltGr on layouts that have it: there, Windows sends a LeftControl with it. */
    RightAlt = 70,
    /** The right Windows key (Command on a Mac). */
    RightSuper = 71,
    /**
     * The keypad's digits, whichever Num Lock says: with it off, Windows gives them as Insert, End, Down... instead.
     */
    Keypad0 = 72,
    Keypad1 = 73,
    Keypad2 = 74,
    Keypad3 = 75,
    Keypad4 = 76,
    Keypad5 = 77,
    Keypad6 = 78,
    Keypad7 = 79,
    Keypad8 = 80,
    Keypad9 = 81,
    /** The keypad's decimal point, whichever character the layout types with it. */
    KeypadDecimal = 82,
    /** The keypad's /. */
    KeypadDivide = 83,
    /** The keypad's *. */
    KeypadMultiply = 84,
    /** The keypad's -. */
    KeypadSubtract = 85,
    /** The keypad's +. */
    KeypadAdd = 86,
    /** The keypad's Enter, apart from Enter. */
    KeypadEnter = 87,
    /** The keypad's =, which a Mac's keypad has; Windows never gives it. */
    KeypadEqual = 88,
    /** ' on a US layout. */
    Apostrophe = 89,
    /** , on a US layout. */
    Comma = 90,
    /** - on a US layout, right of 0. */
    Minus = 91,
    /** . on a US layout. */
    Period = 92,
    /** / on a US layout. */
    Slash = 93,
    /** ; on a US layout. */
    Semicolon = 94,
    /** = on a US layout, right of -. */
    Equal = 95,
    /** [ on a US layout. */
    LeftBracket = 96,
    /** ] on a US layout. */
    RightBracket = 97,
    /** \ on a US layout, above Enter. */
    Backslash = 98,
    /** ` on a US layout, left of 1. */
    GraveAccent = 99,
    /** The key between the left Shift and Z that ISO keyboards have, and US ones don't. */
    IntlBackslash = 100,
    CapsLock      = 101,
    NumLock       = 102,
    ScrollLock    = 103,
    /** Print Screen: Windows sends only its going up, so its KeyDown comes just before its KeyUp. */
    PrintScreen = 104,
    Pause = 105,
    /** The menu or application key, right of the right Windows key. */
    Menu = 106,
    F13  = 107,
    F14  = 108,
    F15  = 109,
    F16  = 110,
    F17  = 111,
    F18  = 112,
    F19  = 113,
    F20  = 114,
    F21  = 115,
    F22  = 116,
    F23  = 117,
    F24  = 118,
}

/** The modifier keys held as a key went down, either side of each. */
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

/**
 * A place in pixels: in an event or a window function, from the window's drawing area's top left (outside it while a
 * button's held); in a screen one, on the desktop, from the primary display's top left.
 */
Point :: struct {
    x : i32,
    y : i32,
}

/**
 * A pointer the program moves itself, in place of the system's: with post_event, it gives the program's windows input
 * in the background, without the user's pointer, the foreground, or the windows being shown, as a test or a script
 * driving the program does. It's a context extension (docs/multitasking.md), so it's in effect in the scope it's pushed
 * for, and in the threads and fibers started there, and nowhere else:
 *
 *     pointer :: runtime.new(window.SimulatedPointer) // a context's data can't point into the stack
 *     defer runtime.free(pointer)
 *     node := runtime.extension_node(pointer)
 *     push_context simulated (extensions = &node) {
 *         pointer.position = window.Point.{x = 300, y = 200}
 *         window.post_event(win, .PointerMoved(window.Point.{x = 300 - origin.x, y = 200 - origin.y}))
 *         // poll_events(win) gives the PointerMoved, and window_at(300, 200) answers from the program's windows
 *     }
 *
 * While it's in effect, screen_pointer_position gives its position, set_pointer_position moves it and not the
 * system's, and window_at answers from the program's own windows, not the system's (see each). It's moved only by the
 * program setting position or calling set_pointer_position: the windows' events, posted or real, don't move it, and
 * setting it adds no event, so the program posts what its windows should hear of it.
 */
SimulatedPointer :: struct {
    /**
     * Where it is, in the desktop's pixels (see screen_position), anywhere, on a display or not; None for nowhere, as
     * when the system won't say where its pointer is.
     */
    position : Point?,
}

/** The pointer's shape while it's over a window's drawing area, as the system draws it. */
PointerShape :: enum #backed_by(u8) {
    /** The usual arrow. */
    Arrow = 0,
    /** An I-beam, for text that can be typed into or selected. */
    Text = 1,
    /** Arrows four ways, for moving something. */
    ResizeAll = 2,
    /** Arrows up and down, for a top or bottom edge. */
    ResizeNS = 3,
    /** Arrows left and right, for a left or right edge. */
    ResizeEW = 4,
    /** Arrows to the top right and bottom left, for those corners. */
    ResizeNESW = 5,
    /** Arrows to the top left and bottom right, for those corners. */
    ResizeNWSE = 6,
    /** A pointing hand, for a link. */
    Hand = 7,
    /** Busy, with nothing to be done until it's not. */
    Wait = 8,
    /** Busy, but still taking input: an arrow with a wait sign. */
    Progress = 9,
    /** A slashed circle, for what can't be done here. */
    NotAllowed = 10,
    /** None: the pointer isn't drawn, as when the program draws its own. */
    Hidden = 11,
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
    /**
     * The pointer left the drawing area, for its border, another window or nowhere: once, until a PointerMoved says
     * it's back. While a button's held it comes only once they're all let go of, if the pointer's outside then.
     */
    PointerLeft,
    /** A button went down. */
    ButtonDown(Button),
    /** A button came up. */
    ButtonUp(Button),
    /** The wheel turned, in notches, positive away from the user; touchpads give fractions of one. */
    Wheel(f32),
    /**
     * The wheel tilted sideways, or a touchpad scrolled sideways: in notches as Wheel's, positive to the right, as a
     * page scrolled to see what's right of it.
     */
    HorizontalWheel(f32),
    /** The display's scale changed, as when the window moves to another display: 1 is 100%, 1.5 150%. */
    ScaleChanged(f32),
    /**
     * The window moved, by the user or the system, not by the program (open, set_screen_position, set_size or
     * set_style): its drawing area's new top left on the desktop, as screen_position gives it. Not while it's
     * minimized: minimizing and restoring it don't move it.
     */
    Moved(Point),
    /**
     * The displays may have changed, one added, taken away, moved or rescaled, or its work area changed: monitors gives
     * them anew. It also comes when the window's scale changes, with ScaleChanged, as it does when the window moves to
     * a display of another scale, though no display changed.
     */
    DisplaysChanged,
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
     * wait_events gave, and the rest those since, which the system's callbacks and post_event may add outside either.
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
    /** Whether the pointer's in the drawing area as far as is known: from a PointerMoved until a PointerLeft. */
    pointer_inside : bool,
    /** The pointer's shape over the drawing area, as set_pointer_shape last set it; Arrow until it's called. */
    pointer_shape : PointerShape,
    /**
     * Which modifier keys are held that the system can let go of without a message (on Windows, the first Shift let go
     * of while both are held, and the Windows keys), as their KeyDowns said: a bit for each, as the system's backend
     * numbers them, so a pump that finds one up gives its KeyUp.
     */
    modifiers_held : u8,
    /** Whether the user can resize and maximize it, as Options said: set_style keeps it when decorations come back. */
    resizable : bool,
    /**
     * How it looks, and where it stands, as Options or set_style last said; but its owner, which only the system
     * keeps, is always None here.
     */
    style : Style,
    /**
     * Its drawing area's top left on the desktop, the last known while it wasn't minimized: what screen_position gives
     * while it is, and what a Moved is told from.
     */
    position : Point,
    /** Whether it had a FocusGained since its last FocusLost: is_focused asks the system too whether it's in front. */
    focused : bool,
    /** Whether the program is moving it itself, so its moves aren't Moved events. */
    moving : bool,
}

/**
 * Open a window, shown unless options say not to, and focused if they say it's shown and focused on showing.
 *
 * @param options How: its title, size, place and style; an owner in its style must be open.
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
 * Call it once a frame. While the user drags the window's border or title bar, the system runs its own loop, and this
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
 * Add an event to a window's, as if it had happened to it: the next poll_events or wait_events gives it, after the
 * events already waiting and before those the system adds after, so whatever the program does with its events runs
 * on it as on a real one. With a SimulatedPointer, it's how a test or a script gives a program input in the
 * background.
 *
 * It's given as it is: nothing std/window keeps of the window changes for it, which stays what the system says. A
 * posted Resized doesn't resize the window (size gives its own), a Moved doesn't move it, Minimized, Restored and
 * ScaleChanged don't change is_minimized or scale, FocusGained doesn't give it the keys (is_focused stays as the
 * system has it), a ButtonDown doesn't capture the pointer (pass_pointer_capture has none to pass), a KeyDown of a
 * Shift or Windows key gets no KeyUp made for it, and a PointerMoved or PointerLeft doesn't move the pointer, the
 * system's or a SimulatedPointer. To change those, call what changes them (set_size, set_screen_position, focus,
 * a SimulatedPointer's position) and post what the program should hear of it.
 *
 * @param window The window, from the thread that opened it, as always; on a system std/window has no backend on, a
 *     Window made otherwise (none opens there), whose poll_events gives what's posted.
 * @param event The event, copied: any Event, even one the system wouldn't give, like a PointerMoved far outside the
 *     window while no button's held. The window's events grow from its allocator, as for the system's; running out of
 *     memory ends the program, as it does for theirs.
 */
post_event :: fn(window : ptr[mut Window], event : Event) {
    add_event(window, event)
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
 * @return Its size in the display's own pixels, not scaled (unlike Options' width and height, which are at 100%), as
 *     last Resized; while it's minimized, its size before.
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
 * Give a window's native handles, for a graphics API to draw into it. Vulkan's surfaces are made on a window with
 * vendor:vulkan/window. Once a graphics API draws into it, present mustn't be used.
 *
 * @param window The window.
 * @return Its handles, good until it's closed.
 */
native_handle :: fn(window : ptr[Window]) -> NativeHandle {
    return window.native
}

/**
 * Set the pointer's shape over a window's drawing area: it changes at once if the pointer's there, and whenever it
 * comes back in, until it's set again. Over the window's border and title bar it's the system's, as it always is.
 *
 * @param window The window, from open; on a system std/window has no backend on, nothing changes.
 * @param shape The shape; Hidden for none drawn.
 */
set_pointer_shape :: fn(window : ptr[mut Window], shape : PointerShape) {
    window.pointer_shape = shape
    system_set_pointer_shape(window)
}

/**
 * Move the pointer to a place in a window's drawing area, as a keyboard-driven interface does to follow what it's
 * moved to. Nothing's added to the window's events for the move itself, but the system may say it moved, as a
 * PointerMoved, like any other.
 *
 * With a SimulatedPointer in effect, it's moved instead, and the system's stays where it is: to the window's
 * screen_position plus point, wherever that is, even off every display; no event comes of it.
 *
 * @param window The window, from open.
 * @param point Where, in pixels from the drawing area's top left; outside it, the pointer goes there, outside the
 *     window, as far as the displays reach, and no further.
 * @return Whether it moved: false on a system std/window has no backend on, or when the system refuses, as Windows
 *     does while another desktop, like the lock screen, has the input; always true for a SimulatedPointer. On a
 *     Wayland desktop, X11's programs can't move the pointer the user sees, though this gives true.
 */
set_pointer_position :: fn(window : ptr[mut Window], point : Point) -> bool {
    match runtime.get_extension(SimulatedPointer) {
        case Some(simulated) => {
            origin :: screen_position(window)
            moved :: cast[ptr[mut SimulatedPointer]](simulated)
            moved.position = Point.{x = origin.x + point.x, y = origin.y + point.y}
            return true
        }
        case None => return system_set_pointer_position(window, point)
    }
}

/**
 * Pass the pointer's capture from one window to another, as a program does when the window a drag started in is about
 * to close before the drag ends. A window captures the pointer while a button that went down in it is held: the
 * pointer's moves, and the buttons coming up, go to it wherever the pointer is, until they're all let go of. Passed
 * on, they go to the other window instead, as if the buttons had gone down in it: the PointerMoveds and ButtonUps
 * until they're let go of are its events, and none are the first window's.
 *
 * @param from The window that may have the capture.
 * @param to The window to have it, open, and not from.
 * @return Whether it was passed: false, changing nothing, when from hasn't the capture (no button that went down in it
 *     is held, or the system took the capture away, as Windows does when another window takes it), when to is from,
 *     and on a system std/window has no backend on.
 */
pass_pointer_capture :: fn(from : ptr[mut Window], to : ptr[mut Window]) -> bool {
    return system_pass_pointer_capture(from, to)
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

/*
 * A program's own windows, as a docking interface makes them: where they are on the desktop, their size, title, style
 * and focus, the displays they can go on, and which window's under the pointer. On a system std/window has no backend
 * on, no window opens, so those taking one aren't reached; the others give nothing.
 */

/**
 * Give where a window's drawing area is on the desktop.
 *
 * @param window The window.
 * @return Its top left, in the desktop's pixels: from the primary display's top left, and negative left of or above
 *     it. While it's minimized, where it was before.
 */
screen_position :: fn(window : ptr[Window]) -> Point {
    return system_screen_position(window)
}

/**
 * Move a window, so its drawing area's top left is at a place on the desktop. No Moved event's added for it. Moved
 * onto a display of another scale, it gets a ScaleChanged, and the system resizes it for that scale (a Resized
 * follows), which may shift it from the place asked for: set_screen_position again after it to be sure.
 *
 * @param window The window.
 * @param point Where, in the desktop's pixels, as screen_position gives them; off every display, it's still moved.
 */
set_screen_position :: fn(window : ptr[mut Window], point : Point) {
    system_set_screen_position(window, point)
}

/**
 * Resize a window's drawing area, keeping its top left where it is. A Resized event follows, as for the user's,
 * unless the size is what it was (or the system kept it so).
 *
 * @param window The window.
 * @param size Its new size in the display's own pixels, as size gives it (not at 100%, as Options' are), at least 1 by
 *     1 (0 is taken as 1); the system may keep it within limits of its own: on Windows, a decorated window is at least
 *     as wide as its title bar's buttons need, and no window is much larger than the desktop.
 */
set_size :: fn(window : ptr[mut Window], size : Size) {
    system_set_size(window, Size.{width = max(size.width, 1), height = max(size.height, 1)})
}

/**
 * Change a window's title.
 *
 * @param window The window.
 * @param title The title, UTF-8, only read; a window without decorations still has it, for the taskbar. Bytes that
 *     aren't UTF-8 show as U+FFFD; a title the memory can't be had for leaves the one before.
 */
set_title :: fn(window : ptr[mut Window], title : string) {
    system_set_title(window, title)
}

/**
 * Change how a window looks and where it stands, as Options' style is when it's opened. Its drawing area keeps its
 * place on the desktop and its size, so the window's frame moves around it as decorations come or go. A hidden window
 * stays hidden, and a minimized one minimized. Windows refuses to make a window topmost while another program is in
 * front, as it refuses focus: a window opened topmost always is, and one made not topmost always stops being. On Linux
 * the window manager can refuse decorations, being topmost and leaving the taskbar, and does what it does a moment
 * later.
 *
 * @param window The window.
 * @param style The new style; an owner in it must be open, and not the window itself.
 */
set_style :: fn(window : ptr[mut Window], style : Style) {
    system_set_style(window, style)
    window.style = unowned(style)
}

/**
 * Show a hidden window, above the program's other windows that aren't topmost.
 *
 * @param window The window; one already shown stays as it is.
 * @param focus Whether it's made the window keys go to, as Options' focus_on_show; even then, the system may refuse,
 *     as focus says. Without the keys, a window with an owner is shown without moving its owner; with them, Windows
 *     brings the owner up just below it, as it does whenever an owned window becomes the one keys go to.
 */
show :: fn(window : ptr[mut Window], focus : bool) {
    system_show(window, focus)
}

/**
 * Hide a window, which stays open, and gets events posted to it, until it's shown again. If it had the keys, a
 * FocusLost follows.
 *
 * @param window The window; one already hidden stays as it is.
 */
hide :: fn(window : ptr[mut Window]) {
    system_hide(window)
}

/**
 * Make a window the one keys go to, bringing it to the front: a FocusGained follows, and a FocusLost for the one that
 * had them, if it's the program's.
 *
 * @param window The window, shown.
 * @return Whether it has them now: false when the system refuses, as Windows does when another program's in front and
 *     the user's busy with it, or a Linux window manager does for its own reasons, and for a hidden window. On Linux it
 *     waits for up to half a second for the answer.
 */
focus :: fn(window : ptr[mut Window]) -> bool {
    return system_focus(window)
}

/**
 * Tell whether a window is the one keys go to.
 *
 * @param window The window.
 * @return Whether it has them: from its FocusGained until its FocusLost, and while it's the system's foreground
 *     window. Windows can give a FocusGained to a window of a program that isn't in front, as when it's shown, while
 *     the keys still go to the program that is: then this is false until the program comes to the front.
 */
is_focused :: fn(window : ptr[Window]) -> bool {
    return window.focused && system_is_foreground(window)
}

/**
 * Make a window see-through, all of it alike.
 *
 * @param window The window.
 * @param alpha How opaque: 1 for not at all see-through, 0 for invisible; clamped to between them, and NaN taken as
 *     1. The system keeps it in 256 steps, and one that rounds to 0 leaves the window invisible to the pointer too,
 *     which goes through it to what's under it, as through a pass_through window.
 */
set_alpha :: fn(window : ptr[mut Window], alpha : f32) {
    clamped :: if alpha >= 1 || alpha != alpha { cast[f32](1) } else if alpha <= 0 { cast[f32](0) } else { alpha }
    system_set_alpha(window, clamped)
}

/**
 * List the displays.
 *
 * @param allocator Where the list comes from.
 * @return Each display, the primary one first, in a new array from allocator that the caller frees; empty on a system
 *     std/window has no backend on, or when allocating fails. A display the system gives no scale for (on Windows,
 *     a virtual one some accessibility tools make) is left out.
 */
monitors :: fn(allocator := context.allocator) -> Monitor[..] {
    return system_monitors(allocator)
}

/**
 * Give where the pointer is on the desktop, wherever it is, over the program's windows or not.
 *
 * @return Its place, in the desktop's pixels; None on a system std/window has no backend on, or when the system won't
 *     say, as Windows won't while another desktop, like the lock screen, has the input. With a SimulatedPointer in
 *     effect, its position instead, on any system, None included.
 */
screen_pointer_position :: fn() -> Point? {
    match runtime.get_extension(SimulatedPointer) {
        case Some(simulated) => return simulated.position
        case None => return system_screen_pointer_position()
    }
}

/**
 * Find which of the program's windows is under a place on the desktop, as the pointer at it would be over: the
 * topmost there, past any whose style is pass_through. Hidden windows, and invisible ones (alpha 0), are passed over
 * too. On macOS a window just shown is found a moment after the next poll_events, which tells the system of it.
 *
 * With a SimulatedPointer in effect, the answer is from the program's own windows instead of what the system's
 * pointer would hit, so windows that aren't shown, or are covered by another program's, still take input: the topmost
 * of this thread's open windows whose drawing area (not its frame), as screen_position and size give them, holds the
 * place, by their order on the desktop as the system keeps it (a window opened, shown or focused goes above the
 * program's others but the topmost, and an owned window is above its owner), past those that are pass_through,
 * invisible (alpha 0) or minimized. Hidden windows count, so a test's windows can stay hidden.
 *
 * @param point The place, in the desktop's pixels.
 * @return The window, opened by this thread; None when the place is over another program's window (or another
 *     thread's), the desktop, or nothing (with a SimulatedPointer, over none of this thread's windows), and on a
 *     system std/window has no backend on.
 */
window_at :: fn(point : Point) -> ptr[mut Window]? {
    if runtime.get_extension(SimulatedPointer) is_some {
        return system_simulated_window_at(point)
    }
    return system_window_at(point)
}

/**
 * Give a style without its owner, as Window keeps it.
 *
 * @param style The style.
 * @return The same, with owner None.
 */
unowned :: fn(style : Style) -> Style {
    return Style.{
        decorated = style.decorated,
        taskbar = style.taskbar,
        topmost = style.topmost,
        focus_on_click = style.focus_on_click,
        pass_through = style.pass_through,
    }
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

// What the systems' backends share

/**
 * Give a button's bit in Window.buttons_held.
 *
 * @param button The button.
 * @return Its bit, by its value.
 */
button_bit :: fn(button : Button) -> u8 {
    return cast[u8](1) << cast[u8](button)
}

/**
 * Handle a UTF-16 unit that was typed: a Text event for a printable character, once both halves of a surrogate pair
 * have come.
 *
 * @param window The Window.
 * @param unit The unit.
 */
typed :: fn(window : ptr[mut Window], unit : u16) {
    if unit >= 0xD800 && unit < 0xDC00 {
        window.high_surrogate = unit
        return void
    }
    point : u32 = unit
    if unit >= 0xDC00 && unit < 0xE000 {
        if window.high_surrogate == 0 {
            return void
        }
        point = 0x10000 + ((cast[u32](window.high_surrogate) - 0xD800) << 10) + (cast[u32](unit) - 0xDC00)
    }
    window.high_surrogate = 0
    // Control characters are keys, which KeyDown already said
    if point < 0x20 || point == 0x7F {
        return void
    }
    add_event(window, .Text(point))
}
