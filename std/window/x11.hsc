package window

/*
 * Linux's side, over X11, which Wayland desktops have too, through XWayland. It speaks X11's protocol to the server
 * itself, so a program with windows needs no C library: x11_connection.hsc has the connection, x11_events.hsc what it
 * tells of, and this the windows.
 *
 * Where a window goes, what's above what, and what has the keys is the desktop's window manager's to say. It's asked,
 * and answers when it does: this package takes a place or a size asked for as so meanwhile, and says so if it turns
 * out otherwise.
 *
 * SPEC: the ICCCM, https://www.x.org/releases/current/doc/xorg-docs/icccm/icccm.html, and
 *     https://specifications.freedesktop.org/wm-spec/latest/
 */
#if OS == .Linux {
    import runtime from "base:runtime"
    import intrinsics from "base:intrinsics"
    import os from "std:os"
    import strings from "std:strings"

    // ---- Windows and their records

    /** A Window's record; None when it has no native window, or another thread opened it. */
    record_of_window :: fn(desktop : ptr[Desktop], window : ptr[Window]) -> ptr[mut X11Window]? {
        for record in desktop.windows {
            if record.window == window {
                return record
            }
        }
        return null
    }

    /** The record of the window that owns those of a style; None for no owner, or one that's closed. */
    owner_of :: fn(desktop : ptr[Desktop], style : Style) -> ptr[mut X11Window]? {
        owner :: style.owner or_return null
        return record_of_window(desktop, owner)
    }

    /** Whether the desktop has a window manager: a window it keeps, whose number the root window has, says so. */
    is_managed :: fn(desktop : ptr[mut Desktop]) -> bool {
        check : u8[..]
        runtime.resizable(&check).allocator = desktop_allocator()
        defer runtime.array_free(&check)
        property :: atom_of(desktop, .NetSupportingWmCheck)
        _ = read_property(desktop, desktop.setup.root, property, &check)
        manager :: u32_at(check, 0)
        if manager == 0 {
            return false
        }
        // One that's gone may have left its number, but not its window
        _ = read_property(desktop, manager, property, &check)
        return u32_at(check, 0) == manager
    }

    // ---- Opening and closing

    /**
     * Open an X11 window for a Window, on this thread's connection to the display, made if it's the thread's first.
     *
     * @param window The Window, whose native handle, size, scale and place are set.
     * @param options How it's opened.
     * @return Why it couldn't open; None once it's open.
     */
    system_open :: fn(window #escaping : ptr[mut Window], options : Options) -> WindowError? {
        opened, code :: opened_desktop()
        desktop := opened or_return .System(code)
        record, error :: runtime.new_aligned(X11Window, align_of(X11Window), window.allocator)
        if error is_some {
            let_go(desktop)
            return .OutOfMemory
        }
        window.resizable = options.resizable
        window.style = unowned(options.style)
        window.scale = desktop.scale
        window.size = Size.{
            width = x_length(cast[u32](cast[f32](min(options.width, 32767)) * desktop.scale)),
            height = x_length(cast[u32](cast[f32](min(options.height, 32767)) * desktop.scale)),
        }
        window.position = options.position or_else Point.{x = -desktop.origin.x, y = -desktop.origin.y}
        record.window = window
        record.id = new_id(desktop)
        record.frame = record.id
        record.graphics = new_id(desktop)
        record.alpha = 255
        record.owner = owner_of(desktop, options.style)
        record.placed = options.position is_some
        make_window(
            desktop,
            record.id,
            Point.{x = window.position.x + desktop.origin.x, y = window.position.y + desktop.origin.y},
            window.size,
            EVENTS_OF_WINDOW
        )
        // No GraphicsExpose events for what's drawn
        _ = request_of(desktop, REQUEST_CREATE_GRAPHICS, 0, u32.[record.graphics, record.id, 0x10000, 0])
        select_device_events(desktop, record.id)
        runtime.array_add(&desktop.windows, record)
        window.native = .X11(X11Handle.{window = record.id, visual = desktop.setup.visual})
        introduce(desktop, record)
        system_set_title(window, options.title)
        apply_style(desktop, record)
        // The desktop's own arrow, which a window's isn't until it's told
        system_set_pointer_shape(window)
        raise(desktop, record)
        if options.visible {
            system_show(window, options.focus_on_show)
            // The window manager's place for it, and its size, are how it opened, and no news
            window.moving = true
            if await_mapped(desktop, record) {
                match place_of_x_window(desktop, record.id) {
                    case Some(place) => window.position = place
                    case None => {}
                }
                size :: size_of_x_window(desktop, record.id)
                if size.width > 0 && size.height > 0 {
                    window.size = size
                }
            }
            drop_placing(window)
            window.moving = false
        }
        flush(desktop)
        if desktop.lost {
            system_close(window)
            return .System(ERROR_NO_DISPLAY)
        }
        return null
    }

    /** This thread's connection, for a window; or none, and why. */
    opened_desktop :: fn() -> (desktop : ptr[mut Desktop]?, code : u32) {
        match use_desktop() {
            case Ok(desktop) => return desktop, 0
            case Error(code) => return null, code
        }
    }

    /** Take a window's Resizeds and Moveds out of its events, as those from opening it are no news. */
    drop_placing :: fn(window : ptr[mut Window]) {
        i : usize = 0
        loop {
            if i >= window.events.count {
                break
            }
            placing :: match window.events[i] {
                case Resized(_), Moved(_) => true
                case _ => false
            }
            if placing {
                runtime.array_remove(&window.events, i)
            }
            else {
                i += 1
            }
        }
    }

    /** Wait until the server shows a window, reading events meanwhile: whether it does, before long. */
    await_mapped :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) -> bool {
        until :: milliseconds() + PATIENCE * 2
        loop {
            pump(desktop)
            now :: milliseconds()
            if record.mapped || desktop.lost || now >= until {
                return record.mapped
            }
            wait_desktop(desktop, cast[i64](until - now))
        }
    }

    /** Tell the window manager whose a window is, and what it may be told. */
    introduce :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        id :: record.id
        set_property(
            desktop,
            id,
            atom_of(desktop, .WmProtocols),
            ATOM_KIND,
            u32.[atom_of(desktop, .WmDeleteWindow), atom_of(desktop, .NetWmPing)]
        )
        set_property(
            desktop,
            id,
            atom_of(desktop, .NetWmPid),
            CARDINAL_KIND,
            u32.[cast[u32](runtime.linux_syscall(SYS_GETPID))]
        )
        set_property(
            desktop,
            id,
            atom_of(desktop, .NetWmWindowType),
            ATOM_KIND,
            u32.[atom_of(desktop, .NetWmWindowTypeNormal)]
        )
        // The program's name, as an instance and as a class of them, which its windows are grouped by
        arguments :: os.arguments()
        path :: if arguments.count > 0 { arguments[0] } else { "hemera" }
        name :: match strings.find_last(path, "/") {
            case Some(slash) => strings.slice(path, slash + 1, path.count)
            case None => path
        }
        class :: strings.concat(string.[name, "\0", name, "\0"], desktop_allocator()) or_return void
        set_text_property(desktop, id, WM_CLASS, STRING_KIND, string_bytes(class))
        strings.free_string(class, desktop_allocator())
    }

    /**
     * Close a Window's X11 window; the thread's connection closes with its last.
     *
     * @param window The Window.
     */
    system_close :: fn(window : ptr[mut Window]) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        for other in desktop.windows {
            if other.owner == record {
                other.owner = null
            }
        }
        if desktop.captured == record {
            release_capture(desktop)
        }
        for i in 0..<desktop.windows.count {
            if i < desktop.windows.count && desktop.windows[i] == record {
                runtime.array_remove(&desktop.windows, i)
                break
            }
        }
        _ = request_about(desktop, REQUEST_FREE_GRAPHICS, record.graphics)
        _ = request_about(desktop, REQUEST_DESTROY_WINDOW, record.id)
        flush(desktop)
        window.native = .None
        runtime.free(record, window.allocator)
        let_go(desktop)
    }

    // ---- Drawing

    /** PutImage's format for whole pixels, ZPixmap. */
    IMAGE_PIXELS : u8 : 2
    /** The shared memory extension's requests. */
    SHARED_ATTACH : u8 : 1
    SHARED_DETACH : u8 : 2
    SHARED_PUT_IMAGE : u8 : 3
    /** shmget's IPC_CREAT, for the program's user to read and write; shmctl's IPC_RMID. */
    SHARED_NEW : u64 : 0x380
    SHARED_REMOVE : u64 : 0

    /** Have memory shared with the server for a number of bytes: whether there is. */
    share_pixels :: fn(desktop : ptr[mut Desktop], bytes : usize) -> bool {
        if desktop.no_sharing {
            return false
        }
        if desktop.pixels.memory != null && desktop.pixels.bytes >= bytes {
            return true
        }
        unshare_pixels(desktop)
        // Half again as large, so a window being dragged larger doesn't need more each time
        size :: bytes + bytes / 2
        made :: runtime.linux_syscall(SYS_SHMGET, 0, cast[u64](size), SHARED_NEW)
        if runtime.syscall_failed(made) {
            desktop.no_sharing = true
            return false
        }
        memory :: runtime.linux_syscall(SYS_SHMAT, made, 0, 0)
        id :: new_id(desktop)
        request :: request_of(desktop, desktop.shared_memory, SHARED_ATTACH, u32.[id, cast[u32](made), 0])
        synchronize(desktop)
        // Both have it now, or it's no use: it goes once neither does
        _ = runtime.linux_syscall(SYS_SHMCTL, made, SHARED_REMOVE, 0)
        if runtime.syscall_failed(memory) || desktop.refused == cast[u16](request & 0xFFFF) || desktop.lost {
            // Another machine's server, or one in a container
            if !runtime.syscall_failed(memory) {
                _ = runtime.linux_syscall(SYS_SHMDT, memory)
            }
            desktop.no_sharing = true
            return false
        }
        desktop.pixels = SharedPixels.{memory = cast[mut rawptr](cast[usize](memory)), bytes = size, id = id}
        return true
    }

    /** Give back the memory shared with the server. */
    unshare_pixels :: fn(desktop : ptr[mut Desktop]) {
        if desktop.pixels.memory == null {
            return void
        }
        _ = request_about(desktop, desktop.shared_memory, desktop.pixels.id, SHARED_DETACH)
        _ = runtime.linux_syscall(SYS_SHMDT, cast[u64](desktop.pixels.memory))
        desktop.pixels = SharedPixels.{}
    }

    /**
     * Show pixels in a window's drawing area: through memory shared with the server, or by sending them.
     *
     * @param window The Window; with no native window, nothing's drawn.
     * @param pixels At least stride × height bytes, as present checked.
     * @param width Columns drawn.
     * @param height Rows drawn.
     * @param stride Bytes from a row to the next.
     * @return Whether they're shown: false when the server's gone, or a row's longer than it takes in one request.
     */
    system_present :: fn(window : ptr[mut Window], pixels : u8[], width : u32, height : u32, stride : usize) -> bool {
        desktop := this_desktop() or_return false
        record := record_of_window(desktop, window) or_return false
        across :: min(width, window.size.width)
        down :: min(height, window.size.height)
        row :: cast[usize](across) * 4
        out :: &desktop.output
        if share_pixels(desktop, row * cast[usize](down)) {
            into :: view_of(cast[ptr[mut u8]](desktop.pixels.memory), desktop.pixels.bytes)
            for y in cast[usize](0)..<cast[usize](down) {
                line :: bytes_from(pixels, y * stride, row)
                at :: y * row
                if at > into.count {
                    break
                }
                rest :: into[at..<into.count]
                intrinsics.mem_copy(cast[mut rawptr](rest.data), line.data, min(line.count, rest.count))
            }
            size :: across | (down << 16)
            _ = request_of(
                desktop,
                desktop.shared_memory,
                SHARED_PUT_IMAGE,
                u32.[
                    record.id,
                    record.graphics,
                    size,
                    0,
                    size,
                    0,
                    cast[u32](desktop.setup.depth) | (cast[u32](IMAGE_PIXELS) << 8),
                    desktop.pixels.id,
                    0
                ]
            )
        }
        else {
            most :: (cast[usize](desktop.setup.longest_request) * 4 - 24) / max(row, 1)
            if most == 0 {
                return false
            }
            y : usize = 0
            loop {
                if y >= cast[usize](down) {
                    break
                }
                rows :: min(most, cast[usize](down) - y)
                start :: begin_request(desktop, REQUEST_PUT_IMAGE, IMAGE_PIXELS)
                put32(out, record.id)
                put32(out, record.graphics)
                put16(out, cast[u16](across))
                put16(out, cast[u16](rows))
                put16(out, 0)
                put16(out, cast[u16](y))
                put8(out, 0)
                put8(out, desktop.setup.depth)
                put16(out, 0)
                for i in cast[usize](0)..<rows {
                    put_bytes(out, bytes_from(pixels, (y + i) * stride, row))
                }
                _ = end_request(desktop, start)
                y += rows
            }
        }
        if across < window.size.width || down < window.size.height {
            // Black right of them, and below
            start :: begin_request(desktop, REQUEST_FILL_RECTANGLES)
            put32(out, record.id)
            put32(out, record.graphics)
            if across < window.size.width {
                put16(out, cast[u16](across))
                put16(out, 0)
                put16(out, cast[u16](window.size.width - across))
                put16(out, cast[u16](window.size.height))
            }
            if down < window.size.height {
                put16(out, 0)
                put16(out, cast[u16](down))
                put16(out, cast[u16](across))
                put16(out, cast[u16](window.size.height - down))
            }
            _ = end_request(desktop, start)
        }
        // Until the server's done with the memory, the next frame can't be drawn in it
        synchronize(desktop)
        return !desktop.lost
    }

    // ---- A program's own windows

    /** Where a Window's drawing area is, as last known. */
    system_screen_position :: fn(window : ptr[Window]) -> Point {
        return window.position
    }

    /** The parts of a window ConfigureWindow changes, in the order their values go. */
    CONFIGURE_PLACE : u32 : 0x1 | 0x2
    CONFIGURE_SIZE : u32 : 0x4 | 0x8
    CONFIGURE_ORDER : u32 : 0x40

    /** Ask for a window to be somewhere, by its drawing area, and take it that it is. */
    ask_place :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window], point : Point) {
        record.window.position = point
        record.asked_place = point
        record.asked_until = milliseconds() + PATIENCE
        _ = request_of(
            desktop,
            REQUEST_CONFIGURE_WINDOW,
            0,
            u32.[
                record.id,
                CONFIGURE_PLACE,
                bit_cast[u32](point.x + desktop.origin.x),
                bit_cast[u32](point.y + desktop.origin.y)
            ]
        )
    }

    /** How many times a window manager's told again where a window is and how large, when it's given it a frame. */
    INSISTENCE : u32 : 4

    /** Have a window stay where it is and as large, whatever the window manager's about to do with its frame. */
    insist :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        record.insists = if is_managed(desktop) { INSISTENCE } else { 0 }
        record.asked_size = record.window.size
        ask_place(desktop, record, record.window.position)
        record.insists_until = record.asked_until
    }

    /** Ask once more for a window to be where it was asked to be, and as large. */
    ask_again :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        window :: record.window
        _ = request_of(
            desktop,
            REQUEST_CONFIGURE_WINDOW,
            0,
            u32.[
                record.id,
                CONFIGURE_PLACE | CONFIGURE_SIZE,
                bit_cast[u32](window.position.x + desktop.origin.x),
                bit_cast[u32](window.position.y + desktop.origin.y),
                window.size.width,
                window.size.height
            ]
        )
        flush(desktop)
    }

    /** Move a Window so its drawing area's top left is at a place, in the desktop's pixels, without a Moved for it. */
    system_set_screen_position :: fn(window : ptr[mut Window], point : Point) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        // As far as X11's 16 bits go
        LIMIT : i32 : 32000
        place :: Point.{x = clamp(point.x, -LIMIT, LIMIT), y = clamp(point.y, -LIMIT, LIMIT)}
        if !record.placed {
            record.placed = true
            hint_size(desktop, record)
        }
        ask_place(desktop, record, place)
        flush(desktop)
    }

    /** Resize a Window's drawing area, its top left staying; its Resized comes at once. */
    system_set_size :: fn(window : ptr[mut Window], size : Size) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        wanted :: Size.{width = x_length(size.width), height = x_length(size.height)}
        if wanted == window.size {
            return void
        }
        window.size = wanted
        record.asked_size = wanted
        record.asked_until = milliseconds() + PATIENCE
        // One the user can't resize is let be this size, and only this
        hint_size(desktop, record)
        _ = request_of(
            desktop,
            REQUEST_CONFIGURE_WINDOW,
            0,
            u32.[record.id, CONFIGURE_SIZE, wanted.width, wanted.height]
        )
        add_event(window, .Resized(wanted))
        flush(desktop)
    }

    /** Set a Window's title. */
    system_set_title :: fn(window : ptr[mut Window], title : string) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        text : u8[..]
        runtime.resizable(&text).allocator = desktop_allocator()
        defer runtime.array_free(&text)
        put_text(&text, string_bytes(title))
        utf8 :: atom_of(desktop, .Utf8)
        set_text_property(desktop, record.id, atom_of(desktop, .NetWmName), utf8, text)
        // And where old programs look
        set_text_property(desktop, record.id, WM_NAME, utf8, text)
        flush(desktop)
    }

    /** Tell the window manager where a window's place is from, whether it was asked for, and which sizes it can be. */
    hint_size :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        window :: record.window
        size :: window.size
        // USPosition and PPosition; PMinSize and PMaxSize; PWinGravity
        flags : u32 = 512 | 16
        if record.placed {
            flags |= 1 | 4
        }
        least := Size.{width = 1, height = 1}
        if !window.resizable {
            flags |= 32
            least = size
        }
        values : u32[18]
        values[0] = flags
        values[5] = least.width
        values[6] = least.height
        values[7] = size.width
        values[8] = size.height
        // Static: a place is the drawing area's, not its frame's
        values[17] = 10
        set_property(desktop, record.id, WM_NORMAL_HINTS, WM_SIZE_HINTS, values)
    }

    /** Tell the window manager whether a window may be given the keys. */
    hint_input :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window], takes_keys : bool) {
        // InputHint and StateHint, for one that's shown as a window and not an icon
        values : u32[9]
        values[0] = 1 | 2
        values[1] = if takes_keys { 1 } else { 0 }
        values[2] = 1
        set_property(desktop, record.id, WM_HINTS, WM_HINTS, values)
    }

    /** Tell the window manager what a Window's style says, but not what a shown one's _NET_WM_STATE has to be asked. */
    apply_style :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        style :: record.window.style
        hint_size(desktop, record)
        hint_input(desktop, record, style.focus_on_click)
        motif :: atom_of(desktop, .MotifWmHints)
        // Only the decorations, all of them or none
        set_property(desktop, record.id, motif, motif, u32.[2, 0, if style.decorated { 1 } else { 0 }, 0, 0])
        match record.owner {
            case Some(owner) => set_property(desktop, record.id, WM_TRANSIENT_FOR, WINDOW_KIND, u32.[owner.id])
            case None => delete_property(desktop, record.id, WM_TRANSIENT_FOR)
        }
        apply_input_shape(desktop, record)
    }

    /** The shape extension's requests, and what it calls where the pointer's events go. */
    SHAPE_RECTANGLES : u8 : 1
    SHAPE_MASK : u8 : 2
    SHAPE_OF_INPUT : u32 : 2

    /** Have the pointer go through a window, or not: through one that's pass_through, and one that's invisible. */
    apply_input_shape :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        if desktop.shape == 0 {
            return void
        }
        if record.window.style.pass_through || record.alpha == 0 {
            // Set it to no rectangles
            _ = request_of(desktop, desktop.shape, SHAPE_RECTANGLES, u32.[SHAPE_OF_INPUT << 8, record.id, 0])
        }
        else {
            // To no mask, which is all of it
            _ = request_of(desktop, desktop.shape, SHAPE_MASK, u32.[SHAPE_OF_INPUT << 8, record.id, 0, 0])
        }
    }

    /** Give a window its _NET_WM_STATE before it's shown, when it's the program's to set. */
    set_state :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        states : u32[3]
        count : usize = 0
        if is_topmost(record) {
            states[0] = atom_of(desktop, .NetWmStateAbove)
            count = 1
        }
        if !record.window.style.taskbar && count <= 1 {
            states[count] = atom_of(desktop, .NetWmStateSkipTaskbar)
            states[count + 1] = atom_of(desktop, .NetWmStateSkipPager)
            count += 2
        }
        set_property(desktop, record.id, atom_of(desktop, .NetWmState), ATOM_KIND, states[0..<min(count, 3)])
    }

    /** Ask the window manager to change up to two of a shown window's states. */
    ask_state :: fn(
        desktop : ptr[mut Desktop],
        record : ptr[mut X11Window],
        on : bool,
        first : Atom,
        second : u32 = 0
    ) {
        // Add or remove; and that it's a program asking
        send_message(
            desktop,
            desktop.setup.root,
            record.id,
            atom_of(desktop, .NetWmState),
            u32.[if on { 1 } else { 0 }, atom_of(desktop, first), second, 1]
        )
    }

    /**
     * Change how a Window looks and where it stands, its drawing area staying where it is.
     *
     * @param window The Window, whose style is still the old one.
     * @param style The new style.
     */
    system_set_style :: fn(window : ptr[mut Window], style : Style) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        before :: window.style
        was_topmost :: is_topmost(record)
        window.style = unowned(style)
        record.owner = owner_of(desktop, style)
        apply_style(desktop, record)
        if record.shown {
            if before.taskbar != style.taskbar {
                ask_state(
                    desktop,
                    record,
                    !style.taskbar,
                    .NetWmStateSkipTaskbar,
                    atom_of(desktop, .NetWmStateSkipPager)
                )
            }
            if before.decorated != style.decorated && !window.minimized {
                // The window manager may keep the frame's corner where it was, and not the drawing area's
                insist(desktop, record)
            }
        }
        if was_topmost != is_topmost(record) {
            restate_topmost(desktop, record)
        }
        if record.owner is_some {
            raise(desktop, record)
        }
        flush(desktop)
    }

    /** Ask for a window, and those it owns, to stay above the others or not, as they now should. */
    restate_topmost :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        if record.shown {
            ask_state(desktop, record, is_topmost(record), .NetWmStateAbove)
        }
        for other in desktop.windows {
            if other.owner == record {
                restate_topmost(desktop, other)
            }
        }
    }

    // ---- The order of the program's windows

    /** Whether a window's to stay above those that aren't, by its own style or an owner's, which it's always above. */
    is_topmost :: fn(record : ptr[X11Window]) -> bool {
        if record.window.style.topmost {
            return true
        }
        owner :: record.owner or_return false
        return is_topmost(owner)
    }

    /** Whether a window's owned by another, or by one it owns. */
    is_owned_by :: fn(record : ptr[X11Window], owner : ptr[X11Window]) -> bool {
        above :: record.owner or_return false
        return above == owner || is_owned_by(above, owner)
    }

    /**
     * Put a window at the top of the order this package keeps, and those it owns above it, in the order they were. With
     * no window manager to do it, the shown ones are put in that order on the desktop too.
     */
    raise :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        // It and those it owns, in turn, go from where they are to the end
        lift(desktop, record)
        left :: desktop.windows.count
        at : usize = 0
        for step in 0..<left {
            if at >= desktop.windows.count {
                break
            }
            other :: desktop.windows[at]
            if other != record && is_owned_by(other, record) {
                lift(desktop, other)
            }
            else {
                at += 1
            }
        }
        if is_managed(desktop) {
            return void
        }
        for topmost in bool.[false, true] {
            for other in desktop.windows {
                if other.shown && is_topmost(other) == topmost {
                    // Above
                    _ = request_of(desktop, REQUEST_CONFIGURE_WINDOW, 0, u32.[other.id, CONFIGURE_ORDER, 0])
                }
            }
        }
    }

    /** Move a window to the end of the list of them. */
    lift :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        for i in 0..<desktop.windows.count {
            if i < desktop.windows.count && desktop.windows[i] == record {
                kept :: desktop.windows[i]
                runtime.array_remove(&desktop.windows, i)
                runtime.array_add(&desktop.windows, kept)
                return void
            }
        }
    }

    // ---- Showing, hiding and focus

    /** Show a hidden Window. */
    system_show :: fn(window : ptr[mut Window], focus : bool) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        if record.shown {
            return void
        }
        set_state(desktop, record)
        time_property :: atom_of(desktop, .NetWmUserTime)
        if !focus {
            // A window whose last use is at 0 isn't given the keys as it's shown
            set_property(desktop, record.id, time_property, CARDINAL_KIND, u32.[0])
        }
        else if desktop.time != 0 {
            note_use(desktop, record)
        }
        else {
            delete_property(desktop, record.id, time_property)
        }
        takes_keys :: window.style.focus_on_click
        if focus && !takes_keys {
            hint_input(desktop, record, true)
        }
        record.shown = true
        raise(desktop, record)
        restored(record)
        if record.placed {
            // The window manager's told where again, as one that was hidden is new to it
            insist(desktop, record)
            if !record.was_shown {
                // Where it's first put is the window manager's to say, as one that tiles its windows does
                record.insists = 0
            }
        }
        record.was_shown = true
        _ = request_about(desktop, REQUEST_MAP_WINDOW, record.id)
        if focus {
            if !is_managed(desktop) {
                take_focus(desktop, record)
            }
            if !takes_keys {
                _ = await_mapped(desktop, record)
                hint_input(desktop, record, false)
            }
        }
        flush(desktop)
    }

    /** Hide a Window. */
    system_hide :: fn(window : ptr[mut Window]) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        if !record.shown {
            return void
        }
        record.shown = false
        root :: desktop.setup.root
        _ = request_about(desktop, REQUEST_UNMAP_WINDOW, record.id)
        // And said to the window manager, which may have it unmapped already, as when it's minimized
        start :: begin_request(desktop, REQUEST_SEND_EVENT)
        out :: &desktop.output
        for value in u32.[root, 0x180000, EVENT_UNMAP, root, record.id, 0, 0, 0, 0, 0] {
            put32(out, value)
        }
        _ = end_request(desktop, start)
        // It goes back to the root window, where another place is meant
        synchronize(desktop)
    }

    /** Give a window the keys, with no window manager to ask. */
    take_focus :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        // Going back to whatever's under the pointer once it's hidden
        _ = request_of(desktop, REQUEST_SET_INPUT_FOCUS, 1, u32.[record.id, 0])
    }

    /** Make a Window the one keys go to: whether it is, before long. */
    system_focus :: fn(window : ptr[mut Window]) -> bool {
        desktop := this_desktop() or_return false
        record := record_of_window(desktop, window) or_return false
        if !record.shown || desktop.lost {
            return false
        }
        // A window can't have them before the server shows it
        if !window.minimized {
            _ = await_mapped(desktop, record)
        }
        pump(desktop)
        managed :: is_managed(desktop)
        takes_keys :: window.style.focus_on_click
        if managed {
            if !takes_keys {
                hint_input(desktop, record, true)
            }
            // From a program, for its last use's time
            send_message(
                desktop,
                desktop.setup.root,
                record.id,
                atom_of(desktop, .NetActiveWindow),
                u32.[1, server_time(desktop), 0]
            )
        }
        else {
            take_focus(desktop, record)
        }
        raise(desktop, record)
        until :: milliseconds() + PATIENCE
        loop {
            pump(desktop)
            now :: milliseconds()
            if window.focused || desktop.lost || now >= until {
                break
            }
            wait_desktop(desktop, cast[i64](until - now))
        }
        if managed && !takes_keys {
            hint_input(desktop, record, false)
            flush(desktop)
        }
        return window.focused
    }

    /** Whether a window with the keys is in front: always here, as FocusIn and FocusOut say just that. */
    system_is_foreground :: fn(window : ptr[Window]) -> bool {
        return window.focused
    }

    /** Make a Window see-through, if the desktop composites its windows, as all do that aren't very plain. */
    system_set_alpha :: fn(window : ptr[mut Window], alpha : f32) {
        desktop := this_desktop() or_return void
        record := record_of_window(desktop, window) or_return void
        record.alpha = cast[u8](alpha * 255 + 0.5)
        property :: atom_of(desktop, .NetWmWindowOpacity)
        if record.alpha == 255 {
            delete_property(desktop, record.id, property)
        }
        else {
            // The same 8 bits four times over, so 255 of them is all
            set_property(desktop, record.id, property, CARDINAL_KIND, u32.[cast[u32](record.alpha) * 0x01010101])
        }
        apply_input_shape(desktop, record)
        flush(desktop)
    }

    // ---- The pointer

    /** Where the pointer is, from the root window's top left; None when it's on another screen. */
    root_pointer :: fn(desktop : ptr[mut Desktop]) -> Point? {
        reply :: wait_reply(desktop, request_about(desktop, REQUEST_QUERY_POINTER, desktop.setup.root))
        if byte_at(reply, 1) == 0 {
            return null
        }
        return Point.{x = i16_at(reply, 16), y = i16_at(reply, 18)}
    }

    /** Where the pointer is on the desktop. */
    system_screen_pointer_position :: fn() -> Point? {
        desktop := use_desktop() or_return null
        defer let_go(desktop)
        place :: root_pointer(desktop) or_return null
        return Point.{x = place.x - desktop.origin.x, y = place.y - desktop.origin.y}
    }

    /** Move the pointer to a place in a Window's drawing area: whether it's there, or moved as far as it goes. */
    system_set_pointer_position :: fn(window : ptr[mut Window], point : Point) -> bool {
        desktop := this_desktop() or_return false
        if record_of_window(desktop, window) is_none {
            return false
        }
        before :: root_pointer(desktop) or_return false
        root :: desktop.setup.root
        wanted :: Point.{
            x = clamp(window.position.x + desktop.origin.x + point.x, -32768, 32767),
            y = clamp(window.position.y + desktop.origin.y + point.y, -32768, 32767),
        }
        start :: begin_request(desktop, REQUEST_WARP_POINTER)
        out :: &desktop.output
        for value in u32.[0, root, 0, 0] {
            put32(out, value)
        }
        put_i16(out, wanted.x)
        put_i16(out, wanted.y)
        _ = end_request(desktop, start)
        after :: root_pointer(desktop) or_return false
        return after == wanted || after != before
    }

    /**
     * Pass the pointer's capture: a button held in a Window is the other's, as if it had gone down there.
     *
     * @param from The Window that may have the capture.
     * @param to The Window to have it.
     * @return Whether it was passed.
     */
    system_pass_pointer_capture :: fn(from : ptr[mut Window], to : ptr[mut Window]) -> bool {
        desktop := this_desktop() or_return false
        target := record_of_window(desktop, to) or_return false
        if from == to || record_of_window(desktop, from) is_none || from.buttons_held == 0 {
            return false
        }
        if !grab_pointer(desktop, shape_id(desktop, to.pointer_shape)) {
            return false
        }
        to.buttons_held |= from.buttons_held
        from.buttons_held = 0
        desktop.captured = target
        return true
    }

    /**
     * Have the server tell of the pointer as the root window's from now on, which stays open and shown whatever the
     * windows do, until release_capture. It's asked the way the windows' own events are, as it has the pointer that way
     * while a button's held, and refuses the other.
     *
     * @param desktop The connection.
     * @param shape The pointer's shape meanwhile, by its id.
     * @return Whether it does.
     */
    grab_pointer :: fn(desktop : ptr[mut Desktop], shape : u32) -> bool {
        root :: desktop.setup.root
        if desktop.input_devices != 0 {
            // The pointer and the keyboard go on without waiting; a mask of one word, of buttons and moves
            bits :: (cast[u32](1) << cast[u32](DEVICE_BUTTON_PRESS))
                | (cast[u32](1) << cast[u32](DEVICE_BUTTON_RELEASE))
                | (cast[u32](1) << cast[u32](DEVICE_MOTION))
            request :: request_of(
                desktop,
                desktop.input_devices,
                DEVICES_GRAB,
                u32.[root, 0, shape, desktop.pointer_device | (0x0101 << 16), 1 << 16, bits]
            )
            reply :: wait_reply(desktop, request)
            return reply.count > 0 && byte_at(reply, 8) == 0
        }
        start :: begin_request(desktop, REQUEST_GRAB_POINTER)
        out :: &desktop.output
        put32(out, root)
        // ButtonPress, ButtonRelease and PointerMotion
        put16(out, 0x4 | 0x8 | 0x40)
        put8(out, 1)
        put8(out, 1)
        put32(out, 0)
        put32(out, shape)
        put32(out, 0)
        reply :: wait_reply(desktop, end_request(desktop, start))
        return reply.count > 0 && byte_at(reply, 1) == 0
    }

    // ---- Which window's where

    /**
     * Find the program's window under a place, by asking the server for what's there, down from the root window. The
     * windows the pointer goes through have no shape for it, so the server passes them over itself.
     */
    system_window_at :: fn(point : Point) -> ptr[mut Window]? {
        desktop := this_desktop() or_return null
        root :: desktop.setup.root
        place :: Point.{x = point.x + desktop.origin.x, y = point.y + desktop.origin.y}
        if place.x < -32768 || place.x > 32767 || place.y < -32768 || place.y > 32767 {
            return null
        }
        packed :: (bit_cast[u32](place.x) & 0xFFFF) | (bit_cast[u32](place.y) << 16)
        at := root
        // A frame, the window in it, and any the window manager has between them
        for deep in 0..<8 {
            reply :: wait_reply(desktop, request_of(desktop, REQUEST_TRANSLATE_COORDINATES, 0, u32.[root, at, packed]))
            at = u32_at(reply, 8)
            if at == 0 {
                return null
            }
            for record in desktop.windows {
                if record.id == at || record.frame == at {
                    return record.window
                }
            }
        }
        return null
    }

    /**
     * Find the program's window under a place as a SimulatedPointer has it: the topmost ones first, then the others,
     * each from the top of the order down, hidden or not, past those the pointer goes through and minimized ones.
     */
    system_simulated_window_at :: fn(point : Point) -> ptr[mut Window]? {
        desktop := this_desktop() or_return null
        for topmost in bool.[true, false] {
            for record in desktop.windows #reverse {
                window :: record.window
                if is_topmost(record) != topmost || window.style.pass_through || record.alpha == 0 || window.minimized {
                    continue
                }
                // In i64, so a place at the far edge of what there is doesn't overflow
                x :: cast[i64](point.x) - cast[i64](window.position.x)
                y :: cast[i64](point.y) - cast[i64](window.position.y)
                if x >= 0 && y >= 0 && x < cast[i64](window.size.width) && y < cast[i64](window.size.height) {
                    return window
                }
            }
        }
        return null
    }
}
