/*
 * What std/window on macOS works out without a window: the desktop's pixels for displays of the same and different
 * scales, there and back; keys by where they are, and by what the layout types there; and which side's modifier a
 * change of flags is of.
 */

package window_macos_test

import testing from "std:testing"
import window from "std:window"

/** Expect a place in points to be one in pixels, and that one to be the first. */
expect_place :: fn(
    t : ptr[mut testing.T],
    screens : window.Screen[],
    x : f64,
    y : f64,
    wanted : window.Point,
    location := #caller_location
) {
    testing.expect_eq(t, window.pixels_of(screens, x, y), wanted, "in pixels", location)
    back :: window.points_of(screens, wanted)
    testing.expect_eq(t, back.x, x, "back across", location)
    testing.expect_eq(t, back.y, y, "back down", location)
}

converts_places #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    retina :: window.Screen.{width = 1512, height = 982, scale = 2}
    expect_place(t, window.Screen.[retina], 0, 0, window.Point.{x = 0, y = 0})
    expect_place(t, window.Screen.[retina], 100.5, 20, window.Point.{x = 201, y = 40})
    // Off it, by its scale still
    expect_place(t, window.Screen.[retina], -10, 1000, window.Point.{x = -20, y = 2000})

    // Two of one scale meet
    beside :: window.Screen.[retina, window.Screen.{x = 1512, y = -100, width = 1000, height = 800, scale = 2}]
    expect_place(t, beside, 1511, 0, window.Point.{x = 3022, y = 0})
    expect_place(t, beside, 1512, 0, window.Point.{x = 3024, y = 0})
    expect_place(t, beside, 1512, -100, window.Point.{x = 3024, y = -200})

    // One of another scale has a pixel to a point from where it starts, and doesn't overlap the first
    mixed :: window.Screen.[
        retina,
        window.Screen.{x = 1512, y = 0, width = 1920, height = 1080, scale = 1},
        window.Screen.{x = -1920, y = 0, width = 1920, height = 1080, scale = 1}
    ]
    expect_place(t, mixed, 1511.5, 10, window.Point.{x = 3023, y = 20})
    expect_place(t, mixed, 1512, 0, window.Point.{x = 3024, y = 0})
    expect_place(t, mixed, 1612, 50, window.Point.{x = 3124, y = 50})
    expect_place(t, mixed, -1920, 7, window.Point.{x = -3840, y = 7})
    expect_place(t, mixed, -1, 7, window.Point.{x = -1921, y = 7})

    // With none, a point's a pixel
    none : window.Screen[]
    expect_place(t, none, 12, -7, window.Point.{x = 12, y = -7})
    return .Ok
}

names_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    Case :: struct {
        code  : u16,
        typed : u16,
        iso   : bool,
        key   : window.Key,
    }
    cases :: Case.[
        // A US layout
        Case.{code = 0x00, typed = 0x61, key = .A},
        Case.{code = 0x2E, typed = 0x6D, key = .M},
        Case.{code = 0x12, typed = 0x31, key = .Digit1},
        Case.{code = 0x2B, typed = 0x2C, key = .Comma},
        Case.{code = 0x32, typed = 0x60, key = .GraveAccent},
        Case.{code = 0x7B, typed = 0xF702, key = .Left},
        Case.{code = 0x24, typed = 0x0D, key = .Enter},
        Case.{code = 0x4C, typed = 0x03, key = .KeypadEnter},
        Case.{code = 0x47, typed = 0xF739, key = .NumLock},
        Case.{code = 0x72, typed = 0xF746, key = .Insert},
        Case.{code = 0x57, typed = 0x35, key = .Keypad5},
        Case.{code = 0x69, typed = 0xF710, key = .F13},
        // AZERTY: A where Q is, M where ; is, digits by where they are
        Case.{code = 0x0C, typed = 0x61, key = .A},
        Case.{code = 0x29, typed = 0x6D, key = .M},
        Case.{code = 0x2E, typed = 0x2C, key = .Comma},
        Case.{code = 0x12, typed = 0x26, key = .Digit1},
        // Dvorak: ' where Q is, Z where / is
        Case.{code = 0x0C, typed = 0x27, key = .Apostrophe},
        Case.{code = 0x2C, typed = 0x7A, key = .Z},
        // Letters of no Latin alphabet, and a dead key, by where they are
        Case.{code = 0x00, typed = 0x0444, key = .A},
        Case.{code = 0x21, typed = 0, key = .LeftBracket},
        // An ISO keyboard's two keys, sent the other way round
        Case.{code = 0x0A, typed = 0xA7, iso = true, key = .GraveAccent},
        Case.{code = 0x32, typed = 0x3C, iso = true, key = .IntlBackslash},
        // Without names
        Case.{code = 0x7F, key = .Unknown},
        Case.{code = 0xFFFF, typed = 0x61, key = .Unknown}
    ]
    for each in cases {
        testing.note(t, "code %, typing %", each.code, each.typed)
        testing.expect_eq(t, window.translate_key_code(each.code, each.typed, each.iso), each.key, "its key")
        testing.end_note(t)
    }
    return .Ok
}

tells_modifiers_sides #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Both Shifts' bits, then the right one's alone: the left's come up though Shift is still held
    testing.expect(t, window.modifier_is_down(.LeftShift, 0x20006), "the left, with both held")
    testing.expect(t, !window.modifier_is_down(.LeftShift, 0x20004), "not with only the right")
    testing.expect(t, window.modifier_is_down(.RightShift, 0x20004), "which is")
    testing.expect(t, !window.modifier_is_down(.LeftShift, 0), "none held")
    // An event without the sides' bits, as a program can make
    testing.expect(t, window.modifier_is_down(.LeftSuper, 0x100000), "by the flag for both")
    testing.expect(t, window.modifier_is_down(.RightControl, 0x42000), "the right Control")
    testing.expect(t, !window.modifier_is_down(.LeftControl, 0x42000), "not the left")
    testing.expect(t, window.modifier_is_down(.RightAlt, 0x80040), "the right Option")
    testing.expect(t, window.modifier_is_down(.RightSuper, 0x100010), "the right Command")
    testing.expect(t, !window.modifier_is_down(.A, 0x20006), "no modifier")
    return .Ok
}
