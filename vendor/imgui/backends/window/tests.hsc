package imgui_impl_window

import testing from "std:testing"
import window from "std:window"
import imgui from "vendor:imgui"

/*
 * Tests of the window backend's events: each std/window event given to process_event, and what it queues for
 * Dear ImGui, as upstream's Win32 backend queues for the messages they stand for.
 */

/** The last input event queued; a zeroed one when none is. */
last_event :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiInputEvent {
    count :: g.input_events_queue.count
    if count == 0 {
        return imgui.ImGuiInputEvent.{}
    }
    return g.input_events_queue[count - 1]
}

queues_the_windows_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    atlas :: new(imgui.ImFontAtlas)
    defer free(atlas)
    g :: imgui.create_context(atlas)
    defer imgui.destroy_context(g)
    io :: &g.io

    process_event(io, window.Event.PointerMoved(window.Point.{x = 12, y = 34}))
    moved :: last_event(g)
    testing.expect(t, moved.type_ == .MousePos, "the pointer moving queues a position")
    testing.expect(t, moved.mouse_pos.pos_x == 12 && moved.mouse_pos.pos_y == 34, "where it went")

    process_event(io, window.Event.ButtonDown(.Forward))
    forward :: last_event(g)
    testing.expect(t, forward.type_ == .MouseButton && forward.mouse_button.button == 4, "Forward is button 4, X2")
    testing.expect(t, forward.mouse_button.down, "down")

    process_event(io, window.Event.Wheel(-1))
    wheel :: last_event(g)
    testing.expect(t, wheel.type_ == .MouseWheel && wheel.mouse_wheel.wheel_y == -1, "a notch toward the user")

    control :: window.KeyPress.{key = .Control, repeat = false, modifiers = window.Modifiers.{}}
    process_event(io, window.Event.KeyDown(control))
    ctrl :: last_event(g)
    testing.expect(t, ctrl.type_ == .Key && ctrl.key.key == .LeftCtrl && ctrl.key.down, "Control's the left Ctrl")
    before :: g.input_events_queue.count
    press :: window.KeyPress.{key = .A, repeat = false, modifiers = window.Modifiers.{control = true}}
    process_event(io, window.Event.KeyDown(press))
    testing.expect_eq(t, g.input_events_queue.count, before + 1, "Ctrl's mod already down, so just the key")
    key :: last_event(g)
    testing.expect(t, key.type_ == .Key && key.key.key == .A && key.key.down, "A down")

    process_event(io, window.Event.KeyUp(.Control))
    released :: last_event(g)
    testing.expect(t, released.type_ == .Key && released.key.key == .LeftCtrl && !released.key.down, "Control up")

    process_event(io, window.Event.Text(0x263A))
    text :: last_event(g)
    testing.expect(t, text.type_ == .Text && text.text.char == 0x263A, "a typed character")

    process_event(io, window.Event.FocusLost)
    focus :: last_event(g)
    testing.expect(t, focus.type_ == .Focus && !focus.app_focused.focused, "focus lost")

    testing.expect_eq(t, key_to_imgui_key(.Digit7), imgui.ImGuiKey.Key7, "digits")
    testing.expect_eq(t, key_to_imgui_key(.F12), imgui.ImGuiKey.F12, "function keys")
    testing.expect_eq(t, key_to_imgui_key(.PageDown), imgui.ImGuiKey.PageDown, "the rest by name")
    return .Ok
}
