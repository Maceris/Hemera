package gamepad

/*
 * Windows' side: XInput, and PlayStation pads by themselves (windows_playstation.hsc). Both are found as it's opened,
 * so that a system without them has no pads rather than a program that won't start.
 */
#if OS == .Windows {
    import runtime from "base:runtime"
    import time from "std:time"

    /** kernel32.dll, to find XInput with. */
    KERNEL32 :: #library("kernel32")

    LoadLibraryExA #foreign(KERNEL32) : fn(name : cstring, file : rawptr, flags : u32) -> rawptr : ---
    FreeLibrary #foreign(KERNEL32) : fn(module : rawptr) -> i32 : ---
    GetProcAddress #foreign(KERNEL32) : fn(module : rawptr, name : cstring) -> rawptr : ---

    /** Look only in System32, so no DLL beside the program is taken for it. */
    LOAD_LIBRARY_SEARCH_SYSTEM32 : u32 : 0x800

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/xinput/ns-xinput-xinput_state
    /** A pad's state (XINPUT_STATE, with its XINPUT_GAMEPAD in it). */
    XInputState :: struct {
        /** Changes when anything else does. */
        packet        : u32,
        buttons       : u16,
        left_trigger  : u8,
        right_trigger : u8,
        left_x        : i16,
        left_y        : i16,
        right_x       : i16,
        right_y       : i16,
    }
    #assert size_of(XInputState) == 16

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/xinput/nf-xinput-xinputgetstate
    /** XInputGetState: 0 when it's given the state, ERROR_DEVICE_NOT_CONNECTED for no pad. */
    GetState :: alias fn(user : u32, state : ptr[mut XInputState]) -> u32 #calling_convention(.c) #no_context

    /** The most pads XInput has. */
    XUSER_MAX_COUNT :: 4
    #assert XUSER_MAX_COUNT <= MAX_GAMEPADS

    /** How long until pads that have come are looked for again, in nanoseconds: it takes a while. */
    LOOK_EVERY : i64 : 250_000_000

    /** A pad's place, from 0; null for none. */
    PadPlace :: alias usize?

    /** What's kept of XInput and of PlayStation pads. */
    SystemGamepads :: struct {
        module : rawptr,
        /** Null without XInput. */
        get_state : GetState?,
        /** The place of each of XInput's pads; null for one that wasn't there when it was last asked for. */
        xinput_places : PadPlace[XUSER_MAX_COUNT],
        /** What PlayStation pads are read with; null on a system without it. */
        hid : HidCalls?,
        playstation : PlayStationPad[MAX_GAMEPADS],
        /** Which places are some pad's. */
        taken : bool[MAX_GAMEPADS],
        /** Whether everything has been looked for once. */
        looked : bool,
        /** Which of XInput's that isn't there is to be asked for next, and when that and the others are. */
        next : usize,
        next_time : i64,
    }

    /** Find XInput, and what PlayStation pads are read with. */
    system_open :: fn(system : ptr[mut SystemGamepads]) {
        system.hid = find_hid_calls()
        // Windows 8's and later; then the one Windows Vista and 7 come with
        for name in cstring.["xinput1_4.dll", "xinput9_1_0.dll"] {
            module :: LoadLibraryExA(name, null, LOAD_LIBRARY_SEARCH_SYSTEM32)
            if module == null {
                continue
            }
            found :: GetProcAddress(module, "XInputGetState")
            if found != null {
                system.module = module
                system.get_state = cast[GetState](found)
                return void
            }
            _ = FreeLibrary(module)
        }
    }

    /** Close the pads, and let go of what they're read with. */
    system_close :: fn(system : ptr[mut SystemGamepads]) {
        for &pad in system.playstation {
            close_playstation_pad(pad)
        }
        match system.hid {
            case Some(hid) => {
                _ = FreeLibrary(hid.hid)
                _ = FreeLibrary(hid.devices)
            }
            case None => {}
        }
        if system.module != null {
            _ = FreeLibrary(system.module)
        }
    }

    /** Read the pads there are, and look for others if it's time. */
    system_update :: fn(pads : ptr[mut Gamepads]) {
        system :: &pads.system
        now :: cast[i64](time.monotonic())
        // One of XInput's that isn't there is asked for at a time
        look : usize = XUSER_MAX_COUNT
        if !system.looked || now >= system.next_time {
            look = system.next
            system.next = (system.next + 1) % XUSER_MAX_COUNT
            system.next_time = now + LOOK_EVERY
            open_playstation_pads(system)
        }
        read_xinput_pads(pads, look)
        read_playstation_pads(pads)
        system.looked = true
    }

    /**
     * Read XInput's pads.
     *
     * @param pads The pads.
     * @param look Which of XInput's to ask for though it wasn't there; past them for none. The first time all are.
     */
    read_xinput_pads :: fn(pads : ptr[mut Gamepads], look : usize) {
        system :: &pads.system
        get_state :: system.get_state or_return void
        for &place, i in system.xinput_places {
            if system.looked && place^ is_none && i != look {
                continue
            }
            read := XInputState.{}
            there :: get_state(cast[u32](i), &read) == 0
            keep_in_place(pads, place, if there { state_of_xinput(read) } else { null })
        }
    }

    /**
     * Keep how a pad is in its place, giving it the first that's free if it has none. One there's no place for isn't
     * seen until there is.
     *
     * @param pads The pads.
     * @param place The pad's place, or null for none, which this changes.
     * @param state How it is; null for a pad that's gone, which leaves its place.
     */
    keep_in_place :: fn(pads : ptr[mut Gamepads], place : ptr[mut PadPlace], state : State?) {
        if state is_some && place^ is_none {
            for &taken, i in pads.system.taken {
                if !taken^ {
                    taken^ = true
                    place^ = i
                    break
                }
            }
        }
        index :: place^ or_return void
        keep_state(pads, index, state)
        if state is_none {
            place^ = null
            if index < MAX_GAMEPADS {
                pads.system.taken[index] = false
            }
        }
    }

    /** Which bit each button is in XInputState.buttons (XINPUT_GAMEPAD_A and the rest). */
    XInputButton :: struct {
        mask : u16,
        button : Button,
    }

    /** A row of XINPUT_BUTTONS. */
    masked :: fn(mask : u16, button : Button) -> XInputButton {
        return XInputButton.{mask = mask, button = button}
    }

    XINPUT_BUTTONS :: XInputButton.[
        masked(0x0001, .DpadUp),
        masked(0x0002, .DpadDown),
        masked(0x0004, .DpadLeft),
        masked(0x0008, .DpadRight),
        masked(0x0010, .Start),
        masked(0x0020, .Back),
        masked(0x0040, .LeftStick),
        masked(0x0080, .RightStick),
        masked(0x0100, .LeftShoulder),
        masked(0x0200, .RightShoulder),
        masked(0x1000, .FaceDown),
        masked(0x2000, .FaceRight),
        masked(0x4000, .FaceLeft),
        masked(0x8000, .FaceUp)
    ]

    /** XInput's state as this package's. */
    state_of_xinput :: fn(read : XInputState) -> State {
        buttons : u32 = 0
        for row in XINPUT_BUTTONS {
            buttons |= bit_if((read.buttons & row.mask) != 0, row.button)
        }
        return State.{
            buttons = buttons,
            left_x = stick_of(read.left_x),
            left_y = stick_of(read.left_y),
            right_x = stick_of(read.right_x),
            right_y = stick_of(read.right_y),
            left_trigger = cast[f32](read.left_trigger) / 255.0,
            right_trigger = cast[f32](read.right_trigger) / 255.0,
        }
    }

    /** A stick's direction from -32768 to 32767, as -1 to 1: 0 stays 0, and both ends are reached. */
    stick_of :: fn(value : i16) -> f32 {
        return max(cast[f32](value) / 32767.0, -1.0)
    }
}
