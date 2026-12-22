package imgui_impl_window

import testing from "std:testing"
import window from "std:window"
import imgui from "vendor:imgui"

/*
 * Tests of the window backend's events: each std/window event given to process_event, and what it queues for
 * Dear ImGui, as upstream's Win32 backend queues for the messages they stand for. The window is a zeroed Window with
 * no native one, which the backend only reads the size of and sets the pointer shape of.
 */

/** The last input event queued; a zeroed one when none is. */
last_event :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiInputEvent {
    count :: g.input_events_queue.count
    if count == 0 {
        return imgui.ImGuiInputEvent.{}
    }
    return g.input_events_queue[count - 1]
}

/** Whether the queue's last event is a key's, down or up as said. */
last_is_key :: fn(g : ptr[mut imgui.ImGuiContext], key : imgui.ImGuiKey, down : bool) -> bool {
    event :: last_event(g)
    return event.type_ == .Key && event.key.key == key && event.key.down == down
}

/** Whether a modifier's last event queued says it's down. */
modifier_down :: fn(g : ptr[mut imgui.ImGuiContext], modifier : imgui.ImGuiKey) -> bool {
    down := false
    for event in g.input_events_queue {
        if event.type_ == .Key && event.key.key == modifier {
            down = event.key.down
        }
    }
    return down
}

queues_the_windows_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    io :: &g.io
    // On macOS Dear ImGui takes Command for Ctrl, once the backend's given it each as itself
    io.config_mac_osx_behaviors = false
    win :: new(window.Window)
    defer free(win)
    bd :: init(io, win)
    defer shutdown(io, bd)

    process_event(io, window.Event.PointerMoved(window.Point.{x = 12, y = 34}))
    moved :: last_event(g)
    testing.expect(t, moved.type_ == .MousePos, "the pointer moving queues a position")
    testing.expect(t, moved.mouse_pos.pos_x == 12 && moved.mouse_pos.pos_y == 34, "where it went")

    process_event(io, window.Event.PointerLeft)
    left :: last_event(g)
    testing.expect(t, left.type_ == .MousePos, "the pointer leaving queues a position")
    testing.expect(t, left.mouse_pos.pos_x == -imgui.FLT_MAX && left.mouse_pos.pos_y == -imgui.FLT_MAX, "nowhere")

    process_event(io, window.Event.ButtonDown(.Forward))
    forward :: last_event(g)
    testing.expect(t, forward.type_ == .MouseButton && forward.mouse_button.button == 4, "Forward is button 4, X2")
    testing.expect(t, forward.mouse_button.down, "down")

    process_event(io, window.Event.Wheel(-1))
    wheel :: last_event(g)
    testing.expect(t, wheel.type_ == .MouseWheel && wheel.mouse_wheel.wheel_y == -1, "a notch toward the user")

    process_event(io, window.Event.HorizontalWheel(0.5))
    sideways :: last_event(g)
    testing.expect(t, sideways.type_ == .MouseWheel, "the wheel tilted queues a turn")
    testing.expect(t, sideways.mouse_wheel.wheel_x == -0.5 && sideways.mouse_wheel.wheel_y == 0, "right, flipped")

    control :: window.KeyPress.{key = .LeftControl, repeat = false, modifiers = window.Modifiers.{}}
    process_event(io, window.Event.KeyDown(control))
    testing.expect(t, last_is_key(g, .LeftCtrl, true), "the left Control")
    testing.expect(t, modifier_down(g, cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl)), "holds Ctrl")
    before :: g.input_events_queue.count
    press :: window.KeyPress.{key = .A, repeat = false, modifiers = window.Modifiers.{control = true}}
    process_event(io, window.Event.KeyDown(press))
    testing.expect_eq(t, g.input_events_queue.count, before + 1, "Ctrl's mod already down, so just the key")
    testing.expect(t, last_is_key(g, .A, true), "A down")

    right :: window.KeyPress.{key = .RightControl, repeat = false, modifiers = window.Modifiers.{control = true}}
    process_event(io, window.Event.KeyDown(right))
    testing.expect(t, last_is_key(g, .RightCtrl, true), "the right Control")
    process_event(io, window.Event.KeyUp(.LeftControl))
    testing.expect(t, last_is_key(g, .LeftCtrl, false), "the left Control up")
    testing.expect(t, modifier_down(g, cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl)), "Ctrl's still held by the right")
    process_event(io, window.Event.KeyUp(.RightControl))
    testing.expect(t, last_is_key(g, .RightCtrl, false), "the right Control up")
    testing.expect(t, !modifier_down(g, cast[imgui.ImGuiKey](imgui.ImGuiMod_Ctrl)), "Ctrl let go")

    process_event(io, window.Event.Text(0x263A))
    text :: last_event(g)
    testing.expect(t, text.type_ == .Text && text.text.char == 0x263A, "a typed character")

    process_event(io, window.Event.FocusLost)
    focus :: last_event(g)
    testing.expect(t, focus.type_ == .Focus && !focus.app_focused.focused, "focus lost")

    testing.expect_eq(t, key_to_imgui_key(.Digit7), imgui.ImGuiKey.Key7, "digits")
    testing.expect_eq(t, key_to_imgui_key(.F12), imgui.ImGuiKey.F12, "function keys")
    testing.expect_eq(t, key_to_imgui_key(.F24), imgui.ImGuiKey.F24, "to F24")
    testing.expect_eq(t, key_to_imgui_key(.KeypadEnter), imgui.ImGuiKey.KeypadEnter, "the keypad")
    testing.expect_eq(t, key_to_imgui_key(.GraveAccent), imgui.ImGuiKey.GraveAccent, "punctuation")
    testing.expect_eq(t, key_to_imgui_key(.IntlBackslash), imgui.ImGuiKey.Oem102, "the ISO key")
    testing.expect_eq(t, key_to_imgui_key(.RightSuper), imgui.ImGuiKey.RightSuper, "right modifiers")
    testing.expect_eq(t, key_to_imgui_key(.PageDown), imgui.ImGuiKey.PageDown, "the rest by name")
    return .Ok
}

sets_the_windows_cursor #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    io :: &g.io
    win :: new(window.Window)
    defer free(win)
    bd :: init(io, win)
    defer shutdown(io, bd)
    testing.expect(t, (io.backend_flags & imgui.ImGuiBackendFlags_HasMouseCursors) != 0, "says it sets cursors")
    testing.expect(t, (io.backend_flags & imgui.ImGuiBackendFlags_HasSetMousePos) != 0, "and moves the mouse")

    imgui.set_mouse_cursor(g, .TextInput)
    new_frame(io, bd)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.Text, "text input's an I-beam")

    imgui.set_mouse_cursor(g, .ResizeNWSE)
    new_frame(io, bd)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.ResizeNWSE, "a corner's resize")

    imgui.set_mouse_cursor(g, .None)
    new_frame(io, bd)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.Hidden, "none hides it")

    imgui.set_mouse_cursor(g, .Hand)
    io.mouse_draw_cursor = true
    new_frame(io, bd)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.Hidden, "hidden while Dear ImGui draws its own")
    io.mouse_draw_cursor = false

    io.config_flags |= imgui.ImGuiConfigFlags_NoMouseCursorChange
    new_frame(io, bd)
    testing.expect_eq(t, win.pointer_shape, window.PointerShape.Hidden, "left as it was when the app sets it")
    return .Ok
}
