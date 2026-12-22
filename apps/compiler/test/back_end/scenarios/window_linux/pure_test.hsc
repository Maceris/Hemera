/*
 * What std/window on Linux works out without a display: a display's name, its cookie, what the server says of itself,
 * keys by the layout and by where they are, what dead keys make, the displays and what docked bars leave of them, a
 * theme's pointer pictures, and the axes a wheel turns.
 */

package window_linux_test

import runtime from "base:runtime"
import testing from "std:testing"
import window from "std:window"

/** Add little-endian u32s to bytes. */
put_words :: fn(out : ptr[mut u8[..]], words : u32[]) {
    for word in words {
        window.put32(out, word)
    }
}

reads_display_names #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, window.parse_display(":0"), window.DisplayName.{host = ""}, "this machine's first")
    testing.expect_eq(t, window.parse_display("unix:12.3"), window.DisplayName.{host = "", number = 12, screen = 3}, "")
    testing.expect_eq(
        t,
        window.parse_display("localhost:10.0"),
        window.DisplayName.{host = "localhost", number = 10},
        "one ssh forwards"
    )
    for wrong in string.["", "0", ":", ":x", ":1.", ":99999999999999999999", ":70000", ":-1"] {
        testing.expect(t, window.parse_display(wrong) is_none, wrong)
    }
    return .Ok
}

/** Add an .Xauthority entry. */
put_entry :: fn(out : ptr[mut u8[..]], family : u16, host : string, number : string, kind : string, cookie : string) {
    runtime.array_add(out, cast[u8](family >> 8))
    runtime.array_add(out, cast[u8](family & 0xFF))
    for text in string.[host, number, kind, cookie] {
        runtime.array_add(out, 0)
        runtime.array_add(out, cast[u8](text.count & 0xFF))
        window.put_bytes(out, string_bytes(text))
    }
}

finds_cookies #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    file : u8[..]
    defer array_free(&file)
    put_entry(&file, 256, "elsewhere", "0", window.COOKIE_NAME, "not this machine")
    put_entry(&file, 256, "here", "1", window.COOKIE_NAME, "another display")
    put_entry(&file, 256, "here", "0", "XDM-AUTHORIZATION-1", "another way in")
    put_entry(&file, 256, "here", "0", window.COOKIE_NAME, "the one")
    put_entry(&file, 65535, "", "", window.COOKIE_NAME, "any")
    testing.expect(t, window.same_text(window.find_cookie(file, "here", 0), "the one"), "this display's")
    testing.expect(t, window.same_text(window.find_cookie(file, "here", 1), "another display"), "the next's")
    testing.expect(t, window.same_text(window.find_cookie(file, "here", 7), "any"), "one for any display")
    testing.expect_eq(t, window.find_cookie(u8.[], "here", 0).count, 0, "none in an empty file")
    // Cut short anywhere, it's never read past
    for count in 0..<file.count {
        if count <= file.count {
            _ = window.find_cookie(file[0..<count], "here", 7)
        }
    }
    return .Ok
}

reads_the_scale #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, window.scale_of_resources("Xft.antialias:\t1\nXft.dpi:\t144\nXft.rgba: none"), 1.5, "144 dpi")
    testing.expect_eq(t, window.scale_of_resources("Xft.dpi: 192.0\n"), 2, "with a point")
    testing.expect_eq(t, window.scale_of_resources("*dpi: 192\nXft.dpis: 192"), 1, "not another's")
    testing.expect_eq(t, window.scale_of_resources("Xft.dpi: many"), 1, "nonsense")
    testing.expect_eq(t, window.scale_of_resources("Xft.dpi: 5"), 1, "too small to be so")
    return .Ok
}

gives_characters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    Pair :: struct {
        keysym : u32,
        character : u32,
    }
    for pair in Pair.[
        Pair.{keysym = 0x61, character = 0x61},
        Pair.{keysym = 0xE9, character = 0xE9},
        // Aogonek, Cyrillic_a, Greek_omega, EuroSign, and one given by its code point
        Pair.{keysym = 0x1A1, character = 0x104},
        Pair.{keysym = 0x6C1, character = 0x430},
        Pair.{keysym = 0x7F9, character = 0x3C9},
        Pair.{keysym = 0x20AC, character = 0x20AC},
        Pair.{keysym = 0x0101F600, character = 0x1F600},
        // The keypad's 7, + and =
        Pair.{keysym = 0xFFB7, character = 0x37},
        Pair.{keysym = 0xFFAB, character = 0x2B},
        Pair.{keysym = 0xFFBD, character = 0x3D},
        // Return, Shift_L, dead_acute, NoSymbol, and one between two runs
        Pair.{keysym = 0xFF0D, character = 0},
        Pair.{keysym = 0xFFE1, character = 0},
        Pair.{keysym = 0xFE51, character = 0},
        Pair.{keysym = 0, character = 0},
        Pair.{keysym = 0x1A4, character = 0},
        Pair.{keysym = 0xFFFFFFFF, character = 0}
    ] {
        testing.expect_eq(t, window.character_of_keysym(pair.keysym), pair.character, "what it types")
    }
    before : u32 = 0
    for i in 0..<window.KEYSYM_RUNS.count / 3 {
        first :: cast[u32](window.KEYSYM_RUNS[i * 3])
        testing.expect(t, first >= before, "in order, none in two")
        before = first + cast[u32](window.KEYSYM_RUNS[i * 3 + 1])
    }
    return .Ok
}

accents_letters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    acute, alone :: window.accent_of_keysym(0xFE51)
    testing.expect_eq(t, window.accented(0x65, acute), 0xE9, "e and acute")
    testing.expect_eq(t, alone, 0xB4, "acute on its own")
    testing.expect_eq(t, window.accented(0x78, acute), 0, "x has none")
    stroke, _ :: window.accent_of_keysym(0xFE63)
    testing.expect_eq(t, window.accented(0x6F, stroke), 0xF8, "o with a stroke")
    none, _ :: window.accent_of_keysym(0x65)
    testing.expect_eq(t, none, 0, "e isn't an accent")
    return .Ok
}

names_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    Named :: struct {
        place  : u8,
        keysym : u32,
        key    : window.Key,
        what   : string,
    }
    for each in Named.[
        Named.{place = 16, keysym = 0x71, key = .Q, what = "Q"},
        Named.{place = 16, keysym = 0x61, key = .A, what = "A on AZERTY"},
        Named.{place = 39, keysym = 0x6D, key = .M, what = "M on AZERTY"},
        Named.{place = 16, keysym = 0x27, key = .Apostrophe, what = "' on Dvorak"},
        Named.{place = 16, keysym = 0x6CA, key = .Q, what = "a Cyrillic letter, by its place"},
        Named.{place = 2, keysym = 0x26, key = .Digit1, what = "1 on AZERTY, which types &"},
        Named.{place = 26, keysym = 0xFE52, key = .LeftBracket, what = "a dead key, by its place"},
        Named.{place = 58, keysym = 0xFF1B, key = .Escape, what = "Caps Lock made Escape"},
        Named.{place = 71, keysym = 0xFF95, key = .Keypad7, what = "the keypad's 7, with Num Lock off"},
        Named.{place = 71, keysym = 0xFFB7, key = .Keypad7, what = "and on"},
        Named.{place = 96, keysym = 0xFF8D, key = .KeypadEnter, what = "the keypad's Enter"},
        Named.{place = 15, keysym = 0xFE20, key = .Tab, what = "Shift and Tab"},
        Named.{place = 100, keysym = 0xFE03, key = .RightAlt, what = "AltGr"},
        Named.{place = 183, keysym = 0, key = .F13, what = "F13"},
        Named.{place = 194, keysym = 0, key = .F24, what = "F24"},
        Named.{place = 88, keysym = 0xFFC9, key = .F12, what = "F12"},
        Named.{place = 86, keysym = 0x3C, key = .IntlBackslash, what = "ISO's extra key"},
        Named.{place = 163, keysym = 0x1008FF17, key = .Unknown, what = "next track"}
    ] {
        testing.expect_eq(t, window.translate_x_key(each.place + 8, each.keysym), each.key, each.what)
    }
    testing.expect_eq(t, window.translate_x_key(0, 0), window.Key.Unknown, "no key has a code below 8")
    testing.expect_eq(t, window.translate_x_key(255, 0), window.Key.Unknown, "nor one past the last")
    return .Ok
}

/** Make XkbGetMap's reply for two keys: 24 of two groups (q and Q; Cyrillic), 25 of one with AltGr. */
keyboard_reply :: fn(out : ptr[mut u8[..]]) {
    for i in 0..<40 {
        runtime.array_add(out, 0)
    }
    // Two types, two keys from 24
    if out.count >= 40 {
        out^[15] = 2
        out^[17] = 24
        out^[20] = 2
    }
    // ALPHABETIC: Shift or Lock for the second level, and one that keeps Lock
    window.put_bytes(out, u8.[3, 3, 0, 0, 2, 2, 1, 0])
    window.put_bytes(out, u8.[1, 1, 1, 1, 0, 0, 0, 0])
    window.put_bytes(out, u8.[1, 2, 1, 2, 0, 0, 0, 0])
    put_words(out, u32.[0, 0x0202])
    // Shift, AltGr (Mod5), both; and an entry that isn't active, though its bits are
    window.put_bytes(out, u8.[0x81, 1, 0, 0, 4, 4, 0, 0])
    window.put_bytes(out, u8.[0, 1, 3, 1, 0, 0, 0, 0])
    window.put_bytes(out, u8.[1, 1, 1, 1, 0, 0, 0, 0])
    window.put_bytes(out, u8.[1, 0x80, 2, 0, 0, 0, 0, 0])
    window.put_bytes(out, u8.[1, 0x81, 3, 0, 0, 0, 0, 0])
    window.put_bytes(out, u8.[0, 0, 0, 0, 2, 2, 4, 0])
    put_words(out, u32.[0x71, 0x51, 0x6CA, 0x6EA])
    window.put_bytes(out, u8.[1, 0, 0, 0, 1, 4, 4, 0])
    put_words(out, u32.[0x65, 0x45, 0x20AC, 0xA2])
}

reads_keyboards #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    reply : u8[..]
    defer array_free(&reply)
    keyboard_reply(&reply)
    keyboard :: runtime.new(window.Keyboard)
    defer {
        array_free(&keyboard.types)
        array_free(&keyboard.entries)
        array_free(&keyboard.symbols)
        runtime.free(keyboard)
    }
    // Twice over, as when the layout changes: the second takes the first's place
    window.parse_keyboard(reply, keyboard)
    window.parse_keyboard(reply, keyboard)
    CYRILLIC : u32 : 1 << 13
    THIRD : u32 : 2 << 13
    testing.expect_eq(t, window.keysym_of(keyboard, 24, 0), 0x71, "q")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, 1), 0x51, "with Shift")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, 2), 0x51, "with Caps Lock")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, 3), 0x71, "with both")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, 4 | 0x10), 0x71, "Control and Num Lock are nothing to it")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, CYRILLIC), 0x6CA, "the second layout's")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, CYRILLIC | 1), 0x6EA, "with Shift")
    testing.expect_eq(t, window.keysym_of(keyboard, 24, THIRD), 0x71, "a third wraps round to the first")
    testing.expect_eq(t, window.keysym_of(keyboard, 25, 0), 0x65, "e")
    testing.expect_eq(t, window.keysym_of(keyboard, 25, 1), 0x45, "E")
    testing.expect_eq(t, window.keysym_of(keyboard, 25, 0x80), 0x20AC, "with AltGr")
    testing.expect_eq(t, window.keysym_of(keyboard, 25, 0x81), 0xA2, "with both")
    testing.expect_eq(t, window.keysym_of(keyboard, 25, 2), 0x45, "Caps Lock, which its type doesn't look at")
    testing.expect_eq(t, window.keysym_of(keyboard, 26, 0), 0, "a key there's nothing on")
    for count in 0..<reply.count {
        if count <= reply.count {
            window.parse_keyboard(reply[0..<count], keyboard)
            _ = window.keysym_of(keyboard, 25, 0x81)
        }
    }
    return .Ok
}

reads_displays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    reply : u8[..]
    screens : window.X11Screen[..]
    defer array_free(&reply)
    defer array_free(&screens)
    // One left of the primary, with two outputs, and the primary
    put_words(&reply, u32.[1, 0, 0, 2, 3, 0, 0, 0])
    put_words(&reply, u32.[5, 2 << 16, 0 | (100 << 16), 1280 | (1024 << 16), 300, 200, 71, 72])
    put_words(&reply, u32.[6, 1 | (1 << 16), 1280, 1920 | (1080 << 16), 500, 300, 73])
    window.parse_screens(reply, &screens)
    if screens.count != 2 {
        testing.expect_eq(t, screens.count, 2, "both")
        return .Ok
    }
    first :: screens[0]
    second :: screens[1]
    primary :: window.Area.{x = 1280, width = 1920, height = 1080}
    testing.expect_eq(t, first.area, primary, "the primary first")
    testing.expect_eq(t, first.output, 73, "its output")
    testing.expect_eq(t, second.area, window.Area.{y = 100, width = 1280, height = 1024}, "then the other")
    testing.expect_eq(t, second.output, 71, "its first output")
    // What's left by a bar at the top of the primary, across both displays
    areas : u8[..]
    defer array_free(&areas)
    testing.expect_eq(t, window.work_area_of(primary, areas), primary, "all of it, when nothing's said")
    put_words(&areas, u32.[0, 32, 3200, 1048])
    testing.expect_eq(
        t,
        window.work_area_of(primary, areas),
        window.Area.{x = 1280, y = 32, width = 1920, height = 1048},
        "its part of what's across both"
    )
    array_reset(&areas)
    put_words(&areas, u32.[0, 100, 1280, 1024, 1280, 27, 1920, 1053])
    testing.expect_eq(
        t,
        window.work_area_of(primary, areas),
        window.Area.{x = 1280, y = 27, width = 1920, height = 1053},
        "its own, when each has one"
    )
    array_reset(&areas)
    put_words(&areas, u32.[5000, 0, 100, 100])
    testing.expect_eq(t, window.work_area_of(primary, areas), primary, "all of it, when it's elsewhere")
    return .Ok
}

chooses_pointer_pictures #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    file : u8[..]
    defer array_free(&file)
    // "Xcur", and two pictures, of 24 and 48 pixels nominally, 2 by 1 and 1 by 1 really, and a comment
    put_words(&file, u32.[0x72756358, 16, 0x10000, 3])
    put_words(&file, u32.[0xFFFE0001, 1, 0, 0xFFFD0002, 24, 52, 0xFFFD0002, 48, 96])
    put_words(&file, u32.[36, 0xFFFD0002, 24, 1, 2, 1, 1, 0, 0, 0xFF112233, 0x80404040])
    put_words(&file, u32.[36, 0xFFFD0002, 48, 1, 1, 1, 0, 0, 0, 0xFFFFFFFF])
    small := window.choose_pointer_image(file, 30) or_else window.PointerImage.{pixels = u8.[]}
    testing.expect_eq(t, small.width, 2, "the nearest")
    testing.expect_eq(t, small.hot, window.Point.{x = 1}, "its hot spot")
    testing.expect_eq(t, small.pixels.count, 8, "its pixels")
    large := window.choose_pointer_image(file, 400) or_else window.PointerImage.{pixels = u8.[]}
    testing.expect_eq(t, large.width, 1, "the largest, for more than there is")
    if file.count > 1 {
        testing.expect(t, window.choose_pointer_image(file[0..<file.count - 1], 48) is_none, "one cut short")
    }
    testing.expect(t, window.choose_pointer_image(string_bytes("PNG, or so it says"), 24) is_none, "another file")
    return .Ok
}

reads_axes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    reply : u8[..]
    axes : window.ScrollAxis[..]
    defer array_free(&reply)
    defer array_free(&axes)
    put_words(&reply, u32.[1, 0, 1, 0, 0, 0, 0, 0])
    // A device with a 5-letter name, and four classes: a button's, axis 3's, and that it scrolls 15 down or -2 across
    put_words(&reply, u32.[2 | (1 << 16), 3 | (4 << 16), 5 | (1 << 16)])
    window.put_bytes(&reply, string_bytes("mouse\0\0\0"))
    put_words(&reply, u32.[1 | (2 << 16), 2])
    put_words(&reply, u32.[2 | (11 << 16), 2 | (3 << 16), 0, 0, 0, 0, 0, 100, 0x80000000, 0, 0])
    put_words(&reply, u32.[3 | (6 << 16), 2 | (3 << 16), 1, 0, 15, 0])
    put_words(&reply, u32.[3 | (6 << 16), 2 | (2 << 16), 2, 0, 0xFFFFFFFE, 0])
    window.parse_axes(reply, &axes)
    if axes.count != 2 {
        testing.expect_eq(t, axes.count, 2, "both that scroll")
        return .Ok
    }
    down :: axes[0]
    across :: axes[1]
    testing.expect_eq(t, down, window.ScrollAxis.{number = 3, notch = 15, value = 100.5}, "down")
    testing.expect_eq(t, across, window.ScrollAxis.{number = 2, horizontal = true, notch = -2}, "across")
    // An event with a word of buttons, and where axes 0, 1 and 3 are
    event : u8[..]
    defer array_free(&event)
    for i in 0..<12 {
        window.put32(&event, 0)
    }
    put_words(&event, u32.[1 | (1 << 16), 0, 0, 0, 0, 0, 0, 0, 0, 0b1011, 10, 0, 20, 0, 0xFFFFFFFF, 0x40000000])
    testing.expect_eq(t, window.axis_value(event, 1), 20, "the second")
    testing.expect_eq(t, window.axis_value(event, 3), -0.75, "the third there, a fraction below 0")
    testing.expect(t, window.axis_value(event, 2) is_none, "one that didn't move")
    testing.expect(t, window.axis_value(event, 200) is_none, "one there's no bit for")
    return .Ok
}
