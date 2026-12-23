package gamepad

/*
 * PlayStation pads on Windows: XInput doesn't have them, so what they report is read as they send it, through the
 * system's own driver for USB's and Bluetooth's input devices (HID). Nothing's written to them, so a program that
 * lights or shakes one, or reads it too, isn't disturbed.
 *
 * SPEC: Sony publishes none. The layouts are those of Linux' driver and SDL's:
 * https://github.com/torvalds/linux/blob/master/drivers/hid/hid-playstation.c
 * https://github.com/libsdl-org/SDL/tree/main/src/joystick/hidapi
 */
#if OS == .Windows {
    import runtime from "base:runtime"

    // ---- The system's calls

    CreateFileW #foreign(KERNEL32) : fn(
        name : rawptr,
        access : u32,
        share : u32,
        security : rawptr,
        disposition : u32,
        flags : u32,
        template : rawptr
    ) -> rawptr : ---
    CloseHandle #foreign(KERNEL32) : fn(handle : rawptr) -> i32 : ---
    ReadFile #foreign(KERNEL32) : fn(
        file : rawptr,
        buffer : rawptr,
        size : u32,
        count : ptr[mut u32],
        overlapped : ptr[mut Overlapped]
    ) -> i32 : ---
    GetOverlappedResult #foreign(KERNEL32) : fn(
        file : rawptr,
        overlapped : ptr[mut Overlapped],
        count : ptr[mut u32],
        wait : i32
    ) -> i32 : ---
    CancelIoEx #foreign(KERNEL32) : fn(file : rawptr, overlapped : ptr[mut Overlapped]) -> i32 : ---
    GetLastError #foreign(KERNEL32) : fn() -> u32 : ---

    /**
     * CreateFileW's access to read, sharing with readers and writers, opening what's there, for reads that don't wait.
     */
    GENERIC_READ         : u32 : 0x8000_0000
    SHARE_READ_WRITE     : u32 : 3
    OPEN_EXISTING        : u32 : 3
    FILE_FLAG_OVERLAPPED : u32 : 0x4000_0000

    /** What CreateFileW gives when it can't open a file, as a number. */
    INVALID_HANDLE : usize : 0xFFFF_FFFF_FFFF_FFFF

    /** What a read that hasn't ended says as it's asked for, and as its result is. */
    ERROR_IO_PENDING : u32 : 997
    ERROR_IO_INCOMPLETE : u32 : 996

    /** A read that goes on by itself (OVERLAPPED): it stays where it is until that ends. */
    Overlapped :: struct {
        internal      : usize,
        internal_high : usize,
        offset        : u32,
        offset_high   : u32,
        event         : rawptr,
    }

    /** What a kind of device is found by (GUID). */
    DeviceClass :: struct {
        a : u32,
        b : u16,
        c : u16,
        d : u8[8],
    }
    #assert size_of(DeviceClass) == 16

    /** Who made a device (HIDD_ATTRIBUTES). */
    HidAttributes :: struct {
        /** The struct's own size, set before asking. */
        size    : u32,
        vendor  : u16,
        product : u16,
        version : u16,
    }
    #assert size_of(HidAttributes) == 12

    // SPEC: https://learn.microsoft.com/en-us/windows-hardware/drivers/ddi/hidpi/ns-hidpi-_hidp_caps
    /** What a device is and how long its reports are (HIDP_CAPS). */
    HidCapabilities :: struct {
        usage : u16,
        usage_page : u16,
        /** An input report's length in bytes, its number included: a read takes this many. */
        input_length   : u16,
        output_length  : u16,
        feature_length : u16,
        rest           : u16[27],
    }
    #assert size_of(HidCapabilities) == 64

    /** HidP_GetCaps' success. */
    HIDP_STATUS_SUCCESS : i32 : 0x0011_0000
    /** USB's numbers for a gamepad: the generic desktop's page, and the gamepad on it. */
    DESKTOP_PAGE : u16 : 1
    GAMEPAD_USAGE : u16 : 5

    GetAttributes   :: alias fn(
        device : rawptr,
        into : ptr[mut HidAttributes]
    ) -> u8 #calling_convention(.c) #no_context
    GetPreparsed    :: alias fn(device : rawptr, into : ptr[mut rawptr]) -> u8 #calling_convention(.c) #no_context
    FreePreparsed   :: alias fn(preparsed : rawptr) -> u8 #calling_convention(.c) #no_context
    GetCapabilities :: alias fn(
        preparsed : rawptr,
        into : ptr[mut HidCapabilities]
    ) -> i32 #calling_convention(.c) #no_context
    GetListSize     :: alias fn(
        units : ptr[mut u32],
        class : ptr[DeviceClass],
        device : rawptr,
        flags : u32
    ) -> u32 #calling_convention(.c) #no_context
    GetList         :: alias fn(
        class : ptr[DeviceClass],
        device : rawptr,
        into : rawptr,
        units : u32,
        flags : u32
    ) -> u32 #calling_convention(.c) #no_context

    /** The calls of hid.dll and cfgmgr32.dll that are used, and the libraries they're in. */
    HidCalls :: struct {
        hid : rawptr,
        devices : rawptr,
        /** HidD_GetAttributes. */
        attributes : GetAttributes,
        /** HidD_GetPreparsedData and HidD_FreePreparsedData, what HidP_GetCaps is asked with. */
        preparsed : GetPreparsed,
        free_preparsed : FreePreparsed,
        capabilities : GetCapabilities,
        /** CM_Get_Device_Interface_List_SizeW and CM_Get_Device_Interface_ListW: 0 when they've done it. */
        list_size : GetListSize,
        list : GetList,
    }

    /** Find the calls; null, with nothing loaded, on a system without them. */
    find_hid_calls :: fn() -> HidCalls? {
        hid :: LoadLibraryExA("hid.dll", null, LOAD_LIBRARY_SEARCH_SYSTEM32)
        devices :: LoadLibraryExA("cfgmgr32.dll", null, LOAD_LIBRARY_SEARCH_SYSTEM32)
        if hid != null && devices != null {
            attributes :: GetProcAddress(hid, "HidD_GetAttributes")
            preparsed :: GetProcAddress(hid, "HidD_GetPreparsedData")
            free_preparsed :: GetProcAddress(hid, "HidD_FreePreparsedData")
            capabilities :: GetProcAddress(hid, "HidP_GetCaps")
            list_size :: GetProcAddress(devices, "CM_Get_Device_Interface_List_SizeW")
            list :: GetProcAddress(devices, "CM_Get_Device_Interface_ListW")
            if attributes != null
                && preparsed != null
                && free_preparsed != null
                && capabilities != null
                && list_size != null
                && list != null {
                return HidCalls.{
                    hid = hid,
                    devices = devices,
                    attributes = cast[GetAttributes](attributes),
                    preparsed = cast[GetPreparsed](preparsed),
                    free_preparsed = cast[FreePreparsed](free_preparsed),
                    capabilities = cast[GetCapabilities](capabilities),
                    list_size = cast[GetListSize](list_size),
                    list = cast[GetList](list),
                }
            }
        }
        if hid != null {
            _ = FreeLibrary(hid)
        }
        if devices != null {
            _ = FreeLibrary(devices)
        }
        return null
    }

    // ---- The pads

    /** The kinds of pad that are read here. */
    PlayStationModel :: enum {
        /** A PlayStation 4's. */
        DualShock4,
        /** The adapter that one's used through without a cable: it's there whether a pad is or not. */
        DualShock4Adapter,
        /** A PlayStation 5's, the Edge too. */
        DualSense,
    }

    /** Sony, by USB's numbers. */
    SONY : u16 : 0x054C

    /** Which of Sony's devices a product number is; null for one that isn't read here. */
    model_of_product :: fn(product : u16) -> PlayStationModel? {
        return match product {
            case 0x05C4, 0x09CC => .DualShock4
            case 0x0BA0 => .DualShock4Adapter
            case 0x0CE6, 0x0DF2 => .DualSense
            case _ => null
        }
    }

    /** The most bytes a report has here: a DualShock 4's over Bluetooth are 547, everything else's shorter. */
    REPORT_BYTES :: 1024
    /** How long a report is over USB: over Bluetooth they're longer. */
    USB_REPORT_BYTES : usize : 64
    /** The longest path that's kept, in UTF-16 units. A device with a longer one isn't read. */
    PATH_UNITS :: 512
    /** The most reports one update reads of a pad: the system keeps 32, so more would only be ones that came since. */
    MOST_REPORTS :: 64

    /** A pad that's open. */
    PlayStationPad :: struct {
        /** Whether there's one here. */
        open : bool,
        /** The device, open, as a number. */
        file : usize,
        model : PlayStationModel,
        /** Its path, with zeroes after it. */
        path : u16[PATH_UNITS],
        /** How many bytes each of its reports has, up to REPORT_BYTES. */
        length : usize,
        /** The read that's going on, if waiting. */
        reading : Overlapped,
        waiting : bool,
        /** Where reads go. */
        report : u8[REPORT_BYTES],
        /** How it was at its last report; null before one, and for an adapter with no pad. */
        state : State?,
        /** Its place among the pads. */
        place : PadPlace,
    }

    /** Read what each open pad has sent, close those that are gone, and keep how each is. */
    read_playstation_pads :: fn(pads : ptr[mut Gamepads]) {
        for &pad in pads.system.playstation {
            if !pad.open {
                continue
            }
            if !read_reports(pad) {
                pad.state = null
                close_playstation_pad(pad)
            }
            keep_in_place(pads, &pad.place, pad.state)
        }
    }

    /** Read what a pad has sent since the last time. False when it's gone. */
    read_reports :: fn(pad : ptr[mut PlayStationPad]) -> bool {
        for i in 0..<MOST_REPORTS {
            _ = i
            count : u32 = 0
            if !pad.waiting {
                pad.reading = Overlapped.{}
                size :: cast[u32](pad.length)
                if ReadFile(cast[rawptr](pad.file), cast[rawptr](&pad.report[0]), size, &count, &pad.reading) == 0 {
                    pad.waiting = GetLastError() == ERROR_IO_PENDING
                    if !pad.waiting {
                        return false
                    }
                }
            }
            if GetOverlappedResult(cast[rawptr](pad.file), &pad.reading, &count, 0) == 0 {
                pad.waiting = GetLastError() == ERROR_IO_INCOMPLETE
                return pad.waiting
            }
            pad.waiting = false
            take_report(pad, cast[usize](count))
        }
        return true
    }

    /** Keep how a pad is by the report that's been read of it. */
    take_report :: fn(pad : ptr[mut PlayStationPad], count : usize) {
        if pad.model == .DualShock4Adapter && has_no_pad(&pad.report, count) {
            pad.state = null
            return void
        }
        // One that says something else, like what a headset hears, leaves it as it was
        pad.state = state_of_report(pad.model, &pad.report, count) or_return void
    }

    /** Close a pad, once the read that's going on has ended: it writes into the pad. */
    close_playstation_pad :: fn(pad : ptr[mut PlayStationPad]) {
        if !pad.open {
            return void
        }
        if pad.waiting {
            _ = CancelIoEx(cast[rawptr](pad.file), &pad.reading)
            count : u32 = 0
            _ = GetOverlappedResult(cast[rawptr](pad.file), &pad.reading, &count, 1)
            pad.waiting = false
        }
        _ = CloseHandle(cast[rawptr](pad.file))
        pad.open = false
    }

    /** Open the PlayStation pads that aren't, while there's room for them. */
    open_playstation_pads :: fn(system : ptr[mut SystemGamepads]) {
        hid :: system.hid or_return void
        // GUID_DEVINTERFACE_HID: every input device there is
        class :: DeviceClass.{
            a = 0x4D1E_55B2,
            b = 0xF16F,
            c = 0x11CF,
            d = u8.[0x88, 0xCB, 0x00, 0x11, 0x11, 0x00, 0x00, 0x30],
        }
        size : u32 = 0
        if hid.list_size(&size, &class, null, 0) != 0 || size <= 1 {
            return void
        }
        paths, error :: runtime.new_array(u16, cast[usize](size), context.allocator)
        if error is_some {
            return void
        }
        defer runtime.free_array(paths, context.allocator)
        // It fails if a device came between the two: the next look has it
        if hid.list(&class, null, cast[rawptr](paths.data), size, 0) != 0 {
            return void
        }
        // Each path has a terminator, and the last another
        no_path : u16[PATH_UNITS]
        path := no_path
        count : usize = 0
        for unit in paths {
            if unit != 0 {
                if count < PATH_UNITS {
                    path[count] = unit
                }
                count += 1
                continue
            }
            if count == 0 {
                return void
            }
            if count < PATH_UNITS && is_sonys(&path) {
                open_playstation_pad(system, hid, &path)
            }
            path = no_path
            count = 0
        }
    }

    /** Whether a device's path has Sony's number in it, in either case: vid_054c, or vid&0002054c over Bluetooth. */
    is_sonys :: fn(path : ptr[u16[PATH_UNITS]]) -> bool {
        for i in 0..<PATH_UNITS - 3 {
            if path[i] == cast[u16]('0')
                && path[i + 1] == cast[u16]('5')
                && path[i + 2] == cast[u16]('4')
                && (path[i + 3] == cast[u16]('c') || path[i + 3] == cast[u16]('C')) {
                return true
            }
        }
        return false
    }

    /** Open a device of Sony's if it's a pad that isn't open. */
    open_playstation_pad :: fn(system : ptr[mut SystemGamepads], hid : HidCalls, path : ptr[u16[PATH_UNITS]]) {
        for &pad in system.playstation {
            if pad.open && pad.path == path^ {
                return void
            }
        }
        for &pad in system.playstation {
            if pad.open {
                continue
            }
            file :: cast[usize](CreateFileW(
                cast[rawptr](path),
                GENERIC_READ,
                SHARE_READ_WRITE,
                null,
                OPEN_EXISTING,
                FILE_FLAG_OVERLAPPED,
                null
            ))
            // Gone since, or another program keeps it to itself
            if file == INVALID_HANDLE {
                return void
            }
            made := PlayStationPad.{open = true, file = file, path = path^}
            if learn_playstation_pad(&made, hid) {
                pad^ = made
            }
            else {
                _ = CloseHandle(cast[rawptr](file))
            }
            return void
        }
    }

    /** Find what an open device is. False if it isn't a pad that's read here. */
    learn_playstation_pad :: fn(pad : ptr[mut PlayStationPad], hid : HidCalls) -> bool {
        attributes := HidAttributes.{size = cast[u32](size_of(HidAttributes))}
        if hid.attributes(cast[rawptr](pad.file), &attributes) == 0 || attributes.vendor != SONY {
            return false
        }
        pad.model = model_of_product(attributes.product) or_return false
        preparsed : rawptr = null
        if hid.preparsed(cast[rawptr](pad.file), &preparsed) == 0 {
            return false
        }
        defer _ = hid.free_preparsed(preparsed)
        found := HidCapabilities.{}
        if hid.capabilities(preparsed, &found) != HIDP_STATUS_SUCCESS {
            return false
        }
        pad.length = cast[usize](found.input_length)
        return found.usage_page == DESKTOP_PAGE
            && found.usage == GAMEPAD_USAGE
            && pad.length > 0
            && pad.length <= REPORT_BYTES
    }

    // ---- Their reports

    /** Where things are in a report, in bytes from its start, which is its number. */
    ReportLayout :: struct {
        /** The left stick's x and y, then the right's. */
        sticks : usize,
        /** Two bytes of buttons. */
        buttons : usize,
        /** The left trigger, then the right. */
        triggers : usize,
    }

    /**
     * Where things are in a report of a pad's.
     *
     * Over Bluetooth a pad begins with short reports, numbered as USB's are, and sends its own long ones once a program
     * has asked it for more: both are read, as another program may have.
     *
     * @param model Which pad's it is.
     * @param report The report.
     * @param count How many bytes of it were read.
     * @return The layout; null for a report that doesn't say how the pad is.
     */
    layout_of_report :: fn(model : PlayStationModel, report : ptr[u8[REPORT_BYTES]], count : usize) -> ReportLayout? {
        number :: report[0]
        if number == 0x01 && count >= 10 {
            if model == .DualSense && count == USB_REPORT_BYTES {
                return ReportLayout.{sticks = 1, buttons = 8, triggers = 5}
            }
            return ReportLayout.{sticks = 1, buttons = 5, triggers = 8}
        }
        if model == .DualSense {
            if number == 0x31 && count >= 12 {
                return ReportLayout.{sticks = 2, buttons = 9, triggers = 6}
            }
            return null
        }
        // 0x12 and on are the same with sound after it. The bit says that there's more than sound
        if number >= 0x11 && number <= 0x19 && count >= 12 && (report[1] & 0x80) != 0 {
            return ReportLayout.{sticks = 3, buttons = 7, triggers = 10}
        }
        return null
    }

    /** Whether an adapter's report says that no pad is connected to it. */
    has_no_pad :: fn(report : ptr[u8[REPORT_BYTES]], count : usize) -> bool {
        return report[0] == 0x01 && count == USB_REPORT_BYTES && (report[31] & 0x04) != 0
    }

    /** A byte of a report; 0 past its end. */
    report_byte :: fn(report : ptr[u8[REPORT_BYTES]], index : usize) -> u8 {
        return if index < REPORT_BYTES { report[index] } else { 0 }
    }

    /**
     * How a pad is by a report.
     *
     * @param model Which pad's it is.
     * @param report The report, from its number on.
     * @param count How many bytes of it were read.
     * @return Its state; null for a report that doesn't say.
     */
    state_of_report :: fn(model : PlayStationModel, report : ptr[u8[REPORT_BYTES]], count : usize) -> State? {
        layout :: layout_of_report(model, report, count) or_return null
        first :: report_byte(report, layout.buttons)
        second :: report_byte(report, layout.buttons + 1)
        // The directional pad's is a number: 0 for up and on around with the clock, to 7; 8 for none
        way :: first & 0x0F
        buttons :: bit_if(way == 7 || way <= 1, .DpadUp)
            | bit_if(way >= 1 && way <= 3, .DpadRight)
            | bit_if(way >= 3 && way <= 5, .DpadDown)
            | bit_if(way >= 5 && way <= 7, .DpadLeft)
            | bit_if((first & 0x10) != 0, .FaceLeft)
            | bit_if((first & 0x20) != 0, .FaceDown)
            | bit_if((first & 0x40) != 0, .FaceRight)
            | bit_if((first & 0x80) != 0, .FaceUp)
            | bit_if((second & 0x01) != 0, .LeftShoulder)
            | bit_if((second & 0x02) != 0, .RightShoulder)
            | bit_if((second & 0x10) != 0, .Back)
            | bit_if((second & 0x20) != 0, .Start)
            | bit_if((second & 0x40) != 0, .LeftStick)
            | bit_if((second & 0x80) != 0, .RightStick)
        return State.{
            buttons = buttons,
            left_x = -toward_start(report_byte(report, layout.sticks)),
            left_y = toward_start(report_byte(report, layout.sticks + 1)),
            right_x = -toward_start(report_byte(report, layout.sticks + 2)),
            right_y = toward_start(report_byte(report, layout.sticks + 3)),
            left_trigger = cast[f32](report_byte(report, layout.triggers)) / 255.0,
            right_trigger = cast[f32](report_byte(report, layout.triggers + 1)) / 255.0,
        }
    }

    /** How far a stick is toward 0, which is left or up, from the middle, 128: 1 at 0, and -1 at 255. */
    toward_start :: fn(value : u8) -> f32 {
        return min((128.0 - cast[f32](value)) / 127.0, 1.0)
    }
}
