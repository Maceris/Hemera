package imgui_impl_window

import gamepad from "std:gamepad"
import testing from "std:testing"
import window from "std:window"
import imgui from "vendor:imgui"

// Tests of the pads' keys, with pads that are made up, over a window that isn't one

/** The state with one button held. */
holding :: fn(button : gamepad.Button) -> gamepad.State {
    return gamepad.State.{buttons = gamepad.button_bit(button)}
}

/** Begin a frame with a made-up pad, or none, and end it. */
frame_with :: fn(g : ptr[mut imgui.ImGuiContext], bd : ptr[mut Data], state : gamepad.State?) {
    gamepad.make_up(bd.gamepads, 0, state)
    // Not new_frame, which asks the window for its size
    update_gamepads(&g.io, bd)
    g.io.display_size = f32.[400, 300]
    g.io.delta_time = 0.01
    imgui.new_frame(g)
    imgui.end_frame(g)
}

feeds_gamepads #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    io :: &g.io
    io.ini_filename = ""
    // Each event in the frame it's queued, however many there are
    io.config_input_trickle_event_queue = false
    io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures
    win :: new(window.Window)
    defer free(win)
    win.scale = 1
    bd :: init(io, win)
    defer shutdown(io, bd)

    frame_with(g, bd, gamepad.State.{})
    testing.expect(t, (io.backend_flags & imgui.ImGuiBackendFlags_HasGamepad) != 0, "there's a pad")
    for row in BUTTON_KEYS {
        frame_with(g, bd, holding(row.button))
        testing.expect(t, imgui.is_key_pressed(g, row.key, false), "each button's its own key")
        for other in BUTTON_KEYS {
            testing.expect_eq(t, imgui.is_key_down(g, other.key), other.key == row.key, "and no other's")
        }
    }

    // A stick, past its dead zone, held at its edge, and back
    frame_with(g, bd, gamepad.State.{left_x = -0.2, left_y = 0.2, left_trigger = 0.09})
    for key in imgui.ImGuiKey.[.GamepadLStickLeft, .GamepadLStickUp, .GamepadL2] {
        testing.expect(t, !imgui.is_key_down(g, key), "not past it")
        testing.expect_eq(t, imgui.get_key_data(g, key).analog_value, 0, "at all")
    }
    frame_with(g, bd, gamepad.State.{left_x = -0.625, right_y = -1, left_trigger = 0.55})
    testing.expect(t, imgui.is_key_pressed(g, .GamepadLStickLeft, false), "left")
    testing.expect(t, !imgui.is_key_down(g, .GamepadLStickRight), "and not right")
    testing.expect(t, imgui.is_key_down(g, .GamepadRStickDown), "down")
    testing.expect_eq(t, imgui.get_key_data(g, .GamepadLStickLeft).analog_value, 0.5, "by half")
    testing.expect_eq(t, imgui.get_key_data(g, .GamepadRStickDown).analog_value, 1, "all of it")
    testing.expect(t, imgui.is_key_down(g, .GamepadL2), "pulled")
    frame_with(g, bd, gamepad.State.{left_x = -0.24})
    testing.expect(t, imgui.is_key_down(g, .GamepadLStickLeft), "still, just within it")
    frame_with(g, bd, gamepad.State.{left_x = -0.26})
    testing.expect(t, !imgui.is_key_pressed(g, .GamepadLStickLeft, false), "so not pressed again")
    frame_with(g, bd, gamepad.State.{left_x = -0.19})
    testing.expect(t, !imgui.is_key_down(g, .GamepadLStickLeft), "let go of")

    // One that's disconnected lets go of everything
    frame_with(g, bd, gamepad.State.{buttons = gamepad.button_bit(.FaceDown), right_trigger = 1})
    testing.expect(t, imgui.is_key_down(g, .GamepadFaceDown) && imgui.is_key_down(g, .GamepadR2), "held")
    frame_with(g, bd, null)
    if (io.backend_flags & imgui.ImGuiBackendFlags_HasGamepad) != 0 {
        return testing.skip(t, "there's a real pad")
    }
    testing.expect(t, !imgui.is_key_down(g, .GamepadFaceDown) && !imgui.is_key_down(g, .GamepadR2), "let go of")
    frame_with(g, bd, gamepad.State.{right_trigger = 1})
    testing.expect(t, imgui.is_key_pressed(g, .GamepadR2, false), "and pressed again by the next")
    return .Ok
}
