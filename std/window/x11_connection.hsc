package window

/*
 * A thread's connection to the X server: a socket, the requests on their way there, and the replies and events that
 * come back. Each thread with windows has its own, kept in the process state, since a program has no variables of its
 * own; it's closed with the thread's last window.
 */
#if OS == .Linux {
    import intrinsics from "base:intrinsics"
    import runtime from "base:runtime"
    import os from "std:os"
    import strings from "std:strings"

    // The system calls' numbers
    #if TARGET_ARCH == .x86_64 {
        SYS_READ          : u64 : 0
        SYS_CLOSE         : u64 : 3
        SYS_POLL_READY    : u64 : 7
        SYS_SHMGET        : u64 : 29
        SYS_SHMAT         : u64 : 30
        SYS_SHMCTL        : u64 : 31
        SYS_GETPID        : u64 : 39
        SYS_SOCKET        : u64 : 41
        SYS_CONNECT       : u64 : 42
        SYS_SENDTO        : u64 : 44
        SYS_RECVFROM      : u64 : 45
        SYS_SHMDT         : u64 : 67
        SYS_GETTID        : u64 : 186
        SYS_CLOCK_GETTIME : u64 : 228
    }
    #else {
        SYS_READ : u64 : 63
        SYS_CLOSE : u64 : 57
        /** ppoll, as the generic table has no poll. */
        SYS_POLL_READY    : u64 : 73
        SYS_SHMGET        : u64 : 194
        SYS_SHMCTL        : u64 : 195
        SYS_SHMAT         : u64 : 196
        SYS_SHMDT         : u64 : 197
        SYS_GETPID        : u64 : 172
        SYS_SOCKET        : u64 : 198
        SYS_CONNECT       : u64 : 203
        SYS_SENDTO        : u64 : 206
        SYS_RECVFROM      : u64 : 207
        SYS_GETTID        : u64 : 178
        SYS_CLOCK_GETTIME : u64 : 113
    }

    AF_UNIX : u16 : 1
    AF_INET : u16 : 2
    /** SOCK_STREAM | SOCK_CLOEXEC, so a program this one starts doesn't hold the connection open. */
    STREAM_SOCKET : u64 : 0x80001
    /** MSG_DONTWAIT, and MSG_NOSIGNAL for sending: a server that's gone is a failure, not a signal. */
    WITHOUT_WAITING   : u64 : 0x40
    WITHOUT_SIGNAL    : u64 : 0x4000
    POLL_IN           : i16 : 1
    POLL_OUT          : i16 : 4
    ERRNO_INTERRUPTED : u64 : 0xFFFF_FFFF_FFFF_FFFC
    ERRNO_AGAIN       : u64 : 0xFFFF_FFFF_FFFF_FFF5

    /** poll's description of what's waited for on a descriptor. */
    PollDescriptor :: struct {
        descriptor : i32,
        events : i16,
        ready : i16,
    }

    /** WindowError.System's code for no display to open a window on: DISPLAY isn't set, or nothing's there. */
    ERROR_NO_DISPLAY : u32 : 1
    /** And for the display's server not letting the program in. */
    ERROR_REFUSED : u32 : 2
    /** And for a display without 32-bit pixels of blue, green and red. */
    ERROR_NO_VISUAL : u32 : 3

    /** What's kept of a window beside its Window. */
    X11Window :: struct {
        window : ptr[mut Window],
        /** The X server's id for it. */
        id : u32,
        /** The window the window manager put it in, or its own id while it's in none: what's on the root window. */
        frame : u32,
        /** What present draws with. */
        graphics : u32,
        /** The window that owns it. */
        owner : ptr[mut X11Window]?,
        /** Whether the program has it shown, minimized or not, and whether the server says it is. */
        shown : bool,
        mapped : bool,
        /** How opaque it is, 0 to 255. */
        alpha : u8,
        /** Where the pointer last was, as a PointerMoved said. */
        pointer : Point,
        /**
         * The place the program last asked for, until the server says it's there or asked_until passes: what's said of
         * other places meanwhile is from before it was asked for.
         */
        asked_place : Point?,
        asked_size : Size?,
        asked_until : u64,
        /**
         * How many more times to ask again when the window manager puts it elsewhere before insists_until, as it may on
         * giving it a frame or taking it away; and that it has.
         */
        insists : u32,
        /** Whether it's been shown before now. */
        was_shown : bool,
        insists_until : u64,
        astray : bool,
        /** Whether the program's said where it goes, and not left it to the window manager. */
        placed : bool,
        /** Whether it moved without the server saying where to, so it's to be asked. */
        place_unknown : bool,
    }

    /** One of the pointer device's axes that scroll. */
    ScrollAxis :: struct {
        /** Its number, a bit in a motion event's mask. */
        number : usize,
        horizontal : bool,
        /** How far it moves for one notch. */
        notch : f64,
        /** Where it last was. */
        value : f64,
    }

    /** Memory both this program and the server have, which present draws in. */
    SharedPixels :: struct {
        /** Where it is; null for none. */
        memory : mut rawptr,
        bytes : usize,
        /** The server's id for it. */
        id : u32,
    }

    /** How many PointerShapes there are. */
    SHAPE_COUNT :: 12

    /** A thread's connection to the X server, and what its windows share. */
    Desktop :: struct {
        /** The next thread's, or null. */
        next : ptr[mut Desktop]?,
        /** The thread's id. */
        thread : u64,
        /** How many are using it: its windows, and calls that need none. It's closed when none are. */
        users : usize,
        socket : u64,
        /** Whether the server's gone. */
        lost : bool,
        /** What's been read and not taken yet starts at taken. */
        input : u8[..],
        taken : usize,
        output : u8[..],
        /** How many requests have been made, the number the server knows the last by (its low 16 bits). */
        requests : u32,
        /** The low 16 bits of the number of the last request the server refused, that nobody waited for. */
        refused : u16,
        /** The last reply waited for. */
        reply : u8[..],
        /** Events read while waiting for a reply, one after another from events_taken. */
        events : u8[..],
        events_taken : usize,
        /** The event being handled. */
        event : u8[..],
        setup : Setup,
        /** How many ids have been given to things made. */
        ids_given : u32,
        atoms : u32[ATOM_COUNT],
        /** Each extension's request code, 0 when the server hasn't it, and its first event's. */
        shared_memory   : u8,
        shape           : u8,
        render          : u8,
        input_devices   : u8,
        displays        : u8,
        displays_event  : u8,
        keyboards       : u8,
        keyboards_event : u8,
        /** A window never shown, which the clipboard is held and read through. */
        helper : u32,
        /** The server's time of the last event that had one, in milliseconds. */
        time : u32,
        /** Its open windows, from the bottom of their order to the top. */
        windows : ptr[mut X11Window][..],
        keyboard : Keyboard,
        /** Whether what's on the keys has changed since keyboard was read. */
        keyboard_changed : bool,
        /** The keys held, by their codes. */
        keys_held : bool[256],
        /** The accent waiting for a letter, and what it is on its own; 0 for none. */
        accent : u32,
        accent_alone : u32,
        axes : ScrollAxis[..],
        /** XInput2's number for the pointer. */
        pointer_device : u32,
        /** The window the pointer's capture was passed to. */
        captured : ptr[mut X11Window]?,
        /** Where the primary display's top left is, from the root window's: what the desktop's places are from. */
        origin : Point,
        scale : f32,
        /** Whether the displays have changed since the windows were told. */
        displays_changed : bool,
        /** The clipboard's text while it's this program's, and the server's time it became so. */
        copied        : string,
        copied_at     : u32,
        has_clipboard : bool,
        pixels        : SharedPixels,
        /** Whether the server wouldn't share memory, so it's not asked again. */
        no_sharing : bool,
        /** The pointer's shapes made so far, 0 for those that aren't. */
        shapes : u32[SHAPE_COUNT],
    }

    // ---- Which connection

    /** Where a connection's own memory is from: not a window's allocator, which it can outlive. */
    desktop_allocator :: fn() -> runtime.Allocator {
        return runtime.HOSTED_CONTEXT.allocator
    }

    /** Hold the list of connections, for a few instructions. */
    hold_desktops :: fn() {
        state :: intrinsics.process_state()
        loop {
            _, held :: intrinsics.interlocked_compare_exchange_u32_acquire(&state.desktops_lock, 1, 0)
            if held {
                break
            }
        }
    }

    /** Let the list of connections go. */
    release_desktops :: fn() {
        intrinsics.atomic_store_u32_release(&intrinsics.process_state().desktops_lock, 0)
    }

    /** This thread's connection; None when it has none. */
    this_desktop :: fn() -> ptr[mut Desktop]? {
        thread :: runtime.linux_syscall(SYS_GETTID)
        hold_desktops()
        defer release_desktops()
        at := cast[mut rawptr](intrinsics.process_state().desktops)
        loop {
            if at == null {
                break
            }
            desktop :: cast[ptr[mut Desktop]](at)
            if desktop.thread == thread {
                return desktop
            }
            match desktop.next {
                case Some(next) => at = next
                case None => at = null
            }
        }
        return null
    }

    /**
     * Give this thread's connection, making it if there's none, and keep it open until let_go.
     *
     * @return The connection; or one of the ERROR_ codes why there's none.
     */
    use_desktop :: fn() -> Result[ptr[mut Desktop], u32] {
        match this_desktop() {
            case Some(desktop) => {
                desktop.users += 1
                return .Ok(desktop)
            }
            case None => {}
        }
        desktop, error :: runtime.new_aligned(Desktop, align_of(Desktop), desktop_allocator())
        if error is_some {
            return .Error(ERROR_NO_DISPLAY)
        }
        runtime.resizable(&desktop.input).allocator = desktop_allocator()
        runtime.resizable(&desktop.output).allocator = desktop_allocator()
        runtime.resizable(&desktop.reply).allocator = desktop_allocator()
        runtime.resizable(&desktop.events).allocator = desktop_allocator()
        runtime.resizable(&desktop.event).allocator = desktop_allocator()
        runtime.resizable(&desktop.windows).allocator = desktop_allocator()
        runtime.resizable(&desktop.axes).allocator = desktop_allocator()
        runtime.resizable(&desktop.keyboard.types).allocator = desktop_allocator()
        runtime.resizable(&desktop.keyboard.entries).allocator = desktop_allocator()
        runtime.resizable(&desktop.keyboard.symbols).allocator = desktop_allocator()
        desktop.thread = runtime.linux_syscall(SYS_GETTID)
        desktop.users = 1
        desktop.scale = 1
        failed :: connect(desktop)
        if failed != 0 {
            free_desktop(desktop)
            return .Error(failed)
        }
        hold_desktops()
        state :: intrinsics.process_state()
        if state.desktops != null {
            desktop.next = cast[ptr[mut Desktop]](cast[mut rawptr](state.desktops))
        }
        state.desktops = desktop
        release_desktops()
        start_desktop(desktop)
        return .Ok(desktop)
    }

    /** Stop using a connection, closing it when nothing else is using it. */
    let_go :: fn(desktop : ptr[mut Desktop]) {
        desktop.users -= 1
        if desktop.users > 0 {
            return void
        }
        hand_over_clipboard(desktop)
        flush(desktop)
        hold_desktops()
        state :: intrinsics.process_state()
        if state.desktops == cast[rawptr](desktop) {
            state.desktops = null
            match desktop.next {
                case Some(next) => state.desktops = next
                case None => {}
            }
        }
        else {
            at := cast[mut rawptr](state.desktops)
            loop {
                if at == null {
                    break
                }
                other :: cast[ptr[mut Desktop]](at)
                at = null
                match other.next {
                    case Some(next) => {
                        if next == desktop {
                            other.next = desktop.next
                        }
                        else {
                            at = next
                        }
                    }
                    case None => {}
                }
            }
        }
        release_desktops()
        free_desktop(desktop)
    }

    /** Close a connection's socket and free its memory; the server forgets what was made through it. */
    free_desktop :: fn(desktop : ptr[mut Desktop]) {
        unshare_pixels(desktop)
        if desktop.socket != 0 {
            _ = runtime.linux_syscall(SYS_CLOSE, desktop.socket)
        }
        runtime.array_free(&desktop.input)
        runtime.array_free(&desktop.output)
        runtime.array_free(&desktop.reply)
        runtime.array_free(&desktop.events)
        runtime.array_free(&desktop.event)
        runtime.array_free(&desktop.windows)
        runtime.array_free(&desktop.axes)
        runtime.array_free(&desktop.keyboard.types)
        runtime.array_free(&desktop.keyboard.entries)
        runtime.array_free(&desktop.keyboard.symbols)
        forget_copied(desktop)
        runtime.free(desktop, desktop_allocator())
    }

    // ---- Connecting

    /**
     * Connect to the display DISPLAY names.
     *
     * @param desktop The connection, whose socket and setup are set.
     * @return 0 once it's connected; one of the ERROR_ codes when it can't be.
     */
    connect :: fn(desktop : ptr[mut Desktop]) -> u32 {
        allocator :: desktop_allocator()
        text :: os.get_environment("DISPLAY", allocator) or_else ""
        defer strings.free_string(text, allocator)
        name :: parse_display(text) or_return ERROR_NO_DISPLAY
        authority := read_authority()
        defer strings.free_string(authority, allocator)
        host_text :: os.read_entire_file("/proc/sys/kernel/hostname", allocator) or_else ""
        defer strings.free_string(host_text, allocator)
        cookie :: find_cookie(string_bytes(authority), strings.trim(host_text), name.number)
        /*
         * A server may start afresh when its last program goes, and drops whoever comes meanwhile without a word, so
         * that's tried again, for up to a second
         */
        for attempt in 0..<20 {
            desktop.socket = open_socket(name)
            if desktop.socket == 0 {
                return ERROR_NO_DISPLAY
            }
            if !greet(desktop, cookie) {
                return ERROR_REFUSED
            }
            if !desktop.lost {
                break
            }
            _ = runtime.linux_syscall(SYS_CLOSE, desktop.socket)
            desktop.socket = 0
            if attempt < 19 {
                desktop.lost = false
                // Nothing comes on no descriptor, so it's only a wait
                desktop.socket = 0xFFFF_FFFF_FFFF_FFFF
                _ = wait_socket(desktop, 0, 50)
                desktop.socket = 0
            }
        }
        if desktop.lost {
            return ERROR_REFUSED
        }
        setup :: parse_setup(desktop.input, name.screen) or_return ERROR_NO_VISUAL
        desktop.setup = setup
        desktop.taken = 8 + cast[usize](u16_at(desktop.input, 6)) * 4
        return 0
    }

    /**
     * Say what the program is to the server, and wait for its answer.
     *
     * @param desktop The connection, whose socket's open.
     * @param cookie The display's cookie; empty for none.
     * @return False when the server says no; otherwise its answer's in input, or lost is set when it went instead.
     */
    greet :: fn(desktop : ptr[mut Desktop], cookie : u8[]) -> bool {
        runtime.array_reset(&desktop.input)
        // How it starts: little-endian numbers, version 11.0, and the cookie
        put8(&desktop.output, 0x6C)
        put8(&desktop.output, 0)
        put16(&desktop.output, 11)
        put16(&desktop.output, 0)
        put16(&desktop.output, if cookie.count > 0 { cast[u16](COOKIE_NAME.count) } else { 0 })
        put16(&desktop.output, cast[u16](cookie.count & 0xFFFF))
        put16(&desktop.output, 0)
        if cookie.count > 0 {
            put_bytes(&desktop.output, string_bytes(COOKIE_NAME))
            put_padding(&desktop.output, 0)
            put_bytes(&desktop.output, cookie)
            put_padding(&desktop.output, 0)
        }
        flush(desktop)
        needed : usize = 8
        loop {
            if desktop.input.count >= 8 {
                needed = 8 + cast[usize](u16_at(desktop.input, 6)) * 4
            }
            if desktop.input.count >= needed {
                break
            }
            if desktop.lost {
                return true
            }
            _ = receive(desktop, NO_LIMIT)
        }
        return byte_at(desktop.input, 0) == 1
    }

    /** What's in the file of the displays' cookies; "" when there's none. */
    read_authority :: fn() -> string {
        allocator :: desktop_allocator()
        named :: os.get_environment("XAUTHORITY", allocator) or_else ""
        defer strings.free_string(named, allocator)
        if named.count > 0 {
            return os.read_entire_file(named, allocator) or_else ""
        }
        home :: os.get_environment("HOME", allocator) or_else ""
        defer strings.free_string(home, allocator)
        path :: strings.concat(string.[home, "/.Xauthority"], allocator) or_return ""
        defer strings.free_string(path, allocator)
        return os.read_entire_file(path, allocator) or_else ""
    }

    /** Connect a socket to a display: this machine's, or one ssh forwards from its localhost; 0 when it can't. */
    open_socket :: fn(name : DisplayName) -> u64 {
        address : u8[110]
        size : u64 = 0
        family := AF_UNIX
        if name.host.count == 0 {
            // The server's socket is a file, or on some systems only a name like one, after a zero byte
            for start in 0..<2 {
                size = put_socket_path(address[0..<address.count], cast[usize](start), name.number)
                made :: connected_socket(AF_UNIX, address[0..<address.count], size)
                if made != 0 {
                    return made
                }
            }
            return 0
        }
        if !strings.equal(name.host, "localhost") && !strings.equal(name.host, "127.0.0.1") {
            return 0
        }
        family = AF_INET
        port :: 6000 + name.number
        address[0] = cast[u8](AF_INET)
        address[2] = cast[u8]((port >> 8) & 0xFF)
        address[3] = cast[u8](port & 0xFF)
        address[4] = 127
        address[7] = 1
        return connected_socket(family, address[0..<address.count], 16)
    }

    /** Write a Unix socket's address, from a start in its path, giving its size. */
    put_socket_path :: fn(address : mut u8[], start : usize, number : u32) -> u64 {
        digits : u8[5]
        count : usize = 0
        rest := number
        loop #at_least_once {
            if count < digits.count {
                digits[count] = cast[u8](rest % 10) + 0x30
                count += 1
            }
            rest /= 10
        }
        while rest > 0
        for at in 0..<address.count {
            address[at] = 0
        }
        at := 2 + start
        if address.count > 0 {
            address[0] = cast[u8](AF_UNIX)
        }
        for byte in string_bytes("/tmp/.X11-unix/X") {
            if at < address.count {
                address[at] = byte
            }
            at += 1
        }
        loop {
            if count == 0 {
                break
            }
            count -= 1
            if at < address.count && count < digits.count {
                address[at] = digits[count]
            }
            at += 1
        }
        // A file's path ends with a zero, and a name doesn't
        return cast[u64](at + 1 - start)
    }

    /** Make a socket and connect it; 0 when it can't be. */
    connected_socket :: fn(family : u16, address : u8[], size : u64) -> u64 {
        made :: runtime.linux_syscall(SYS_SOCKET, family, STREAM_SOCKET, 0)
        if runtime.syscall_failed(made) {
            return 0
        }
        loop {
            result :: runtime.linux_syscall(SYS_CONNECT, made, cast[u64](address.data), size)
            if result == ERRNO_INTERRUPTED {
                continue
            }
            if runtime.syscall_failed(result) {
                _ = runtime.linux_syscall(SYS_CLOSE, made)
                return 0
            }
            return made
        }
    }

    // ---- Sending and receiving

    /** For receive: wait as long as it takes. */
    NO_LIMIT : i64 : -1

    /**
     * The system's clock that only goes forward, in milliseconds: poll's waits are by it, whatever context.clock is.
     */
    milliseconds :: fn() -> u64 {
        now : i64[2]
        _ = runtime.linux_syscall(SYS_CLOCK_GETTIME, 1, cast[u64](&now[0]))
        return cast[u64](now[0]) * 1000 + cast[u64](now[1]) / 1_000_000
    }

    /** Wait until the socket's ready for some of events, up to a number of milliseconds or NO_LIMIT; which it is. */
    wait_socket :: fn(desktop : ptr[mut Desktop], events : i16, limit : i64) -> i16 {
        waited := PollDescriptor.{descriptor = cast[i32](desktop.socket), events = events}
        result : u64 = 0
        #if TARGET_ARCH == .x86_64 {
            result = runtime.linux_syscall(SYS_POLL_READY, cast[u64](&waited), 1, bit_cast[u64](limit))
        }
        #else {
            time := i64.[limit / 1000, (limit % 1000) * 1_000_000]
            until :: if limit < 0 { cast[u64](0) } else { cast[u64](&time[0]) }
            result = runtime.linux_syscall(SYS_POLL_READY, cast[u64](&waited), 1, until, 0, 8)
        }
        // A signal ends the wait early, and so does nothing being ready: whoever waits looks again
        return if runtime.syscall_failed(result) || result == 0 { 0 } else { waited.ready }
    }

    /**
     * Read what the server's sent, waiting for some.
     *
     * @param desktop The connection; lost is set once the server's gone.
     * @param limit How many milliseconds to wait, 0 not to; NO_LIMIT for as long as it takes.
     * @return Whether anything was read.
     */
    receive :: fn(desktop : ptr[mut Desktop], limit : i64) -> bool {
        if desktop.lost || (limit != 0 && wait_socket(desktop, POLL_IN, limit) == 0) {
            return false
        }
        if desktop.taken > 0 {
            runtime.array_remove_range(&desktop.input, 0, min(desktop.taken, desktop.input.count))
            desktop.taken = 0
        }
        chunk : u8[16384] = ---
        any := false
        loop {
            got :: runtime.linux_syscall(
                SYS_RECVFROM,
                desktop.socket,
                cast[u64](&chunk[0]),
                cast[u64](chunk.count),
                WITHOUT_WAITING
            )
            if got == ERRNO_INTERRUPTED {
                continue
            }
            if got == ERRNO_AGAIN {
                return any
            }
            if runtime.syscall_failed(got) || got == 0 {
                desktop.lost = true
                return any
            }
            put_bytes(&desktop.input, bytes_from(chunk[0..<chunk.count], 0, cast[usize](got)))
            any = true
            if got < cast[u64](chunk.count) {
                return true
            }
        }
    }

    /** Send the server the requests made so far. */
    flush :: fn(desktop : ptr[mut Desktop]) {
        sent : usize = 0
        loop {
            left :: bytes_from(desktop.output, sent, desktop.output.count)
            if left.count == 0 || desktop.lost {
                break
            }
            result :: runtime.linux_syscall(
                SYS_SENDTO,
                desktop.socket,
                cast[u64](left.data),
                cast[u64](left.count),
                WITHOUT_WAITING | WITHOUT_SIGNAL
            )
            if result == ERRNO_INTERRUPTED {
                continue
            }
            if result == ERRNO_AGAIN {
                // The server may be waiting for this program to read, before it reads more itself
                ready :: wait_socket(desktop, POLL_IN | POLL_OUT, NO_LIMIT)
                if (ready & POLL_IN) != 0 {
                    _ = receive(desktop, 0)
                }
                continue
            }
            if runtime.syscall_failed(result) {
                desktop.lost = true
                break
            }
            sent += cast[usize](result)
        }
        runtime.array_reset(&desktop.output)
    }

    /** Take the next packet that's been read, a part of input good until the next receive; empty for none. */
    take_packet :: fn(desktop : ptr[mut Desktop]) -> u8[] {
        waiting :: bytes_from(desktop.input, desktop.taken, desktop.input.count)
        size :: packet_size(waiting)
        if size == 0 || size > waiting.count {
            return waiting[0..<0]
        }
        desktop.taken += size
        return waiting[0..<size]
    }

    /** Copy bytes over a buffer's. */
    set_bytes :: fn(into : ptr[mut u8[..]], bytes : u8[]) {
        runtime.array_reset(into)
        put_bytes(into, bytes)
    }

    /**
     * Wait for the reply to a request.
     *
     * @param desktop The connection.
     * @param request Its number, as end_request gave it.
     * @return All of the reply, at least 32 bytes, good until the next wait_reply; empty when the server refused the
     *     request, or is gone. The events that came before it are kept for the next pump.
     */
    wait_reply :: fn(desktop : ptr[mut Desktop], request : u32) -> u8[] {
        flush(desktop)
        loop {
            packet :: take_packet(desktop)
            if packet.count == 0 {
                if desktop.lost {
                    return packet
                }
                _ = receive(desktop, NO_LIMIT)
                continue
            }
            kind :: byte_at(packet, 0)
            if kind != PACKET_REPLY && kind != PACKET_ERROR {
                put_bytes(&desktop.events, packet)
                continue
            }
            // Any other's one nobody's waiting for
            if u16_at(packet, 2) != cast[u16](request & 0xFFFF) {
                if kind == PACKET_ERROR {
                    desktop.refused = u16_at(packet, 2)
                }
                continue
            }
            if kind == PACKET_ERROR {
                return packet[0..<0]
            }
            set_bytes(&desktop.reply, packet)
            return desktop.reply
        }
    }

    /** Have the server do everything asked of it so far. */
    synchronize :: fn(desktop : ptr[mut Desktop]) {
        _ = wait_reply(desktop, simple_request(desktop, REQUEST_GET_INPUT_FOCUS))
    }

    /** Take the next event into desktop.event: whether there was one, among those read. */
    next_x_event :: fn(desktop : ptr[mut Desktop]) -> bool {
        waiting :: bytes_from(desktop.events, desktop.events_taken, desktop.events.count)
        size :: packet_size(waiting)
        if size > 0 {
            set_bytes(&desktop.event, bytes_from(waiting, 0, size))
            desktop.events_taken += size
            return true
        }
        runtime.array_reset(&desktop.events)
        desktop.events_taken = 0
        loop {
            packet :: take_packet(desktop)
            if packet.count == 0 {
                return false
            }
            if byte_at(packet, 0) != PACKET_ERROR && byte_at(packet, 0) != PACKET_REPLY {
                set_bytes(&desktop.event, packet)
                return true
            }
        }
    }

    // ---- Requests

    REQUEST_CREATE_WINDOW         : u8 : 1
    REQUEST_CHANGE_WINDOW         : u8 : 2
    REQUEST_DESTROY_WINDOW        : u8 : 4
    REQUEST_MAP_WINDOW            : u8 : 8
    REQUEST_UNMAP_WINDOW          : u8 : 10
    REQUEST_CONFIGURE_WINDOW      : u8 : 12
    REQUEST_GET_GEOMETRY          : u8 : 14
    REQUEST_INTERN_ATOM           : u8 : 16
    REQUEST_CHANGE_PROPERTY       : u8 : 18
    REQUEST_DELETE_PROPERTY       : u8 : 19
    REQUEST_GET_PROPERTY          : u8 : 20
    REQUEST_SET_SELECTION_OWNER   : u8 : 22
    REQUEST_GET_SELECTION_OWNER   : u8 : 23
    REQUEST_CONVERT_SELECTION     : u8 : 24
    REQUEST_SEND_EVENT            : u8 : 25
    REQUEST_GRAB_POINTER          : u8 : 26
    REQUEST_UNGRAB_POINTER        : u8 : 27
    REQUEST_QUERY_POINTER         : u8 : 38
    REQUEST_TRANSLATE_COORDINATES : u8 : 40
    REQUEST_WARP_POINTER          : u8 : 41
    REQUEST_SET_INPUT_FOCUS       : u8 : 42
    REQUEST_GET_INPUT_FOCUS       : u8 : 43
    REQUEST_OPEN_FONT             : u8 : 45
    REQUEST_CLOSE_FONT            : u8 : 46
    REQUEST_CREATE_PIXMAP         : u8 : 53
    REQUEST_FREE_PIXMAP           : u8 : 54
    REQUEST_CREATE_GRAPHICS       : u8 : 55
    REQUEST_FREE_GRAPHICS         : u8 : 60
    REQUEST_FILL_RECTANGLES       : u8 : 70
    REQUEST_PUT_IMAGE             : u8 : 72
    REQUEST_CREATE_COLORMAP       : u8 : 78
    REQUEST_CREATE_CURSOR         : u8 : 93
    REQUEST_CREATE_GLYPH_CURSOR   : u8 : 94
    REQUEST_QUERY_EXTENSION       : u8 : 98

    /** Start a request in output: its code and the byte beside it, its size to come. Give where it starts. */
    begin_request :: fn(desktop : ptr[mut Desktop], code : u8, detail : u8 = 0) -> usize {
        if desktop.output.count > 0x10000 {
            flush(desktop)
        }
        start :: desktop.output.count
        put8(&desktop.output, code)
        put8(&desktop.output, detail)
        put16(&desktop.output, 0)
        return start
    }

    /** End a request that starts at a place in output, padded and with its size. Give its number. */
    end_request :: fn(desktop : ptr[mut Desktop], start : usize) -> u32 {
        put_padding(&desktop.output, start)
        patch16(&desktop.output, start + 2, cast[u16](((desktop.output.count - start) / 4) & 0xFFFF))
        desktop.requests += 1
        return desktop.requests
    }

    /** Make a request that's only its code. */
    simple_request :: fn(desktop : ptr[mut Desktop], code : u8) -> u32 {
        return end_request(desktop, begin_request(desktop, code))
    }

    /** Make a request about one thing, by its id. */
    request_about :: fn(desktop : ptr[mut Desktop], code : u8, id : u32, detail : u8 = 0) -> u32 {
        start :: begin_request(desktop, code, detail)
        put32(&desktop.output, id)
        return end_request(desktop, start)
    }

    /** Make a request of u32s. */
    request_of :: fn(desktop : ptr[mut Desktop], code : u8, detail : u8, values : u32[]) -> u32 {
        start :: begin_request(desktop, code, detail)
        for value in values {
            put32(&desktop.output, value)
        }
        return end_request(desktop, start)
    }

    /** Give an id for something to be made. */
    new_id :: fn(desktop : ptr[mut Desktop]) -> u32 {
        desktop.ids_given += 1
        return desktop.setup.ids | (desktop.ids_given & desktop.setup.ids_mask)
    }

    // ---- Names

    // The atoms the protocol itself numbers
    ATOM_KIND         : u32 : 4
    CARDINAL_KIND     : u32 : 6
    RESOURCE_MANAGER  : u32 : 23
    STRING_KIND       : u32 : 31
    WINDOW_KIND       : u32 : 33
    WM_HINTS          : u32 : 35
    WM_CLIENT_MACHINE : u32 : 36
    WM_NAME           : u32 : 39
    WM_NORMAL_HINTS   : u32 : 40
    WM_SIZE_HINTS     : u32 : 41
    WM_CLASS          : u32 : 67
    WM_TRANSIENT_FOR  : u32 : 68

    /** The other names properties, messages and kinds of data are known by, as an index in Desktop.atoms. */
    Atom :: enum #backed_by(u8) {
        Utf8                  = 0,
        WmProtocols           = 1,
        WmDeleteWindow        = 2,
        WmState               = 3,
        NetWmPing             = 4,
        NetWmName             = 5,
        NetWmPid              = 6,
        NetWmState            = 7,
        NetWmStateAbove       = 8,
        NetWmStateSkipTaskbar = 9,
        NetWmStateSkipPager   = 10,
        NetWmWindowType       = 11,
        NetWmWindowTypeNormal = 12,
        NetWmWindowOpacity    = 13,
        NetWmUserTime         = 14,
        NetActiveWindow       = 15,
        NetSupportingWmCheck  = 16,
        NetWorkarea           = 17,
        NetCurrentDesktop     = 18,
        GtkWorkareas          = 19,
        MotifWmHints          = 20,
        Clipboard             = 21,
        ClipboardManager      = 22,
        SaveTargets           = 23,
        Targets               = 24,
        Timestamp             = 25,
        Multiple              = 26,
        Incremental           = 27,
        AtomPair              = 28,
        PlainText             = 29,
        Transfer              = 30,
    }

    /** How many Atoms there are. */
    ATOM_COUNT :: 31

    /** Their names, in order. */
    ATOM_NAMES :: atom_names()

    /** Make the names. */
    atom_names :: fn() -> string[ATOM_COUNT] {
        return string.[
            "UTF8_STRING",
            "WM_PROTOCOLS",
            "WM_DELETE_WINDOW",
            "WM_STATE",
            "_NET_WM_PING",
            "_NET_WM_NAME",
            "_NET_WM_PID",
            "_NET_WM_STATE",
            "_NET_WM_STATE_ABOVE",
            "_NET_WM_STATE_SKIP_TASKBAR",
            "_NET_WM_STATE_SKIP_PAGER",
            "_NET_WM_WINDOW_TYPE",
            "_NET_WM_WINDOW_TYPE_NORMAL",
            "_NET_WM_WINDOW_OPACITY",
            "_NET_WM_USER_TIME",
            "_NET_ACTIVE_WINDOW",
            "_NET_SUPPORTING_WM_CHECK",
            "_NET_WORKAREA",
            "_NET_CURRENT_DESKTOP",
            "_GTK_WORKAREAS_D0",
            "_MOTIF_WM_HINTS",
            "CLIPBOARD",
            "CLIPBOARD_MANAGER",
            "SAVE_TARGETS",
            "TARGETS",
            "TIMESTAMP",
            "MULTIPLE",
            "INCR",
            "ATOM_PAIR",
            "text/plain;charset=utf-8",
            "HEMERA_TRANSFER"
        ]
    }

    /** The server's number for a name. */
    atom_of :: fn(desktop : ptr[Desktop], atom : Atom) -> u32 {
        at :: cast[usize](cast[u8](atom))
        return if at < desktop.atoms.count { desktop.atoms[at] } else { 0 }
    }

    /** Ask for a name's number. */
    ask_atom :: fn(desktop : ptr[mut Desktop], name : string) -> u32 {
        start :: begin_request(desktop, REQUEST_INTERN_ATOM)
        put16(&desktop.output, cast[u16](name.count & 0xFFFF))
        put16(&desktop.output, 0)
        put_bytes(&desktop.output, string_bytes(name))
        return end_request(desktop, start)
    }

    /** Ask whether the server has an extension. */
    ask_extension :: fn(desktop : ptr[mut Desktop], name : string) -> u32 {
        start :: begin_request(desktop, REQUEST_QUERY_EXTENSION)
        put16(&desktop.output, cast[u16](name.count & 0xFFFF))
        put16(&desktop.output, 0)
        put_bytes(&desktop.output, string_bytes(name))
        return end_request(desktop, start)
    }

    /** An extension's request code and first event's code, from the reply; 0 and 0 when the server hasn't it. */
    take_extension :: fn(desktop : ptr[mut Desktop], request : u32) -> (code : u8, event : u8) {
        reply :: wait_reply(desktop, request)
        if byte_at(reply, 8) == 0 {
            return 0, 0
        }
        return byte_at(reply, 9), byte_at(reply, 10)
    }

    /** Get a new connection ready: its names, extensions, keyboard, displays and helper window. */
    start_desktop :: fn(desktop : ptr[mut Desktop]) {
        // All asked for at once, so it's one wait and not dozens
        first_atom :: desktop.requests + 1
        for name in ATOM_NAMES {
            _ = ask_atom(desktop, name)
        }
        memory :: ask_extension(desktop, "MIT-SHM")
        shape :: ask_extension(desktop, "SHAPE")
        render :: ask_extension(desktop, "RENDER")
        devices :: ask_extension(desktop, "XInputExtension")
        displays :: ask_extension(desktop, "RANDR")
        keyboards :: ask_extension(desktop, "XKEYBOARD")
        for i in 0..<desktop.atoms.count {
            desktop.atoms[i] = u32_at(wait_reply(desktop, first_atom + cast[u32](i)), 8)
        }
        desktop.shared_memory, _ = take_extension(desktop, memory)
        desktop.shape, _ = take_extension(desktop, shape)
        desktop.render, _ = take_extension(desktop, render)
        desktop.input_devices, _ = take_extension(desktop, devices)
        desktop.displays, desktop.displays_event = take_extension(desktop, displays)
        desktop.keyboards, desktop.keyboards_event = take_extension(desktop, keyboards)
        desktop.no_sharing = desktop.shared_memory == 0
        if desktop.setup.colormap == 0 {
            desktop.setup.colormap = new_id(desktop)
            _ = request_of(
                desktop,
                REQUEST_CREATE_COLORMAP,
                0,
                u32.[desktop.setup.colormap, desktop.setup.root, desktop.setup.visual]
            )
        }
        // The root window's properties say when the displays' work areas and scale change
        _ = request_of(desktop, REQUEST_CHANGE_WINDOW, 0, u32.[desktop.setup.root, ATTRIBUTE_EVENTS, EVENTS_PROPERTY])
        desktop.helper = new_id(desktop)
        make_window(desktop, desktop.helper, Point.{x = -1, y = -1}, Size.{width = 1, height = 1}, EVENTS_PROPERTY)
        start_displays(desktop)
        start_devices(desktop)
        start_keyboard(desktop)
    }

    // CreateWindow's and ChangeWindowAttributes' attributes, in the order their values go
    ATTRIBUTE_BACKGROUND  : u32 : 0x0002
    ATTRIBUTE_BORDER      : u32 : 0x0008
    ATTRIBUTE_BIT_GRAVITY : u32 : 0x0010
    ATTRIBUTE_EVENTS      : u32 : 0x0800
    ATTRIBUTE_COLORMAP    : u32 : 0x2000
    ATTRIBUTE_CURSOR      : u32 : 0x4000

    /** The events a window's asked to be told of: its properties changing. */
    EVENTS_PROPERTY : u32 : 0x400000
    /**
     * And for the program's own windows: keys, buttons and moves (which XInput2 tells of instead when it's there), the
     * pointer coming and going, moving, showing and hiding, focus and properties.
     */
    EVENTS_OF_WINDOW : u32 : 0x0001
        | 0x0002
        | 0x0004
        | 0x0008
        | 0x0010
        | 0x0020
        | 0x0040
        | 0x20000
        | 0x200000
        | EVENTS_PROPERTY

    /** Make a window on the root window, not shown, black until it's drawn in. */
    make_window :: fn(desktop : ptr[mut Desktop], id : u32, place : Point, size : Size, events : u32) {
        start :: begin_request(desktop, REQUEST_CREATE_WINDOW, desktop.setup.depth)
        out :: &desktop.output
        put32(out, id)
        put32(out, desktop.setup.root)
        put_i16(out, place.x)
        put_i16(out, place.y)
        put16(out, x_length(size.width))
        put16(out, x_length(size.height))
        put16(out, 0)
        // InputOutput
        put16(out, 1)
        put32(out, desktop.setup.visual)
        put32(
            out,
            ATTRIBUTE_BACKGROUND | ATTRIBUTE_BORDER | ATTRIBUTE_BIT_GRAVITY | ATTRIBUTE_EVENTS | ATTRIBUTE_COLORMAP
        )
        put32(out, 0)
        put32(out, 0)
        // NorthWest: what's drawn stays at the top left as it's resized
        put32(out, 1)
        put32(out, events)
        put32(out, desktop.setup.colormap)
        _ = end_request(desktop, start)
    }

    /** A window's width or height as X11 has it: from 1 to 32767. */
    x_length :: fn(length : u32) -> u16 {
        return cast[u16](clamp(length, 1, 32767))
    }

    // ---- Properties

    /** Put 32-bit values in a window's property. */
    set_property :: fn(desktop : ptr[mut Desktop], window : u32, property : u32, kind : u32, values : u32[]) {
        start :: begin_request(desktop, REQUEST_CHANGE_PROPERTY)
        out :: &desktop.output
        put32(out, window)
        put32(out, property)
        put32(out, kind)
        put32(out, 32)
        put32(out, cast[u32](values.count))
        for value in values {
            put32(out, value)
        }
        _ = end_request(desktop, start)
    }

    /** Put bytes in a window's property, as many requests as it takes. */
    set_text_property :: fn(desktop : ptr[mut Desktop], window : u32, property : u32, kind : u32, bytes : u8[]) {
        at : usize = 0
        // Well within any server's longest request, which is at least 16384 bytes
        LARGEST : usize : 16000
        loop #at_least_once {
            part :: bytes_from(bytes, at, LARGEST)
            // Replace, then append
            start :: begin_request(desktop, REQUEST_CHANGE_PROPERTY, if at == 0 { 0 } else { 2 })
            out :: &desktop.output
            put32(out, window)
            put32(out, property)
            put32(out, kind)
            put32(out, 8)
            put32(out, cast[u32](part.count))
            put_bytes(out, part)
            _ = end_request(desktop, start)
            at += LARGEST
        }
        while at < bytes.count
    }

    /** Take a property off a window. */
    delete_property :: fn(desktop : ptr[mut Desktop], window : u32, property : u32) {
        _ = request_of(desktop, REQUEST_DELETE_PROPERTY, 0, u32.[window, property])
    }

    /**
     * Read a window's property, all of it.
     *
     * @param desktop The connection.
     * @param window The window's id.
     * @param property The property's atom.
     * @param into Where its bytes go, in place of what was there; empty when there's no such property.
     * @param delete Whether to take it off the window.
     * @return Its kind, an atom; 0 when there's none.
     */
    read_property :: fn(
        desktop : ptr[mut Desktop],
        window : u32,
        property : u32,
        into : ptr[mut u8[..]],
        delete := false
    ) -> u32 {
        runtime.array_reset(into)
        // In words, and few enough at a time for the server to be quick about it
        AT_A_TIME : u32 : 65536
        at : u32 = 0
        loop {
            request :: request_of(
                desktop,
                REQUEST_GET_PROPERTY,
                if delete { 1 } else { 0 },
                u32.[window, property, 0, at, AT_A_TIME]
            )
            reply :: wait_reply(desktop, request)
            kind :: u32_at(reply, 8)
            if kind == 0 {
                return 0
            }
            wide :: cast[usize](byte_at(reply, 1)) / 8
            put_bytes(into, bytes_from(reply, 32, cast[usize](u32_at(reply, 16)) * wide))
            if u32_at(reply, 12) == 0 {
                return kind
            }
            at += AT_A_TIME
        }
    }

    /** Send a message as an event: to the window manager, through the root window, or to a window. */
    send_message :: fn(desktop : ptr[mut Desktop], to : u32, about : u32, kind : u32, values : u32[]) {
        to_manager :: to == desktop.setup.root
        start :: begin_request(desktop, REQUEST_SEND_EVENT)
        out :: &desktop.output
        put32(out, to)
        // SubstructureNotify | SubstructureRedirect
        put32(out, if to_manager { 0x180000 } else { 0 })
        put8(out, EVENT_CLIENT_MESSAGE)
        put8(out, 32)
        put16(out, 0)
        put32(out, about)
        put32(out, kind)
        for i in cast[usize](0)..<5 {
            put32(out, if i < values.count { values[i] } else { 0 })
        }
        _ = end_request(desktop, start)
    }
}
