package window

/*
 * Keys on X11: what the keyboard's layout has on each, from the XKB extension, and which Key each is: a letter by what
 * it types in the layout, a key like Escape or an arrow by what the layout has it do, and the rest by where they are.
 * All of it's pure, so it's tested without a keyboard.
 *
 * SPEC: the X Keyboard Extension's protocol, https://www.x.org/releases/current/doc/kbproto/xkbproto.html
 */
#if OS == .Linux {
    import runtime from "base:runtime"

    /** How a key's modifiers pick what it types: its level, from those of these the type looks at. */
    KeyType :: struct {
        /** The modifiers it looks at, a bit for each as a key event's state has them. */
        mask : u8,
        /** Where its entries start in Keyboard.entries, and how many there are. */
        first : usize,
        count : usize,
    }

    /** One entry of a KeyType: the level for exactly these modifiers. Others give the first level, 0. */
    LevelEntry :: struct {
        modifiers : u8,
        level : u8,
    }

    /** What's on a key: the keysyms at each level of each group (a layout the user can switch to). */
    KeySymbols :: struct {
        /** Each group's KeyType. */
        types : u8[4],
        /** How many groups it has. */
        groups : u8,
        /** What a group past those gives: 0 for wrapping round, 1 for the last, 2 for another (redirect). */
        past : u8,
        redirect : u8,
        /** How many levels each group has a place for. */
        width : usize,
        /** Where its keysyms start in Keyboard.symbols. */
        first : usize,
    }

    /** What the server says is on every key. */
    Keyboard :: struct {
        types   : KeyType[..],
        entries : LevelEntry[..],
        symbols : u32[..],
        keys    : KeySymbols[256],
    }

    // A key event's state: the modifiers held, a bit for each, as every layout in use has them
    STATE_SHIFT   : u32 : 0x01
    STATE_LOCK    : u32 : 0x02
    STATE_CONTROL : u32 : 0x04
    STATE_ALT     : u32 : 0x08
    STATE_SUPER   : u32 : 0x40
    /** Where the group is in the state, 2 bits. */
    STATE_GROUP_SHIFT : u32 : 13

    /** Empty a keyboard, keeping its memory for the next. */
    clear_keyboard :: fn(keyboard : ptr[mut Keyboard]) {
        runtime.array_reset(&keyboard.types)
        runtime.array_reset(&keyboard.entries)
        runtime.array_reset(&keyboard.symbols)
        for i in 0..<256 {
            keyboard.keys[i] = KeySymbols.{}
        }
    }

    /**
     * Read what's on the keys from XkbGetMap's reply.
     *
     * @param reply All of it, asked for with every key type and keysym.
     * @param keyboard Where it goes, in place of what was there.
     */
    parse_keyboard :: fn(reply : u8[], keyboard : ptr[mut Keyboard]) {
        clear_keyboard(keyboard)
        at : usize = 40
        for step in 0..<cast[int](byte_at(reply, 15)) {
            entries :: cast[usize](byte_at(reply, at + 5))
            preserves :: byte_at(reply, at + 6) != 0
            type :: KeyType.{mask = byte_at(reply, at), first = keyboard.entries.count, count = entries}
            runtime.array_add(&keyboard.types, type)
            at += 8
            for i in cast[usize](0)..<entries {
                entry :: at + i * 8
                // One whose virtual modifiers are on no key isn't active, and none of its own can match
                active :: byte_at(reply, entry) != 0
                runtime.array_add(
                    &keyboard.entries,
                    LevelEntry.{
                        modifiers = if active { byte_at(reply, entry + 1) } else { 0 },
                        level = if active { byte_at(reply, entry + 2) } else { 0 },
                    }
                )
            }
            at += entries * 8 + (if preserves { entries * 4 } else { 0 })
        }
        first :: cast[usize](byte_at(reply, 17))
        for i in cast[usize](0)..<cast[usize](byte_at(reply, 20)) {
            count :: cast[usize](u16_at(reply, at + 6))
            groups :: byte_at(reply, at + 4)
            if first + i < keyboard.keys.count {
                key :: &keyboard.keys[first + i]
                for group in 0..<4 {
                    key.types[group] = byte_at(reply, at + cast[usize](group))
                }
                key.groups = groups & 0x0F
                key.past = groups >> 6
                key.redirect = (groups >> 4) & 3
                key.width = cast[usize](byte_at(reply, at + 5))
                key.first = keyboard.symbols.count
            }
            at += 8
            for s in cast[usize](0)..<count {
                runtime.array_add(&keyboard.symbols, u32_at(reply, at + s * 4))
            }
            at += count * 4
        }
    }

    /** The keysym a key has at a level of a group it has; 0 for none. */
    symbol_at :: fn(keyboard : ptr[Keyboard], code : u8, group : u8, level : u8) -> u32 {
        key :: &keyboard.keys[code]
        if group >= key.groups || cast[usize](level) >= key.width {
            return 0
        }
        at :: key.first + cast[usize](group) * key.width + cast[usize](level)
        return if at < keyboard.symbols.count { keyboard.symbols[at] } else { 0 }
    }

    /** The group a key gives for the keyboard's, which can be past the ones it has. */
    group_of_key :: fn(key : ptr[KeySymbols], group : u8) -> u8 {
        if group < key.groups || key.groups == 0 {
            return group
        }
        return match key.past {
            case 1 => key.groups - 1
            case 2 => if key.redirect < key.groups {
                key.redirect
            }
            else {
                0
            }
            case _ => group % key.groups
        }
    }

    /**
     * Give what a key types.
     *
     * @param keyboard What's on the keys.
     * @param code The key's code.
     * @param state The event's state: the modifiers held and the group.
     * @return Its keysym; 0 for none.
     */
    keysym_of :: fn(keyboard : ptr[Keyboard], code : u8, state : u32) -> u32 {
        key :: &keyboard.keys[code]
        group :: group_of_key(key, cast[u8]((state >> STATE_GROUP_SHIFT) & 3))
        if group >= 4 {
            return 0
        }
        at :: cast[usize](key.types[group])
        level : u8 = 0
        looked : u8 = 0
        if at < keyboard.types.count {
            type :: keyboard.types[at]
            looked = type.mask
            held :: cast[u8](state & 0xFF) & type.mask
            for i in type.first..<type.first + type.count {
                if held != 0 && i < keyboard.entries.count && keyboard.entries[i].modifiers == held {
                    level = keyboard.entries[i].level
                    break
                }
            }
        }
        keysym :: symbol_at(keyboard, code, group, level)
        // Caps Lock on a key whose type doesn't look at it still capitalizes a plain letter
        lower :: (keysym >= 0x61 && keysym <= 0x7A) || (keysym >= 0xE0 && keysym <= 0xFE && keysym != 0xF7)
        if lower && (state & STATE_LOCK) != 0 && (cast[u32](looked) & STATE_LOCK) == 0 {
            return keysym - 0x20
        }
        return keysym
    }

    // SPEC: Linux's input-event-codes.h, KEY_; X11's codes are 8 more
    /** The Key at each place on the keyboard, as a US layout has it, by Linux's code for it. */
    KEYS_BY_PLACE :: places_of_keys()
    /** What X11 adds to Linux's code of a key. */
    CODE_OFFSET : u8 : 8

    /** Make the table. */
    places_of_keys :: fn() -> Key[128] {
        return Key.[
            // 0
            .Unknown, .Escape, .Digit1, .Digit2, .Digit3, .Digit4, .Digit5, .Digit6, .Digit7, .Digit8, .Digit9,
            .Digit0, .Minus, .Equal, .Backspace, .Tab,
            // 16
            .Q, .W, .E, .R, .T, .Y, .U, .I, .O, .P, .LeftBracket, .RightBracket, .Enter, .LeftControl, .A, .S,
            // 32
            .D, .F, .G, .H, .J, .K, .L, .Semicolon, .Apostrophe, .GraveAccent, .LeftShift, .Backslash, .Z, .X, .C, .V,
            // 48
            .B, .N, .M, .Comma, .Period, .Slash, .RightShift, .KeypadMultiply, .LeftAlt, .Space, .CapsLock, .F1, .F2,
            .F3, .F4, .F5,
            // 64
            .F6, .F7, .F8, .F9, .F10, .NumLock, .ScrollLock, .Keypad7, .Keypad8, .Keypad9, .KeypadSubtract, .Keypad4,
            .Keypad5, .Keypad6, .KeypadAdd, .Keypad1,
            // 80
            .Keypad2, .Keypad3, .Keypad0, .KeypadDecimal, .Unknown, .Unknown, .IntlBackslash, .F11, .F12, .Unknown,
            .Unknown, .Unknown, .Unknown, .Unknown, .Unknown, .Unknown,
            // 96
            .KeypadEnter, .RightControl, .KeypadDivide, .PrintScreen, .RightAlt, .Unknown, .Home, .Up, .PageUp, .Left,
            .Right, .End, .Down, .PageDown, .Insert, .Delete,
            // 112
            .Unknown, .Unknown, .Unknown, .Unknown, .Unknown, .KeypadEqual, .Unknown, .Pause, .Unknown, .Unknown,
            .Unknown, .Unknown, .Unknown, .LeftSuper, .RightSuper, .Menu
        ]
    }

    /** The Key at a code's place, as a US layout has it. */
    key_at_place :: fn(code : u8) -> Key {
        if code < CODE_OFFSET {
            return .Unknown
        }
        place :: cast[usize](code - CODE_OFFSET)
        // KEY_F13 to KEY_F24
        if place >= 183 && place <= 194 {
            return cast[Key](cast[u8](Key.F13) + cast[u8](place - 183))
        }
        return if place < KEYS_BY_PLACE.count { KEYS_BY_PLACE[place] } else { Key.Unknown }
    }

    /** The Key a keysym that types nothing is; Unknown for one that types something, or hasn't a name here. */
    key_of_keysym :: fn(keysym : u32) -> Key {
        if keysym >= 0xFFBE && keysym <= 0xFFD5 {
            by_f :: keysym - 0xFFBE
            return if by_f < 12 {
                cast[Key](cast[u8](Key.F1) + cast[u8](by_f))
            }
            else {
                cast[Key](cast[u8](Key.F13) + cast[u8](by_f - 12))
            }
        }
        return match keysym {
            case 0xFF08 => .Backspace
            // Shift and Tab is ISO_Left_Tab
            case 0xFF09, 0xFE20 => .Tab
            case 0xFF0D => .Enter
            case 0xFF13 => .Pause
            case 0xFF14 => .ScrollLock
            case 0xFF1B => .Escape
            case 0xFF50 => .Home
            case 0xFF51 => .Left
            case 0xFF52 => .Up
            case 0xFF53 => .Right
            case 0xFF54 => .Down
            case 0xFF55 => .PageUp
            case 0xFF56 => .PageDown
            case 0xFF57 => .End
            case 0xFF61 => .PrintScreen
            case 0xFF63 => .Insert
            case 0xFF67 => .Menu
            case 0xFF7F => .NumLock
            case 0xFFE1 => .LeftShift
            case 0xFFE2 => .RightShift
            case 0xFFE3 => .LeftControl
            case 0xFFE4 => .RightControl
            case 0xFFE5 => .CapsLock
            // Meta, which older layouts have on Alt with Shift
            case 0xFFE7, 0xFFE9 => .LeftAlt
            case 0xFFE8, 0xFFEA => .RightAlt
            case 0xFFEB => .LeftSuper
            case 0xFFEC => .RightSuper
            case 0xFFFF => .Delete
            case _ => .Unknown
        }
    }

    /**
     * Give a key event's Key.
     *
     * @param code The event's key code.
     * @param keysym What's on the key in the layout with no modifiers; 0 for nothing.
     * @return Its Key, Unknown for one without a name.
     */
    translate_x_key :: fn(code : u8, keysym : u32) -> Key {
        place :: key_at_place(code)
        // The keypad's, whichever Num Lock says
        if place >= .Keypad0 && place <= .KeypadEqual {
            return place
        }
        // Where the layout, or the user, has moved a key like Escape to
        does :: key_of_keysym(keysym)
        if does != .Unknown {
            return does
        }
        if keysym >= 0x61 && keysym <= 0x7A {
            return cast[Key](cast[u8](Key.A) + cast[u8](keysym - 0x61))
        }
        if keysym >= 0x41 && keysym <= 0x5A {
            return cast[Key](cast[u8](Key.A) + cast[u8](keysym - 0x41))
        }
        digit :: place >= .Digit0 && place <= .Digit9
        if digit || place == .Unknown {
            // The digits' row, whether or not Shift's needed for the digits, as on AZERTY
            if keysym >= 0x30 && keysym <= 0x39 {
                return cast[Key](cast[u8](Key.Digit0) + cast[u8](keysym - 0x30))
            }
            return place
        }
        if place < .A || place > .Z {
            return place
        }
        // Punctuation where a US keyboard has a letter, as Dvorak has; any other's a letter of another alphabet
        return match keysym {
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
            case _ => place
        }
    }

    /**
     * Give the modifiers held as a key went down, the key itself among them.
     *
     * @param state The event's state, which is from just before.
     * @param key The key.
     */
    modifiers_of_state :: fn(state : u32, key := Key.Unknown) -> Modifiers {
        return Modifiers.{
            shift = (state & STATE_SHIFT) != 0 || key == .LeftShift || key == .RightShift,
            control = (state & STATE_CONTROL) != 0 || key == .LeftControl || key == .RightControl,
            alt = (state & STATE_ALT) != 0 || key == .LeftAlt || key == .RightAlt,
            super = (state & STATE_SUPER) != 0 || key == .LeftSuper || key == .RightSuper,
        }
    }
}
