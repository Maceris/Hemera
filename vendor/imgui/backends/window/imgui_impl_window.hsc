package imgui_impl_window

import runtime from "base:runtime"
import time from "std:time"
import window from "std:window"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's backends/imgui_impl_win32.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license
 * in LICENSE.txt, over std/window in place of Win32.
 *
 * A platform backend, as imgui_impl_* backends are: a window's events fed to Dear ImGui's input queue (the mouse's
 * position, its leaving, buttons and both wheels, keys and their modifiers, typed text, focus), and each frame the
 * window's size, the time since the last, the mouse cursor's shape and, when asked, the mouse's position.
 *
 * What upstream's Win32 backend has that std/window doesn't give, so this hasn't:
 * - Gamepads, native key codes, and the mouse's source (mouse, touch or pen): it's always the mouse.
 * - The mouse's position read while the window has focus but the mouse isn't over it, as upstream reads it each
 *   frame: Dear ImGui has it only from the window's events.
 * - The non-client area's mouse moves, and multiple viewports.
 * Upstream's workarounds for a Shift or Windows key let go of without a WM_KEYUP are std/window's: it gives the KeyUp.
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
 *     }
 */

/** The backend's state for a window. */
Data :: struct {
    /** The window, as init was given: the backend reads its size and sets its pointer, and doesn't own it. */
    win : ptr[mut window.Window],
    /** When the last frame began, by the monotonic clock: init's time until the first new_frame. */
    time : runtime.MonotonicTime,
    /** The cursor last given to the window, so it's set only when it changes; None until the first new_frame. */
    last_mouse_cursor : imgui.ImGuiMouseCursor?,
    /** Whether the window has focus, by its FocusGained and FocusLost: it does once it's opened. */
    focused : bool,
    /** Which of the left and right modifier keys are down, by their KeyDowns and KeyUps: a bit each, by side_bit. */
    sides_down : u8,
}

/**
 * Start the backend for a window: io says this backend's name and what it can do, and its state is made.
 *
 * @param io The context's io, &g.io.
 * @param win The window whose events will be given to process_event; it must stay open until shutdown.
 * @return The backend's state, on the heap: give it to new_frame each frame, and to shutdown at the end.
 */
init :: fn(io : ptr[mut imgui.ImGuiIO], win #escaping : ptr[mut window.Window]) -> ptr[mut Data] {
    assert(io.backend_platform_user_data == null, "Already initialized a platform backend!")
    bd :: new(Data)
    bd.win = win
    bd.time = time.monotonic()
    bd.focused = true

    // Setup backend capabilities flags
    io.backend_platform_user_data = cast[rawptr](bd)
    io.backend_platform_name = "imgui_impl_window"
    // We can honor get_mouse_cursor() values (optional)
    io.backend_flags |= imgui.ImGuiBackendFlags_HasMouseCursors
    // We can honor io.want_set_mouse_pos requests (optional, rarely used)
    io.backend_flags |= imgui.ImGuiBackendFlags_HasSetMousePos
    return bd
}

/**
 * Stop the backend: io forgets it, and its state is freed.
 *
 * @param io The io init was given.
 * @param bd The state init made; not used after this.
 */
shutdown :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data]) {
    io.backend_platform_name = ""
    io.backend_platform_user_data = null
    io.backend_flags &= ~(imgui.ImGuiBackendFlags_HasMouseCursors | imgui.ImGuiBackendFlags_HasSetMousePos)
    free(bd)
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
 * Give the window the cursor Dear ImGui asks for, unless io.config_flags says the application sets it itself.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 * @param cursor The cursor: None, as when io.mouse_draw_cursor has Dear ImGui draw its own, hides the system's.
 */
update_mouse_cursor :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data], cursor : imgui.ImGuiMouseCursor) {
    if (io.config_flags & imgui.ImGuiConfigFlags_NoMouseCursorChange) != 0 {
        return void
    }
    // std/window keeps the shape, and shows it again whenever the mouse comes back into the drawing area
    window.set_pointer_shape(bd.win, cursor_to_pointer_shape(cursor))
}

/**
 * Begin a frame for the backend, before imgui.new_frame: io's display size is the window's, and its delta time the
 * time since the last frame began; the mouse is moved where io.want_set_mouse_pos asks, and the window's cursor is the
 * one Dear ImGui last asked for.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 */
new_frame :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data]) {
    // Setup display size (every frame to accommodate for window resizing)
    size :: window.size(bd.win)
    io.display_size = f32.[cast[f32](size.width), cast[f32](size.height)]

    // Setup time step
    current_time :: time.monotonic()
    elapsed :: runtime.duration_between(bd.time, current_time)
    delta_time :: cast[f32](elapsed.seconds) + cast[f32](elapsed.nanos) / 1000000000.0
    // Upstream's ticks always move on between frames; a clock that hasn't still gives new_frame a positive time
    io.delta_time = if delta_time > 0.0 { delta_time } else { cast[f32](0.00001) }
    bd.time = current_time

    /*
     * (Optional) Set OS mouse position from Dear ImGui if requested (rarely used, only with
     * io.config_nav_move_set_mouse_pos)
     */
    if bd.focused && io.want_set_mouse_pos {
        point :: window.Point.{x = cast[i32](io.mouse_pos[0]), y = cast[i32](io.mouse_pos[1])}
        _ = window.set_pointer_position(bd.win, point)
    }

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
 * @param io The io init was given, with the backend's state in it, until shutdown.
 * @param event The event; those that aren't input (Resized, CloseRequested...) are left alone.
 */
process_event :: fn(io : ptr[mut imgui.ImGuiIO], event : window.Event) {
    assert(io.backend_platform_user_data != null, "Did you call imgui_impl_window.init()?")
    bd :: cast[ptr[mut Data]](io.backend_platform_user_data)
    match event {
        case PointerMoved(point) => {
            imgui.io_add_mouse_source_event(io, .Mouse)
            imgui.io_add_mouse_pos_event(io, cast[f32](point.x), cast[f32](point.y))
        }
        case PointerLeft => {
            imgui.io_add_mouse_pos_event(io, -imgui.FLT_MAX, -imgui.FLT_MAX)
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
            bd.focused = true
            imgui.io_add_focus_event(io, true)
        }
        case FocusLost => {
            // Keys held are let go of without their KeyUps, as Dear ImGui lets go of its own
            bd.focused = false
            bd.sides_down = 0
            imgui.io_add_focus_event(io, false)
        }
        case _ => {}
    }
}
