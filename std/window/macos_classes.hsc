package window

/*
 * The Objective-C classes AppKit calls into, made at run time: HemeraWindow, an NSWindow that's its own delegate;
 * HemeraView, its content, which has its keys, pointer and typed text; and HemeraApplicationDelegate. Their methods are
 * the .c functions here, each taking the object and the selector first, which find the MacWindow by the object.
 */
#if OS == .Mac {
    import intrinsics from "base:intrinsics"

    /** A precise wheel's or touchpad's scrolling to a notch, in points: about what a notch scrolls a page. */
    POINTS_A_NOTCH : f64 : 50
    /** KBGetLayoutType's answer for an ISO keyboard ('ISO '). */
    LAYOUT_ISO : u32 : 0x49534F20
    /** NSTerminateCancel. */
    TERMINATE_CANCEL : int : 0

    /** Make the classes, once a program. */
    make_classes :: fn() {
        if objc_getClass("HemeraWindow") != null {
            return void
        }
        // The types: v nothing, B a BOOL, @ an object, : a selector, q an NSInteger, Q an NSUInteger, S a unichar
        window :: objc_allocateClassPair(objc_getClass("NSWindow"), "HemeraWindow", 0)
        add_method(window, "canBecomeKeyWindow", cast[rawptr](may_take_keys), "B@:")
        add_method(window, "canBecomeMainWindow", cast[rawptr](may_take_keys), "B@:")
        add_method(
            window,
            "constrainFrameRect:toScreen:",
            cast[rawptr](unconstrained),
            "{CGRect={CGPoint=dd}{CGSize=dd}}@:{CGRect={CGPoint=dd}{CGSize=dd}}@"
        )
        add_method(window, "windowShouldClose:", cast[rawptr](should_close), "B@:@")
        add_method(window, "windowDidMove:", cast[rawptr](did_move), "v@:@")
        add_method(window, "windowDidResize:", cast[rawptr](did_resize), "v@:@")
        add_method(window, "windowDidMiniaturize:", cast[rawptr](did_minimize), "v@:@")
        add_method(window, "windowDidDeminiaturize:", cast[rawptr](did_restore), "v@:@")
        add_method(window, "windowDidBecomeKey:", cast[rawptr](did_gain_keys), "v@:@")
        add_method(window, "windowDidResignKey:", cast[rawptr](did_lose_keys), "v@:@")
        add_method(window, "windowDidChangeBackingProperties:", cast[rawptr](did_rescale), "v@:@")
        objc_registerClassPair(window)

        view :: objc_allocateClassPair(objc_getClass("NSView"), "HemeraView", 0)
        _ = class_addProtocol(view, objc_getProtocol("NSTextInputClient"))
        for name in cstring.["acceptsFirstResponder", "isFlipped", "isOpaque"] {
            add_method(view, name, cast[rawptr](always), "B@:")
        }
        add_method(view, "mouseDownCanMoveWindow", cast[rawptr](never), "B@:")
        add_method(view, "acceptsFirstMouse:", cast[rawptr](always_of), "B@:@")
        moves :: cstring.[
            "mouseMoved:", "mouseEntered:", "mouseDragged:", "rightMouseDragged:", "otherMouseDragged:", "mouseDown:",
            "mouseUp:", "rightMouseDown:", "rightMouseUp:", "otherMouseDown:", "otherMouseUp:"
        ]
        for name in moves {
            add_method(view, name, cast[rawptr](on_pointer), "v@:@")
        }
        add_method(view, "mouseExited:", cast[rawptr](on_pointer_left), "v@:@")
        add_method(view, "scrollWheel:", cast[rawptr](on_wheel), "v@:@")
        add_method(view, "resetCursorRects", cast[rawptr](reset_cursor), "v@:")
        add_method(view, "keyDown:", cast[rawptr](on_key_down), "v@:@")
        add_method(view, "keyUp:", cast[rawptr](on_key_up), "v@:@")
        add_method(view, "flagsChanged:", cast[rawptr](on_flags_changed), "v@:@")
        add_method(view, "insertText:replacementRange:", cast[rawptr](insert_text), "v@:@{_NSRange=QQ}")
        add_method(
            view,
            "setMarkedText:selectedRange:replacementRange:",
            cast[rawptr](set_marked_text),
            "v@:@{_NSRange=QQ}{_NSRange=QQ}"
        )
        add_method(view, "unmarkText", cast[rawptr](unmark_text), "v@:")
        add_method(view, "hasMarkedText", cast[rawptr](has_marked_text), "B@:")
        add_method(view, "markedRange", cast[rawptr](marked_range), "{_NSRange=QQ}@:")
        add_method(view, "selectedRange", cast[rawptr](selected_range), "{_NSRange=QQ}@:")
        add_method(view, "validAttributesForMarkedText", cast[rawptr](no_attributes), "@@:")
        add_method(
            view,
            "attributedSubstringForProposedRange:actualRange:",
            cast[rawptr](no_substring),
            "@@:{_NSRange=QQ}^{_NSRange=QQ}"
        )
        add_method(view, "characterIndexForPoint:", cast[rawptr](character_index), "Q@:{CGPoint=dd}")
        add_method(
            view,
            "firstRectForCharacterRange:actualRange:",
            cast[rawptr](character_frame),
            "{CGRect={CGPoint=dd}{CGSize=dd}}@:{_NSRange=QQ}^{_NSRange=QQ}"
        )
        add_method(view, "doCommandBySelector:", cast[rawptr](do_command), "v@::")
        objc_registerClassPair(view)

        delegate :: objc_allocateClassPair(objc_getClass("NSObject"), "HemeraApplicationDelegate", 0)
        add_method(delegate, "applicationShouldTerminate:", cast[rawptr](should_quit), "Q@:@")
        add_method(delegate, "screensChanged:", cast[rawptr](screens_changed), "v@:@")
        objc_registerClassPair(delegate)
    }

    always #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> bool {
        return true
    }

    never #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> bool {
        return false
    }

    always_of #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, a : rawptr) -> bool {
        return true
    }

    // ---- The window

    /** canBecomeKeyWindow: not by a click, if its style says so, but by the program, and then it keeps them. */
    may_take_keys #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> bool {
        record :: record_of(self) or_return true
        return record.window.style.focus_on_click || record.taking_keys || record.window.focused
    }

    /** constrainFrameRect:toScreen: a window goes where the program puts it, under the menu bar or off every screen. */
    unconstrained #calling_convention(.c) :: fn(
        self : rawptr,
        selector : rawptr,
        frame : Frame,
        screen : rawptr
    ) -> Frame {
        return frame
    }

    should_close #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, sender : rawptr) -> bool {
        match record_of(self) {
            case Some(record) => add_event(record.window, .CloseRequested)
            case None => {}
        }
        return false
    }

    did_move #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        if !record.window.minimized {
            note_place(record)
        }
    }

    did_resize #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        // Dragged by its left or top edge, it moves too
        note_place(record)
        note_size(record)
    }

    did_minimize #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        if record.window.minimized {
            return void
        }
        record.window.minimized = true
        add_event(record.window, .Minimized)
        show_owned(record, false)
    }

    did_restore #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        if !record.window.minimized {
            return void
        }
        record.window.minimized = false
        add_event(record.window, .Restored)
        show_owned(record, true)
    }

    /** Hide the windows a window owns, as it's minimized, or show again those hidden so. */
    show_owned :: fn(record : ptr[mut MacWindow], shown : bool) {
        owned :: owned_by(record)
        for i in 0..<give_int(owned, "count") {
            other :: record_of(send_int(owned, "objectAtIndex:", i)) or_continue
            if shown && other.hidden_with_owner {
                other.hidden_with_owner = false
                _ = send(other.handle, "orderFrontRegardless")
                show_owned(other, true)
            }
            else if !shown && give_bool(other.handle, "isVisible") {
                show_owned(other, false)
                other.hidden_with_owner = true
                _ = send_object(other.handle, "orderOut:", null)
            }
        }
        if shown {
            stack_owned(record)
        }
    }

    did_gain_keys #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        if record.window.focused {
            return void
        }
        record.window.focused = true
        add_event(record.window, .FocusGained)
        raise(record)
        stack_owned(record)
    }

    did_lose_keys #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        if !record.window.focused {
            return void
        }
        record.window.focused = false
        add_event(record.window, .FocusLost)
    }

    did_rescale #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        record :: record_of(self) or_return void
        scale :: cast[f32](give_double(record.handle, "backingScaleFactor"))
        // The colours a display can show change this way too
        if scale == record.window.scale {
            return void
        }
        record.window.scale = scale
        /*
         * AppKit keeps the view's own layer at the display's scale, but not one a graphics API was given in its place
         * (a CAMetalLayer): its pixels are the display's only once it's told
         */
        _ = message[SendDouble]()(send(record.view, "layer"), sel_registerName("setContentsScale:"), cast[f64](scale))
        add_event(record.window, .ScaleChanged(scale))
        note_size(record)
        add_event(record.window, .DisplaysChanged)
    }

    // ---- The application

    /** applicationShouldTerminate: quitting asks each window to close, which is for the program to do. */
    should_quit #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, sender : rawptr) -> int {
        for i in 0..<window_count() {
            record :: window_in_order(i) or_continue
            add_event(record.window, .CloseRequested)
        }
        return TERMINATE_CANCEL
    }

    screens_changed #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, notification : rawptr) {
        for i in 0..<window_count() {
            record :: window_in_order(i) or_continue
            add_event(record.window, .DisplaysChanged)
            // The primary may be another, which places are from
            if !record.window.minimized {
                note_place(record)
            }
        }
    }

    // ---- The pointer

    /**
     * Where an event is in a window's drawing area, in pixels, wherever AppKit has it from: its own window, or the
     * screen for one with none, as after its window's closed.
     */
    event_place :: fn(record : ptr[MacWindow], event : rawptr) -> Point {
        place := give_place(event, "locationInWindow")
        from :: send(event, "window")
        content :: content_of(record.handle)
        if from != null {
            frame :: give_frame(from, "frame")
            place.x += frame.x
            place.y += frame.y
        }
        scale :: give_double(record.handle, "backingScaleFactor")
        return Point.{
            x = cast[i32](intrinsics.floor((place.x - content.x) * scale)),
            y = cast[i32](intrinsics.floor((content.y + content.height - place.y) * scale)),
        }
    }

    /** Whether a place is in a window's drawing area. */
    in_window :: fn(window : ptr[Window], place : Point) -> bool {
        return place.x >= 0
            && place.y >= 0
            && cast[i64](place.x) < cast[i64](window.size.width)
            && cast[i64](place.y) < cast[i64](window.size.height)
    }

    /** Turn a pointer's event, a move or a button, into a window's. */
    pointer_event :: fn(record : ptr[mut MacWindow], event : rawptr) {
        window :: record.window
        type :: give_int(event, "type")
        place :: event_place(record, event)
        // A click says where it is, which may be news: the window may have come under the pointer
        if !window.pointer_inside || place != record.pointer {
            window.pointer_inside = true
            record.pointer = place
            add_event(window, .PointerMoved(place))
        }
        button : Button? = null
        match type {
            case EVENT_LEFT_DOWN, EVENT_LEFT_UP => button = .Left
            case EVENT_RIGHT_DOWN, EVENT_RIGHT_UP => button = .Right
            case EVENT_OTHER_DOWN, EVENT_OTHER_UP => {
                match give_int(event, "buttonNumber") {
                    case 2 => button = .Middle
                    case 3 => button = .Back
                    case 4 => button = .Forward
                    case _ => {}
                }
            }
            case _ => {}
        }
        down :: type == EVENT_LEFT_DOWN || type == EVENT_RIGHT_DOWN || type == EVENT_OTHER_DOWN
        match button {
            case Some(changed) => {
                if down {
                    window.buttons_held |= button_bit(changed)
                    add_event(window, .ButtonDown(changed))
                    return void
                }
                window.buttons_held &= ~button_bit(changed)
                add_event(window, .ButtonUp(changed))
                if window.buttons_held == 0 && !in_window(window, place) {
                    window.pointer_inside = false
                    add_event(window, .PointerLeft)
                }
            }
            case None => {}
        }
    }

    on_pointer #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, event : rawptr) {
        match record_of(self) {
            case Some(record) => pointer_event(record, event)
            case None => {}
        }
    }

    on_pointer_left #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, event : rawptr) {
        record :: record_of(self) or_return void
        window :: record.window
        // While a button's held, it's said once they're let go of
        if window.pointer_inside && window.buttons_held == 0 {
            window.pointer_inside = false
            add_event(window, .PointerLeft)
        }
    }

    on_wheel #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, event : rawptr) {
        record :: record_of(self) or_return void
        x := give_double(event, "scrollingDeltaX")
        y := give_double(event, "scrollingDeltaY")
        if give_bool(event, "hasPreciseScrollingDeltas") {
            x /= POINTS_A_NOTCH
            y /= POINTS_A_NOTCH
        }
        if y != 0 {
            add_event(record.window, .Wheel(cast[f32](y)))
        }
        if x != 0 {
            // AppKit's is how far what's shown moves, to the right for what's left of it
            add_event(record.window, .HorizontalWheel(cast[f32](-x)))
        }
    }

    reset_cursor #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) {
        record :: record_of(self) or_return void
        _ = message[SendFrameObject]()(
            self,
            sel_registerName("addCursorRect:cursor:"),
            give_frame(self, "bounds"),
            cursor_for(record.shape)
        )
    }

    // ---- Keys

    KBGetLayoutType :: alias fn(kind : i16) -> u32 #calling_convention(.c) #no_context
    LMGetKbdType :: alias fn() -> u8 #calling_convention(.c) #no_context

    /** Whether the keyboard last typed on is an ISO one; false when AppKit's HIToolbox won't say. */
    is_iso_keyboard :: fn() -> bool {
        kind :: appkit_function("LMGetKbdType")
        layout :: appkit_function("KBGetLayoutType")
        if kind == null || layout == null {
            return false
        }
        return cast[KBGetLayoutType](layout)(cast[i16](cast[LMGetKbdType](kind)())) == LAYOUT_ISO
    }

    /** A key event's Key. */
    key_of_event :: fn(event : rawptr) -> Key {
        code :: cast[u16](give_int(event, "keyCode") & 0xFFFF)
        typed : u16 = 0
        text :: send_int(event, "charactersByApplyingModifiers:", 0)
        if text != null && give_int(text, "length") > 0 {
            typed = message[GiveUnit]()(text, sel_registerName("characterAtIndex:"), 0)
        }
        // Asked only for the two keys it matters for
        iso :: (code == CODE_ISO_SECTION || code == CODE_GRAVE) && is_iso_keyboard()
        return translate_key_code(code, typed, iso)
    }

    on_key_down #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, event #escaping : rawptr) {
        record :: record_of(self) or_return void
        flags :: cast[usize](give_int(event, "modifierFlags"))
        // One that goes to an input method's composition isn't the program's
        key :: if record.composing > 0 { Key.Unknown } else { key_of_event(event) }
        add_event(
            record.window,
            .KeyDown(
                KeyPress.{key = key, repeat = give_bool(event, "isARepeat"), modifiers = modifiers_of_flags(flags)}
            )
        )
        if (flags & (FLAG_COMMAND | FLAG_CONTROL)) != 0 && record.composing == 0 {
            // A shortcut, which types nothing
            return void
        }
        _ = send_object(self, "interpretKeyEvents:", send_object(objc_getClass("NSArray"), "arrayWithObject:", event))
    }

    on_key_up #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, event : rawptr) {
        record :: record_of(self) or_return void
        add_event(record.window, .KeyUp(key_of_event(event)))
    }

    on_flags_changed #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, event : rawptr) {
        record :: record_of(self) or_return void
        flags :: cast[usize](give_int(event, "modifierFlags"))
        code :: cast[u16](give_int(event, "keyCode") & 0xFFFF)
        key :: translate_key_code(code, 0, false)
        press :: KeyPress.{key = key, modifiers = modifiers_of_flags(flags)}
        if key == .CapsLock {
            // Told once as the lock goes on and once as it goes off, each a press
            add_event(record.window, .KeyDown(press))
            add_event(record.window, .KeyUp(key))
        }
        else if modifier_is_down(key, flags) {
            add_event(record.window, .KeyDown(press))
        }
        else if key != .Unknown {
            add_event(record.window, .KeyUp(key))
        }
    }

    // ---- Typed text: NSTextInputClient

    /** The NSString of what's typed, which may come as an NSAttributedString. */
    plain_text :: fn(text : rawptr) -> rawptr {
        attributed :: message[GiveBoolOf]()(
            text,
            sel_registerName("isKindOfClass:"),
            objc_getClass("NSAttributedString")
        )
        return if attributed { send(text, "string") } else { text }
    }

    insert_text #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, text : rawptr, replaced : TextRange) {
        record :: record_of(self) or_return void
        record.composing = 0
        plain :: plain_text(text)
        for i in 0..<give_int(plain, "length") {
            unit :: message[GiveUnit]()(plain, sel_registerName("characterAtIndex:"), cast[usize](i))
            // AppKit's own characters for the arrows and function keys, which are keys
            if unit < 0xF700 || unit > 0xF8FF {
                typed(record.window, unit)
            }
        }
    }

    set_marked_text #calling_convention(.c) :: fn(
        self : rawptr,
        selector : rawptr,
        text : rawptr,
        selected : TextRange,
        replaced : TextRange
    ) {
        record :: record_of(self) or_return void
        record.composing = cast[usize](give_int(plain_text(text), "length"))
    }

    unmark_text #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) {
        record :: record_of(self) or_return void
        record.composing = 0
    }

    has_marked_text #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> bool {
        record :: record_of(self) or_return false
        return record.composing > 0
    }

    marked_range #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> TextRange {
        none :: TextRange.{location = NOT_FOUND}
        record :: record_of(self) or_return none
        return if record.composing > 0 { TextRange.{length = record.composing} } else { none }
    }

    selected_range #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> TextRange {
        return TextRange.{location = NOT_FOUND}
    }

    no_attributes #calling_convention(.c) :: fn(self : rawptr, selector : rawptr) -> rawptr {
        return send(objc_getClass("NSArray"), "array")
    }

    no_substring #calling_convention(.c) :: fn(
        self : rawptr,
        selector : rawptr,
        range : TextRange,
        actual : rawptr
    ) -> rawptr {
        return null
    }

    character_index #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, place : Place) -> usize {
        return NOT_FOUND
    }

    /**
     * Where an input method's list of choices goes: the drawing area's bottom left, as what's typed into isn't known.
     */
    character_frame #calling_convention(.c) :: fn(
        self : rawptr,
        selector : rawptr,
        range : TextRange,
        actual : rawptr
    ) -> Frame {
        record :: record_of(self) or_return Frame.{}
        content :: content_of(record.handle)
        return Frame.{x = content.x, y = content.y}
    }

    /** doCommandBySelector: a key that isn't text, which KeyDown said; NSResponder's own would beep. */
    do_command #calling_convention(.c) :: fn(self : rawptr, selector : rawptr, command : rawptr) {}
}
