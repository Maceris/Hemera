package window

/*
 * X11's protocol, as bytes: numbers read from what the server sent and written into requests, what it says of itself as
 * a connection starts, and the cookie that lets the program in. All of it's pure, so it's tested without a display.
 *
 * SPEC: the X Window System Protocol, version 11, https://www.x.org/releases/current/doc/xproto/x11protocol.html
 */
#if OS == .Linux {
    import intrinsics from "base:intrinsics"
    import runtime from "base:runtime"
    import strings from "std:strings"

    // ---- Reading

    /** The byte at a place; 0 past the end. */
    byte_at :: fn(bytes : u8[], at : usize) -> u8 {
        return if at < bytes.count { bytes[at] } else { 0 }
    }

    /** The little-endian u16 at a place, with 0 for bytes past the end. */
    u16_at :: fn(bytes : u8[], at : usize) -> u16 {
        return cast[u16](byte_at(bytes, at)) | (cast[u16](byte_at(bytes, at + 1)) << 8)
    }

    /** The little-endian u32 at a place, with 0 for bytes past the end. */
    u32_at :: fn(bytes : u8[], at : usize) -> u32 {
        return cast[u32](u16_at(bytes, at)) | (cast[u32](u16_at(bytes, at + 2)) << 16)
    }

    /** The little-endian i16 at a place, as an i32. */
    i16_at :: fn(bytes : u8[], at : usize) -> i32 {
        return cast[i32](bit_cast[i16](u16_at(bytes, at)))
    }

    /** The little-endian i32 at a place. */
    i32_at :: fn(bytes : u8[], at : usize) -> i32 {
        return bit_cast[i32](u32_at(bytes, at))
    }

    /** XInput2's FP1616 at a place, a 16.16 fixed-point number, rounded down to a whole one. */
    fixed16_at :: fn(bytes : u8[], at : usize) -> i32 {
        return i32_at(bytes, at) >> 16
    }

    /** XInput2's FP3232 at a place: a whole number, then a fraction in 2³²ths. */
    fixed32_at :: fn(bytes : u8[], at : usize) -> f64 {
        return cast[f64](i32_at(bytes, at)) + cast[f64](u32_at(bytes, at + 4)) / 4294967296.0
    }

    /** Some of the bytes, from a place and up to a count of them: fewer, or none, where they end first. */
    bytes_from :: fn(bytes : u8[], start : usize, count : usize) -> u8[] {
        if start >= bytes.count {
            return bytes[0..<0]
        }
        rest :: bytes[start..<bytes.count]
        taken :: min(count, rest.count)
        return rest[0..<taken]
    }

    /** A count of bytes rounded up to a multiple of 4, as everything in the protocol is padded to. */
    padded :: fn(count : usize) -> usize {
        return (count + 3) / 4 * 4
    }

    /**
     * Give the size of the packet that starts what the server sent.
     *
     * @param bytes What's been read, from a packet's start.
     * @return Its size in bytes, at least 32; 0 when too few are here to tell.
     */
    packet_size :: fn(bytes : u8[]) -> usize {
        if bytes.count < 32 {
            return 0
        }
        // A reply, and an extension's generic event, say how many more words they have
        kind :: byte_at(bytes, 0) & 0x7F
        if kind == PACKET_REPLY || kind == EVENT_GENERIC {
            return 32 + cast[usize](u32_at(bytes, 4)) * 4
        }
        return 32
    }

    // ---- Writing

    /** Add a byte to a request. */
    put8 :: fn(out : ptr[mut u8[..]], value : u8) {
        runtime.array_add(out, value)
    }

    /** Add a little-endian u16 to a request. */
    put16 :: fn(out : ptr[mut u8[..]], value : u16) {
        runtime.array_add(out, cast[u8](value & 0xFF))
        runtime.array_add(out, cast[u8](value >> 8))
    }

    /** Add an i32 to a request as an i16, the nearest there is. */
    put_i16 :: fn(out : ptr[mut u8[..]], value : i32) {
        put16(out, bit_cast[u16](cast[i16](clamp(value, -32768, 32767))))
    }

    /** Add a little-endian u32 to a request. */
    put32 :: fn(out : ptr[mut u8[..]], value : u32) {
        put16(out, cast[u16](value & 0xFFFF))
        put16(out, cast[u16](value >> 16))
    }

    /** Add bytes to a request, as they are and not padded. */
    put_bytes :: fn(out : ptr[mut u8[..]], bytes : u8[]) {
        start :: out.count
        if start + bytes.count > out.capacity {
            // Twice as much, as resizing makes only what's asked for, and what's put is often a few bytes of many
            runtime.array_reserve(out, max(out.capacity * 2, start + bytes.count))
        }
        runtime.array_resize(out, start + bytes.count)
        if start < out.count {
            rest :: out^[start..<out.count]
            intrinsics.mem_copy(cast[mut rawptr](rest.data), bytes.data, min(rest.count, bytes.count))
        }
    }

    /** Add zeros until a request, from its start, is a multiple of 4 bytes. */
    put_padding :: fn(out : ptr[mut u8[..]], start : usize) {
        loop {
            if !((out.count - start) % 4 != 0) {
                break
            }
            runtime.array_add(out, 0)
        }
    }

    /** Write a u16 over the one at a place in what's written. */
    patch16 :: fn(out : ptr[mut u8[..]], at : usize, value : u16) {
        written :: out^[0..<out.count]
        if written.count >= 2 && at < written.count - 1 {
            written[at] = cast[u8](value & 0xFF)
            written[at + 1] = cast[u8](value >> 8)
        }
    }

    // ---- Kinds of packets

    PACKET_ERROR : u8 : 0
    PACKET_REPLY : u8 : 1

    EVENT_KEY_PRESS         : u8 : 2
    EVENT_KEY_RELEASE       : u8 : 3
    EVENT_BUTTON_PRESS      : u8 : 4
    EVENT_BUTTON_RELEASE    : u8 : 5
    EVENT_MOTION            : u8 : 6
    EVENT_ENTER             : u8 : 7
    EVENT_LEAVE             : u8 : 8
    EVENT_FOCUS_IN          : u8 : 9
    EVENT_FOCUS_OUT         : u8 : 10
    EVENT_UNMAP             : u8 : 18
    EVENT_MAP               : u8 : 19
    EVENT_REPARENT          : u8 : 21
    EVENT_CONFIGURE         : u8 : 22
    EVENT_PROPERTY          : u8 : 28
    EVENT_SELECTION_CLEAR   : u8 : 29
    EVENT_SELECTION_REQUEST : u8 : 30
    EVENT_SELECTION_NOTIFY  : u8 : 31
    EVENT_CLIENT_MESSAGE    : u8 : 33
    EVENT_MAPPING           : u8 : 34
    /** An extension's own event: here, XInput2's. */
    EVENT_GENERIC : u8 : 35

    // ---- How a connection starts

    /** A display's name, as DISPLAY gives it: host:number.screen. */
    DisplayName :: struct {
        /** The host; "" for this machine. */
        host : string,
        number : u32,
        screen : u32,
    }

    /** Read a display's name; None for one that isn't one. */
    parse_display :: fn(text : string) -> DisplayName? {
        colon :: strings.find_last(text, ":") or_return null
        host := strings.slice(text, 0, colon)
        if strings.equal(host, "unix") {
            host = ""
        }
        rest := strings.slice(text, colon + 1, text.count)
        screen : u32 = 0
        match strings.find(rest, ".") {
            case Some(dot) => {
                screen = cast[u32]((strings.parse_unsigned(strings.slice(rest, dot + 1, rest.count)) or_return null)
                    & 0xFF)
                rest = strings.slice(rest, 0, dot)
            }
            case None => {}
        }
        number :: strings.parse_unsigned(rest) or_return null
        if number > 0xFFFF {
            return null
        }
        return DisplayName.{host = host, number = cast[u32](number), screen = screen}
    }

    /** The families of address .Xauthority has a cookie for: this machine by its name, and any address. */
    FAMILY_LOCAL : u16 : 256
    FAMILY_WILD : u16 : 65535
    /** The only way in this package knows: 16 bytes both sides have. */
    COOKIE_NAME :: "MIT-MAGIC-COOKIE-1"

    /** The big-endian u16 at a place, as .Xauthority's are. */
    big_u16_at :: fn(bytes : u8[], at : usize) -> u16 {
        return (cast[u16](byte_at(bytes, at)) << 8) | cast[u16](byte_at(bytes, at + 1))
    }

    /** Whether some bytes are a text's. */
    same_text :: fn(bytes : u8[], text : string) -> bool {
        return strings.equal(string_of_bytes(bytes), text)
    }

    /**
     * Find a display's cookie in what's in an .Xauthority file.
     *
     * @param file The file: entries of a family, an address, a display's number, the cookie's kind and the cookie, each
     *     but the family a big-endian u16 count and that many bytes.
     * @param host This machine's name, which local displays' entries are under.
     * @param number The display's number.
     * @return The cookie, a part of file; empty when it has none for the display.
     */
    find_cookie :: fn(file : u8[], host : string, number : u32) -> u8[] {
        at : usize = 0
        loop {
            if !(at + 2 <= file.count) {
                break
            }
            family :: big_u16_at(file, at)
            at += 2
            fields : u8[4][]
            for i in 0..<4 {
                count :: cast[usize](big_u16_at(file, at))
                fields[i] = bytes_from(file, at + 2, count)
                at += 2 + count
            }
            here :: family == FAMILY_WILD || (family == FAMILY_LOCAL && same_text(fields[0], host))
            this_one :: fields[1].count == 0 || strings.parse_unsigned(string_of_bytes(fields[1])) == number
            if at <= file.count && here && this_one && same_text(fields[2], COOKIE_NAME) {
                return fields[3]
            }
        }
        return file[0..<0]
    }

    /** What the server says of itself as a connection starts, as far as it matters here. */
    Setup :: struct {
        /** The first id the program may give a thing it makes, and the bits it may count in. */
        ids : u32,
        ids_mask : u32,
        /** The most a request may be, in 4-byte words. */
        longest_request : u32,
        /** The screen's root window. */
        root : u32,
        /** A way to show pixels as 4 bytes: blue, green, red, and one ignored. */
        visual : u32,
        /** The bits of colour it has. */
        depth : u8,
        /** The screen's own colormap if the visual's the root's; 0 when it needs one made. */
        colormap : u32,
    }

    /** X11's TrueColor, a visual whose pixels are their colours. */
    TRUE_COLOR : u8 : 4

    /**
     * Read the server's answer to a connection starting.
     *
     * @param answer All of it, one that says the program's in (its first byte 1).
     * @param wanted Which screen, 0 for the first.
     * @return What it says; None when there's no such screen, or it can't show 32-bit pixels.
     */
    parse_setup :: fn(answer : u8[], wanted : u32) -> Setup? {
        setup := Setup.{
            ids = u32_at(answer, 12),
            ids_mask = u32_at(answer, 16),
            longest_request = cast[u32](u16_at(answer, 26)),
        }
        // Pixels are sent as this machine has them, so a server that has them the other way round won't do
        if byte_at(answer, 30) != 0 {
            return null
        }
        formats :: cast[usize](byte_at(answer, 29))
        at := 40 + padded(cast[usize](u16_at(answer, 24)))
        depth : u8 = 0
        for i in cast[usize](0)..<formats {
            format :: at + i * 8
            if byte_at(answer, format) == 24 && byte_at(answer, format + 1) == 32 {
                depth = 24
            }
        }
        at += formats * 8
        if depth == 0 || wanted >= cast[u32](byte_at(answer, 28)) {
            return null
        }
        for screen in cast[u32](0)..<cast[u32](byte_at(answer, 28)) {
            root_visual :: u32_at(answer, at + 32)
            if screen == wanted {
                setup.root = u32_at(answer, at)
                setup.depth = depth
            }
            colormap :: u32_at(answer, at + 4)
            depths :: byte_at(answer, at + 39)
            at += 40
            for step in 0..<cast[int](depths) {
                this_depth :: byte_at(answer, at)
                visuals :: cast[usize](u16_at(answer, at + 2))
                at += 8
                for i in cast[usize](0)..<visuals {
                    visual :: at + i * 24
                    right :: byte_at(answer, visual + 4) == TRUE_COLOR
                        && u32_at(answer, visual + 8) == 0xFF0000
                        && u32_at(answer, visual + 12) == 0xFF00
                        && u32_at(answer, visual + 16) == 0xFF
                    if screen != wanted || this_depth != depth || !right {
                        continue
                    }
                    id :: u32_at(answer, visual)
                    // The root's own if it will do, as a window like it needs no colormap
                    if setup.visual == 0 || id == root_visual {
                        setup.visual = id
                        setup.colormap = if id == root_visual { colormap } else { 0 }
                    }
                }
                at += visuals * 24
            }
        }
        return if setup.visual == 0 { null } else { setup }
    }

    // ---- Settings

    /**
     * Find a setting in the desktop's X resources, as xrdb gives them.
     *
     * @param resources Lines of a name, a colon and a value.
     * @param name The setting's whole name.
     * @return Its value, a part of resources without the spaces around it; None when it isn't there.
     */
    find_resource :: fn(resources : string, name : string) -> string? {
        rest := strings.lines(resources)
        loop {
            line :: strings.next_line(&rest) or_break
            match strings.find(line, ":") {
                case Some(colon) => {
                    if strings.equal(strings.trim(strings.slice(line, 0, colon)), name) {
                        return strings.trim(strings.slice(line, colon + 1, line.count))
                    }
                }
                case None => {}
            }
        }
        return null
    }

    /** The desktop's scale its X resources' Xft.dpi says, 1 for 96 or none: whole hundredths, from 0.5 to 8. */
    scale_of_resources :: fn(resources : string) -> f32 {
        value := find_resource(resources, "Xft.dpi") or_return 1
        match strings.find(value, ".") {
            case Some(dot) => value = strings.slice(value, 0, dot)
            case None => {}
        }
        dpi :: strings.parse_unsigned(value) or_return 1
        if dpi < 48 || dpi > 768 {
            return 1
        }
        return cast[f32](dpi * 100 / 96) / 100
    }
}
