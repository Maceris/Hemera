package imgui_impl_window

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import gamepad from "std:gamepad"
import strings from "std:strings"
import time from "std:time"
import window from "std:window"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's backends/imgui_impl_win32.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license
 * in LICENSE.txt, over std/window in place of Win32.
 *
 * A platform backend, as imgui_impl_* backends are: a window's events fed to Dear ImGui's input queue (the mouse's
 * position, its leaving, buttons and both wheels, keys and their modifiers, typed text, focus), and each frame the
 * window's size, the time since the last, the mouse cursor's shape, the mouse's position when asked, the viewport the
 * mouse is over, the displays, and the gamepads (gamepads.hsc, over std/gamepad). With io.config_flags'
 * ImGuiConfigFlags_ViewportsEnable, it makes a std/window window for each viewport Dear ImGui takes out of the main one
 * (platform_io's platform_* handlers), and new_frame reads those windows' events itself: the application reads only its
 * own window's. Copying and pasting use the system's clipboard.
 *
 * What upstream's Win32 backend has that std/window doesn't give, so this hasn't:
 * - Native key codes, and the mouse's source (mouse, touch or pen): it's always the mouse.
 * - The non-client area's mouse moves.
 * Upstream's workarounds for a Shift or Windows key let go of without a WM_KEYUP are std/window's: it gives the KeyUp.
 *
 * Input that isn't the user's, from a test or a script, takes the same path: events posted to the windows
 * (window.post_event) are read as theirs, and with a window.SimulatedPointer in the context, the mouse's place and the
 * viewport it's over come from it and the program's own windows, hidden ones included (viewports_tests.hsc drags
 * windows out, back in and into dock nodes that way).
 *
 *     bd :: imgui_impl_window.init(&g.io, win)
 *     defer imgui_impl_window.shutdown(&g.io, bd)
 *     loop {
 *         for event in window.poll_events(win) {
 *             imgui_impl_window.process_event(&g.io, event)
 *         }
 *         imgui_impl_window.new_frame(&g.io, bd)
 *         imgui.new_frame(g)
 *         ...
 *         imgui.render(g)
 *         // With viewports enabled, after the main window's drawn:
 *         imgui.update_platform_windows(g)
 *         imgui.render_platform_windows_default(g)
 *     }
 */

/** Whether all of the backend's multiple viewports (upstream's MULTI-VIEWPORT / PLATFORM INTERFACE) is ported. */
IMGUI_IMPL_WINDOW_VIEWPORTS_PORTED :: true

/** The backend's state for a window. */
Data :: struct {
    /** The window, as init was given: the backend reads its size and sets its pointer, and doesn't own it. */
    win : ptr[mut window.Window],
    /**
     * Upstream's MouseHwnd: the window the mouse last moved in, as a PointerMoved said, until its PointerLeft; null
     * while it's over none of the backend's windows. Only compared, never read through.
     */
    mouse_window : rawptr,
    /** When the last frame began, by the monotonic clock: init's time until the first new_frame. */
    time : runtime.MonotonicTime,
    /** The cursor last given to the window, so it's set only when it changes; None until the first new_frame. */
    last_mouse_cursor : imgui.ImGuiMouseCursor?,
    /** Whether the displays changed, by a DisplaysChanged, so new_frame reads them anew (update_monitors). */
    want_update_monitors : bool,
    /**
     * The window that last gained the keys, by its FocusGained, until its FocusLost; null when none has them, as
     * Dear ImGui was told. Only compared, never read through.
     */
    focused_window : rawptr,
    /** Which of the left and right modifier keys are down, by their KeyDowns and KeyUps: a bit each, by side_bit. */
    sides_down : u8,
    /** The pads new_frame reads, the backend's own: a test or a script puts one there with gamepad.make_up. */
    gamepads : ptr[mut gamepad.Gamepads],
    /** Which of the sticks' directions and triggers are down, a bit each, by their order in feed_gamepad. */
    pushed : u32,
}

/**
 * Start the backend for a window: io says this backend's name and what it can do (multiple viewports among it), its
 * state is made, the displays are read into the platform io's monitors, and the main viewport's platform window is
 * the window.
 *
 * @param io The context's io, &g.io.
 * @param win The window whose events will be given to process_event; it must stay open until shutdown.
 * @return The backend's state, on the heap: give it to new_frame each frame, and to shutdown at the end.
 */
init :: fn(io : ptr[mut imgui.ImGuiIO], win #escaping : ptr[mut window.Window]) -> ptr[mut Data] {
    assert(io.backend_platform_user_data == null, "Already initialized a platform backend!")
    g :: io.ctx

    // Setup backend capabilities flags
    bd :: new(Data)
    io.backend_platform_user_data = cast[rawptr](bd)
    io.backend_platform_name = "imgui_impl_window"
    // The system's clipboard, which upstream's Win32 and macOS default handlers use
    platform_io :: imgui.get_platform_io(g)
    platform_io.platform_get_clipboard_text_fn = get_clipboard_text
    platform_io.platform_set_clipboard_text_fn = set_clipboard_text
    // We can honor get_mouse_cursor() values (optional)
    io.backend_flags |= imgui.ImGuiBackendFlags_HasMouseCursors
    // We can honor io.want_set_mouse_pos requests (optional, rarely used)
    io.backend_flags |= imgui.ImGuiBackendFlags_HasSetMousePos
    // We can create multi-viewports on the Platform side (optional)
    io.backend_flags |= imgui.ImGuiBackendFlags_PlatformHasViewports
    // We can call io.add_mouse_viewport_event() with correct data (optional)
    io.backend_flags |= imgui.ImGuiBackendFlags_HasMouseHoveredViewport
    /*
     * We can honor viewport.parent_viewport_id by applying the corresponding parent/child relationship at platform
     * level (optional)
     */
    io.backend_flags |= imgui.ImGuiBackendFlags_HasParentViewport

    bd.win = win
    bd.time = time.monotonic()
    bd.gamepads = gamepad.open()

    // Update monitor a first time during init
    update_monitors(io)

    // Our mouse update function expect platform_handle to be filled for the main viewport
    main_viewport :: imgui.get_main_viewport(g)
    // Upstream's are both the HWND; here the handle is the std/window Window, and the raw one its native window
    main_viewport.platform_handle = cast[rawptr](win)
    main_viewport.platform_handle_raw = native_window(win)

    // Upstream sets the IMGUI_CONTEXT property for its platform windows' procedure; new_frame reads their events here
    init_multi_viewport_support(io)
    return bd
}

/**
 * Stop the backend: the platform windows are destroyed, io and the platform io forget the backend and its handlers,
 * and its state is freed.
 *
 * @param io The io init was given.
 * @param bd The state init made; not used after this.
 */
shutdown :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data]) {
    assert(io.backend_platform_user_data != null, "No platform backend to shutdown, or already shutdown?")
    platform_io :: imgui.get_platform_io(io.ctx)

    shutdown_multi_viewport_support(io)

    io.backend_platform_name = ""
    io.backend_platform_user_data = null
    io.backend_flags &= ~(imgui.ImGuiBackendFlags_HasMouseCursors
        | imgui.ImGuiBackendFlags_HasSetMousePos
        | imgui.ImGuiBackendFlags_HasGamepad
        | imgui.ImGuiBackendFlags_PlatformHasViewports
        | imgui.ImGuiBackendFlags_HasMouseHoveredViewport
        | imgui.ImGuiBackendFlags_HasParentViewport)
    imgui.platform_io_clear_platform_handlers(platform_io)
    gamepad.close(bd.gamepads)
    free(bd)
}

/**
 * Platform_GetClipboardTextFn: the system's clipboard's text.
 *
 * @param g The context, whose clipboard_handler_data keeps it.
 * @return The text, good until the clipboard's next read through g or the context's end; "" when it has none.
 */
get_clipboard_text :: fn(g : ptr[mut imgui.ImGuiContext]) -> string {
    runtime.array_reset(&g.clipboard_handler_data)
    match window.clipboard_text() {
        case Some(text) => {
            for byte in string_bytes(text) {
                runtime.array_add(&g.clipboard_handler_data, byte)
            }
            strings.free_string(text)
        }
        case None => {}
    }
    return string_of_bytes(g.clipboard_handler_data[..])
}

/** Platform_SetClipboardTextFn: text put on the system's clipboard; nothing when the system won't have it. */
set_clipboard_text :: fn(g : ptr[mut imgui.ImGuiContext], text : string) {
    _ = window.set_clipboard_text(text)
}

/**
 * A window's native window, for a viewport's platform_handle_raw.
 *
 * @param win The window.
 * @return Its HWND on Windows, its NSWindow on macOS, and its X11 window's number on Linux, which upstream's X11
 *     backends have there too; null for a window with none.
 */
native_window :: fn(win : ptr[window.Window]) -> rawptr {
    return match window.native_handle(win) {
        case Win32(handles) => handles.window
        case AppKit(handles) => handles.window
        case X11(handles) => cast[rawptr](cast[uintptr](handles.window))
        case None => null
    }
}

/**
 * The window's pointer shape for an ImGuiMouseCursor, as upstream's ImGui_ImplWin32_UpdateMouseCursor picks a Win32
 * cursor.
 *
 * @param cursor The cursor; None is Hidden.
 * @return Its shape.
 */
cursor_to_pointer_shape :: fn(cursor : imgui.ImGuiMouseCursor) -> window.PointerShape {
    return match cursor {
        case .Arrow => .Arrow
        case .TextInput => .Text
        case .ResizeAll => .ResizeAll
        case .ResizeNS => .ResizeNS
        case .ResizeEW => .ResizeEW
        case .ResizeNESW => .ResizeNESW
        case .ResizeNWSE => .ResizeNWSE
        case .Hand => .Hand
        case .Wait => .Wait
        case .Progress => .Progress
        case .NotAllowed => .NotAllowed
        case .None => .Hidden
        // Upstream's default, for values a user hacked in
        case _ => .Arrow
    }
}

/**
 * Give the backend's windows the cursor Dear ImGui asks for, unless io.config_flags says the application sets it
 * itself.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 * @param cursor The cursor: None, as when io.mouse_draw_cursor has Dear ImGui draw its own, hides the system's.
 */
update_mouse_cursor :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data], cursor : imgui.ImGuiMouseCursor) {
    if (io.config_flags & imgui.ImGuiConfigFlags_NoMouseCursorChange) != 0 {
        return void
    }
    /*
     * Upstream's SetCursor changes the cursor wherever it is, and its WM_SETCURSOR gives it back in each of the
     * backend's windows. std/window's shape is a window's, which it shows again whenever the mouse comes back into the
     * drawing area, so the main window and each platform window get it.
     */
    shape :: cursor_to_pointer_shape(cursor)
    window.set_pointer_shape(bd.win, shape)
    for viewport in io.ctx.viewports {
        match viewport_data(cast[ptr[imgui.ImGuiViewport]](viewport)) {
            case Some(vd) => {
                match vd.win {
                    case Some(win) => {
                        if vd.owned {
                            window.set_pointer_shape(win, shape)
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }
}

/**
 * ImGui_ImplWin32_FindViewportByPlatformHandle: the viewport whose platform window a window is.
 *
 * @param platform_io The platform io, whose viewports are searched.
 * @param win The window, as a viewport's platform_handle has it.
 * @return The viewport; null when none of platform_io.viewports has it.
 */
find_viewport_by_platform_handle :: fn(
    platform_io : ptr[imgui.ImGuiPlatformIO],
    win : rawptr
) -> ptr[mut imgui.ImGuiViewport]? {
    /*
     * We cannot use imgui.find_viewport_by_platform_handle() because it doesn't take a context.
     * When called from the platform windows' events we don't assume that context is bound.
     * return imgui.find_viewport_by_platform_handle(g, win)
     */
    for viewport in platform_io.viewports {
        if viewport.platform_handle == win {
            return viewport
        }
    }
    return null
}

/**
 * Whether one of the backend's windows is the one keys go to: the main window, or a viewport's platform window.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 * @return Upstream's is_app_focused, its foreground window being one of them.
 */
is_app_focused :: fn(io : ptr[imgui.ImGuiIO], bd : ptr[Data]) -> bool {
    if window.is_focused(bd.win) {
        return true
    }
    for viewport in io.ctx.platform_io.viewports {
        match window_from_viewport(viewport) {
            case Some(win) => {
                if window.is_focused(win) {
                    return true
                }
            }
            case None => {}
        }
    }
    return false
}

/*
 * This code supports multi-viewports (multiple OS Windows mapped into different Dear ImGui viewports)
 * Because of that, it is a little more complicated than your typical single-viewport binding code!
 */
/**
 * ImGui_ImplWin32_UpdateMouseData: move the mouse where io.want_set_mouse_pos asks, give Dear ImGui the mouse's
 * position while the program has the keys and the mouse is over none of its windows, and the viewport it's over.
 *
 * @param io The io init was given.
 * @param platform_io The platform io, whose viewports the mouse may be over.
 */
update_mouse_data :: fn(io : ptr[mut imgui.ImGuiIO], platform_io : ptr[imgui.ImGuiPlatformIO]) {
    bd :: cast[ptr[mut Data]](io.backend_platform_user_data)

    mouse_screen_pos :: window.screen_pointer_position()
    viewports_enabled :: (io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0
    if is_app_focused(io, bd) {
        /*
         * (Optional) Set OS mouse position from Dear ImGui if requested (rarely used, only when
         * io.config_nav_move_set_mouse_pos is enabled by user)
         * When multi-viewports are enabled, all Dear ImGui positions are the same as OS positions.
         */
        if io.want_set_mouse_pos {
            pos := window.Point.{x = cast[i32](io.mouse_pos.x), y = cast[i32](io.mouse_pos.y)}
            // Upstream moves it on the desktop; std/window moves it in a window, so a desktop place is made the main's
            if viewports_enabled {
                origin :: window.screen_position(bd.win)
                pos = window.Point.{x = pos.x - origin.x, y = pos.y - origin.y}
            }
            _ = window.set_pointer_position(bd.win, pos)
        }

        /*
         * (Optional) Fallback to provide mouse position when focused (PointerMoved already provides this when hovered
         * or captured)
         */
        if !io.want_set_mouse_pos && bd.mouse_window == null {
            match mouse_screen_pos {
                case Some(screen_pos) => {
                    /*
                     * Single viewport mode: mouse position in client window coordinates (io.mouse_pos is (0,0) when the
                     * mouse is on the upper-left corner of the app window)
                     * Multi-viewport mode: mouse position in OS absolute coordinates (io.mouse_pos is (0,0) when the
                     * mouse is on the upper-left of the primary monitor)
                     */
                    mouse_pos := screen_pos
                    if !viewports_enabled {
                        origin :: window.screen_position(bd.win)
                        mouse_pos = window.Point.{x = mouse_pos.x - origin.x, y = mouse_pos.y - origin.y}
                    }
                    imgui.io_add_mouse_pos_event(io, cast[f32](mouse_pos.x), cast[f32](mouse_pos.y))
                }
                case None => {}
            }
        }
    }

    /*
     * (Optional) When using multiple viewports: call io.add_mouse_viewport_event() with the viewport the OS mouse
     * cursor is hovering over. If ImGuiBackendFlags_HasMouseHoveredViewport is not set by the backend, Dear ImGui will
     * ignore this field and infer the information using its flawed heuristic.
     * - [X] This backend correctly ignores viewports with the _NoInputs flag (here using window.window_at, which passes
     *   over windows whose style is pass_through, as update_window makes those viewports' windows)
     *   Some backends are not able to handle that correctly. If a backend reports a hovered viewport that has the
     *   _NoInputs flag (e.g. when dragging a window for docking, the viewport has the _NoInputs flag in order to allow
     *   us to find the viewport under), then Dear ImGui is forced to ignore the value reported by the backend, and use
     *   its flawed heuristic to guess the viewport behind.
     * - [X] This backend correctly reports this regardless of another viewport being focused and dragged from (we need
     *   this to find a useful drag and drop target).
     */
    imgui.io_add_mouse_viewport_event(io, viewport_id_at(platform_io, mouse_screen_pos))
}

/**
 * The viewport whose platform window is under a place on the desktop, as the mouse there would be over it.
 *
 * @param platform_io The platform io, whose viewports are searched.
 * @param point The place, in the desktop's pixels; None for nowhere.
 * @return The viewport's ID; 0 when the place is None, or over no viewport's window (another program's, the desktop,
 *     or a window that passes the pointer through, to what's under it).
 */
viewport_id_at :: fn(platform_io : ptr[imgui.ImGuiPlatformIO], point : window.Point?) -> imgui.ImGuiID {
    match point {
        case Some(screen_pos) => {
            match window.window_at(screen_pos) {
                case Some(hovered) => {
                    match find_viewport_by_platform_handle(platform_io, cast[rawptr](hovered)) {
                        case Some(viewport) => return viewport.id
                        case None => {}
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }
    return 0
}

/**
 * ImGui_ImplWin32_UpdateMonitors: the platform io's monitors made anew from the displays, the primary one first.
 *
 * @param io The io init was given; its context's platform io gets them.
 */
update_monitors :: fn(io : ptr[mut imgui.ImGuiIO]) {
    bd :: cast[ptr[mut Data]](io.backend_platform_user_data)
    platform_io :: imgui.get_platform_io(io.ctx)
    runtime.array_reset(&platform_io.monitors)
    /*
     * Upstream's EnumDisplayMonitors callback puts the primary first and leaves out a display with no DPI (some
     * accessibility applications are declaring virtual monitors with a DPI of 0, see #7902); window.monitors does both.
     */
    monitors := window.monitors()
    for monitor in monitors {
        imgui_monitor := imgui.ImGuiPlatformMonitor.{}
        imgui_monitor.main_pos = f32.[cast[f32](monitor.position.x), cast[f32](monitor.position.y)]
        imgui_monitor.main_size = f32.[cast[f32](monitor.size.width), cast[f32](monitor.size.height)]
        imgui_monitor.work_pos = f32.[cast[f32](monitor.work_position.x), cast[f32](monitor.work_position.y)]
        imgui_monitor.work_size = f32.[cast[f32](monitor.work_size.width), cast[f32](monitor.work_size.height)]
        imgui_monitor.dpi_scale = monitor.scale
        imgui_monitor.platform_handle = monitor.native
        runtime.array_add(&platform_io.monitors, imgui_monitor)
    }
    runtime.array_free(&monitors)
    bd.want_update_monitors = false
}

/**
 * Begin a frame for the backend, before imgui.new_frame: the platform windows' events are read (as upstream's window
 * procedure has them), io's display size is the window's, the displays are read again if they changed, and io's delta
 * time is the time since the last frame began; the mouse is moved where io.want_set_mouse_pos asks, its position given
 * while the program has the keys but the mouse is over none of its windows, and the viewport it's over; the windows'
 * cursor is the one Dear ImGui last asked for; and its gamepad keys are as the pads are (update_gamepads).
 *
 * @param io The io init was given.
 * @param bd The state init made.
 */
new_frame :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data]) {
    platform_io :: imgui.get_platform_io(io.ctx)

    /*
     * Upstream's platform windows' messages reach its window procedure while the application reads its own; std/window
     * keeps each window's events apart, so the backend reads its platform windows' here.
     */
    process_platform_windows_events(io, bd)

    // Setup display size (every frame to accommodate for window resizing)
    size :: window.size(bd.win)
    io.display_size = f32.[cast[f32](size.width), cast[f32](size.height)]
    if bd.want_update_monitors {
        update_monitors(io)
    }

    // Setup time step
    current_time :: time.monotonic()
    elapsed :: runtime.duration_between(bd.time, current_time)
    delta_time :: cast[f32](elapsed.seconds) + cast[f32](elapsed.nanos) / 1000000000.0
    // Upstream's ticks always move on between frames; a clock that hasn't still gives new_frame a positive time
    io.delta_time = if delta_time > 0.0 { delta_time } else { cast[f32](0.00001) }
    bd.time = current_time

    // Update OS mouse position
    update_mouse_data(io, platform_io)

    // Update OS mouse cursor with the cursor requested by imgui
    mouse_cursor :: if io.mouse_draw_cursor { imgui.ImGuiMouseCursor.None } else { imgui.get_mouse_cursor(io.ctx) }
    changed :: match bd.last_mouse_cursor {
        case Some(last) => last != mouse_cursor
        case None => true
    }
    if changed {
        bd.last_mouse_cursor = mouse_cursor
        update_mouse_cursor(io, bd, mouse_cursor)
    }

    // Update game controllers (if enabled and available)
    update_gamepads(io, bd)
}

/**
 * The ImGuiKey for a std/window key, as upstream's ImGui_ImplWin32_KeyEventToImGuiKey maps virtual keys.
 *
 * @param key The key.
 * @return Its ImGuiKey; ImGuiKey.None for Unknown.
 */
key_to_imgui_key :: fn(key : window.Key) -> imgui.ImGuiKey {
    return match key {
        case .Unknown => .None
        case .A => .A
        case .B => .B
        case .C => .C
        case .D => .D
        case .E => .E
        case .F => .F
        case .G => .G
        case .H => .H
        case .I => .I
        case .J => .J
        case .K => .K
        case .L => .L
        case .M => .M
        case .N => .N
        case .O => .O
        case .P => .P
        case .Q => .Q
        case .R => .R
        case .S => .S
        case .T => .T
        case .U => .U
        case .V => .V
        case .W => .W
        case .X => .X
        case .Y => .Y
        case .Z => .Z
        case .Digit0 => .Key0
        case .Digit1 => .Key1
        case .Digit2 => .Key2
        case .Digit3 => .Key3
        case .Digit4 => .Key4
        case .Digit5 => .Key5
        case .Digit6 => .Key6
        case .Digit7 => .Key7
        case .Digit8 => .Key8
        case .Digit9 => .Key9
        case .F1 => .F1
        case .F2 => .F2
        case .F3 => .F3
        case .F4 => .F4
        case .F5 => .F5
        case .F6 => .F6
        case .F7 => .F7
        case .F8 => .F8
        case .F9 => .F9
        case .F10 => .F10
        case .F11 => .F11
        case .F12 => .F12
        case .F13 => .F13
        case .F14 => .F14
        case .F15 => .F15
        case .F16 => .F16
        case .F17 => .F17
        case .F18 => .F18
        case .F19 => .F19
        case .F20 => .F20
        case .F21 => .F21
        case .F22 => .F22
        case .F23 => .F23
        case .F24 => .F24
        case .Left => .LeftArrow
        case .Right => .RightArrow
        case .Up => .UpArrow
        case .Down => .DownArrow
        case .Enter => .Enter
        case .Escape => .Escape
        case .Space => .Space
        case .Tab => .Tab
        case .Backspace => .Backspace
        case .Delete => .Delete
        case .Insert => .Insert
        case .Home => .Home
        case .End => .End
        case .PageUp => .PageUp
        case .PageDown => .PageDown
        case .LeftShift => .LeftShift
        case .LeftControl => .LeftCtrl
        case .LeftAlt => .LeftAlt
        case .LeftSuper => .LeftSuper
        case .RightShift => .RightShift
        case .RightControl => .RightCtrl
        case .RightAlt => .RightAlt
        case .RightSuper => .RightSuper
        case .Keypad0 => .Keypad0
        case .Keypad1 => .Keypad1
        case .Keypad2 => .Keypad2
        case .Keypad3 => .Keypad3
        case .Keypad4 => .Keypad4
        case .Keypad5 => .Keypad5
        case .Keypad6 => .Keypad6
        case .Keypad7 => .Keypad7
        case .Keypad8 => .Keypad8
        case .Keypad9 => .Keypad9
        case .KeypadDecimal => .KeypadDecimal
        case .KeypadDivide => .KeypadDivide
        case .KeypadMultiply => .KeypadMultiply
        case .KeypadSubtract => .KeypadSubtract
        case .KeypadAdd => .KeypadAdd
        case .KeypadEnter => .KeypadEnter
        case .KeypadEqual => .KeypadEqual
        case .Apostrophe => .Apostrophe
        case .Comma => .Comma
        case .Minus => .Minus
        case .Period => .Period
        case .Slash => .Slash
        case .Semicolon => .Semicolon
        case .Equal => .Equal
        case .LeftBracket => .LeftBracket
        case .RightBracket => .RightBracket
        case .Backslash => .Backslash
        case .GraveAccent => .GraveAccent
        case .IntlBackslash => .Oem102
        case .CapsLock => .CapsLock
        case .NumLock => .NumLock
        case .ScrollLock => .ScrollLock
        case .PrintScreen => .PrintScreen
        case .Pause => .Pause
        case .Menu => .Menu
    }
}

/**
 * A left or right modifier key's bit in Data.sides_down.
 *
 * @param key The key.
 * @return 1 and 2 for the left and right Shift, 4 and 8 Control, 16 and 32 Alt, 64 and 128 Super; 0 for any other key.
 */
side_bit :: fn(key : window.Key) -> u8 {
    return match key {
        case .LeftShift => 1
        case .RightShift => 2
        case .LeftControl => 4
        case .RightControl => 8
        case .LeftAlt => 16
        case .RightAlt => 32
        case .LeftSuper => 64
        case .RightSuper => 128
        case _ => 0
    }
}

/*
 * Upstream's UpdateKeyModifiers reads each modifier's state from Win32 before a key event; std/window gives them with
 * a key going down, and as a modifier key comes up, the other side's still down or not.
 */
/** The modifiers' state to io, as ImGuiMod_ key events. */
update_key_modifiers :: fn(io : ptr[mut imgui.ImGuiIO], modifiers : window.Modifiers) {
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl), modifiers.control)
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Shift), modifiers.shift)
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Alt), modifiers.alt)
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Super), modifiers.super)
}

/**
 * The modifiers held by the left and right modifier keys down.
 *
 * @param sides Which are down, by side_bit.
 * @return Each modifier held when either of its keys is.
 */
modifiers_of_sides :: fn(sides : u8) -> window.Modifiers {
    return window.Modifiers.{
        shift = (sides & 3) != 0,
        control = (sides & 12) != 0,
        alt = (sides & 48) != 0,
        super = (sides & 192) != 0,
    }
}

/** The ImGuiMouseButton index of a std/window button: 0 left, 1 right, 2 middle, 3 back (X1), 4 forward (X2). */
button_to_imgui_button :: fn(button : window.Button) -> i32 {
    return match button {
        case .Left => 0
        case .Right => 1
        case .Middle => 2
        case .Back => 3
        case .Forward => 4
    }
}

/**
 * Give an event of the window to Dear ImGui's input queue, as upstream's ImGui_ImplWin32_WndProcHandler does a
 * message: call it for each event poll_events or wait_events gives, before new_frame. io.want_capture_mouse and
 * io.want_capture_keyboard say whether the application should leave the event to Dear ImGui.
 *
 * The main window's events come here; the platform windows' are read by new_frame.
 *
 * @param io The io init was given, with the backend's state in it, until shutdown.
 * @param event The event, of the window init was given; those that aren't input (Resized, CloseRequested...) are left
 *     alone, but for DisplaysChanged, which has new_frame read the displays again.
 */
process_event :: fn(io : ptr[mut imgui.ImGuiIO], event : window.Event) {
    assert(io.backend_platform_user_data != null, "Did you call imgui_impl_window.init()?")
    bd :: cast[ptr[mut Data]](io.backend_platform_user_data)
    process_window_event(io, bd, bd.win, event)
}

/**
 * ImGui_ImplWin32_WndProcHandlerEx: give an event of one of the backend's windows, the main one or a platform window,
 * to Dear ImGui's input queue.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 * @param win The window the event is of.
 * @param event The event; those that aren't input, nor DisplaysChanged, are left alone.
 */
process_window_event :: fn(
    io : ptr[mut imgui.ImGuiIO],
    bd : ptr[mut Data],
    win #escaping : ptr[mut window.Window],
    event : window.Event
) {
    match event {
        case PointerMoved(point) => {
            bd.mouse_window = cast[rawptr](win)
            mouse_pos := point
            // Events are drawing area-relative coordinates
            want_absolute_pos :: (io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0
            if want_absolute_pos {
                origin :: window.screen_position(win)
                mouse_pos = window.Point.{x = point.x + origin.x, y = point.y + origin.y}
            }
            imgui.io_add_mouse_source_event(io, .Mouse)
            imgui.io_add_mouse_pos_event(io, cast[f32](mouse_pos.x), cast[f32](mouse_pos.y))
        }
        case PointerLeft => {
            /*
             * Upstream lets the pointer go on any of its windows' WM_MOUSELEAVE while it's tracked. Here one window's
             * events come all before another's, not as they happened, so a window's PointerLeft that comes after
             * another's PointerMoved (the mouse went from it to the other) mustn't take the mouse away: only the window
             * it last moved in lets it go.
             */
            if bd.mouse_window == cast[rawptr](win) {
                bd.mouse_window = null
                imgui.io_add_mouse_pos_event(io, -imgui.FLT_MAX, -imgui.FLT_MAX)
            }
        }
        case ButtonDown(button) => {
            imgui.io_add_mouse_source_event(io, .Mouse)
            imgui.io_add_mouse_button_event(io, button_to_imgui_button(button), true)
        }
        case ButtonUp(button) => {
            imgui.io_add_mouse_source_event(io, .Mouse)
            imgui.io_add_mouse_button_event(io, button_to_imgui_button(button), false)
        }
        case Wheel(notches) => {
            imgui.io_add_mouse_wheel_event(io, 0.0, notches)
        }
        case HorizontalWheel(notches) => {
            // Upstream flips WM_MOUSEHWHEEL's value, which is std/window's, to match other backends
            imgui.io_add_mouse_wheel_event(io, -notches, 0.0)
        }
        case KeyDown(press) => {
            // Submit modifiers: those held, with the key itself if it's one
            bd.sides_down |= side_bit(press.key)
            modifiers := press.modifiers
            pressed :: modifiers_of_sides(side_bit(press.key))
            modifiers.shift = modifiers.shift || pressed.shift
            modifiers.control = modifiers.control || pressed.control
            modifiers.alt = modifiers.alt || pressed.alt
            modifiers.super = modifiers.super || pressed.super
            update_key_modifiers(io, modifiers)

            // Submit key event
            key :: key_to_imgui_key(press.key)
            if key != .None {
                imgui.io_add_key_event(io, key, true)
            }
        }
        case KeyUp(released) => {
            // Submit modifiers: a modifier key coming up lets its modifier go, unless the other side's is down
            bit :: side_bit(released)
            if bit != 0 {
                bd.sides_down &= ~bit
                update_key_modifiers(io, modifiers_of_sides(bd.sides_down))
            }

            // Submit key event
            key :: key_to_imgui_key(released)
            if key != .None {
                imgui.io_add_key_event(io, key, false)
            }
        }
        case Text(code_point) => {
            imgui.io_add_input_character(io, code_point)
        }
        case FocusGained => {
            bd.focused_window = cast[rawptr](win)
            imgui.io_add_focus_event(io, true)
        }
        case FocusLost => {
            /*
             * Upstream gives each WM_KILLFOCUS as it comes, before the next window's WM_SETFOCUS. Here a window's
             * FocusLost can come after another of the backend's windows' FocusGained (the keys went from it to the
             * other), and the program hasn't lost them: only the window that last gained them loses them.
             */
            if bd.focused_window == null || bd.focused_window == cast[rawptr](win) {
                // Keys held are let go of without their KeyUps, as Dear ImGui lets go of its own
                bd.focused_window = null
                bd.sides_down = 0
                imgui.io_add_focus_event(io, false)
            }
        }
        // Upstream's WM_DISPLAYCHANGE, and WM_SETTINGCHANGE for the work area
        case DisplaysChanged => {
            bd.want_update_monitors = true
        }
        case _ => {}
    }
}

/*
 * MULTI-VIEWPORT / PLATFORM INTERFACE SUPPORT
 * This is an _advanced_ and _optional_ feature, allowing the backend to create and handle multiple viewports
 * simultaneously. If you are new to Dear ImGui or creating a new binding for Dear ImGui, it is recommended that you
 * completely ignore this section at first.
 */

/**
 * ImGui_ImplWin32_ViewportData: what the backend keeps of a viewport's platform window, in the viewport's
 * platform_user_data, from create_window (the main viewport's from init) until destroy_window.
 */
ViewportData :: struct {
    /**
     * Upstream's Hwnd: the window, which is in the viewport's platform_handle too (and its native window in
     * platform_handle_raw); null once it's destroyed, or when it couldn't be opened.
     */
    win : ptr[mut window.Window]?,
    /** Upstream's HwndParent: the window that owns it, its parent viewport's; null for none. */
    parent : ptr[mut window.Window]?,
    /** Upstream's HwndOwned: whether the backend opened it, and closes it; the main viewport's isn't. */
    owned : bool,
    /**
     * Upstream's DwStyle and DwExStyle: the style it was last given, by the viewport's flags
     * (style_from_viewport_flags), its owner the parent's.
     */
    style : window.Style,
}

/**
 * ImGui_ImplWin32_GetWin32StyleFromViewportFlags: a platform window's style for a viewport's flags.
 *
 * @param flags The viewport's flags.
 * @return The style, with no owner: undecorated for ImGuiViewportFlags_NoDecoration, off the taskbar for
 *     _NoTaskBarIcon, topmost for _TopMost; not activated by a click for _NoFocusOnClick, and passing the pointer
 *     through for _NoInputs, which upstream's window procedure answers from the flags as they are (WM_MOUSEACTIVATE,
 *     WM_NCHITTEST), and std/window from the style.
 */
style_from_viewport_flags :: fn(flags : imgui.ImGuiViewportFlags) -> window.Style {
    return window.Style.{
        decorated = (flags & imgui.ImGuiViewportFlags_NoDecoration) == 0,
        taskbar = (flags & imgui.ImGuiViewportFlags_NoTaskBarIcon) == 0,
        topmost = (flags & imgui.ImGuiViewportFlags_TopMost) != 0,
        focus_on_click = (flags & imgui.ImGuiViewportFlags_NoFocusOnClick) == 0,
        pass_through = (flags & imgui.ImGuiViewportFlags_NoInputs) != 0,
    }
}

/**
 * ImGui_ImplWin32_GetHwndFromViewport: a viewport's platform window.
 *
 * @param viewport The viewport; null for none.
 * @return Its platform_handle, the window; null for no viewport, or one without a platform window.
 */
window_from_viewport :: fn(viewport : ptr[imgui.ImGuiViewport]?) -> ptr[mut window.Window]? {
    match viewport {
        case Some(found) => {
            if found.platform_handle != null {
                return cast[ptr[mut window.Window]](found.platform_handle)
            }
        }
        case None => {}
    }
    return null
}

/**
 * The backend's data for a viewport's platform window.
 *
 * @param viewport The viewport.
 * @return Its platform_user_data; null when it has none.
 */
viewport_data :: fn(viewport : ptr[imgui.ImGuiViewport]) -> ptr[mut ViewportData]? {
    if viewport.platform_user_data == null {
        return null
    }
    return cast[ptr[mut ViewportData]](viewport.platform_user_data)
}

/**
 * The window of a viewport the backend made a platform window for, as each platform handler is given one.
 *
 * @param viewport The viewport, with the backend's data and an open window: upstream asserts on vd.Hwnd.
 * @return The window.
 */
viewport_window :: fn(viewport : ptr[imgui.ImGuiViewport]) -> ptr[mut window.Window] {
    vd :: viewport_data(viewport) or_else compute[ptr[mut ViewportData]] {
            assert(false, "the viewport has no platform window from the backend")
            intrinsics.trap()
        }
    return vd.win or_else compute[ptr[mut window.Window]] {
            assert(false, "the viewport's platform window is open")
            intrinsics.trap()
        }
}

/**
 * platform_io.platform_create_window, ImGui_ImplWin32_CreateWindow: open a hidden window for a viewport, its drawing
 * area at the viewport's place and size, styled and owned as its flags and parent say.
 *
 * @param g The context.
 * @param viewport The viewport, which gets the backend's data, and the window in platform_handle (its native window in
 *     platform_handle_raw); when the window can't be opened, both stay null, and the other handlers assert.
 */
create_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: cast[ptr[mut Data]](g.io.backend_platform_user_data)
    vd :: new(ViewportData)
    viewport.platform_user_data = cast[rawptr](vd)

    // Select style and parent window
    vd.style = style_from_viewport_flags(viewport.flags)
    vd.parent = window_from_viewport(viewport.parent_viewport)
    vd.style.owner = vd.parent

    /*
     * Create window
     * Upstream sizes the frame around the drawing area (AdjustWindowRect) and creates it there at once. std/window
     * places the drawing area itself, but opens it at a size at 100% scale: it's opened hidden at the place, then
     * given the viewport's size in the display's own pixels.
     */
    size :: window.Size.{width = cast[u32](viewport.size.x), height = cast[u32](viewport.size.y)}
    options :: window.Options.{
        title = "Untitled",
        width = size.width,
        height = size.height,
        visible = false,
        position = window.Point.{x = cast[i32](viewport.pos.x), y = cast[i32](viewport.pos.y)},
        style = vd.style,
        focus_on_show = (viewport.flags & imgui.ImGuiViewportFlags_NoFocusOnAppearing) == 0,
    }
    match window.open(options) {
        case Ok(win) => {
            window.set_size(win, size)
            vd.win = win
            viewport.platform_handle = cast[rawptr](win)
            viewport.platform_handle_raw = native_window(win)
            // Upstream's WM_SETCURSOR gives every window of the backend's the cursor last asked for
            match bd.last_mouse_cursor {
                case Some(cursor) => {
                    if (g.io.config_flags & imgui.ImGuiConfigFlags_NoMouseCursorChange) == 0 {
                        window.set_pointer_shape(win, cursor_to_pointer_shape(cursor))
                    }
                }
                case None => {}
            }
        }
        case Error(_) => {}
    }
    vd.owned = true
    viewport.platform_request_resize = false
}

/**
 * platform_io.platform_destroy_window, ImGui_ImplWin32_DestroyWindow: close a viewport's platform window, if the
 * backend opened it, and free the backend's data for it.
 *
 * @param g The context.
 * @param viewport The viewport; its platform_user_data and platform_handle are null after.
 */
destroy_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: cast[ptr[mut Data]](g.io.backend_platform_user_data)
    match viewport_data(viewport) {
        case Some(vd) => {
            match vd.win {
                case Some(win) => {
                    /*
                     * Transfer capture so if we started dragging from a window that later disappears, we'll still
                     * receive the ButtonUp event. (It passes nothing when the window hasn't the capture, nor from the
                     * main window to itself.)
                     */
                    _ = window.pass_pointer_capture(win, bd.win)
                    if vd.owned {
                        /*
                         * Upstream's window procedure hears WM_DESTROY, and WM_KILLFOCUS if it had the keys, as the
                         * window goes; std/window gives a window it closes no more events, so they're here: the mouse
                         * isn't over it any more, and the keys are no longer the program's until another of its
                         * windows says it gained them (as the one Windows gives them to next does).
                         */
                        if bd.mouse_window == cast[rawptr](win) {
                            bd.mouse_window = null
                            imgui.io_add_mouse_pos_event(&g.io, -imgui.FLT_MAX, -imgui.FLT_MAX)
                        }
                        if bd.focused_window == cast[rawptr](win) {
                            bd.focused_window = null
                            bd.sides_down = 0
                            imgui.io_add_focus_event(&g.io, false)
                        }
                        free_owned_windows(g, win)
                        window.close(win)
                    }
                }
                case None => {}
            }
            vd.win = null
            free(vd)
        }
        case None => {}
    }
    viewport.platform_user_data = null
    viewport.platform_handle = null
}

/*
 * Upstream's DestroyWindow takes the windows a window owns with it (Win32 destroys owned windows), leaving their
 * viewports' handles to dead windows; std/window's owner mustn't be closed first, so they're freed of it instead, and
 * stay open until their own viewports' go.
 */
/**
 * Free the platform windows a window owns of their owner, before it's closed.
 *
 * @param g The context, whose viewports' windows are looked at.
 * @param owner The window about to be closed.
 */
free_owned_windows :: fn(g : ptr[mut imgui.ImGuiContext], owner : ptr[mut window.Window]) {
    for viewport in g.viewports {
        match viewport_data(cast[ptr[imgui.ImGuiViewport]](viewport)) {
            case Some(vd) => {
                match vd.win {
                    case Some(win) => {
                        if vd.parent == owner && win != owner {
                            vd.parent = null
                            vd.style.owner = null
                            window.set_style(win, vd.style)
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }
}

/**
 * platform_io.platform_show_window, ImGui_ImplWin32_ShowWindow: show a viewport's platform window, above the
 * program's others, taking the keys unless its flags say ImGuiViewportFlags_NoFocusOnAppearing.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window from create_window.
 */
show_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    win :: viewport_window(viewport)

    /*
     * ShowWindow() even with SW_SHOWNA also brings parent to front, which is not always desirable. We previously
     * temporarily disabled parenting. (#7354, #8669)
     * Using SetWindowPos() directly w/ SWP_NOOWNERZORDER seems to solve things better and prevent situation where task
     * bar icon does not appear. (#9568)
     * Upstream shows it with SetWindowPos, activated or not; std/window's show does that without the keys, and with
     * them shows it by ShowWindow, which brings the owner up just below it.
     */
    window.show(win, (viewport.flags & imgui.ImGuiViewportFlags_NoFocusOnAppearing) == 0)
}

/**
 * platform_io.platform_update_window, ImGui_ImplWin32_UpdateWindow: give a viewport's platform window the owner and
 * style its parent and flags say now, if they changed; a change of decorations, taskbar or topmost has Dear ImGui read
 * its place and size back.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window from create_window.
 */
update_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    win :: viewport_window(viewport)
    vd :: viewport_data(viewport) or_else intrinsics.trap()

    /*
     * Update Win32 parent if it changed _after_ creation
     * Unlike style settings derived from configuration flags, this is more likely to change for advanced apps that are
     * manipulating parent_viewport_id manually.
     * Win32 windows can either have a "Parent" (for a WS_CHILD window) or an "Owner" (which among other things keeps
     * the window above its owner). Our Dear ImGui-side concept of parenting mostly cares about what Win32 calls
     * "Owner": std/window's Style.owner.
     */
    new_parent :: window_from_viewport(viewport.parent_viewport)
    parent_changed :: new_parent != vd.parent

    /*
     * (Optional) Update Win32 style if it changed _after_ creation.
     * Generally they won't change unless configuration flags are changed, but advanced uses (such as manually
     * rewriting viewport flags) make this useful.
     */
    new_style := style_from_viewport_flags(viewport.flags)
    new_style.owner = new_parent
    /*
     * Only reapply the flags that have been changed from our point of view (as other flags are being modified by
     * Windows)
     */
    style_changed :: new_style.decorated != vd.style.decorated
        || new_style.taskbar != vd.style.taskbar
        || new_style.topmost != vd.style.topmost
    /*
     * Upstream's window procedure reads _NoFocusOnClick and _NoInputs from the flags at each message; std/window keeps
     * them in the style, so they're given here as they change (_NoInputs does while a viewport is dragged).
     */
    inputs_changed :: new_style.focus_on_click != vd.style.focus_on_click
        || new_style.pass_through != vd.style.pass_through
    if !parent_changed && !style_changed && !inputs_changed {
        return void
    }

    /*
     * Apply flags and position (since it is affected by flags)
     * std/window's set_style keeps the drawing area where it is, sizes the frame around it again, keeps the window
     * shown or hidden as it was, and moves it in or out of the topmost band: upstream's SetWindowPos, SWP_FRAMECHANGED
     * and ShowWindow(SW_SHOWNA).
     */
    vd.parent = new_parent
    vd.style = new_style
    window.set_style(win, new_style)
    if style_changed {
        viewport.platform_request_move = true
        viewport.platform_request_resize = true
    }
}

/**
 * platform_io.platform_get_window_pos, ImGui_ImplWin32_GetWindowPos: where a viewport's platform window's drawing area
 * is.
 *
 * @param g The context.
 * @param viewport The viewport, the main one included, with a platform window.
 * @return Its top left, in the desktop's pixels.
 */
get_window_pos :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> imgui.ImVec2 {
    pos :: window.screen_position(viewport_window(viewport))
    return f32.[cast[f32](pos.x), cast[f32](pos.y)]
}

/**
 * platform_io.platform_set_window_pos, ImGui_ImplWin32_SetWindowPos: move a viewport's platform window, its drawing
 * area's top left to a place.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window.
 * @param pos The place, in the desktop's pixels, cut to whole pixels toward zero as upstream's LONG.
 */
set_window_pos :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], pos : imgui.ImVec2) {
    /*
     * Upstream reads an ImGuiViewportFlags_OwnedByApp window's style back before sizing its frame; std/window sizes the
     * frame from the window's own style.
     */
    window.set_screen_position(viewport_window(viewport), window.Point.{x = cast[i32](pos.x), y = cast[i32](pos.y)})
}

/**
 * platform_io.platform_get_window_size, ImGui_ImplWin32_GetWindowSize: the size of a viewport's platform window's
 * drawing area.
 *
 * @param g The context.
 * @param viewport The viewport, the main one included, with a platform window.
 * @return Its size, in the display's own pixels; while it's minimized, its size before (upstream's is 0 by 0 then).
 */
get_window_size :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> imgui.ImVec2 {
    /*
     * Upstream's GetClientRect is 0 by 0 while the window's minimized; std/window keeps the size before, and Dear ImGui
     * doesn't read a minimized viewport's size anyway.
     */
    size :: window.size(viewport_window(viewport))
    return f32.[cast[f32](size.width), cast[f32](size.height)]
}

/**
 * platform_io.platform_set_window_size, ImGui_ImplWin32_SetWindowSize: resize a viewport's platform window's drawing
 * area, keeping its top left.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window.
 * @param size The size, in the display's own pixels, cut to whole pixels toward zero; at least 1 by 1.
 */
set_window_size :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], size : imgui.ImVec2) {
    window.set_size(
        viewport_window(viewport),
        window.Size.{width = cast[u32](max(size.x, 0.0)), height = cast[u32](max(size.y, 0.0))}
    )
}

/**
 * platform_io.platform_set_window_focus, ImGui_ImplWin32_SetWindowFocus: bring a viewport's platform window to the
 * front and give it the keys, which Windows may refuse (std/window's focus).
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window.
 */
set_window_focus :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    _ = window.focus(viewport_window(viewport))
}

/**
 * platform_io.platform_get_window_focus, ImGui_ImplWin32_GetWindowFocus: whether a viewport's platform window has the
 * keys.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window.
 * @return Whether it's the foreground window, as upstream's GetForegroundWindow() == hwnd.
 */
get_window_focus :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> bool {
    return window.is_focused(viewport_window(viewport))
}

/**
 * platform_io.platform_get_window_minimized, ImGui_ImplWin32_GetWindowMinimized: whether a viewport's platform window
 * is minimized.
 *
 * @param g The context.
 * @param viewport The viewport, the main one included, with a platform window.
 * @return Whether it is.
 */
get_window_minimized :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> bool {
    return window.is_minimized(viewport_window(viewport))
}

/**
 * platform_io.platform_set_window_title, ImGui_ImplWin32_SetWindowTitle: title a viewport's platform window.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window.
 * @param title The title, UTF-8 (std/window converts it, as upstream does with MultiByteToWideChar).
 */
set_window_title :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], title : string) {
    window.set_title(viewport_window(viewport), title)
}

/**
 * platform_io.platform_set_window_alpha, ImGui_ImplWin32_SetWindowAlpha: make a viewport's platform window see-through,
 * all of it alike.
 *
 * @param g The context.
 * @param viewport The viewport, with a platform window.
 * @param alpha How opaque, 0 to 1 (asserted): 1 for not see-through at all.
 */
set_window_alpha :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], alpha : f32) {
    win :: viewport_window(viewport)
    assert(alpha >= 0.0 && alpha <= 1.0, "the alpha is between 0 and 1")
    window.set_alpha(win, alpha)
}

/**
 * platform_io.platform_get_window_dpi_scale, ImGui_ImplWin32_GetWindowDpiScale: the scale of a viewport's platform
 * window's display.
 *
 * @param g The context.
 * @param viewport The viewport, the main one included, with a platform window.
 * @return 1 for 100% (96 DPI), 1.5 for 150%.
 */
get_window_dpi_scale :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> f32 {
    return window.scale(viewport_window(viewport))
}

/**
 * ImGui_ImplWin32_WndProcHandler_PlatformWindow: give an event of a viewport's platform window to Dear ImGui, as the
 * main window's are, and its close, move and resize to the viewport's requests.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 * @param viewport The viewport whose platform window it is.
 * @param win The window.
 * @param event The event.
 */
process_platform_window_event :: fn(
    io : ptr[mut imgui.ImGuiIO],
    bd : ptr[mut Data],
    viewport : ptr[mut imgui.ImGuiViewport],
    win #escaping : ptr[mut window.Window],
    event : window.Event
) {
    process_window_event(io, bd, win, event)
    match event {
        // The window stays open: we close ourselves
        case CloseRequested => viewport.platform_request_close = true
        /*
         * Upstream's WM_MOVE comes for the program's own moves too; a Moved only for the user's and the system's, and
         * Dear ImGui reads back where it put the window anyway.
         */
        case Moved(_) => viewport.platform_request_move = true
        case Resized(_) => viewport.platform_request_resize = true
        /*
         * WM_MOUSEACTIVATE and WM_NCHITTEST (_NoFocusOnClick, _NoInputs): std/window answers them from the style
         * update_window gives.
         */
        case _ => {}
    }
}

/**
 * Read the events of the platform windows the backend opened, as upstream's window procedure gets their messages,
 * each to process_platform_window_event.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 */
process_platform_windows_events :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data]) {
    /*
     * Upstream finds a window's viewport among platform_io.viewports; a window whose viewport isn't among them this
     * frame (it wasn't submitted, and its window goes at the next update_platform_windows) still has its events read
     * here, so they don't wait in it.
     */
    for viewport_p in io.ctx.viewports {
        viewport :: cast[ptr[mut imgui.ImGuiViewport]](viewport_p)
        match viewport_data(viewport) {
            case Some(vd) => {
                match vd.win {
                    case Some(win) => {
                        if vd.owned {
                            for event in window.poll_events(win) {
                                process_platform_window_event(io, bd, viewport, win, event)
                            }
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }
}

/**
 * ImGui_ImplWin32_InitMultiViewportSupport: install the platform handlers in the platform io, read the displays, and
 * give the main viewport the backend's data for the main window, which the application owns.
 *
 * @param io The io init was given, its backend's state set.
 */
init_multi_viewport_support :: fn(io : ptr[mut imgui.ImGuiIO]) {
    // Upstream registers its platform windows' class here; std/window registers its own as it opens a window
    update_monitors(io)

    // Register platform interface (will be coupled with a renderer interface)
    platform_io :: imgui.get_platform_io(io.ctx)
    platform_io.platform_create_window = create_window
    platform_io.platform_destroy_window = destroy_window
    platform_io.platform_show_window = show_window
    platform_io.platform_set_window_pos = set_window_pos
    platform_io.platform_get_window_pos = get_window_pos
    platform_io.platform_set_window_size = set_window_size
    platform_io.platform_get_window_size = get_window_size
    platform_io.platform_set_window_focus = set_window_focus
    platform_io.platform_get_window_focus = get_window_focus
    platform_io.platform_get_window_minimized = get_window_minimized
    platform_io.platform_set_window_title = set_window_title
    platform_io.platform_set_window_alpha = set_window_alpha
    platform_io.platform_update_window = update_window
    // FIXME-DPI
    platform_io.platform_get_window_dpi_scale = get_window_dpi_scale

    /*
     * Register main window handle (which is owned by the main application, not by us)
     * This is mostly for simplicity and consistency, so that our code (e.g. mouse handling etc.) can use the same logic
     * for main and secondary viewports.
     */
    main_viewport :: imgui.get_main_viewport(io.ctx)
    bd :: cast[ptr[mut Data]](io.backend_platform_user_data)
    vd :: new(ViewportData)
    vd.win = bd.win
    vd.owned = false
    main_viewport.platform_user_data = cast[rawptr](vd)
}

/**
 * ImGui_ImplWin32_ShutdownMultiViewportSupport: destroy every viewport's platform window (Dear ImGui's
 * destroy_platform_windows, through the renderer's handlers and destroy_window), the main viewport's data included.
 *
 * @param io The io init was given.
 */
shutdown_multi_viewport_support :: fn(io : ptr[mut imgui.ImGuiIO]) {
    // Upstream unregisters its platform windows' class here; std/window's stays, as the application's window has it
    imgui.destroy_platform_windows(io.ctx)
}
