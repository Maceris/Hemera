package gamepad

/*
 * Linux's side: evdev, the kernel's event devices. Each update asks a pad's device how its buttons and axes are now,
 * rather than reading its events, so none can be lost on the way. inotify says when a device comes, or its owner
 * changes, which is udev giving it to the user; one that's gone says so when it's asked.
 */
#if OS == .Linux {
    import runtime from "base:runtime"
    import os from "std:os"
    import strings from "std:strings"

    // The system calls' numbers
    #if TARGET_ARCH == .x86_64 {
        SYS_READ              : u64 : 0
        SYS_CLOSE             : u64 : 3
        SYS_IOCTL             : u64 : 16
        SYS_INOTIFY_ADD_WATCH : u64 : 254
        SYS_OPENAT            : u64 : 257
        SYS_INOTIFY_INIT1     : u64 : 294
    }
    #else {
        SYS_INOTIFY_INIT1     : u64 : 26
        SYS_INOTIFY_ADD_WATCH : u64 : 27
        SYS_IOCTL             : u64 : 29
        SYS_OPENAT            : u64 : 56
        SYS_CLOSE             : u64 : 57
        SYS_READ              : u64 : 63
    }

    /** openat's AT_FDCWD, -100. */
    AT_FDCWD : u64 : 0xFFFF_FFFF_FFFF_FF9C
    /** O_RDONLY | O_NONBLOCK | O_CLOEXEC, and inotify_init1's two of the same. */
    WITHOUT_BLOCKING : u64 : 0x80800
    /** IN_ATTRIB | IN_CREATE. */
    COMES_OR_CHANGES : u64 : 0x104
    /** Where the devices are. */
    DEVICES : string : "/dev/input"

    // SPEC: https://docs.kernel.org/input/gamepad.html and include/uapi/linux/input-event-codes.h
    BTN_SOUTH      :: 0x130
    BTN_EAST       :: 0x131
    BTN_NORTH      :: 0x133
    BTN_WEST       :: 0x134
    BTN_TL         :: 0x136
    BTN_TR         :: 0x137
    BTN_TL2        :: 0x138
    BTN_TR2        :: 0x139
    BTN_SELECT     :: 0x13a
    BTN_START      :: 0x13b
    BTN_THUMBL     :: 0x13d
    BTN_THUMBR     :: 0x13e
    BTN_DPAD_UP    :: 0x220
    BTN_DPAD_DOWN  :: 0x221
    BTN_DPAD_LEFT  :: 0x222
    BTN_DPAD_RIGHT :: 0x223
    ABS_X          :: 0x00
    ABS_Y          :: 0x01
    ABS_Z          :: 0x02
    ABS_RX         :: 0x03
    ABS_RY         :: 0x04
    ABS_RZ         :: 0x05
    ABS_GAS        :: 0x09
    ABS_BRAKE      :: 0x0a
    ABS_HAT0X      :: 0x10
    ABS_HAT0Y      :: 0x11
    ABS_HAT2X      :: 0x14
    ABS_HAT2Y      :: 0x15
    /** Bytes of a bit for each key: up to KEY_MAX, 0x2ff. */
    KEY_BYTES :: 96
    /** How many axes are looked at: those up to ABS_HAT2Y. */
    AXES :: 22

    /** The makers whose pads' drivers say which face button is where by the kernel's rule. */
    SONY : u16 : 0x054c
    NINTENDO : u16 : 0x057e

    // SPEC: include/uapi/linux/input.h
    /** EVIOCGID, which gives a DeviceId. */
    GET_ID : u64 : 0x8008_4502
    /** EVIOCGKEY of KEY_BYTES: which keys are down. */
    GET_KEYS_DOWN : u64 : 0x8060_4518
    /** EVIOCGBIT(EV_KEY) of KEY_BYTES: which keys there are. */
    GET_KEYS_THERE : u64 : 0x8060_4521
    /** EVIOCGBIT(EV_ABS) of 8 bytes: which axes there are. */
    GET_AXES_THERE : u64 : 0x8008_4523
    /** EVIOCGABS(0), which gives a DeviceAxis; an axis's is this more than it. */
    GET_AXIS : u64 : 0x8018_4540

    /** What made a device (input_id). */
    DeviceId :: struct {
        bus     : u16,
        vendor  : u16,
        product : u16,
        version : u16,
    }
    #assert size_of(DeviceId) == 8

    /** An axis (input_absinfo). */
    DeviceAxis :: struct {
        value      : i32,
        minimum    : i32,
        maximum    : i32,
        fuzz       : i32,
        flat       : i32,
        resolution : i32,
    }
    #assert size_of(DeviceAxis) == 24

    /** What's read of a pad's device. */
    Readings :: struct {
        /** Its maker, by USB's numbers. */
        vendor : u16,
        /** Which keys are down: a bit each, from each byte's lowest. */
        keys : u8[KEY_BYTES],
        /** Which axes it has: a bit each. */
        axes_there : u64,
        /** Its axes, by their codes; zeroes for one it hasn't. */
        axes : DeviceAxis[AXES],
    }

    /** A pad's device. */
    Device :: struct {
        /** Whether there's one here. */
        open : bool,
        /** Its file. */
        file : u64,
        /** Its number: 7 for event7. */
        number : u32,
        readings : Readings,
    }

    /** What's kept of the devices, each pad's in its slot's place. */
    SystemGamepads :: struct {
        devices : Device[MAX_GAMEPADS],
        /** inotify's file, if watching. */
        watch : u64,
        watching : bool,
        /** Whether the devices there were to begin with have been looked at. */
        looked : bool,
    }

    /** Whether a system call failed. */
    failed :: fn(result : u64) -> bool {
        return result >= 0xFFFF_FFFF_FFFF_F001
    }

    /** Ask a device something. */
    ask :: fn(file : u64, request : u64, into : rawptr) -> bool {
        return !failed(runtime.linux_syscall(SYS_IOCTL, file, request, cast[u64](into)))
    }

    /** Watch for devices. */
    system_open :: fn(system : ptr[mut SystemGamepads]) {
        watch :: runtime.linux_syscall(SYS_INOTIFY_INIT1, WITHOUT_BLOCKING)
        if failed(watch) {
            return void
        }
        folder :: "/dev/input\u{0}"
        added :: runtime.linux_syscall(SYS_INOTIFY_ADD_WATCH, watch, cast[u64](folder.data), COMES_OR_CHANGES)
        if failed(added) {
            _ = runtime.linux_syscall(SYS_CLOSE, watch)
            return void
        }
        system.watch = watch
        system.watching = true
    }

    /** Close the devices. */
    system_close :: fn(system : ptr[mut SystemGamepads]) {
        for &device in system.devices {
            close_device(device)
        }
        if system.watching {
            _ = runtime.linux_syscall(SYS_CLOSE, system.watch)
            system.watching = false
        }
    }

    /** Close a pad's device, if there's one. */
    close_device :: fn(device : ptr[mut Device]) {
        if device.open {
            _ = runtime.linux_syscall(SYS_CLOSE, device.file)
            device.open = false
        }
    }

    /** Open pads that have come, and read each. */
    system_update :: fn(pads : ptr[mut Gamepads]) {
        system :: &pads.system
        // Before looking for others, so that one that's gone leaves its place
        read_devices(pads)
        if !system.looked || anything_came(system) {
            system.looked = true
            open_devices(system)
            read_devices(pads)
        }
    }

    /** Read every pad's device, closing those that are gone. */
    read_devices :: fn(pads : ptr[mut Gamepads]) {
        for &device, i in pads.system.devices {
            if device.open && !read_device(device) {
                close_device(device)
                // There's a place for one there was none for
                pads.system.looked = false
            }
            keep_state(pads, i, if device.open { state_of_readings(&device.readings) } else { null })
        }
    }

    /** Whether a device has come or changed since this was last asked. */
    anything_came :: fn(system : ptr[mut SystemGamepads]) -> bool {
        if !system.watching {
            return false
        }
        came := false
        // What came isn't looked at: they're all looked at again
        events : u64[128]
        loop {
            count :: runtime.linux_syscall(SYS_READ, system.watch, cast[u64](&events[0]), cast[u64](size_of(u64[128])))
            if failed(count) || count == 0 {
                return came
            }
            came = true
        }
    }

    /** Open every device that's a pad and isn't open, while there are places for them, those with low numbers first. */
    open_devices :: fn(system : ptr[mut SystemGamepads]) {
        listing := match os.list_directory(DEVICES) {
            case Ok(entries) => entries
            // No devices, or none this user may see
            case Error(_) => return void
        }
        defer os.free_directory_listing(listing)
        // In no order as they're listed
        last : i64 = -1
        loop {
            next : i64 = -1
            for &entry in listing {
                number :: device_number(entry.name) or_continue
                if number > last && (next < 0 || number < next) {
                    next = number
                }
            }
            if next < 0 || !open_number(system, cast[u32](next)) {
                return void
            }
            last = next
        }
    }

    /** The number of an event device's name, "event7"; null for another's. */
    device_number :: fn(name : string) -> i64? {
        PREFIX :: "event"
        if !strings.starts_with(name, PREFIX) || name.count == PREFIX.count || name.count > PREFIX.count + 6 {
            return null
        }
        number : i64 = 0
        for byte in string_bytes(strings.slice(name, PREFIX.count, name.count)) {
            if byte < '0' || byte > '9' {
                return null
            }
            number = number * 10 + cast[i64](byte - '0')
        }
        return number
    }

    /** Open a device if it's a pad that isn't open. False when there's no place for another. */
    open_number :: fn(system : ptr[mut SystemGamepads], number : u32) -> bool {
        for &device in system.devices {
            if device.open && device.number == number {
                return true
            }
        }
        for &device in system.devices {
            if device.open {
                continue
            }
            path := strings.format("%/event%\u{0}", DEVICES, number) or_return true
            defer strings.free_string(path)
            file :: runtime.linux_syscall(SYS_OPENAT, AT_FDCWD, cast[u64](path.data), WITHOUT_BLOCKING, 0)
            if !failed(file) {
                device^ = Device.{open = true, file = file, number = number}
                if !learn_device(device) || !read_device(device) {
                    close_device(device)
                }
            }
            return true
        }
        return false
    }

    /** Ask what a device is. False if it isn't a pad: BTN_GAMEPAD, which is BTN_SOUTH, says it is. */
    learn_device :: fn(device : ptr[mut Device]) -> bool {
        id := DeviceId.{}
        there : u8[KEY_BYTES]
        if !ask(device.file, GET_KEYS_THERE, &there[0]) || !has_key(&there, BTN_SOUTH) {
            return false
        }
        if ask(device.file, GET_ID, &id) {
            device.readings.vendor = id.vendor
        }
        _ = ask(device.file, GET_AXES_THERE, &device.readings.axes_there)
        return true
    }

    /** Ask how a pad is. False if it's gone. */
    read_device :: fn(device : ptr[mut Device]) -> bool {
        if !ask(device.file, GET_KEYS_DOWN, &device.readings.keys[0]) {
            return false
        }
        for &axis, i in device.readings.axes {
            if has_axis(&device.readings, i) && !ask(device.file, GET_AXIS + cast[u64](i), axis) {
                return false
            }
        }
        return true
    }

    /** Whether a key's bit is set; false past KEY_MAX. */
    has_key :: fn(keys : ptr[u8[KEY_BYTES]], code : usize) -> bool {
        byte :: code / 8
        return byte < KEY_BYTES && (keys[byte] & (cast[u8](1) << cast[u8](code % 8))) != 0
    }

    /** Whether a pad has an axis. */
    has_axis :: fn(readings : ptr[Readings], code : usize) -> bool {
        return code < AXES && (readings.axes_there & (cast[u64](1) << cast[u64](code))) != 0
    }

    /** An axis of a pad's, from 0 at its least to 1 at its most; null if it hasn't it, or it can't move. */
    axis_of :: fn(readings : ptr[Readings], code : usize) -> f32? {
        if code >= AXES || !has_axis(readings, code) {
            return null
        }
        axis :: readings.axes[code]
        // Any i32s there are
        length :: cast[f64](axis.maximum) - cast[f64](axis.minimum)
        if length <= 0 {
            return null
        }
        return cast[f32](min(max((cast[f64](axis.value) - cast[f64](axis.minimum)) / length, 0.0), 1.0))
    }

    /** A stick's axis, or a hat's, from -1 to 1; 0 if the pad hasn't it. */
    stick_of_axis :: fn(readings : ptr[Readings], code : usize) -> f32 {
        value :: axis_of(readings, code) or_return 0
        return value * 2 - 1
    }

    /** A trigger: the first of three axes the pad has, or a button. */
    trigger_of :: fn(readings : ptr[Readings], codes : usize[3], button : usize) -> f32 {
        for code in codes {
            match axis_of(readings, code) {
                case Some(value) => return value
                case None => {}
            }
        }
        return if has_key(&readings.keys, button) { 1 } else { 0 }
    }

    /** What's been read of a pad, as this package's state. */
    state_of_readings :: fn(readings : ptr[Readings]) -> State {
        keys :: &readings.keys
        /*
         * The kernel's rule is that BTN_NORTH is the face button at the top and BTN_WEST the one at the left, and
         * Sony's and Nintendo's drivers keep it. Xbox pads', and all that are like them, give X and Y by those names,
         * which are BTN_NORTH and BTN_WEST again: the other way round.
         */
        by_rule :: readings.vendor == SONY || readings.vendor == NINTENDO
        across :: stick_of_axis(readings, ABS_HAT0X)
        along :: stick_of_axis(readings, ABS_HAT0Y)
        buttons := bit_if(has_key(keys, BTN_SOUTH), .FaceDown)
            | bit_if(has_key(keys, BTN_EAST), .FaceRight)
            | bit_if(has_key(keys, if by_rule { BTN_WEST } else { BTN_NORTH }), .FaceLeft)
            | bit_if(has_key(keys, if by_rule { BTN_NORTH } else { BTN_WEST }), .FaceUp)
            | bit_if(has_key(keys, BTN_DPAD_UP) || along < -0.5, .DpadUp)
            | bit_if(has_key(keys, BTN_DPAD_DOWN) || along > 0.5, .DpadDown)
            | bit_if(has_key(keys, BTN_DPAD_LEFT) || across < -0.5, .DpadLeft)
            | bit_if(has_key(keys, BTN_DPAD_RIGHT) || across > 0.5, .DpadRight)
        buttons |= bit_if(has_key(keys, BTN_TL), .LeftShoulder)
            | bit_if(has_key(keys, BTN_TR), .RightShoulder)
            | bit_if(has_key(keys, BTN_THUMBL), .LeftStick)
            | bit_if(has_key(keys, BTN_THUMBR), .RightStick)
            | bit_if(has_key(keys, BTN_START), .Start)
            | bit_if(has_key(keys, BTN_SELECT), .Back)
        // Z and RZ are the triggers, unless the right stick is them, as it is on Xbox pads over Bluetooth
        usual :: has_axis(readings, ABS_RX) && has_axis(readings, ABS_RY)
        return State.{
            buttons = buttons,
            left_x = stick_of_axis(readings, ABS_X),
            left_y = -stick_of_axis(readings, ABS_Y),
            right_x = stick_of_axis(readings, if usual { ABS_RX } else { ABS_Z }),
            right_y = -stick_of_axis(readings, if usual { ABS_RY } else { ABS_RZ }),
            left_trigger = trigger_of(
                readings,
                usize.[ABS_HAT2Y, ABS_BRAKE, if usual { ABS_Z } else { AXES }],
                BTN_TL2
            ),
            right_trigger = trigger_of(
                readings,
                usize.[ABS_HAT2X, ABS_GAS, if usual { ABS_RZ } else { AXES }],
                BTN_TR2
            ),
        }
    }
}
