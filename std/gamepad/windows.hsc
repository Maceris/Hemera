package gamepad

/*
 * Windows' side: XInput, found as it's opened, so that a system without it has no pads rather than a program that
 * won't start.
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

    /** How long until another place with no pad is asked for one, in nanoseconds: asking takes a while. */
    LOOK_EVERY : i64 : 250_000_000

    /** What's kept of XInput. */
    SystemGamepads :: struct {
        module : rawptr,
        /** Null without XInput. */
        get_state : GetState?,
        /** Whether each place had a pad when it was last asked. */
        connected : bool[XUSER_MAX_COUNT],
        /** Whether every place has been asked once. */
        looked : bool,
        /** Which place with no pad is to be asked next, and when. */
        next : usize,
        next_time : i64,
    }

    /** Find XInput. */
    system_open :: fn(system : ptr[mut SystemGamepads]) {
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

    /** Let go of XInput. */
    system_close :: fn(system : ptr[mut SystemGamepads]) {
        if system.module != null {
            _ = FreeLibrary(system.module)
        }
    }

    /** Read the pads there are, and look for one in the next place that has none if it's time. */
    system_update :: fn(pads : ptr[mut Gamepads]) {
        system :: &pads.system
        get_state :: system.get_state or_return void
        now :: cast[i64](time.monotonic())
        look : usize = MAX_GAMEPADS
        if system.looked && now >= system.next_time {
            look = system.next
            system.next = (system.next + 1) % XUSER_MAX_COUNT
            system.next_time = now + LOOK_EVERY
        }
        for &connected, i in system.connected {
            if system.looked && !connected^ && i != look {
                continue
            }
            read := XInputState.{}
            connected^ = get_state(cast[u32](i), &read) == 0
            keep_state(pads, i, if connected^ { state_of_xinput(read) } else { null })
        }
        system.looked = true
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
