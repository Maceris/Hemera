package window

/*
 * Keys on macOS: a key event's code is by where the key is, so a letter's Key is found from what the key types in the
 * layout, and the rest from where it is.
 */
#if OS == .Mac {
    // SPEC: Carbon's HIToolbox/Events.h, kVK_
    /** Each virtual key code's Key, a letter's or a digit's as a US layout has it. */
    KEYS_BY_CODE :: key_codes()

    /**
     * Make the table of each virtual key code's Key.
     *
     * @return A Key for each of the 128 codes, Unknown for those without one.
     */
    key_codes :: fn() -> Key[128] {
        return Key.[
            // 0x00
            .A, .S, .D, .F, .H, .G, .Z, .X, .C, .V, .IntlBackslash, .B, .Q, .W, .E, .R,
            // 0x10
            .Y, .T, .Digit1, .Digit2, .Digit3, .Digit4, .Digit6, .Digit5, .Equal, .Digit9, .Digit7, .Minus, .Digit8,
            .Digit0, .RightBracket, .O,
            // 0x20
            .U, .LeftBracket, .I, .P, .Enter, .L, .J, .Apostrophe, .K, .Semicolon, .Backslash, .Comma, .Slash, .N, .M,
            .Period,
            // 0x30
            .Tab, .Space, .GraveAccent, .Backspace, .Unknown, .Escape, .RightSuper, .LeftSuper, .LeftShift, .CapsLock,
            .LeftAlt, .LeftControl, .RightShift, .RightAlt, .RightControl, .Unknown,
            // 0x40; Clear is where a PC's Num Lock is
            .F17, .KeypadDecimal, .Unknown, .KeypadMultiply, .Unknown, .KeypadAdd, .Unknown, .NumLock, .Unknown,
            .Unknown, .Unknown, .KeypadDivide, .KeypadEnter, .Unknown, .KeypadSubtract, .F18,
            // 0x50
            .F19, .KeypadEqual, .Keypad0, .Keypad1, .Keypad2, .Keypad3, .Keypad4, .Keypad5, .Keypad6, .Keypad7, .F20,
            .Keypad8, .Keypad9, .Unknown, .Unknown, .Unknown,
            // 0x60
            .F5, .F6, .F7, .F3, .F8, .F9, .Unknown, .F11, .Unknown, .F13, .F16, .F14, .Unknown, .F10, .Menu, .F12,
            // 0x70; Help is where a PC's Insert is
            .Unknown, .F15, .Insert, .Home, .PageUp, .Delete, .F4, .End, .F2, .PageDown, .F1, .Left, .Right, .Down,
            .Up, .Unknown
        ]
    }

    /** The code of the key left of 1 on an ISO keyboard, which is right of the left Shift's place on the others. */
    CODE_ISO_SECTION : u16 : 0x0A
    /** The code of the key left of 1 on an ANSI keyboard, and right of the left Shift on an ISO one. */
    CODE_GRAVE : u16 : 0x32

    // The letters' ends in UTF-16, as in ASCII
    LOWER_A : u16 : 0x61
    LOWER_Z : u16 : 0x7A
    UPPER_A : u16 : 0x41
    UPPER_Z : u16 : 0x5A

    /**
     * Give a key event's Key. A pure function of its parameters, so it's tested without a keyboard.
     *
     * @param code The event's virtual key code.
     * @param typed What the key types in the layout with no modifiers, a UTF-16 unit; 0 for nothing, or a dead key.
     * @param iso Whether the keyboard's an ISO one, which sends two of its keys' codes the other way round.
     * @return Its Key, Unknown for one without a name.
     */
    translate_key_code :: fn(code : u16, typed : u16, iso : bool) -> Key {
        if iso && code == CODE_ISO_SECTION {
            return .GraveAccent
        }
        if iso && code == CODE_GRAVE {
            return .IntlBackslash
        }
        by_code :: if cast[usize](code) < KEYS_BY_CODE.count { KEYS_BY_CODE[code] } else { Key.Unknown }
        letter :: by_code >= .A && by_code <= .Z
        punctuation :: by_code >= .Apostrophe && by_code <= .GraveAccent
        if !letter && !punctuation {
            return by_code
        }
        // Wherever the layout moves a letter to, a US keyboard's punctuation among them, as AZERTY does M
        if typed >= LOWER_A && typed <= LOWER_Z {
            return cast[Key](cast[u8](Key.A) + cast[u8](typed - LOWER_A))
        }
        if typed >= UPPER_A && typed <= UPPER_Z {
            return cast[Key](cast[u8](Key.A) + cast[u8](typed - UPPER_A))
        }
        if punctuation {
            return by_code
        }
        /*
         * Punctuation where a US keyboard has a letter, as Dvorak has: named for what it types, as no place is. Any
         * other's a letter of another alphabet, and is by where it is
         */
        return match typed {
            case 0x27 => .Apostrophe
            case 0x2C => .Comma
            case 0x2D => .Minus
            case 0x2E => .Period
            case 0x2F => .Slash
            case 0x3B => .Semicolon
            case 0x3D => .Equal
            case 0x5B => .LeftBracket
            case 0x5D => .RightBracket
            case 0x5C => .Backslash
            case 0x60 => .GraveAccent
            case _ => by_code
        }
    }

    // SPEC: IOKit's hidsystem/IOLLEvent.h, NX_DEVICE; AppKit's NSEventModifierFlags
    FLAG_CAPS_LOCK : usize : 0x10000
    FLAG_SHIFT     : usize : 0x20000
    FLAG_CONTROL   : usize : 0x40000
    FLAG_OPTION    : usize : 0x80000
    FLAG_COMMAND   : usize : 0x100000

    /**
     * Tell whether a modifier key is down, from the flags of the NSEventTypeFlagsChanged that says it changed: by its
     * own side's bit, or when neither side has one, as in an event a program made, by the flag for both.
     *
     * @param key The key: a Shift, Control, Alt or Super.
     * @param flags The event's modifierFlags.
     * @return Whether it's down; false for any other key.
     */
    modifier_is_down :: fn(key : Key, flags : usize) -> bool {
        left : usize = 0
        right : usize = 0
        both : usize = 0
        match key {
            case .LeftShift, .RightShift => {
                left = 0x2
                right = 0x4
                both = FLAG_SHIFT
            }
            case .LeftControl, .RightControl => {
                left = 0x1
                right = 0x2000
                both = FLAG_CONTROL
            }
            case .LeftAlt, .RightAlt => {
                left = 0x20
                right = 0x40
                both = FLAG_OPTION
            }
            case .LeftSuper, .RightSuper => {
                left = 0x8
                right = 0x10
                both = FLAG_COMMAND
            }
            case _ => return false
        }
        if (flags & (left | right)) == 0 {
            return (flags & both) != 0
        }
        on_left :: key == .LeftShift || key == .LeftControl || key == .LeftAlt || key == .LeftSuper
        return (flags & (if on_left { left } else { right })) != 0
    }

    /** Give an event's modifiers. */
    modifiers_of_flags :: fn(flags : usize) -> Modifiers {
        return Modifiers.{
            shift = (flags & FLAG_SHIFT) != 0,
            control = (flags & FLAG_CONTROL) != 0,
            alt = (flags & FLAG_OPTION) != 0,
            super = (flags & FLAG_COMMAND) != 0,
        }
    }
}
