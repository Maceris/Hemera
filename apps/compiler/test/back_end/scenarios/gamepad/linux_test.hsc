package gamepad_test

/*
 * Linux's pads: readings of them as each driver gives them, and one the kernel makes for the test through /dev/uinput,
 * which only root may use on most systems, so the rest skip it.
 */
#if OS == .Linux {
    import runtime from "base:runtime"
    import gamepad from "std:gamepad"
    import os from "std:os"
    import testing from "std:testing"
    import time from "std:time"

    /** Readings of a pad with these axes, each in the middle of 0 to 255, but for hats, at 0 of -1 to 1. */
    readings_with :: fn(vendor : u16, axes : usize[]) -> gamepad.Readings {
        made := gamepad.Readings.{vendor = vendor}
        for code in axes {
            made.axes_there |= cast[u64](1) << cast[u64](code)
            hat :: code == gamepad.ABS_HAT0X || code == gamepad.ABS_HAT0Y
            set_axis(
                &made,
                code,
                if hat {
                    gamepad.DeviceAxis.{minimum = -1, maximum = 1}
                }
                else {
                    gamepad.DeviceAxis.{value = 0, minimum = -100, maximum = 100}
                }
            )
        }
        return made
    }

    set_axis :: fn(readings : ptr[mut gamepad.Readings], code : usize, axis : gamepad.DeviceAxis) {
        if code < gamepad.AXES {
            readings.axes[code] = axis
        }
    }

    push_axis :: fn(readings : ptr[mut gamepad.Readings], code : usize, value : i32) {
        if code < gamepad.AXES {
            readings.axes[code].value = value
        }
    }

    hold_key :: fn(readings : ptr[mut gamepad.Readings], code : usize) {
        byte :: code / 8
        if byte < gamepad.KEY_BYTES {
            readings.keys[byte] |= cast[u8](1) << cast[u8](code % 8)
        }
    }

    reads_each_makers_face_buttons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        for vendor in u16.[0x045e, gamepad.SONY, gamepad.NINTENDO, 0] {
            by_rule :: vendor == gamepad.SONY || vendor == gamepad.NINTENDO
            north := readings_with(vendor, usize.[])
            hold_key(&north, gamepad.BTN_NORTH)
            expect_held(
                t,
                gamepad.state_of_readings(&north),
                gamepad.Button.[if by_rule { gamepad.Button.FaceUp } else { gamepad.Button.FaceLeft }],
                "BTN_NORTH, or BTN_X"
            )
            west := readings_with(vendor, usize.[])
            hold_key(&west, gamepad.BTN_WEST)
            expect_held(
                t,
                gamepad.state_of_readings(&west),
                gamepad.Button.[if by_rule { gamepad.Button.FaceLeft } else { gamepad.Button.FaceUp }],
                "BTN_WEST, or BTN_Y"
            )
        }
        return .Ok
    }

    reads_sticks_and_triggers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        // By USB: the right stick's RX and RY, the triggers Z and RZ, and the directional pad a hat
        wired := readings_with(
            0x045e,
            usize.[
                gamepad.ABS_X,
                gamepad.ABS_Y,
                gamepad.ABS_Z,
                gamepad.ABS_RX,
                gamepad.ABS_RY,
                gamepad.ABS_RZ,
                gamepad.ABS_HAT0X,
                gamepad.ABS_HAT0Y
            ]
        )
        set_axis(&wired, gamepad.ABS_Z, gamepad.DeviceAxis.{value = 255, maximum = 1023})
        set_axis(&wired, gamepad.ABS_RZ, gamepad.DeviceAxis.{maximum = 1023})
        still :: gamepad.state_of_readings(&wired)
        expect_held(t, still, gamepad.Button.[], "nothing's held")
        expect_near(t, still.left_x, 0, "nor pushed")
        expect_near(t, still.left_trigger, 0.249, "a trigger a little pulled")
        push_axis(&wired, gamepad.ABS_Y, -100)
        push_axis(&wired, gamepad.ABS_RX, 50)
        push_axis(&wired, gamepad.ABS_RY, 5000)
        push_axis(&wired, gamepad.ABS_RZ, 1023)
        push_axis(&wired, gamepad.ABS_HAT0X, 1)
        push_axis(&wired, gamepad.ABS_HAT0Y, -1)
        moved :: gamepad.state_of_readings(&wired)
        expect_near(t, moved.left_y, 1, "up is its least")
        expect_near(t, moved.right_x, 0.5, "halfway right")
        expect_near(t, moved.right_y, -1, "down, past its most")
        expect_near(t, moved.right_trigger, 1, "pulled")
        expect_held(t, moved, gamepad.Button.[.DpadUp, .DpadRight], "up and right")

        // By Bluetooth: the right stick's Z and RZ, and the triggers the pedals
        wireless := readings_with(
            0x045e,
            usize.[gamepad.ABS_X, gamepad.ABS_Y, gamepad.ABS_Z, gamepad.ABS_RZ, gamepad.ABS_GAS, gamepad.ABS_BRAKE]
        )
        push_axis(&wireless, gamepad.ABS_Z, -100)
        push_axis(&wireless, gamepad.ABS_RZ, -50)
        push_axis(&wireless, gamepad.ABS_GAS, 100)
        push_axis(&wireless, gamepad.ABS_BRAKE, -100)
        other :: gamepad.state_of_readings(&wireless)
        expect_near(t, other.right_x, -1, "left")
        expect_near(t, other.right_y, 0.5, "half up")
        expect_near(t, other.right_trigger, 1, "the gas")
        expect_near(t, other.left_trigger, 0, "not the brake")

        // Triggers that are buttons, a directional pad that is too, and an axis that can't move
        plain := readings_with(gamepad.NINTENDO, usize.[gamepad.ABS_X])
        set_axis(&plain, gamepad.ABS_X, gamepad.DeviceAxis.{value = 5, minimum = 5, maximum = 5})
        hold_key(&plain, gamepad.BTN_TR2)
        hold_key(&plain, gamepad.BTN_DPAD_LEFT)
        hold_key(&plain, gamepad.BTN_SELECT)
        simple :: gamepad.state_of_readings(&plain)
        testing.expect_eq(t, simple.right_trigger, 1, "ZR")
        testing.expect_eq(t, simple.left_trigger, 0, "not ZL")
        testing.expect_eq(t, simple.left_x, 0, "no axis")
        testing.expect_eq(t, simple.right_y, 0, "nor this")
        expect_held(t, simple, gamepad.Button.[.DpadLeft, .Back], "left, and -")
        return .Ok
    }

    names_devices #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        testing.expect_eq(t, gamepad.device_number("event0"), 0, "the first")
        testing.expect_eq(t, gamepad.device_number("event256"), 256, "one of many")
        for other in string.["event", "js0", "event1a", "mouse2", "event9999999", ""] {
            testing.expect(t, gamepad.device_number(other) is_none, other)
        }
        return .Ok
    }

    // SPEC: include/uapi/linux/uinput.h
    UI_DEV_CREATE  : u64 : 0x5501
    UI_DEV_DESTROY : u64 : 0x5502
    UI_DEV_SETUP   : u64 : 0x405c_5503
    UI_ABS_SETUP   : u64 : 0x401c_5504
    UI_SET_EVBIT   : u64 : 0x4004_5564
    UI_SET_KEYBIT  : u64 : 0x4004_5565

    #if TARGET_ARCH == .x86_64 {
        SYS_WRITE : u64 : 1
    }
    #else {
        SYS_WRITE : u64 : 64
    }

    /** What a made device is (uinput_setup). */
    MadeDevice :: struct {
        id : gamepad.DeviceId,
        name : u8[80],
        effects : u32,
    }

    /** An axis of one (uinput_abs_setup). */
    MadeAxis :: struct {
        code : u16,
        axis : gamepad.DeviceAxis,
    }

    /** What happened (input_event): a key's 1, an axis's 3, and a report's end 0. */
    Happening :: struct {
        seconds      : i64,
        microseconds : i64,
        kind         : u16,
        code         : u16,
        value        : i32,
    }

    /** Make an Xbox pad, or a keyboard that isn't one. Its file. */
    make_device :: fn(pad : bool) -> u64? {
        path :: "/dev/uinput\u{0}"
        // O_RDWR
        file :: runtime.linux_syscall(gamepad.SYS_OPENAT, gamepad.AT_FDCWD, cast[u64](path.data), 2, 0)
        if gamepad.failed(file) {
            return null
        }
        _ = runtime.linux_syscall(gamepad.SYS_IOCTL, file, UI_SET_EVBIT, 1)
        keys :: if pad { u64.[gamepad.BTN_SOUTH, gamepad.BTN_NORTH, gamepad.BTN_WEST] } else { u64.[30, 31, 32] }
        for key in keys {
            _ = runtime.linux_syscall(gamepad.SYS_IOCTL, file, UI_SET_KEYBIT, key)
        }
        if pad {
            _ = runtime.linux_syscall(gamepad.SYS_IOCTL, file, UI_SET_EVBIT, 3)
            for code in u16.[0, 1, 2, 3, 4, 5] {
                made := MadeAxis.{code = code, axis = gamepad.DeviceAxis.{minimum = -32768, maximum = 32767}}
                if code == gamepad.ABS_Z || code == gamepad.ABS_RZ {
                    made.axis.minimum = 0
                }
                _ = gamepad.ask(file, UI_ABS_SETUP, &made)
            }
        }
        about := MadeDevice.{id = gamepad.DeviceId.{bus = 3, vendor = 0x045e, product = 0x028e}}
        about.name[0] = 'T'
        if !gamepad.ask(file, UI_DEV_SETUP, &about)
            || gamepad.failed(runtime.linux_syscall(gamepad.SYS_IOCTL, file, UI_DEV_CREATE, 0)) {
            _ = runtime.linux_syscall(gamepad.SYS_CLOSE, file)
            return null
        }
        return file
    }

    /** Have something happen on a made device. */
    happen :: fn(file : u64, kind : u16, code : usize, value : i32) {
        for each in Happening.[Happening.{kind = kind, code = cast[u16](code), value = value}, Happening.{}] {
            event := each
            _ = runtime.linux_syscall(SYS_WRITE, file, cast[u64](&event), cast[u64](size_of(Happening)))
        }
    }

    /** Take a made device away. */
    destroy_device :: fn(file : u64) {
        _ = runtime.linux_syscall(gamepad.SYS_IOCTL, file, UI_DEV_DESTROY, 0)
        _ = runtime.linux_syscall(gamepad.SYS_CLOSE, file)
    }

    /** Update until there's a pad in a place, or none. False after 5 seconds. */
    wait_for_pad :: fn(pads : ptr[mut gamepad.Gamepads], index : usize, there : bool) -> bool {
        start :: time.monotonic()
        loop {
            gamepad.update(pads)
            if (gamepad.state_of(pads, index) is_some) == there {
                return true
            }
            if time.since(start).seconds >= 5 {
                return false
            }
            os.sleep_milliseconds(1)
        }
    }

    reads_a_pad_the_kernel_made #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        keyboard :: make_device(false) or_return testing.skip(t, "/dev/uinput isn't this user's")
        defer destroy_device(keyboard)
        pads :: gamepad.open()
        defer gamepad.close(pads)
        gamepad.update(pads)
        if gamepad.combined_state(pads) is_some {
            return testing.skip(t, "there's a real pad")
        }

        file :: make_device(true) or_return missing(t, "a pad's made")
        testing.expect(t, wait_for_pad(pads, 0, true), "one that comes later is seen, and a keyboard isn't")
        happen(file, 1, gamepad.BTN_NORTH, 1)
        happen(file, 3, gamepad.ABS_Y, -32768)
        happen(file, 3, gamepad.ABS_RZ, 32767)
        gamepad.update(pads)
        state :: gamepad.state_of(pads, 0) or_return missing(t, "it's there")
        expect_held(t, state, gamepad.Button.[.FaceLeft], "X")
        expect_near(t, state.left_y, 1, "up")
        expect_near(t, state.right_trigger, 1, "pulled")
        expect_near(t, state.left_x, 0, "nowhere across")

        // Another, and the first goes: each keeps its place
        second :: make_device(true) or_return missing(t, "another's made")
        testing.expect(t, wait_for_pad(pads, 1, true), "it's the second")
        happen(second, 1, gamepad.BTN_SOUTH, 1)
        destroy_device(file)
        testing.expect(t, wait_for_pad(pads, 0, false), "the first is gone")
        left :: gamepad.state_of(pads, 1) or_return missing(t, "and the second isn't")
        expect_held(t, left, gamepad.Button.[.FaceDown], "A")
        third :: make_device(true) or_return missing(t, "a third's made")
        testing.expect(t, wait_for_pad(pads, 0, true), "it takes the free place")

        // Those that are there to begin with, with what's held on them
        again :: gamepad.open()
        gamepad.update(again)
        both :: gamepad.combined_state(again) or_return missing(t, "they're seen at once")
        expect_held(t, both, gamepad.Button.[.FaceDown], "and A's still held")
        gamepad.close(again)
        destroy_device(second)
        destroy_device(third)
        testing.expect(t, wait_for_pad(pads, 1, false) && wait_for_pad(pads, 0, false), "and none")
        return .Ok
    }
}
