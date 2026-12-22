package ui_retained_bindings

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * Chords as text, both ways: "ctrl+shift+f3" in files, "Ctrl+Shift+F3" for people. Every name is this package's own and
 * stays as it is, as players' files have them.
 */

/**
 * A key, mouse button, turn of the wheel or pad button, with the modifiers to hold with it: ImGui's, ImGuiMod_ flags
 * and an ImGuiKey, or one of the WHEEL_ keys below. One of modifiers alone has no key. 0 is no chord.
 *
 * As in ImGui, on a Mac ImGuiMod_Ctrl and LeftCtrl are its Command key, and ImGuiMod_Super and LeftSuper its Control;
 * text says which key it is.
 */
Chord :: alias imgui.ImGuiKeyChord

/** No chord: "none". */
NO_CHORD : Chord : 0

/** The wheel turned away from the user. ImGui has one key for both ways. */
WHEEL_UP : u32 : 0xff0
/** The wheel turned to the user. */
WHEEL_DOWN : u32 : 0xff1
/** The wheel turned or pushed to the left. */
WHEEL_LEFT : u32 : 0xff2
/** The wheel turned or pushed to the right. */
WHEEL_RIGHT : u32 : 0xff3

/** What a key's called. */
KeyName :: struct {
    /** Its ImGuiKey, or a WHEEL_ key. */
    key : u32,
    /** In files. */
    name : string,
    /** For people. */
    label : string,
}

/** A row of KEYS. */
named :: fn(key : imgui.ImGuiKey, name #escaping : string, label #escaping : string) -> KeyName {
    return KeyName.{key = cast[u32](key), name = name, label = label}
}

/** Every key there is but ImGui's MouseWheelX and Y, and its Ctrl and Super keys, which MODIFIER_KEYS has. */
KEYS :: KeyName.[
    named(.Tab, "tab", "Tab"),
    named(.LeftArrow, "left", "Left"),
    named(.RightArrow, "right", "Right"),
    named(.UpArrow, "up", "Up"),
    named(.DownArrow, "down", "Down"),
    named(.PageUp, "page-up", "Page Up"),
    named(.PageDown, "page-down", "Page Down"),
    named(.Home, "home", "Home"),
    named(.End, "end", "End"),
    named(.Insert, "insert", "Insert"),
    named(.Delete, "delete", "Delete"),
    named(.Backspace, "backspace", "Backspace"),
    named(.Space, "space", "Space"),
    named(.Enter, "enter", "Enter"),
    named(.Escape, "escape", "Escape"),
    named(.Menu, "menu", "Menu"),
    named(.Key0, "0", "0"),
    named(.Key1, "1", "1"),
    named(.Key2, "2", "2"),
    named(.Key3, "3", "3"),
    named(.Key4, "4", "4"),
    named(.Key5, "5", "5"),
    named(.Key6, "6", "6"),
    named(.Key7, "7", "7"),
    named(.Key8, "8", "8"),
    named(.Key9, "9", "9"),
    named(.A, "a", "A"),
    named(.B, "b", "B"),
    named(.C, "c", "C"),
    named(.D, "d", "D"),
    named(.E, "e", "E"),
    named(.F, "f", "F"),
    named(.G, "g", "G"),
    named(.H, "h", "H"),
    named(.I, "i", "I"),
    named(.J, "j", "J"),
    named(.K, "k", "K"),
    named(.L, "l", "L"),
    named(.M, "m", "M"),
    named(.N, "n", "N"),
    named(.O, "o", "O"),
    named(.P, "p", "P"),
    named(.Q, "q", "Q"),
    named(.R, "r", "R"),
    named(.S, "s", "S"),
    named(.T, "t", "T"),
    named(.U, "u", "U"),
    named(.V, "v", "V"),
    named(.W, "w", "W"),
    named(.X, "x", "X"),
    named(.Y, "y", "Y"),
    named(.Z, "z", "Z"),
    named(.F1, "f1", "F1"),
    named(.F2, "f2", "F2"),
    named(.F3, "f3", "F3"),
    named(.F4, "f4", "F4"),
    named(.F5, "f5", "F5"),
    named(.F6, "f6", "F6"),
    named(.F7, "f7", "F7"),
    named(.F8, "f8", "F8"),
    named(.F9, "f9", "F9"),
    named(.F10, "f10", "F10"),
    named(.F11, "f11", "F11"),
    named(.F12, "f12", "F12"),
    named(.F13, "f13", "F13"),
    named(.F14, "f14", "F14"),
    named(.F15, "f15", "F15"),
    named(.F16, "f16", "F16"),
    named(.F17, "f17", "F17"),
    named(.F18, "f18", "F18"),
    named(.F19, "f19", "F19"),
    named(.F20, "f20", "F20"),
    named(.F21, "f21", "F21"),
    named(.F22, "f22", "F22"),
    named(.F23, "f23", "F23"),
    named(.F24, "f24", "F24"),
    named(.Apostrophe, "apostrophe", "'"),
    named(.Comma, "comma", ","),
    named(.Minus, "minus", "-"),
    named(.Period, "period", "."),
    named(.Slash, "slash", "/"),
    named(.Semicolon, "semicolon", ";"),
    named(.Equal, "equal", "="),
    named(.LeftBracket, "left-bracket", "["),
    named(.Backslash, "backslash", "\\"),
    named(.RightBracket, "right-bracket", "]"),
    named(.GraveAccent, "grave", "`"),
    named(.CapsLock, "caps-lock", "Caps Lock"),
    named(.ScrollLock, "scroll-lock", "Scroll Lock"),
    named(.NumLock, "num-lock", "Num Lock"),
    named(.PrintScreen, "print-screen", "Print Screen"),
    named(.Pause, "pause", "Pause"),
    named(.Keypad0, "keypad-0", "Keypad 0"),
    named(.Keypad1, "keypad-1", "Keypad 1"),
    named(.Keypad2, "keypad-2", "Keypad 2"),
    named(.Keypad3, "keypad-3", "Keypad 3"),
    named(.Keypad4, "keypad-4", "Keypad 4"),
    named(.Keypad5, "keypad-5", "Keypad 5"),
    named(.Keypad6, "keypad-6", "Keypad 6"),
    named(.Keypad7, "keypad-7", "Keypad 7"),
    named(.Keypad8, "keypad-8", "Keypad 8"),
    named(.Keypad9, "keypad-9", "Keypad 9"),
    named(.KeypadDecimal, "keypad-decimal", "Keypad ."),
    named(.KeypadDivide, "keypad-divide", "Keypad /"),
    named(.KeypadMultiply, "keypad-multiply", "Keypad *"),
    named(.KeypadSubtract, "keypad-subtract", "Keypad -"),
    named(.KeypadAdd, "keypad-add", "Keypad +"),
    named(.KeypadEnter, "keypad-enter", "Keypad Enter"),
    named(.KeypadEqual, "keypad-equal", "Keypad ="),
    named(.AppBack, "app-back", "Browser Back"),
    named(.AppForward, "app-forward", "Browser Forward"),
    named(.Oem102, "oem-102", "Non-US Backslash"),
    named(.GamepadStart, "start", "Start"),
    named(.GamepadBack, "back", "Back"),
    named(.GamepadFaceLeft, "face-left", "Face Left"),
    named(.GamepadFaceRight, "face-right", "Face Right"),
    named(.GamepadFaceUp, "face-up", "Face Up"),
    named(.GamepadFaceDown, "face-down", "Face Down"),
    named(.GamepadDpadLeft, "dpad-left", "D-pad Left"),
    named(.GamepadDpadRight, "dpad-right", "D-pad Right"),
    named(.GamepadDpadUp, "dpad-up", "D-pad Up"),
    named(.GamepadDpadDown, "dpad-down", "D-pad Down"),
    named(.GamepadL1, "left-shoulder", "Left Shoulder"),
    named(.GamepadR1, "right-shoulder", "Right Shoulder"),
    named(.GamepadL2, "left-trigger", "Left Trigger"),
    named(.GamepadR2, "right-trigger", "Right Trigger"),
    named(.GamepadL3, "left-stick", "Left Stick Press"),
    named(.GamepadR3, "right-stick", "Right Stick Press"),
    named(.GamepadLStickLeft, "left-stick-left", "Left Stick Left"),
    named(.GamepadLStickRight, "left-stick-right", "Left Stick Right"),
    named(.GamepadLStickUp, "left-stick-up", "Left Stick Up"),
    named(.GamepadLStickDown, "left-stick-down", "Left Stick Down"),
    named(.GamepadRStickLeft, "right-stick-left", "Right Stick Left"),
    named(.GamepadRStickRight, "right-stick-right", "Right Stick Right"),
    named(.GamepadRStickUp, "right-stick-up", "Right Stick Up"),
    named(.GamepadRStickDown, "right-stick-down", "Right Stick Down"),
    named(.MouseLeft, "mouse-left", "Left Click"),
    named(.MouseRight, "mouse-right", "Right Click"),
    named(.MouseMiddle, "mouse-middle", "Middle Click"),
    named(.MouseX1, "mouse-back", "Mouse Back"),
    named(.MouseX2, "mouse-forward", "Mouse Forward"),
    KeyName.{key = WHEEL_UP, name = "wheel-up", label = "Wheel Up"},
    KeyName.{key = WHEEL_DOWN, name = "wheel-down", label = "Wheel Down"},
    KeyName.{key = WHEEL_LEFT, name = "wheel-left", label = "Wheel Left"},
    KeyName.{key = WHEEL_RIGHT, name = "wheel-right", label = "Wheel Right"}
]

/** A modifier: a flag, and its left and right keys. */
Modifier :: struct {
    flag  : Chord,
    left  : imgui.ImGuiKey,
    right : imgui.ImGuiKey,
    name  : string,
    label : string,
}

/** The modifiers, in the order they're written. */
MODIFIERS :: Modifier.[
    Modifier.{flag = imgui.ImGuiMod_Ctrl, left = .LeftCtrl, right = .RightCtrl, name = "ctrl", label = "Ctrl"},
    Modifier.{flag = imgui.ImGuiMod_Super, left = .LeftSuper, right = .RightSuper, name = "super", label = "Super"},
    Modifier.{flag = imgui.ImGuiMod_Alt, left = .LeftAlt, right = .RightAlt, name = "alt", label = "Alt"},
    Modifier.{flag = imgui.ImGuiMod_Shift, left = .LeftShift, right = .RightShift, name = "shift", label = "Shift"}
]

/** Whether this is for a Mac, where ImGui's Ctrl is Command. */
ON_MAC : bool : OS == .Mac

/** The most bytes of a chord's text, either kind. */
MAX_CHORD_TEXT :: 64

/** A chord's key, without its modifiers: an ImGuiKey, a WHEEL_ key, or 0 for none. */
key_of_chord :: fn(chord : Chord) -> u32 {
    return cast[u32](chord & ~imgui.ImGuiMod_Mask_)
}

/** A chord's modifiers, without its key. */
modifiers_of :: fn(chord : Chord) -> Chord {
    return chord & imgui.ImGuiMod_Mask_
}

/** A chord of a key alone: an ImGuiKey, or with a cast, a WHEEL_ key. */
chord_of :: fn(key : imgui.ImGuiKey, modifiers : Chord = NO_CHORD) -> Chord {
    return cast[Chord](cast[u32](key)) | modifiers
}

/** Whether a key's one of the wheel's turns, which are never held. */
is_wheel :: fn(key : u32) -> bool {
    return key >= WHEEL_UP && key <= WHEEL_RIGHT
}

/** Whether a key's the mouse's: a button, or a turn of its wheel. */
is_mouse :: fn(key : u32) -> bool {
    return is_wheel(key) || (key >= cast[u32](imgui.ImGuiKey.MouseLeft) && key <= cast[u32](imgui.ImGuiKey.MouseX2))
}

/** Whether a key's a gamepad's. */
is_pad :: fn(key : u32) -> bool {
    return key >= cast[u32](imgui.ImGuiKey.GamepadStart) && key <= cast[u32](imgui.ImGuiKey.GamepadRStickDown)
}

/** What a modifier's called: on a Mac, "cmd" for ImGui's Ctrl, "ctrl" for its Super, and "Option" for people's Alt. */
modifier_text :: fn(modifier : Modifier, label : bool, mac : bool) -> string {
    if mac && modifier.flag == imgui.ImGuiMod_Ctrl {
        return if label { "Cmd" } else { "cmd" }
    }
    if mac && modifier.flag == imgui.ImGuiMod_Super {
        return if label { "Ctrl" } else { "ctrl" }
    }
    if mac && label && modifier.flag == imgui.ImGuiMod_Alt {
        return "Option"
    }
    return if label { modifier.label } else { modifier.name }
}

/** Add text's bytes. */
append_bytes :: fn(into : ptr[mut u8[..]], text : string) {
    for byte in string_bytes(text) {
        runtime.array_add(into, byte)
    }
}

/** append_chord and append_label. */
write_chord :: fn(into : ptr[mut u8[..]], chord : Chord, label : bool, mac : bool) {
    if chord == NO_CHORD {
        append_bytes(into, if label { "" } else { "none" })
        return void
    }
    key :: key_of_chord(chord)
    count : usize = 0
    for modifier in MODIFIERS {
        if (chord & modifier.flag) == 0 {
            continue
        }
        if count > 0 {
            runtime.array_add(into, '+')
        }
        append_bytes(into, modifier_text(modifier, label, mac))
        count += 1
    }
    if key == 0 {
        return void
    }
    if count > 0 {
        runtime.array_add(into, '+')
    }
    for modifier in MODIFIERS {
        left :: key == cast[u32](modifier.left)
        if left || key == cast[u32](modifier.right) {
            append_bytes(
                into,
                if label { (if left { "Left " } else { "Right " }) } else { (if left { "left-" } else { "right-" }) }
            )
            append_bytes(into, modifier_text(modifier, label, mac))
            return void
        }
    }
    for row in KEYS {
        if row.key == key {
            append_bytes(into, if label { row.label } else { row.name })
            return void
        }
    }
    // Not a chord parse_chord or picking gives
    append_bytes(into, if label { "?" } else { "none" })
}

/**
 * Add a chord to text as files have it: "ctrl+shift+f3", "mouse-right", "shift" for the modifier alone, "none".
 *
 * parse_chord gives the same chord for it. The text is this system's: ImGui's Ctrl is "cmd" on a Mac.
 *
 * @param into The text.
 * @param chord The chord.
 * @param mac Whether to write it as on a Mac: for tests.
 */
append_chord :: fn(into : ptr[mut u8[..]], chord : Chord, mac : bool = ON_MAC) {
    write_chord(into, chord, false, mac)
}

/** Add a chord to text for people: "Ctrl+Shift+F3", "Right Click"; nothing for no chord. */
append_label :: fn(into : ptr[mut u8[..]], chord : Chord, mac : bool = ON_MAC) {
    write_chord(into, chord, true, mac)
}

/** The modifier a word names, on a Mac or not; null for none. */
modifier_named :: fn(word : string, mac : bool) -> Modifier? {
    flag :: match word {
        case "cmd-or-ctrl" => imgui.ImGuiMod_Ctrl
        case "ctrl", "control" => if mac {
            imgui.ImGuiMod_Super
        }
        else {
            imgui.ImGuiMod_Ctrl
        }
        case "cmd", "command", "super", "win" => if mac {
            imgui.ImGuiMod_Ctrl
        }
        else {
            imgui.ImGuiMod_Super
        }
        case "alt", "option" => imgui.ImGuiMod_Alt
        case "shift" => imgui.ImGuiMod_Shift
        case _ => return null
    }
    for modifier in MODIFIERS {
        if modifier.flag == flag {
            return modifier
        }
    }
    return null
}

/** The key a word names, on a Mac or not; 0 for none. */
key_named :: fn(word : string, mac : bool) -> u32 {
    left :: strings.starts_with(word, "left-")
    if left || strings.starts_with(word, "right-") {
        match modifier_named(strings.slice(word, if left { 5 } else { 6 }, word.count), mac) {
            case Some(modifier) => return cast[u32](if left { modifier.left } else { modifier.right })
            case None => {}
        }
    }
    for row in KEYS {
        // What a key types names it too, like ";", which is its label
        if strings.equal(row.name, word) || (row.label.count == 1 && strings.equal(row.label, word)) {
            return row.key
        }
    }
    return 0
}

/**
 * Read a chord: any modifiers and then a key, with + between them, in any case.
 *
 * The modifiers are ctrl, shift, alt, super, which is also cmd or win, and cmd-or-ctrl: Command on a Mac, and Ctrl
 * elsewhere. The keys are KEYS' names and left-shift and the like. Modifiers may be alone, "ctrl+shift". A pad's
 * buttons have no modifiers.
 *
 * @param text The text; spaces around it, and around each +, are skipped.
 * @param mac Whether to read it as on a Mac: for tests.
 * @return The chord, NO_CHORD for "none"; null if it isn't one.
 */
parse_chord :: fn(text : string, mac : bool = ON_MAC) -> Chord? {
    lowered : u8[MAX_CHORD_TEXT]
    if text.count > lowered.count {
        return null
    }
    for byte, i in string_bytes(text) {
        if i < lowered.count {
            lowered[i] = if byte >= 'A' && byte <= 'Z' { byte + 32 } else { byte }
        }
    }
    rest := strings.trim(string_of_bytes(lowered[0..<text.count]))
    if strings.equal(rest, "none") {
        return NO_CHORD
    }
    chord := NO_CHORD
    loop {
        plus :: strings.find(rest, "+")
        word :: strings.trim(strings.slice(rest, 0, plus or_else rest.count))
        match modifier_named(word, mac) {
            case Some(modifier) => {
                if (chord & modifier.flag) != 0 {
                    return null
                }
                chord |= modifier.flag
            }
            case None => {
                key :: key_named(word, mac)
                if key == 0 || plus is_some || (is_pad(key) && chord != NO_CHORD) {
                    return null
                }
                return chord | cast[Chord](key)
            }
        }
        match plus {
            case Some(at) => rest = strings.slice(rest, at + 1, rest.count)
            case None => return chord
        }
    }
}
