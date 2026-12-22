package window

/*
 * The clipboard on X11, where the text stays in the program it was copied in: others ask for it, through the server,
 * and it answers as it reads its events. A clipboard manager, which desktops have, takes it over as the program ends.
 *
 * SPEC: the Inter-Client Communication Conventions Manual, section 2,
 *     https://www.x.org/releases/current/doc/xorg-docs/icccm/icccm.html
 */
#if OS == .Linux {
    import runtime from "base:runtime"
    import strings from "std:strings"
    import unicode from "std:unicode"

    /** How long another program has to answer, in milliseconds. */
    CLIPBOARD_PATIENCE : u64 : 2000
    /** The kind of a timestamp, INTEGER. */
    INTEGER_KIND : u32 : 19

    /** Forget the text that was on the clipboard. */
    forget_copied :: fn(desktop : ptr[mut Desktop]) {
        strings.free_string(desktop.copied, desktop_allocator())
        desktop.copied = ""
    }

    /** Keep the events read so far for the next pump, dropping what's no one's. */
    gather_events :: fn(desktop : ptr[mut Desktop]) {
        loop {
            packet :: take_packet(desktop)
            if packet.count == 0 {
                return void
            }
            if byte_at(packet, 0) != PACKET_ERROR && byte_at(packet, 0) != PACKET_REPLY {
                put_bytes(&desktop.events, packet)
            }
        }
    }

    /**
     * Take an event about the helper window from those kept, leaving the rest: into desktop.event.
     *
     * @param desktop The connection.
     * @param kind SelectionNotify, or PropertyNotify for the property text is given through having a new value.
     * @return Whether there was one.
     */
    take_helper_event :: fn(desktop : ptr[mut Desktop], kind : u8) -> bool {
        at := desktop.events_taken
        loop {
            event :: bytes_from(desktop.events, at, desktop.events.count)
            size :: packet_size(event)
            if size == 0 || size > event.count {
                return false
            }
            about :: u32_at(event, if kind == EVENT_SELECTION_NOTIFY { 8 } else { 4 })
            right :: kind == EVENT_SELECTION_NOTIFY
                || (u32_at(event, 8) == atom_of(desktop, .Transfer) && byte_at(event, 16) == 0)
            if (byte_at(event, 0) & 0x7F) == kind && about == desktop.helper && right {
                set_bytes(&desktop.event, bytes_from(event, 0, size))
                if at + size <= desktop.events.count {
                    runtime.array_remove_range(&desktop.events, at, at + size)
                }
                return true
            }
            at += size
        }
    }

    /** Wait for such an event, keeping the others: whether it came in time. */
    await_helper_event :: fn(desktop : ptr[mut Desktop], kind : u8) -> bool {
        until :: milliseconds() + CLIPBOARD_PATIENCE
        flush(desktop)
        loop {
            gather_events(desktop)
            if take_helper_event(desktop, kind) {
                return true
            }
            now :: milliseconds()
            if desktop.lost || now >= until {
                return false
            }
            _ = receive(desktop, cast[i64](until - now))
        }
    }

    /** Drop what's been said so far of the property text is given through. */
    drop_helper_events :: fn(desktop : ptr[mut Desktop]) {
        loop {
            if !take_helper_event(desktop, EVENT_PROPERTY) {
                return void
            }
        }
    }

    /** The server's time now, which owning the clipboard is by: a property changing says it. */
    server_time :: fn(desktop : ptr[mut Desktop]) -> u32 {
        // Anything left there by a program that gave more than it was asked for isn't now
        synchronize(desktop)
        drop_helper_events(desktop)
        set_text_property(desktop, desktop.helper, atom_of(desktop, .Transfer), STRING_KIND, u8.[])
        if await_helper_event(desktop, EVENT_PROPERTY) {
            desktop.time = u32_at(desktop.event, 12)
        }
        delete_property(desktop, desktop.helper, atom_of(desktop, .Transfer))
        return desktop.time
    }

    /** The window that has a selection; 0 for none. */
    selection_owner :: fn(desktop : ptr[mut Desktop], selection : u32) -> u32 {
        return u32_at(wait_reply(desktop, request_about(desktop, REQUEST_GET_SELECTION_OWNER, selection)), 8)
    }

    /** Ask a selection's owner for it as a target, in the helper's property: whether it answered with something. */
    convert_selection :: fn(desktop : ptr[mut Desktop], selection : u32, target : u32) -> bool {
        _ = request_of(
            desktop,
            REQUEST_CONVERT_SELECTION,
            0,
            u32.[desktop.helper, selection, target, atom_of(desktop, .Transfer), desktop.time]
        )
        return await_helper_event(desktop, EVENT_SELECTION_NOTIFY) && u32_at(desktop.event, 20) != 0
    }

    /** Take text from the helper's property, whole or in the parts a long one's given in: whether all of it came. */
    take_transfer :: fn(desktop : ptr[mut Desktop], into : ptr[mut u8[..]]) -> bool {
        property :: atom_of(desktop, .Transfer)
        // The value that's there is one, and isn't to be taken for the first part
        drop_helper_events(desktop)
        kind :: read_property(desktop, desktop.helper, property, into, true)
        if kind != atom_of(desktop, .Incremental) {
            return kind != 0
        }
        runtime.array_reset(into)
        part : u8[..]
        runtime.resizable(&part).allocator = desktop_allocator()
        defer runtime.array_free(&part)
        loop {
            if !await_helper_event(desktop, EVENT_PROPERTY) {
                return false
            }
            _ = read_property(desktop, desktop.helper, property, &part, true)
            if part.count == 0 {
                return true
            }
            put_bytes(into, part)
        }
    }

    /** The clipboard's text. */
    system_clipboard_text :: fn(allocator : runtime.Allocator) -> string? {
        desktop := use_desktop() or_return null
        defer let_go(desktop)
        if desktop.has_clipboard {
            // Another program may have copied since this one last looked
            if selection_owner(desktop, atom_of(desktop, .Clipboard)) == desktop.helper {
                return strings.clone(desktop.copied, allocator) or_return null
            }
        }
        if selection_owner(desktop, atom_of(desktop, .Clipboard)) == 0 {
            return null
        }
        _ = server_time(desktop)
        latin := false
        if !convert_selection(desktop, atom_of(desktop, .Clipboard), atom_of(desktop, .Utf8)) {
            // An old program's, in Latin-1
            latin = true
            if !convert_selection(desktop, atom_of(desktop, .Clipboard), STRING_KIND) {
                return null
            }
        }
        taken : u8[..]
        text : u8[..]
        runtime.resizable(&taken).allocator = desktop_allocator()
        runtime.resizable(&text).allocator = desktop_allocator()
        defer runtime.array_free(&taken)
        defer runtime.array_free(&text)
        if !take_transfer(desktop, &taken) {
            return null
        }
        put_text(&text, taken, latin)
        return strings.clone(string_of_bytes(text), allocator) or_return null
    }

    /**
     * Add text to a buffer as UTF-8.
     *
     * @param into Where it goes.
     * @param bytes The text: UTF-8, with U+FFFD for what isn't, or Latin-1.
     * @param latin Whether it's Latin-1.
     */
    put_text :: fn(into : ptr[mut u8[..]], bytes : u8[], latin := false) {
        at : usize = 0
        loop {
            if at >= bytes.count {
                return void
            }
            point : u32 = byte_at(bytes, at)
            length : usize = 1
            if !latin && point >= 0x80 {
                point, length = unicode.decode(bytes, at)
                if length == 0 {
                    point = 0xFFFD
                }
            }
            encoded : u8[4]
            count :: unicode.encode(point, encoded[0..<4])
            put_bytes(into, bytes_from(encoded[0..<4], 0, count))
            at += max(length, 1)
        }
    }

    /** Put text on the clipboard: whether it's there. */
    system_set_clipboard_text :: fn(text : string) -> bool {
        desktop := use_desktop() or_return false
        defer let_go(desktop)
        copy : u8[..]
        runtime.resizable(&copy).allocator = desktop_allocator()
        defer runtime.array_free(&copy)
        put_text(&copy, string_bytes(text))
        kept :: strings.clone(string_of_bytes(copy), desktop_allocator()) or_return false
        forget_copied(desktop)
        desktop.copied = kept
        desktop.copied_at = server_time(desktop)
        clipboard :: atom_of(desktop, .Clipboard)
        _ = request_of(desktop, REQUEST_SET_SELECTION_OWNER, 0, u32.[desktop.helper, clipboard, desktop.copied_at])
        desktop.has_clipboard = selection_owner(desktop, clipboard) == desktop.helper
        if desktop.has_clipboard && desktop.windows.count == 0 {
            // Nothing's left here to answer for it
            return hand_over_clipboard(desktop)
        }
        return desktop.has_clipboard
    }

    /**
     * Have the desktop's clipboard manager keep the text on the clipboard, if it's this connection's, before it closes.
     *
     * @return Whether it does: false when there's no manager, or nothing of this connection's to keep.
     */
    hand_over_clipboard :: fn(desktop : ptr[mut Desktop]) -> bool {
        manager :: atom_of(desktop, .ClipboardManager)
        if !desktop.has_clipboard || desktop.lost || selection_owner(desktop, manager) == 0 {
            return false
        }
        _ = request_of(
            desktop,
            REQUEST_CONVERT_SELECTION,
            0,
            u32.[desktop.helper, manager, atom_of(desktop, .SaveTargets), atom_of(desktop, .Transfer), desktop.time]
        )
        flush(desktop)
        until :: milliseconds() + CLIPBOARD_PATIENCE
        loop {
            // It asks for the text before it says it's done
            loop {
                if !next_x_event(desktop) {
                    break
                }
                if byte_at(desktop.event, 0) & 0x7F == EVENT_SELECTION_NOTIFY && u32_at(desktop.event, 12) == manager {
                    desktop.has_clipboard = false
                    return u32_at(desktop.event, 20) != 0
                }
                handle_event(desktop, desktop.event)
            }
            flush(desktop)
            now :: milliseconds()
            if desktop.lost || now >= until {
                return false
            }
            _ = receive(desktop, cast[i64](until - now))
        }
    }

    // ---- Giving it to others

    /** Answer another program asking for the clipboard. */
    give_clipboard :: fn(desktop : ptr[mut Desktop], event : u8[]) {
        time :: u32_at(event, 4)
        requestor :: u32_at(event, 12)
        selection :: u32_at(event, 16)
        target :: u32_at(event, 20)
        // An old program's names no property, for the target's own
        property :: if u32_at(event, 24) == 0 { target } else { u32_at(event, 24) }
        given := false
        if desktop.has_clipboard && selection == atom_of(desktop, .Clipboard) {
            given = if target == atom_of(desktop, .Multiple) {
                give_several(desktop, requestor, property)
            }
            else {
                give_target(desktop, requestor, target, property)
            }
        }
        start :: begin_request(desktop, REQUEST_SEND_EVENT)
        out :: &desktop.output
        put32(out, requestor)
        put32(out, 0)
        put8(out, EVENT_SELECTION_NOTIFY)
        put8(out, 0)
        put16(out, 0)
        for value in u32.[time, requestor, selection, target, if given { property } else { 0 }, 0, 0] {
            put32(out, value)
        }
        _ = end_request(desktop, start)
    }

    /** Put the clipboard, as a target, in another window's property: whether it can be given so. */
    give_target :: fn(desktop : ptr[mut Desktop], requestor : u32, target : u32, property : u32) -> bool {
        utf8 :: atom_of(desktop, .Utf8)
        plain :: atom_of(desktop, .PlainText)
        if target == atom_of(desktop, .Targets) {
            targets :: u32.[
                target,
                atom_of(desktop, .Timestamp),
                atom_of(desktop, .Multiple),
                atom_of(desktop, .SaveTargets),
                utf8,
                plain,
                STRING_KIND
            ]
            // The last only for text that's the same in Latin-1
            count :: if is_ascii(desktop.copied) { targets.count } else { targets.count - 1 }
            set_property(desktop, requestor, property, ATOM_KIND, targets[0..<count])
            return true
        }
        if target == atom_of(desktop, .Timestamp) {
            set_property(desktop, requestor, property, INTEGER_KIND, u32.[desktop.copied_at])
            return true
        }
        if target == utf8 || target == plain || (target == STRING_KIND && is_ascii(desktop.copied)) {
            set_text_property(desktop, requestor, property, target, string_bytes(desktop.copied))
            return true
        }
        return false
    }

    /** Give the clipboard as several targets, pairs of which with a property each are in a property. */
    give_several :: fn(desktop : ptr[mut Desktop], requestor : u32, property : u32) -> bool {
        pairs : u8[..]
        answers : u32[..]
        runtime.resizable(&pairs).allocator = desktop_allocator()
        runtime.resizable(&answers).allocator = desktop_allocator()
        defer runtime.array_free(&pairs)
        defer runtime.array_free(&answers)
        if read_property(desktop, requestor, property, &pairs) == 0 {
            return false
        }
        for i in cast[usize](0)..<pairs.count / 8 {
            target :: u32_at(pairs, i * 8)
            into :: u32_at(pairs, i * 8 + 4)
            given :: into != 0 && give_target(desktop, requestor, target, into)
            runtime.array_add(&answers, target)
            runtime.array_add(&answers, if given { into } else { 0 })
        }
        set_property(desktop, requestor, property, atom_of(desktop, .AtomPair), answers)
        return true
    }

    /** Whether a text's all ASCII. */
    is_ascii :: fn(text : string) -> bool {
        for byte in string_bytes(text) {
            if byte >= 0x80 {
                return false
            }
        }
        return true
    }
}
