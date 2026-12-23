/*
 * std/gamepad: pads that are made up, in their places and taken as one, dead zones, and what each system says of a pad
 * as this package's State: XInput's and PlayStation pads' on Windows, evdev's on Linux and GameController's on macOS.
 * Linux's is read from a pad the test has the kernel make too, where it may (/dev/uinput).
 */

package gamepad_test

import gamepad from "std:gamepad"
import testing from "std:testing"

/** Fail for something that should be there and isn't, and end the test. */
missing :: fn(t : ptr[mut testing.T], what : string, location := #caller_location) -> testing.Outcome {
    testing.expect(t, false, what, location)
    return .Error(.Failed)
}

/** Expect a stick or trigger to be about where it's meant. */
expect_near :: fn(t : ptr[mut testing.T], value : f32, wanted : f32, what : string, location := #caller_location) {
    off :: value - wanted
    testing.expect(t, off < 0.001 && off > -0.001, what, location)
}

/** Expect only these buttons to be held. */
expect_held :: fn(
    t : ptr[mut testing.T],
    state : gamepad.State,
    buttons : gamepad.Button[],
    what : string,
    location := #caller_location
) {
    wanted : u32 = 0
    for button in buttons {
        wanted |= gamepad.button_bit(button)
        testing.expect(t, gamepad.is_held(state, button), what, location)
    }
    testing.expect_eq(t, state.buttons, wanted, what, location)
}

makes_pads_up #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    pads :: gamepad.open()
    defer gamepad.close(pads)
    testing.expect(t, gamepad.combined_state(pads) is_none, "none before an update")
    testing.expect(t, gamepad.state_of(pads, gamepad.MAX_GAMEPADS) is_none, "nor past the last place")

    // At the far end, where no real pad is likely to be
    one :: gamepad.MAX_GAMEPADS - 1
    other :: gamepad.MAX_GAMEPADS - 2
    first :: gamepad.State.{buttons = gamepad.button_bit(.FaceDown), left_x = -0.5, left_y = 0.5, left_trigger = 0.25}
    gamepad.make_up(pads, one, first)
    second :: gamepad.State.{
        buttons = gamepad.button_bit(.Start),
        left_x = 0.6,
        right_y = -1,
        left_trigger = 0.5,
        right_trigger = 1,
    }
    gamepad.make_up(pads, other, second)
    gamepad.make_up(pads, gamepad.MAX_GAMEPADS, second)
    gamepad.update(pads)
    kept :: gamepad.state_of(pads, one) or_return missing(t, "it's still there after an update")
    testing.expect_eq(t, kept, first, "as it was made")

    both :: gamepad.combined_state(pads, true) or_return missing(t, "there are two")
    expect_held(t, both, gamepad.Button.[.FaceDown, .Start], "what's held on either")
    expect_near(t, both.left_x, -0.5, "the stick that's pushed further, across")
    expect_near(t, both.left_y, 0.5, "and up, together")
    expect_near(t, both.right_y, -1, "the other's")
    expect_near(t, both.left_trigger, 0.5, "the trigger pulled further")
    expect_near(t, both.right_trigger, 1, "and the other")

    gamepad.make_up(pads, other, null)
    alone :: gamepad.combined_state(pads, true) or_return missing(t, "there's one")
    testing.expect_eq(t, alone, first, "it alone")
    gamepad.make_up(pads, one, null)
    testing.expect(t, gamepad.combined_state(pads, true) is_none, "and none")
    gamepad.update(pads)
    testing.expect(t, gamepad.state_of(pads, one) is_none, "nor after an update")
    return .Ok
}

leaves_dead_zones #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    zone :: gamepad.STICK_DEAD_ZONE
    for still in f32.[0, 0.1, -0.1, zone, -zone] {
        testing.expect_eq(t, gamepad.past_dead_zone(still, zone), 0, "within it")
    }
    expect_near(t, gamepad.past_dead_zone(0.26, zone), 0.0133, "from nothing at its edge")
    expect_near(t, gamepad.past_dead_zone(0.625, zone), 0.5, "halfway")
    expect_near(t, gamepad.past_dead_zone(-0.625, zone), -0.5, "the other way")
    expect_near(t, gamepad.past_dead_zone(1, zone), 1, "all of it")
    expect_near(t, gamepad.past_dead_zone(-1.5, zone), -1, "and no more")
    expect_near(t, gamepad.past_dead_zone(0.5, 0), 0.5, "with none, as it is")
    return .Ok
}

#if OS == .Windows {
    reads_xinput #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        testing.expect_eq(t, gamepad.state_of_xinput(gamepad.XInputState.{}), gamepad.State.{}, "nothing")
        read :: gamepad.XInputState.{
            // A, Y, up and the right shoulder
            buttons = 0x1000 | 0x8000 | 0x0001 | 0x0200,
            left_trigger = 255,
            right_trigger = 51,
            left_x = -32768,
            left_y = 32767,
            right_x = 16384,
            right_y = -1,
        }
        state :: gamepad.state_of_xinput(read)
        expect_held(t, state, gamepad.Button.[.FaceDown, .FaceUp, .DpadUp, .RightShoulder], "the buttons")
        testing.expect_eq(t, state.left_x, -1, "all the way left, and no more")
        testing.expect_eq(t, state.left_y, 1, "all the way up")
        expect_near(t, state.right_x, 0.5, "halfway")
        expect_near(t, state.right_y, 0, "still")
        testing.expect_eq(t, state.left_trigger, 1, "pulled")
        expect_near(t, state.right_trigger, 0.2, "a little")
        seen : u32 = 0
        for row in gamepad.XINPUT_BUTTONS {
            seen |= gamepad.button_bit(row.button)
        }
        testing.expect_eq(t, seen, 0x3FFF, "every button has its own")
        return .Ok
    }

    finds_xinput #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        pads :: gamepad.open()
        defer gamepad.close(pads)
        if pads.system.get_state is_none {
            return testing.skip(t, "no XInput here")
        }
        for i in 0..<3 {
            _ = i
            gamepad.update(pads)
        }
        testing.expect(t, pads.system.looked, "every place was asked")
        return .Ok
    }
}
