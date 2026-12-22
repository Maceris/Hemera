package window

/*
 * The pointer's shapes on X11: the desktop's own, from its theme's Xcursor files, or where it has none, those the
 * server has had since the start, in its font of them.
 *
 * SPEC: Xcursor(3), https://www.x.org/releases/current/doc/man/man3/Xcursor.3.xhtml
 */
#if OS == .Linux {
    import runtime from "base:runtime"
    import os from "std:os"
    import strings from "std:strings"

    /** One size of a pointer's picture, in an Xcursor file. */
    PointerImage :: struct {
        width : u32,
        height : u32,
        /** Its pixel that's at the pointer's place. */
        hot : Point,
        /** Its pixels, a part of the file: blue, green, red and alpha, the colours already multiplied by it. */
        pixels : u8[],
    }

    /** The largest picture used, in pixels either way: 4 times a usual one's, whatever the scale. */
    LARGEST_POINTER : u32 : 126

    /**
     * Find the picture nearest a size in an Xcursor file: an animated one's first.
     *
     * @param file All of the file.
     * @param size The size wanted, in pixels.
     * @return The picture; None when the file isn't one, or is cut short.
     */
    choose_pointer_image :: fn(file : u8[], size : u32) -> PointerImage? {
        // "Xcur"
        if u32_at(file, 0) != 0x72756358 {
            return null
        }
        header :: cast[usize](u32_at(file, 4))
        best : usize = 0
        nearest : u32 = 0xFFFFFFFF
        for i in cast[usize](0)..<cast[usize](min(u32_at(file, 12), 1024)) {
            entry :: header + i * 12
            nominal :: u32_at(file, entry + 4)
            away :: if nominal > size { nominal - size } else { size - nominal }
            if u32_at(file, entry) == 0xFFFD0002 && away < nearest {
                nearest = away
                best = cast[usize](u32_at(file, entry + 8))
            }
        }
        width :: u32_at(file, best + 16)
        height :: u32_at(file, best + 20)
        if best == 0 || width == 0 || height == 0 || width > LARGEST_POINTER || height > LARGEST_POINTER {
            return null
        }
        bytes :: cast[usize](width) * cast[usize](height) * 4
        pixels :: bytes_from(file, best + 36, bytes)
        if pixels.count < bytes {
            return null
        }
        return PointerImage.{
            width = width,
            height = height,
            hot = Point.{
                x = cast[i32](u32_at(file, best + 24) & 0xFFFF),
                y = cast[i32](u32_at(file, best + 28) & 0xFFFF),
            },
            pixels = pixels,
        }
    }

    /** What a shape's called in themes, newer ones and older, and its place in the server's font. */
    names_of_shape :: fn(shape : PointerShape) -> (newer : string, older : string, glyph : u16) {
        match shape {
            case .Arrow, .Hidden => return "default", "left_ptr", 68
            case .Text => return "text", "xterm", 152
            case .ResizeAll => return "move", "fleur", 52
            case .ResizeNS => return "ns-resize", "sb_v_double_arrow", 116
            case .ResizeEW => return "ew-resize", "sb_h_double_arrow", 108
            case .ResizeNESW => return "nesw-resize", "fd_double_arrow", 12
            case .ResizeNWSE => return "nwse-resize", "bd_double_arrow", 14
            case .Hand => return "pointer", "hand2", 60
            case .Wait => return "wait", "watch", 150
            case .Progress => return "progress", "left_ptr_watch", 150
            case .NotAllowed => return "not-allowed", "crossed_circle", 24
        }
    }

    /** Read a file in a theme's folder, in each place themes are; "" when none has it. */
    read_theme_file :: fn(theme : string, name : string) -> string {
        allocator :: desktop_allocator()
        home :: os.get_environment("HOME", allocator) or_else ""
        defer strings.free_string(home, allocator)
        places :: string.["/.local/share/icons/", "/.icons/", "/usr/share/icons/", "/usr/share/pixmaps/"]
        for place, i in places {
            path :: strings.concat(string.[if i < 2 { home } else { "" }, place, theme, name], allocator) or_continue
            defer strings.free_string(path, allocator)
            if i < 2 && home.count == 0 {
                continue
            }
            found :: os.read_entire_file(path, allocator) or_else ""
            if found.count > 0 {
                return found
            }
        }
        return ""
    }

    /** A theme's name is only a folder's, not a path to somewhere else. */
    is_theme_name :: fn(name : string) -> bool {
        return name.count > 0 && !strings.contains(name, "/") && !strings.starts_with(name, ".")
    }

    /** Read a shape's file from a theme, or from those it's based on; "" when none has it. */
    read_shape_file :: fn(theme : string, shape : PointerShape, deep : int = 0) -> string {
        allocator :: desktop_allocator()
        newer, older, _ :: names_of_shape(shape)
        if !is_theme_name(theme) || deep > 4 {
            return ""
        }
        for name in string.[newer, older] {
            path :: strings.concat(string.["/cursors/", name], allocator) or_return ""
            defer strings.free_string(path, allocator)
            found :: read_theme_file(theme, path)
            if found.count > 0 {
                return found
            }
        }
        index :: read_theme_file(theme, "/index.theme")
        defer strings.free_string(index, allocator)
        rest := strings.lines(index)
        loop {
            line :: strings.next_line(&rest) or_break
            inherits :: strings.cut_prefix(strings.trim(line), "Inherits=") or_continue
            at : usize = 0
            loop #at_least_once {
                comma :: strings.find(inherits, ",", at) or_else inherits.count
                found :: read_shape_file(strings.trim(strings.slice(inherits, at, comma)), shape, deep + 1)
                if found.count > 0 {
                    return found
                }
                at = comma + 1
            }
            while at < inherits.count
        }
        return ""
    }

    /** A setting for the pointer's theme: from the environment, or the desktop's resources; "" for none. */
    pointer_setting :: fn(desktop : ptr[mut Desktop], variable : string, resource : string) -> string {
        allocator :: desktop_allocator()
        named :: os.get_environment(variable, allocator) or_else ""
        if named.count > 0 {
            return named
        }
        resources : u8[..]
        runtime.resizable(&resources).allocator = allocator
        defer runtime.array_free(&resources)
        _ = read_property(desktop, desktop.setup.root, RESOURCE_MANAGER, &resources)
        return strings.clone(find_resource(string_of_bytes(resources), resource) or_else "", allocator) or_else ""
    }

    // RENDER's requests
    RENDER_QUERY_VERSION  : u8 : 0
    RENDER_QUERY_FORMATS  : u8 : 1
    RENDER_CREATE_PICTURE : u8 : 4
    RENDER_FREE_PICTURE   : u8 : 7
    RENDER_CREATE_CURSOR  : u8 : 27

    /** RENDER's number for pixels of 8 bits each of blue, green, red and alpha; 0 when the server hasn't it. */
    alpha_format :: fn(desktop : ptr[mut Desktop]) -> u32 {
        if desktop.render == 0 {
            return 0
        }
        _ = wait_reply(desktop, request_of(desktop, desktop.render, RENDER_QUERY_VERSION, u32.[0, 11]))
        reply :: wait_reply(desktop, request_of(desktop, desktop.render, RENDER_QUERY_FORMATS, u32.[]))
        for i in cast[usize](0)..<cast[usize](min(u32_at(reply, 8), 256)) {
            at :: 32 + i * 28
            // Direct, 32 bits deep, and each colour's shift and mask
            if byte_at(reply, at + 4) == 1
                && byte_at(reply, at + 5) == 32
                && u32_at(reply, at + 8) == 16 | (0xFF << 16)
                && u32_at(reply, at + 12) == 8 | (0xFF << 16)
                && u32_at(reply, at + 16) == 0xFF << 16
                && u32_at(reply, at + 20) == 24 | (0xFF << 16) {
                return u32_at(reply, at)
            }
        }
        return 0
    }

    /** Make a shape from its theme's picture; 0 when there's none, or the server can't. */
    make_theme_shape :: fn(desktop : ptr[mut Desktop], shape : PointerShape) -> u32 {
        allocator :: desktop_allocator()
        theme :: pointer_setting(desktop, "XCURSOR_THEME", "Xcursor.theme")
        defer strings.free_string(theme, allocator)
        size_text :: pointer_setting(desktop, "XCURSOR_SIZE", "Xcursor.size")
        defer strings.free_string(size_text, allocator)
        usual :: cast[u64](24 * desktop.scale)
        size :: cast[u32](clamp(strings.parse_unsigned(size_text) or_else usual, 8, 256))
        file := read_shape_file(theme, shape)
        defer strings.free_string(file, allocator)
        if file.count == 0 {
            file = read_shape_file("default", shape)
        }
        if file.count == 0 {
            file = read_shape_file("Adwaita", shape)
        }
        image := choose_pointer_image(string_bytes(file), size) or_return 0
        format :: alpha_format(desktop)
        if format == 0 {
            return 0
        }
        pixmap :: new_id(desktop)
        graphics :: new_id(desktop)
        picture :: new_id(desktop)
        cursor :: new_id(desktop)
        across_down :: image.width | (image.height << 16)
        _ = request_of(desktop, REQUEST_CREATE_PIXMAP, 32, u32.[pixmap, desktop.setup.root, across_down])
        _ = request_of(desktop, REQUEST_CREATE_GRAPHICS, 0, u32.[graphics, pixmap, 0])
        start :: begin_request(desktop, REQUEST_PUT_IMAGE, IMAGE_PIXELS)
        out :: &desktop.output
        for value in u32.[pixmap, graphics, across_down, 0, 32 << 8] {
            put32(out, value)
        }
        put_bytes(out, image.pixels)
        _ = end_request(desktop, start)
        _ = request_of(desktop, desktop.render, RENDER_CREATE_PICTURE, u32.[picture, pixmap, format, 0])
        hot :: min(cast[u32](image.hot.x), image.width - 1) | (min(cast[u32](image.hot.y), image.height - 1) << 16)
        _ = request_of(desktop, desktop.render, RENDER_CREATE_CURSOR, u32.[cursor, picture, hot])
        _ = request_about(desktop, desktop.render, picture, RENDER_FREE_PICTURE)
        _ = request_about(desktop, REQUEST_FREE_GRAPHICS, graphics)
        _ = request_about(desktop, REQUEST_FREE_PIXMAP, pixmap)
        return cursor
    }

    /** Make a shape of nothing, from a picture of one bit that isn't set, which is its own mask. */
    make_hidden_shape :: fn(desktop : ptr[mut Desktop]) -> u32 {
        pixmap :: new_id(desktop)
        graphics :: new_id(desktop)
        cursor :: new_id(desktop)
        _ = request_of(desktop, REQUEST_CREATE_PIXMAP, 1, u32.[pixmap, desktop.setup.root, 1 | (1 << 16)])
        _ = request_of(desktop, REQUEST_CREATE_GRAPHICS, 0, u32.[graphics, pixmap, 0])
        _ = request_of(desktop, REQUEST_FILL_RECTANGLES, 0, u32.[pixmap, graphics, 0, 1 | (1 << 16)])
        _ = request_of(desktop, REQUEST_CREATE_CURSOR, 0, u32.[cursor, pixmap, pixmap, 0, 0, 0, 0])
        _ = request_about(desktop, REQUEST_FREE_GRAPHICS, graphics)
        _ = request_about(desktop, REQUEST_FREE_PIXMAP, pixmap)
        return cursor
    }

    /** Make a shape from the server's font of them, black with a white edge. */
    make_font_shape :: fn(desktop : ptr[mut Desktop], glyph : u16) -> u32 {
        font :: new_id(desktop)
        cursor :: new_id(desktop)
        start := begin_request(desktop, REQUEST_OPEN_FONT)
        out :: &desktop.output
        put32(out, font)
        put16(out, 6)
        put16(out, 0)
        put_bytes(out, string_bytes("cursor"))
        _ = end_request(desktop, start)
        start = begin_request(desktop, REQUEST_CREATE_GLYPH_CURSOR)
        put32(out, cursor)
        put32(out, font)
        put32(out, font)
        // Each glyph's mask is the one after it
        put16(out, glyph)
        put16(out, glyph + 1)
        for color in u16.[0, 0, 0, 0xFFFF, 0xFFFF, 0xFFFF] {
            put16(out, color)
        }
        _ = end_request(desktop, start)
        _ = request_about(desktop, REQUEST_CLOSE_FONT, font)
        return cursor
    }

    /** The server's id for a shape, which is made the first time. */
    shape_id :: fn(desktop : ptr[mut Desktop], shape : PointerShape) -> u32 {
        at :: cast[usize](cast[u8](shape))
        if at >= desktop.shapes.count {
            return 0
        }
        if desktop.shapes[at] == 0 {
            made := if shape == .Hidden { make_hidden_shape(desktop) } else { make_theme_shape(desktop, shape) }
            if made == 0 {
                _, _, glyph :: names_of_shape(shape)
                made = make_font_shape(desktop, glyph)
            }
            desktop.shapes[at] = made
        }
        return desktop.shapes[at]
    }

    /** Show a Window's pointer shape from now on while the pointer's over it. */
    system_set_pointer_shape :: fn(window : ptr[mut Window]) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        shape :: shape_id(desktop, window.pointer_shape)
        _ = request_of(desktop, REQUEST_CHANGE_WINDOW, 0, u32.[record.id, ATTRIBUTE_CURSOR, shape])
        flush(desktop)
    }
}
