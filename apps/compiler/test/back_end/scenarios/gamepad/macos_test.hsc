package gamepad_test

// macOS' pads: one GameController makes for a program to set, which is no device's, read as those that are

#if OS == .Mac {
    import gamepad from "std:gamepad"
    import testing from "std:testing"

    SetValue :: alias fn(object : rawptr, selector : rawptr, value : f32) -> rawptr #calling_convention(.c) #no_context
    SetValues :: alias fn(
        object : rawptr,
        selector : rawptr,
        x : f32,
        y : f32
    ) -> rawptr #calling_convention(.c) #no_context

    press :: fn(profile : rawptr, name : cstring, value : f32) {
        _ = gamepad.message[SetValue]()(gamepad.send(profile, name), gamepad.sel_registerName("setValue:"), value)
    }

    push :: fn(profile : rawptr, name : cstring, x : f32, y : f32) {
        _ = gamepad.message[SetValues]()(
            gamepad.send(profile, name),
            gamepad.sel_registerName("setValueForXAxis:yAxis:"),
            x,
            y
        )
    }

    reads_a_controller #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        pads :: gamepad.open()
        defer gamepad.close(pads)
        testing.expect(t, pads.system.class != null, "the framework's there")
        pool :: gamepad.objc_autoreleasePoolPush()
        defer gamepad.objc_autoreleasePoolPop(pool)
        gamepad.update(pads)
        testing.expect(t, gamepad.state_of_controller(null) is_none, "none's none")

        made :: gamepad.send(pads.system.class, "controllerWithExtendedGamepad")
        profile :: gamepad.send(made, "extendedGamepad")
        still :: gamepad.state_of_controller(made) or_return missing(t, "it's one with sticks")
        testing.expect_eq(t, still, gamepad.State.{}, "nothing's held")
        press(profile, "buttonA", 1)
        press(profile, "buttonY", 1)
        press(profile, "rightShoulder", 1)
        press(profile, "rightTrigger", 0.25)
        push(profile, "leftThumbstick", -1, 0.5)
        push(profile, "rightThumbstick", 0, -1)
        push(profile, "dpad", 0, 1)
        state :: gamepad.state_of_controller(made) or_return missing(t, "still")
        expect_held(t, state, gamepad.Button.[.FaceDown, .FaceUp, .RightShoulder, .DpadUp], "what's held")
        expect_near(t, state.left_x, -1, "left")
        expect_near(t, state.left_y, 0.5, "half up")
        expect_near(t, state.right_y, -1, "down")
        expect_near(t, state.right_trigger, 0.25, "a little")
        expect_near(t, state.left_trigger, 0, "not at all")

        // It keeps its place while it's given, and has only one
        gamepad.take_place(&pads.system, made)
        gamepad.take_place(&pads.system, made)
        places := 0
        for each in pads.system.controllers {
            places += if each == made { 1 } else { 0 }
        }
        testing.expect_eq(t, places, 1, "one place")
        gamepad.update(pads)
        for each in pads.system.controllers {
            testing.expect(t, each != made, "which it leaves, as the system hasn't it")
        }
        return .Ok
    }
}
