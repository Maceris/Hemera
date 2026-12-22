package imgui_impl_window

import gamepad from "std:gamepad"
import imgui from "vendor:imgui"

/*
 * Gamepads fed to Dear ImGui's gamepad keys: upstream's ImGui_ImplWin32_UpdateGamepads, over std/gamepad in place of
 * XInput. What differs from upstream:
 * - Every pad is read, as if they were one, rather than the first: the player may pick up any.
 * - They're read only while the program has the keys, or a pad would press what's in a program behind the one it's for.
 * - The dead zones are std/gamepad's, a quarter for a stick and a tenth for a trigger, and what's just past one is
 *   down, until it's well back in it, so a stick held at the edge isn't pressed again and again.
 */

/** How much of its dead zone a stick or trigger that's down has to come back to, to be let go of. */
LET_GO_WITHIN : f32 : 0.8

/** A pad's button, and Dear ImGui's key for it. */
ButtonKey :: struct {
    button : gamepad.Button,
    key : imgui.ImGuiKey,
}

/** A row of BUTTON_KEYS. */
keyed :: fn(button : gamepad.Button, key : imgui.ImGuiKey) -> ButtonKey {
    return ButtonKey.{button = button, key = key}
}

/** Every button but the triggers and sticks' directions, which are analog. */
BUTTON_KEYS :: ButtonKey.[
    keyed(.Start, .GamepadStart),
    keyed(.Back, .GamepadBack),
    keyed(.FaceLeft, .GamepadFaceLeft),
    keyed(.FaceRight, .GamepadFaceRight),
    keyed(.FaceUp, .GamepadFaceUp),
    keyed(.FaceDown, .GamepadFaceDown),
    keyed(.DpadLeft, .GamepadDpadLeft),
    keyed(.DpadRight, .GamepadDpadRight),
    keyed(.DpadUp, .GamepadDpadUp),
    keyed(.DpadDown, .GamepadDpadDown),
    keyed(.LeftShoulder, .GamepadL1),
    keyed(.RightShoulder, .GamepadR1),
    keyed(.LeftStick, .GamepadL3),
    keyed(.RightStick, .GamepadR3)
]

/** A trigger, or one way a stick goes, and Dear ImGui's key for it. */
Push :: struct {
    key : imgui.ImGuiKey,
    /** How far it's pushed that way: from 0, or below for the other way, to 1. */
    value : f32,
    zone : f32,
}

/** A row of feed_gamepad's. */
pushed_by :: fn(key : imgui.ImGuiKey, value : f32, zone : f32) -> Push {
    return Push.{key = key, value = value, zone = zone}
}

/**
 * Read the pads, and give Dear ImGui their keys: new_frame's. With no pad, the backend flag that there's one is
 * cleared, by which Dear ImGui lets go of them all.
 *
 * While the program hasn't the keys, only pads that are made up (gamepad.make_up) are given; the others are as if
 * nothing were held.
 *
 * @param io The io init was given.
 * @param bd The state init made.
 */
update_gamepads :: fn(io : ptr[mut imgui.ImGuiIO], bd : ptr[mut Data]) {
    gamepad.update(bd.gamepads)
    if gamepad.combined_state(bd.gamepads) is_none {
        io.backend_flags &= ~imgui.ImGuiBackendFlags_HasGamepad
        bd.pushed = 0
        return void
    }
    io.backend_flags |= imgui.ImGuiBackendFlags_HasGamepad
    state :: gamepad.combined_state(bd.gamepads, !is_app_focused(io, bd)) or_else gamepad.State.{}
    feed_gamepad(io, state, &bd.pushed)
}

/**
 * Give Dear ImGui a pad's keys, for a program with pads of its own too: each frame, before imgui.new_frame, with
 * ImGuiBackendFlags_HasGamepad set.
 *
 * @param io The context's io.
 * @param state How the pad is.
 * @param pushed Which of its analog keys are down, from the last call; 0 to begin with.
 */
feed_gamepad :: fn(io : ptr[mut imgui.ImGuiIO], state : gamepad.State, pushed : ptr[mut u32]) {
    for row in BUTTON_KEYS {
        imgui.io_add_key_event(io, row.key, gamepad.is_held(state, row.button))
    }
    stick :: gamepad.STICK_DEAD_ZONE
    trigger :: gamepad.TRIGGER_DEAD_ZONE
    pushes :: Push.[
        pushed_by(.GamepadL2, state.left_trigger, trigger),
        pushed_by(.GamepadR2, state.right_trigger, trigger),
        pushed_by(.GamepadLStickLeft, -state.left_x, stick),
        pushed_by(.GamepadLStickRight, state.left_x, stick),
        pushed_by(.GamepadLStickUp, state.left_y, stick),
        pushed_by(.GamepadLStickDown, -state.left_y, stick),
        pushed_by(.GamepadRStickLeft, -state.right_x, stick),
        pushed_by(.GamepadRStickRight, state.right_x, stick),
        pushed_by(.GamepadRStickUp, state.right_y, stick),
        pushed_by(.GamepadRStickDown, -state.right_y, stick)
    ]
    for push, i in pushes {
        bit :: cast[u32](1) << cast[u32](i)
        was_down :: (pushed^ & bit) != 0
        down :: push.value > (if was_down { push.zone * LET_GO_WITHIN } else { push.zone })
        pushed^ = if down { pushed^ | bit } else { pushed^ & ~bit }
        imgui.io_add_key_analog_event(io, push.key, down, gamepad.past_dead_zone(max(push.value, 0.0), push.zone))
    }
}
