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
 * position, buttons and wheel, keys and their modifiers, typed text, focus), and each frame the window's size and the
 * time since the last.
 *
 * What upstream's Win32 backend has that std/window doesn't give, so this hasn't:
 * - The mouse leaving the window: Dear ImGui keeps the last position it was given.
 * - A horizontal wheel, gamepads, native key codes, and keys besides std/window's (the keypad, punctuation, F13-F24,
 *   left from right modifiers: std/window's Shift, Control, Alt and Super are either side, given here as the left).
 * - Setting the mouse's position or cursor shape, so io.backend_flags says neither.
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
    /** The window, as init was given: the backend reads its size, and doesn't own it. */
    win : ptr[mut window.Window],
    /** When the last frame began, by the monotonic clock: init's time until the first new_frame. */
    time : runtime.MonotonicTime,
}

/**
 * Start the backend for a window: io says this backend's name, and its state is made.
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

    // Setup backend capabilities flags
    io.backend_platform_user_data = cast[rawptr](bd)
    io.backend_platform_name = "imgui_impl_window"
    /*
     * Upstream's Win32 backend sets ImGuiBackendFlags_HasMouseCursors and ImGuiBackendFlags_HasSetMousePos: std/window
     * can do neither.
     */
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
    free(bd)
}

/**
 * Begin a frame for the backend, before imgui.new_frame: io's display size is the window's, and its delta time the
 * time since the last frame began.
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
}

/**
 * The ImGuiKey for a std/window key, as upstream's ImGui_ImplWin32_KeyEventToImGuiKey maps virtual keys.
 *
 * @param key The key.
 * @return Its ImGuiKey; ImGuiKey.None for Unknown. Shift, Control, Alt and Super, either side, are the left ones.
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
        case .Shift => .LeftShift
        case .Control => .LeftCtrl
        case .Alt => .LeftAlt
        case .Super => .LeftSuper
    }
}

/*
 * Upstream's UpdateKeyModifiers reads each modifier's state from Win32 before a key event; std/window gives them with
 * a key going down, and a modifier key going up is its modifier let go.
 */
/** The modifiers' state to io, as ImGuiMod_ key events. */
update_key_modifiers :: fn(io : ptr[mut imgui.ImGuiIO], modifiers : window.Modifiers) {
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl), modifiers.control)
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Shift), modifiers.shift)
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Alt), modifiers.alt)
    imgui.io_add_key_event(io, cast[imgui.ImGuiKey](imgui.ImGuiMod_Super), modifiers.super)
}

/** The ImGuiMod_ flag a modifier key sets, as a key; ImGuiKey.None for any other key. */
key_to_imgui_mod :: fn(key : window.Key) -> imgui.ImGuiKey {
    return match key {
        case .Shift => cast[imgui.ImGuiKey](imgui.ImGuiMod_Shift)
        case .Control => cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl)
        case .Alt => cast[imgui.ImGuiKey](imgui.ImGuiMod_Alt)
        case .Super => cast[imgui.ImGuiKey](imgui.ImGuiMod_Super)
        case _ => .None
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
 * @param io The io init was given.
 * @param event The event; those that aren't input (Resized, CloseRequested...) are left alone.
 */
process_event :: fn(io : ptr[mut imgui.ImGuiIO], event : window.Event) {
    match event {
        case PointerMoved(point) => {
            imgui.io_add_mouse_source_event(io, .Mouse)
            imgui.io_add_mouse_pos_event(io, cast[f32](point.x), cast[f32](point.y))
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
        case KeyDown(press) => {
            // Submit modifiers
            modifiers := press.modifiers
            if press.key == .Shift {
                modifiers.shift = true
            }
            if press.key == .Control {
                modifiers.control = true
            }
            if press.key == .Alt {
                modifiers.alt = true
            }
            if press.key == .Super {
                modifiers.super = true
            }
            update_key_modifiers(io, modifiers)

            // Submit key event
            key :: key_to_imgui_key(press.key)
            if key != .None {
                imgui.io_add_key_event(io, key, true)
            }
        }
        case KeyUp(released) => {
            // Submit modifiers: a modifier key coming up lets its modifier go
            modifier :: key_to_imgui_mod(released)
            if modifier != .None {
                imgui.io_add_key_event(io, modifier, false)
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
            imgui.io_add_focus_event(io, true)
        }
        case FocusLost => {
            imgui.io_add_focus_event(io, false)
        }
        case _ => {}
    }
}
