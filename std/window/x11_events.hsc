package window

/*
 * What the X server tells of, made into the windows' Events. All of a thread's windows' come through its one
 * connection, so reading one window's events adds the others' to theirs.
 */
#if OS == .Linux {
    import runtime from "base:runtime"
    import intrinsics from "base:intrinsics"

    /** How long the server and the window manager have to do what a window was asked to, in milliseconds. */
    PATIENCE : u64 : 500

    /** The window with an id; None for one that isn't open, or isn't this thread's. */
    record_of_id :: fn(desktop : ptr[Desktop], id : u32) -> ptr[mut X11Window]? {
        for record in desktop.windows {
            if record.id == id {
                return record
            }
        }
        return null
    }

    // ---- Reading

    /**
     * Handle every event the server's sent, which adds them to their windows'.
     *
     * @param window The window being read; the thread's others' are handled too.
     */
    system_pump :: fn(window : ptr[mut Window]) {
        desktop := this_desktop() or_return void
        pump(desktop)
        if desktop.lost {
            // It's gone from the desktop already, with whatever it was drawn on
            add_event(window, .CloseRequested)
        }
    }

    /** Handle every event the server's sent. */
    pump :: fn(desktop : ptr[mut Desktop]) {
        flush(desktop)
        _ = receive(desktop, 0)
        loop {
            if !next_x_event(desktop) {
                break
            }
            handle_event(desktop, desktop.event)
        }
        settle(desktop)
        flush(desktop)
    }

    /** Wait until the server sends something for this thread's windows, and leave it there. */
    system_wait :: fn() {
        desktop := this_desktop() or_return void
        wait_desktop(desktop, NO_LIMIT)
    }

    /** The same, for up to a number of milliseconds, or until something asked for has had long enough. */
    wait_desktop :: fn(desktop : ptr[mut Desktop], limit : i64) {
        flush(desktop)
        waiting :: bytes_from(desktop.input, desktop.taken, desktop.input.count)
        size :: packet_size(waiting)
        if desktop.events_taken < desktop.events.count || (size > 0 && size <= waiting.count) {
            return void
        }
        until := limit
        now :: milliseconds()
        for record in desktop.windows {
            if record.asked_place is_some || record.asked_size is_some {
                left :: if record.asked_until > now { cast[i64](record.asked_until - now) } else { 0 }
                until = if until < 0 { left } else { min(until, left) }
            }
        }
        if until != 0 {
            _ = receive(desktop, until)
        }
    }

    /** Find what's left to once the events are handled: where windows went, and what the displays are now. */
    settle :: fn(desktop : ptr[mut Desktop]) {
        now :: milliseconds()
        for i in 0..<desktop.windows.count {
            if i >= desktop.windows.count {
                break
            }
            record :: desktop.windows[i]
            if record.astray {
                record.astray = false
                record.insists -= min(record.insists, 1)
                ask_again(desktop, record)
            }
            late :: (record.asked_place is_some || record.asked_size is_some) && now >= record.asked_until
            if !record.place_unknown && !late {
                continue
            }
            record.place_unknown = false
            if late {
                record.insists = 0
                note_size(record, size_of_x_window(desktop, record.id))
            }
            match place_of_x_window(desktop, record.id) {
                case Some(place) => note_place(record, place)
                case None => {}
            }
        }
        if !desktop.displays_changed {
            return void
        }
        desktop.displays_changed = false
        origin :: desktop.origin
        scale :: desktop.scale
        read_displays(desktop)
        for record in desktop.windows {
            window :: record.window
            // The windows are where they were, though what places are from isn't
            window.position.x += origin.x - desktop.origin.x
            window.position.y += origin.y - desktop.origin.y
            if desktop.scale != scale {
                window.scale = desktop.scale
                add_event(window, .ScaleChanged(desktop.scale))
            }
            add_event(window, .DisplaysChanged)
        }
    }

    /** Where a window's top left is on the desktop; None when it's gone. */
    place_of_x_window :: fn(desktop : ptr[mut Desktop], id : u32) -> Point? {
        reply :: wait_reply(
            desktop,
            request_of(desktop, REQUEST_TRANSLATE_COORDINATES, 0, u32.[id, desktop.setup.root, 0])
        )
        if reply.count == 0 {
            return null
        }
        return Point.{x = i16_at(reply, 12) - desktop.origin.x, y = i16_at(reply, 14) - desktop.origin.y}
    }

    /** How large a window is; 0 by 0 when it's gone. */
    size_of_x_window :: fn(desktop : ptr[mut Desktop], id : u32) -> Size {
        reply :: wait_reply(desktop, request_about(desktop, REQUEST_GET_GEOMETRY, id))
        return Size.{width = cast[u32](u16_at(reply, 16)), height = cast[u32](u16_at(reply, 18))}
    }

    /** Take in where a window is: its Moved, unless it's where the program put it, or on its way there. */
    note_place :: fn(record : ptr[mut X11Window], place : Point) {
        window :: record.window
        if !record.shown {
            // Taken out of its frame, which moves it, though it's still to be shown where it was
            record.asked_place = null
            return void
        }
        match record.asked_place {
            case Some(asked) => {
                if milliseconds() >= record.insists_until {
                    record.insists = 0
                }
                if asked != place && milliseconds() < record.asked_until {
                    record.astray = record.insists > 0
                    return void
                }
                if record.insists == 0 {
                    record.asked_place = null
                }
            }
            case None => {}
        }
        if place == window.position || window.minimized {
            return void
        }
        window.position = place
        if !window.moving {
            add_event(window, .Moved(place))
        }
    }

    /** Take in how large a window is, the same way: its Resized. */
    note_size :: fn(record : ptr[mut X11Window], size : Size) {
        window :: record.window
        if size.width == 0 || size.height == 0 {
            return void
        }
        if !record.shown {
            record.asked_size = null
            return void
        }
        match record.asked_size {
            case Some(asked) => {
                if milliseconds() >= record.insists_until {
                    record.insists = 0
                }
                if asked != size && milliseconds() < record.asked_until {
                    record.astray = record.insists > 0
                    return void
                }
                if record.insists == 0 {
                    record.asked_size = null
                }
            }
            case None => {}
        }
        if size == window.size || window.minimized {
            return void
        }
        window.size = size
        add_event(window, .Resized(size))
    }

    /** Handle one event, all its bytes. */
    handle_event :: fn(desktop : ptr[mut Desktop], event : u8[]) {
        kind :: byte_at(event, 0) & 0x7F
        if desktop.displays != 0 && (kind == desktop.displays_event || kind == desktop.displays_event + 1) {
            desktop.displays_changed = true
            return void
        }
        if desktop.keyboards != 0 && kind == desktop.keyboards_event {
            // XkbNewKeyboardNotify and XkbMapNotify
            if byte_at(event, 1) <= 1 {
                desktop.keyboard_changed = true
            }
            return void
        }
        match kind {
            case EVENT_KEY_PRESS, EVENT_KEY_RELEASE => {
                desktop.time = u32_at(event, 4)
                record := record_of_id(desktop, u32_at(event, 12)) or_return void
                key_event(desktop, record, byte_at(event, 1), cast[u32](u16_at(event, 28)), kind == EVENT_KEY_PRESS)
            }
            case EVENT_BUTTON_PRESS, EVENT_BUTTON_RELEASE, EVENT_MOTION => {
                pointer :: PointerEvent.{
                    id = u32_at(event, 12),
                    place = Point.{x = i16_at(event, 24), y = i16_at(event, 26)},
                    root_place = Point.{x = i16_at(event, 20), y = i16_at(event, 22)},
                    // The state's bits from Button1Mask, for buttons 1 to 5
                    held = ((cast[u32](u16_at(event, 28)) >> 8) & 0x1F) << 1,
                    knows = 0x3E,
                    time = u32_at(event, 4),
                }
                pointer_event(
                    desktop,
                    pointer,
                    if kind == EVENT_MOTION { 0 } else { cast[u32](byte_at(event, 1)) },
                    kind == EVENT_BUTTON_PRESS
                )
            }
            case EVENT_ENTER, EVENT_LEAVE => crossing_event(desktop, event, kind == EVENT_ENTER)
            case EVENT_FOCUS_IN, EVENT_FOCUS_OUT => {
                record := record_of_id(desktop, u32_at(event, 4)) or_return void
                mode :: byte_at(event, 8)
                // A grab, as the window manager's while it moves a window, isn't a change; nor is the pointer's window
                if mode == 1 || mode == 2 || byte_at(event, 1) >= 5 {
                    return void
                }
                focus_event(desktop, record, kind == EVENT_FOCUS_IN)
            }
            case EVENT_CONFIGURE => {
                record := record_of_id(desktop, u32_at(event, 8)) or_return void
                note_size(record, Size.{width = cast[u32](u16_at(event, 20)), height = cast[u32](u16_at(event, 22))})
                // The window manager's says where it is on the root window; the server's, in the frame it's in
                if (byte_at(event, 0) & 0x80) != 0 || record.frame == record.id {
                    record.place_unknown = false
                    note_place(
                        record,
                        Point.{x = i16_at(event, 16) - desktop.origin.x, y = i16_at(event, 18) - desktop.origin.y}
                    )
                }
                else {
                    record.place_unknown = true
                }
            }
            case EVENT_REPARENT => {
                record := record_of_id(desktop, u32_at(event, 8)) or_return void
                parent :: u32_at(event, 12)
                record.frame = if parent == desktop.setup.root { record.id } else { parent }
                record.place_unknown = true
            }
            case EVENT_MAP, EVENT_UNMAP => {
                record := record_of_id(desktop, u32_at(event, 8)) or_return void
                record.mapped = kind == EVENT_MAP
            }
            case EVENT_PROPERTY => {
                desktop.time = u32_at(event, 12)
                property_event(desktop, u32_at(event, 4), u32_at(event, 8))
            }
            case EVENT_CLIENT_MESSAGE => message_event(desktop, event)
            case EVENT_SELECTION_CLEAR => {
                // One from before it was last copied to isn't about that
                if bit_cast[i32](u32_at(event, 4) - desktop.copied_at) >= 0 {
                    desktop.has_clipboard = false
                    forget_copied(desktop)
                }
            }
            case EVENT_SELECTION_REQUEST => give_clipboard(desktop, event)
            case EVENT_GENERIC => device_event(desktop, event)
            case EVENT_MAPPING => desktop.keyboard_changed = true
            case _ => {}
        }
    }

    /** Handle a property changing: a window's minimized, or the displays' work areas or scale are others. */
    property_event :: fn(desktop : ptr[mut Desktop], id : u32, property : u32) {
        if id == desktop.setup.root {
            if property == RESOURCE_MANAGER
                || property == atom_of(desktop, .NetWorkarea)
                || property == atom_of(desktop, .GtkWorkareas) {
                desktop.displays_changed = true
            }
            return void
        }
        if property != atom_of(desktop, .WmState) {
            return void
        }
        record := record_of_id(desktop, id) or_return void
        state : u8[..]
        runtime.resizable(&state).allocator = desktop_allocator()
        defer runtime.array_free(&state)
        _ = read_property(desktop, id, property, &state)
        window :: record.window
        // Iconic, and normal
        match u32_at(state, 0) {
            case 3 => {
                if !window.minimized {
                    window.minimized = true
                    add_event(window, .Minimized)
                }
            }
            case 1 => restored(record)
            case _ => {}
        }
    }

    /** Say a window's Restored, if it was minimized. */
    restored :: fn(record : ptr[mut X11Window]) {
        if record.window.minimized {
            record.window.minimized = false
            record.place_unknown = true
            add_event(record.window, .Restored)
        }
    }

    /** Handle a message from the window manager: to close, or to say the program's still answering. */
    message_event :: fn(desktop : ptr[mut Desktop], event : u8[]) {
        if u32_at(event, 8) != atom_of(desktop, .WmProtocols) {
            return void
        }
        asked :: u32_at(event, 12)
        if asked == atom_of(desktop, .NetWmPing) {
            root :: desktop.setup.root
            send_message(
                desktop,
                root,
                root,
                atom_of(desktop, .WmProtocols),
                u32.[asked, u32_at(event, 16), u32_at(event, 20)]
            )
        }
        else if asked == atom_of(desktop, .WmDeleteWindow) {
            record := record_of_id(desktop, u32_at(event, 4)) or_return void
            add_event(record.window, .CloseRequested)
        }
    }

    /** Handle a window becoming the one keys go to, or stopping being it. */
    focus_event :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window], gained : bool) {
        // Keys held are let go of without a KeyUp, and an accent has no letter to wait for
        for i in 0..<256 {
            desktop.keys_held[i] = false
        }
        desktop.accent = 0
        window :: record.window
        if window.focused == gained {
            return void
        }
        window.focused = gained
        if gained {
            raise(desktop, record)
        }
        add_event(window, if gained { .FocusGained } else { .FocusLost })
    }

    // ---- Keys

    /** The keyboard extension's requests. */
    KEYBOARD_USE           : u8 : 0
    KEYBOARD_SELECT_EVENTS : u8 : 1
    KEYBOARD_GET_MAP       : u8 : 8
    KEYBOARD_CLIENT_FLAGS  : u8 : 21
    /** The keyboard keys come from, whichever that is. */
    CORE_KEYBOARD : u16 : 0x100

    /** Ask for what's on the keys, to be told when it changes, and for a held key's repeats without KeyUps. */
    start_keyboard :: fn(desktop : ptr[mut Desktop]) {
        if desktop.keyboards == 0 {
            return void
        }
        out :: &desktop.output
        // Version 1.0
        using_it :: wait_reply(desktop, request_of(desktop, desktop.keyboards, KEYBOARD_USE, u32.[1]))
        if byte_at(using_it, 1) == 0 {
            desktop.keyboards = 0
            return void
        }
        start := begin_request(desktop, desktop.keyboards, KEYBOARD_SELECT_EVENTS)
        put16(out, CORE_KEYBOARD)
        // A new keyboard, and another map; all about each
        put16(out, 3)
        put16(out, 0)
        put16(out, 3)
        put16(out, 0xFF)
        put16(out, 0xFF)
        _ = end_request(desktop, start)
        start = begin_request(desktop, desktop.keyboards, KEYBOARD_CLIENT_FLAGS)
        put16(out, CORE_KEYBOARD)
        put16(out, 0)
        // DetectableAutoRepeat
        put32(out, 1)
        put32(out, 1)
        put32(out, 0)
        put32(out, 0)
        put32(out, 0)
        _ = end_request(desktop, start)
        desktop.keyboard_changed = true
    }

    /** Read what's on the keys, if it's changed since it was read. */
    refresh_keyboard :: fn(desktop : ptr[mut Desktop]) {
        if !desktop.keyboard_changed || desktop.keyboards == 0 {
            return void
        }
        desktop.keyboard_changed = false
        start :: begin_request(desktop, desktop.keyboards, KEYBOARD_GET_MAP)
        out :: &desktop.output
        put16(out, CORE_KEYBOARD)
        // All the key types and keysyms, and none of the rest
        put16(out, 3)
        for step in 0..<20 {
            put8(out, 0)
        }
        parse_keyboard(wait_reply(desktop, end_request(desktop, start)), &desktop.keyboard)
    }

    /** Handle a key going down or coming up. */
    key_event :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window], code : u8, state : u32, down : bool) {
        refresh_keyboard(desktop)
        window :: record.window
        // The key itself is the same whatever's held with it
        key :: translate_x_key(code, keysym_of(&desktop.keyboard, code, state & (3 << STATE_GROUP_SHIFT)))
        held :: desktop.keys_held[code]
        desktop.keys_held[code] = down
        if !down {
            // One that went down elsewhere isn't this window's
            if held {
                add_event(window, .KeyUp(key))
            }
            return void
        }
        note_use(desktop, record)
        modifiers :: modifiers_of_state(state, key)
        add_event(window, .KeyDown(KeyPress.{key = key, repeat = held, modifiers = modifiers}))
        if modifiers.control || modifiers.alt || modifiers.super {
            return void
        }
        keysym :: keysym_of(&desktop.keyboard, code, state)
        combining, alone :: accent_of_keysym(keysym)
        if combining != 0 {
            if desktop.accent != 0 {
                // The accent before has no letter; the same one twice is only it
                type_character(window, desktop.accent_alone)
                if combining == desktop.accent {
                    desktop.accent = 0
                    return void
                }
            }
            desktop.accent = combining
            desktop.accent_alone = alone
            return void
        }
        character :: character_of_keysym(keysym)
        if character == 0 {
            return void
        }
        if desktop.accent == 0 {
            type_character(window, character)
            return void
        }
        whole :: accented(character, desktop.accent)
        alone_before :: desktop.accent_alone
        desktop.accent = 0
        if whole != 0 {
            type_character(window, whole)
            return void
        }
        type_character(window, alone_before)
        if character != 0x20 {
            type_character(window, character)
        }
    }

    /** Add a Text for a character, but none for 0 or a control character. */
    type_character :: fn(window : ptr[mut Window], character : u32) {
        if character >= 0x20 && (character < 0x7F || character >= 0xA0) {
            add_event(window, .Text(character))
        }
    }

    /** Tell the window manager when the user last used a window, which it gives new ones the keys by. */
    note_use :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window]) {
        set_property(desktop, record.id, atom_of(desktop, .NetWmUserTime), CARDINAL_KIND, u32.[desktop.time])
    }

    // ---- The pointer

    /** What the pointer did, from the server's own event or XInput2's. */
    PointerEvent :: struct {
        /** The window it's told to. */
        id : u32,
        /** Where, from that window's top left, and from the root window's. */
        place : Point,
        root_place : Point,
        /** The buttons held as it happened, X11's by number, a bit for each; and which numbers it knows of. */
        held : u32,
        knows : u32,
        time : u32,
    }

    /** X11's number for a button; it has 4 to 7 for the wheel. */
    x_button_of :: fn(button : Button) -> u32 {
        return match button {
            case .Left => 1
            case .Middle => 2
            case .Right => 3
            case .Back => 8
            case .Forward => 9
        }
    }

    /** The button with a number of X11's; None for the wheel's, and those without a name. */
    button_of_x :: fn(number : u32) -> Button? {
        return match number {
            case 1 => .Left
            case 2 => .Middle
            case 3 => .Right
            case 8 => .Back
            case 9 => .Forward
            case _ => null
        }
    }

    /**
     * Handle the pointer moving, or a button changing.
     *
     * @param desktop The connection.
     * @param event What happened.
     * @param number The button's number, 0 for only a move.
     * @param down Whether the button went down.
     */
    pointer_event :: fn(desktop : ptr[mut Desktop], event : PointerEvent, number : u32, down : bool) {
        desktop.time = event.time
        record : ptr[mut X11Window]? = record_of_id(desktop, event.id)
        place := event.place
        match desktop.captured {
            case Some(captured) => {
                record = captured
                place = Point.{
                    x = event.root_place.x - desktop.origin.x - captured.window.position.x,
                    y = event.root_place.y - desktop.origin.y - captured.window.position.y,
                }
            }
            case None => {}
        }
        target := record or_return void
        window :: target.window
        pointer_at(target, place)
        // A button that came up while something else, like the window manager, had the pointer
        for button in Button.[.Left, .Right, .Middle, .Back, .Forward] {
            bit :: cast[u32](1) << x_button_of(button)
            if (event.knows & bit) != 0 && (event.held & bit) == 0 && x_button_of(button) != number {
                button_up(desktop, target, button)
            }
        }
        if number >= 4 && number <= 7 {
            if down {
                match number {
                    case 4 => add_event(window, .Wheel(1))
                    case 5 => add_event(window, .Wheel(-1))
                    case 6 => add_event(window, .HorizontalWheel(-1))
                    case _ => add_event(window, .HorizontalWheel(1))
                }
            }
            return void
        }
        button := button_of_x(number) or_return void
        if !down {
            button_up(desktop, target, button)
            return void
        }
        window.buttons_held |= button_bit(button)
        note_use(desktop, target)
        raise(desktop, target)
        if window.style.focus_on_click && !window.focused && !is_managed(desktop) {
            take_focus(desktop, target)
        }
        add_event(window, .ButtonDown(button))
    }

    /** Say the pointer's at a place in a window, unless it's there already. */
    pointer_at :: fn(record : ptr[mut X11Window], place : Point) {
        window :: record.window
        if window.pointer_inside && place == record.pointer {
            return void
        }
        window.pointer_inside = true
        record.pointer = place
        add_event(window, .PointerMoved(place))
    }

    /** Say a button came up in a window, if it's held there; and that the pointer left, if it's let go of outside. */
    button_up :: fn(desktop : ptr[mut Desktop], record : ptr[mut X11Window], button : Button) {
        window :: record.window
        if (window.buttons_held & button_bit(button)) == 0 {
            return void
        }
        window.buttons_held &= ~button_bit(button)
        add_event(window, .ButtonUp(button))
        if window.buttons_held != 0 {
            return void
        }
        if desktop.captured == record {
            release_capture(desktop)
        }
        place :: record.pointer
        inside :: place.x >= 0
            && place.y >= 0
            && place.x < cast[i32](window.size.width)
            && place.y < cast[i32](window.size.height)
        if !inside {
            pointer_left(record)
        }
    }

    /** Say the pointer left a window, if it was in it. */
    pointer_left :: fn(record : ptr[mut X11Window]) {
        if record.window.pointer_inside {
            record.window.pointer_inside = false
            add_event(record.window, .PointerLeft)
        }
    }

    /** Let go of the pointer once a passed capture's over. */
    release_capture :: fn(desktop : ptr[mut Desktop]) {
        desktop.captured = null
        // At CurrentTime
        if desktop.input_devices != 0 {
            _ = request_of(desktop, desktop.input_devices, DEVICES_UNGRAB, u32.[0, desktop.pointer_device])
        }
        else {
            _ = request_about(desktop, REQUEST_UNGRAB_POINTER, 0)
        }
    }

    /** Handle the pointer coming into a window or leaving it. */
    crossing_event :: fn(desktop : ptr[mut Desktop], event : u8[], entered : bool) {
        desktop.time = u32_at(event, 4)
        // Into or out of a window inside it, of which there are none of this package's
        if byte_at(event, 1) == 2 || desktop.captured is_some {
            return void
        }
        record := record_of_id(desktop, u32_at(event, 12)) or_return void
        if entered {
            // Its axes went on scrolling in other windows
            if desktop.axes.count > 0 {
                refresh_axes(desktop)
            }
            pointer_at(record, Point.{x = i16_at(event, 24), y = i16_at(event, 26)})
        }
        else if record.window.buttons_held == 0 {
            pointer_left(record)
        }
    }

    // ---- XInput2, for wheels that turn less than a notch

    // SPEC: https://gitlab.freedesktop.org/xorg/proto/xorgproto/-/blob/master/specs/XI2proto.txt
    DEVICES_GET_POINTER   : u8 : 45
    DEVICES_SELECT_EVENTS : u8 : 46
    DEVICES_QUERY_VERSION : u8 : 47
    DEVICES_QUERY_DEVICE  : u8 : 48
    DEVICES_GRAB          : u8 : 51
    /** The number of the pointer every server has. */
    FIRST_POINTER         : u32 : 2
    DEVICES_UNGRAB        : u8  : 52
    DEVICE_CHANGED        : u16 : 1
    DEVICE_BUTTON_PRESS   : u16 : 4
    DEVICE_BUTTON_RELEASE : u16 : 5
    DEVICE_MOTION         : u16 : 6
    /** The devices that move the desktop's pointers, each standing for the mice and touchpads that move it. */
    ALL_MASTER_DEVICES : u16 : 1
    /** A button's flag for one the server made of a wheel's axis, which a motion told of too. */
    FLAG_EMULATED : u32 : 0x10000

    /** Find whether the server has XInput 2, and the pointer's axes that scroll. */
    start_devices :: fn(desktop : ptr[mut Desktop]) {
        if desktop.input_devices == 0 {
            return void
        }
        // Version 2.2, a u16 each
        version :: wait_reply(
            desktop,
            request_of(desktop, desktop.input_devices, DEVICES_QUERY_VERSION, u32.[2 | (2 << 16)])
        )
        if u16_at(version, 8) < 2 {
            desktop.input_devices = 0
            return void
        }
        refresh_axes(desktop)
    }

    /** Ask for a window's buttons and moves through XInput2, in place of the server's own events. */
    select_device_events :: fn(desktop : ptr[mut Desktop], id : u32) {
        if desktop.input_devices == 0 {
            return void
        }
        bits : u32 = 0
        for wanted in u16.[DEVICE_CHANGED, DEVICE_BUTTON_PRESS, DEVICE_BUTTON_RELEASE, DEVICE_MOTION] {
            bits |= cast[u32](1) << cast[u32](wanted)
        }
        // One mask, of one word
        _ = request_of(
            desktop,
            desktop.input_devices,
            DEVICES_SELECT_EVENTS,
            u32.[id, 1, cast[u32](ALL_MASTER_DEVICES) | (1 << 16), bits]
        )
    }

    /** Find the pointer's axes that scroll, and where they are now. */
    refresh_axes :: fn(desktop : ptr[mut Desktop]) {
        pointer :: wait_reply(desktop, request_of(desktop, desktop.input_devices, DEVICES_GET_POINTER, u32.[0]))
        // There's none until this program's been told of one, and then it's the first, which is always 2
        found :: cast[u32](u16_at(pointer, 10))
        device :: if found == 0 { FIRST_POINTER } else { found }
        desktop.pointer_device = device
        reply :: wait_reply(desktop, request_of(desktop, desktop.input_devices, DEVICES_QUERY_DEVICE, u32.[device]))
        parse_axes(reply, &desktop.axes)
    }

    /**
     * Read the axes that scroll from XIQueryDevice's reply about one device.
     *
     * @param reply All of it.
     * @param axes Where they go, in place of what's there.
     */
    parse_axes :: fn(reply : u8[], axes : ptr[mut ScrollAxis[..]]) {
        runtime.array_reset(axes)
        if u16_at(reply, 8) == 0 {
            return void
        }
        classes :: cast[int](u16_at(reply, 32 + 6))
        first :: 32 + 12 + padded(cast[usize](u16_at(reply, 32 + 8)))
        // Those that scroll, then where they are, which other classes say
        at := first
        for step in 0..<classes {
            size :: cast[usize](u16_at(reply, at + 2)) * 4
            notch :: fixed32_at(reply, at + 16)
            if u16_at(reply, at) == 3 && notch != 0 {
                runtime.array_add(
                    axes,
                    ScrollAxis.{
                        number = cast[usize](u16_at(reply, at + 6)),
                        horizontal = u16_at(reply, at + 8) == 2,
                        notch = notch,
                    }
                )
            }
            at += size
        }
        at = first
        for step in 0..<classes {
            size :: cast[usize](u16_at(reply, at + 2)) * 4
            if u16_at(reply, at) == 2 {
                for i in 0..<axes.count {
                    if i < axes.count && axes^[i].number == cast[usize](u16_at(reply, at + 6)) {
                        axes^[i].value = fixed32_at(reply, at + 28)
                    }
                }
            }
            at += size
        }
    }

    /** Handle one of XInput2's events. */
    device_event :: fn(desktop : ptr[mut Desktop], event : u8[]) {
        if byte_at(event, 1) != desktop.input_devices || desktop.input_devices == 0 {
            return void
        }
        kind :: u16_at(event, 8)
        if kind == DEVICE_CHANGED {
            refresh_axes(desktop)
            return void
        }
        if kind != DEVICE_MOTION && kind != DEVICE_BUTTON_PRESS && kind != DEVICE_BUTTON_RELEASE {
            return void
        }
        // The one whose button's held is the one to grab
        desktop.pointer_device = cast[u32](u16_at(event, 10))
        buttons :: cast[usize](u16_at(event, 48)) * 4
        pointer :: PointerEvent.{
            id = u32_at(event, 24),
            place = Point.{x = fixed16_at(event, 40), y = fixed16_at(event, 44)},
            root_place = Point.{x = fixed16_at(event, 32), y = fixed16_at(event, 36)},
            held = if buttons > 0 { u32_at(event, 80) } else { 0 },
            knows = 0xFFFFFFFF,
            time = u32_at(event, 12),
        }
        number :: u32_at(event, 16)
        if kind != DEVICE_MOTION {
            // The motion with it told how far it turned
            if number >= 4 && number <= 7 && (u32_at(event, 56) & FLAG_EMULATED) != 0 {
                return void
            }
            pointer_event(desktop, pointer, number, kind == DEVICE_BUTTON_PRESS)
            return void
        }
        pointer_event(desktop, pointer, 0, false)
        record := desktop.captured or_else (record_of_id(desktop, pointer.id) or_return void)
        for i in 0..<desktop.axes.count {
            if i >= desktop.axes.count {
                break
            }
            axis :: &desktop.axes[i]
            value := axis_value(event, axis.number) or_continue
            notches :: cast[f32]((value - axis.value) / axis.notch)
            axis.value = value
            if notches != 0 {
                // An axis goes up as the page scrolls down, or right
                add_event(record.window, if axis.horizontal { .HorizontalWheel(notches) } else { .Wheel(-notches) })
            }
        }
    }

    /**
     * Give where an axis is, from one of XInput2's pointer events.
     *
     * @param event All of it.
     * @param number The axis' number.
     * @return Where it is; None when the event doesn't say, as it didn't move.
     */
    axis_value :: fn(event : u8[], number : usize) -> f64? {
        mask :: 80 + cast[usize](u16_at(event, 48)) * 4
        mask_bytes :: cast[usize](u16_at(event, 50)) * 4
        if number / 8 >= mask_bytes {
            return null
        }
        if (byte_at(event, mask + number / 8) & (cast[u8](1) << cast[u8](number % 8))) == 0 {
            return null
        }
        // The values are those of the axes with a bit, in order
        before : usize = 0
        for i in cast[usize](0)..<number {
            if (byte_at(event, mask + i / 8) & (cast[u8](1) << cast[u8](i % 8))) != 0 {
                before += 1
            }
        }
        return fixed32_at(event, mask + mask_bytes + before * 8)
    }
}
