package gamepad_test

// PlayStation pads on Windows: what each kind reports, by cable and by Bluetooth, and the places they and XInput's take

#if OS == .Windows {
    import gamepad from "std:gamepad"
    import testing from "std:testing"

    Report :: alias u8[gamepad.REPORT_BYTES]

    /** A pad's report with nothing held or pushed: the sticks in the middle, and 8 for no direction. */
    still_report :: fn(number : u8, layout : gamepad.ReportLayout) -> Report {
        report : Report
        report[0] = number
        for i in cast[usize](0)..<4 {
            put(&report, layout.sticks + i, 128)
        }
        put(&report, layout.buttons, 8)
        return report
    }

    put :: fn(report : ptr[mut Report], index : usize, value : u8) {
        if index < gamepad.REPORT_BYTES {
            report[index] = value
        }
    }

    /** Expect everything to be read of a kind of report, by where its driver says each thing is. */
    expect_report :: fn(
        t : ptr[mut testing.T],
        model : gamepad.PlayStationModel,
        number : u8,
        count : usize,
        layout : gamepad.ReportLayout,
        what : string,
        location := #caller_location
    ) {
        report := still_report(number, layout)
        // What a DualShock 4's long reports say there's more than sound with
        if number == 0x11 {
            report[1] = 0x80
        }
        still :: gamepad.state_of_report(model, &report, count) or_else {
            testing.expect(t, false, what, location)
            return void
        }
        testing.expect_eq(t, still, gamepad.State.{}, what, location)

        // Down and right, cross and triangle; L1, options and R3; the PS button and the touchpad, which aren't read
        put(&report, layout.buttons, 3 | 0x20 | 0x80)
        put(&report, layout.buttons + 1, 0x01 | 0x20 | 0x80)
        put(&report, layout.buttons + 2, 0x03)
        put(&report, layout.sticks, 0)
        put(&report, layout.sticks + 1, 0)
        put(&report, layout.sticks + 2, 255)
        put(&report, layout.sticks + 3, 255)
        put(&report, layout.triggers, 255)
        put(&report, layout.triggers + 1, 51)
        state :: gamepad.state_of_report(model, &report, count) or_else {
            testing.expect(t, false, what, location)
            return void
        }
        expect_held(
            t,
            state,
            gamepad.Button.[.DpadDown, .DpadRight, .FaceDown, .FaceUp, .LeftShoulder, .Start, .RightStick],
            what,
            location
        )
        testing.expect_eq(t, state.left_x, -1, what, location)
        testing.expect_eq(t, state.left_y, 1, what, location)
        testing.expect_eq(t, state.right_x, 1, what, location)
        testing.expect_eq(t, state.right_y, -1, what, location)
        testing.expect_eq(t, state.left_trigger, 1, what, location)
        expect_near(t, state.right_trigger, 0.2, what, location)
    }

    reads_playstation_reports #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        short :: gamepad.ReportLayout.{sticks = 1, buttons = 5, triggers = 8}
        expect_report(t, .DualSense, 0x01, 64, .{sticks = 1, buttons = 8, triggers = 5}, "a DualSense by cable")
        expect_report(t, .DualSense, 0x31, 78, .{sticks = 2, buttons = 9, triggers = 6}, "by Bluetooth")
        expect_report(t, .DualSense, 0x01, 78, short, "by Bluetooth, before it's asked for more")
        expect_report(t, .DualShock4, 0x01, 64, short, "a DualShock 4 by cable")
        expect_report(t, .DualShock4Adapter, 0x01, 64, short, "through its adapter")
        expect_report(t, .DualShock4, 0x11, 547, .{sticks = 3, buttons = 7, triggers = 10}, "by Bluetooth")
        expect_report(t, .DualShock4, 0x01, 547, short, "by Bluetooth, before it's asked for more")

        // Those that say nothing of the pad
        other := still_report(0x11, short)
        other[1] = 0
        testing.expect(t, gamepad.state_of_report(.DualShock4, &other, 547) is_none, "only sound")
        testing.expect(t, gamepad.state_of_report(.DualSense, &other, 78) is_none, "another's number")
        other[0] = 0x01
        testing.expect(t, gamepad.state_of_report(.DualSense, &other, 4) is_none, "one that's cut off")
        return .Ok
    }

    reads_every_playstation_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        layout :: gamepad.ReportLayout.{sticks = 1, buttons = 8, triggers = 5}
        report := still_report(0x01, layout)
        seen : u32 = 0
        // Around with the clock, from up
        ways :: u32.[
            gamepad.button_bit(.DpadUp),
            gamepad.button_bit(.DpadUp) | gamepad.button_bit(.DpadRight),
            gamepad.button_bit(.DpadRight),
            gamepad.button_bit(.DpadRight) | gamepad.button_bit(.DpadDown),
            gamepad.button_bit(.DpadDown),
            gamepad.button_bit(.DpadDown) | gamepad.button_bit(.DpadLeft),
            gamepad.button_bit(.DpadLeft),
            gamepad.button_bit(.DpadLeft) | gamepad.button_bit(.DpadUp),
            0
        ]
        for wanted, way in ways {
            report[8] = cast[u8](way)
            state :: gamepad.state_of_report(.DualSense, &report, 64) or_return missing(t, "a state")
            testing.expect_eq(t, state.buttons, wanted, "the direction")
            seen |= state.buttons
        }
        rest :: gamepad.Button.[
            .FaceLeft, .FaceDown, .FaceRight, .FaceUp,
            .LeftShoulder, .RightShoulder, .Back, .Start, .LeftStick, .RightStick
        ]
        bits :: u16.[0x10, 0x20, 0x40, 0x80, 0x0100, 0x0200, 0x1000, 0x2000, 0x4000, 0x8000]
        for bit, i in bits {
            report[8] = 8 | cast[u8](bit & 0xFF)
            report[9] = cast[u8](bit >> 8)
            state :: gamepad.state_of_report(.DualSense, &report, 64) or_return missing(t, "a state")
            for button, k in rest {
                testing.expect_eq(t, gamepad.is_held(state, button), i == k, "one at a time")
            }
            seen |= state.buttons
        }
        testing.expect_eq(t, seen, 0x3FFF, "every button has its own")
        return .Ok
    }

    knows_an_adapter_with_no_pad #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        pad :: new(gamepad.PlayStationPad)
        defer free(pad)
        pad.model = .DualShock4Adapter
        pad.report = still_report(0x01, .{sticks = 1, buttons = 5, triggers = 8})
        pad.report[31] = 0x04
        gamepad.take_report(pad, 64)
        testing.expect(t, pad.state is_none, "none yet")
        pad.report[31] = 0
        gamepad.take_report(pad, 64)
        testing.expect(t, pad.state is_some, "one that's connected")
        pad.report[31] = 0x04
        gamepad.take_report(pad, 64)
        testing.expect(t, pad.state is_none, "and gone")
        // A pad itself has something else there
        pad.model = .DualShock4
        gamepad.take_report(pad, 64)
        testing.expect(t, pad.state is_some, "a pad's always there")
        return .Ok
    }

    finds_sonys_devices #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        Path :: struct {
            text : string,
            wanted : bool,
        }
        for row in Path.[
            Path.{text = "\\\\?\\hid#vid_054c&pid_0ce6&mi_03#7&1", wanted = true},
            Path.{text = "\\\\?\\HID#VID_054C&PID_0CE6", wanted = true},
            Path.{text = "\\\\?\\hid#{00001124}_vid&0002054c_pid&0ce6", wanted = true},
            Path.{text = "hid#vid_0054c", wanted = true},
            Path.{text = "\\\\?\\hid#vid_045e&pid_028e", wanted = false},
            Path.{text = "054", wanted = false}
        ] {
            path : u16[gamepad.PATH_UNITS]
            for byte, i in string_bytes(row.text) {
                if i < gamepad.PATH_UNITS {
                    path[i] = cast[u16](byte)
                }
            }
            testing.expect_eq(t, gamepad.is_sonys(&path), row.wanted, row.text)
        }
        testing.expect(t, gamepad.model_of_product(0x0CE6) == .DualSense, "a DualSense")
        testing.expect(t, gamepad.model_of_product(0x0268) is_none, "a PlayStation 3's isn't read")
        return .Ok
    }

    gives_pads_places #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        // Never updated, so none of the system's own come
        pads :: gamepad.open()
        defer gamepad.close(pads)
        first : gamepad.PadPlace = null
        second : gamepad.PadPlace = null
        a :: gamepad.State.{left_x = 1}
        b :: gamepad.State.{left_x = -1}
        gamepad.keep_in_place(pads, &first, a)
        gamepad.keep_in_place(pads, &second, b)
        testing.expect_eq(t, gamepad.state_of(pads, 0) or_else gamepad.State.{}, a, "the first is first")
        testing.expect_eq(t, gamepad.state_of(pads, 1) or_else gamepad.State.{}, b, "then the other")
        gamepad.keep_in_place(pads, &first, null)
        gamepad.keep_in_place(pads, &second, b)
        testing.expect(t, first is_none && gamepad.state_of(pads, 0) is_none, "the first is gone")
        testing.expect(t, gamepad.state_of(pads, 1) is_some, "and the other stays where it was")

        more : gamepad.PadPlace[gamepad.MAX_GAMEPADS]
        for &place in more {
            gamepad.keep_in_place(pads, place, a)
        }
        testing.expect(t, more[0] is_some && more[gamepad.MAX_GAMEPADS - 1] is_none, "there are only so many places")
        gamepad.keep_in_place(pads, &second, null)
        gamepad.keep_in_place(pads, &more[gamepad.MAX_GAMEPADS - 1], b)
        testing.expect_eq(t, gamepad.state_of(pads, 1) or_else gamepad.State.{}, b, "one that's left goes to another")
        return .Ok
    }
}
