package window

/*
 * macOS' side, over AppKit: a window's an NSWindow of a class made here (macos_classes.hsc), whose view and delegate
 * methods turn what AppKit tells them into Events. AppKit calls them from inside nextEventMatchingMask and sendEvent,
 * which system_pump calls, so they run with that call's context.
 *
 * AppKit works on the program's first thread alone, so windows open only there. What the windows share, their order and
 * which has the pointer's capture, is kept with the application object, as the program has no variables of its own.
 */
#if OS == .Mac {
    import intrinsics from "base:intrinsics"
    import runtime from "base:runtime"

    /** What's kept of a window beside its Window: associated with its NSWindow, and its view. */
    MacWindow :: struct {
        window : ptr[mut Window],
        /** Its NSWindow. */
        handle : rawptr,
        /** Its content view, whose layer has what present shows. */
        view : rawptr,
        /** The window that owns it. */
        owner : ptr[mut MacWindow]?,
        /**
         * Whether it may take the keys though its style says a click doesn't give it them: while focus or show does.
         */
        taking_keys : bool,
        /** How opaque it is, 0 for one the pointer goes through. */
        alpha : f32,
        /** Whether it's hidden only because its owner's minimized. */
        hidden_with_owner : bool,
        /** The pointer's shape its view was last given. */
        shape : PointerShape,
        /** Where the pointer last was, as a PointerMoved said. */
        pointer : Point,
        /** How many characters an input method is composing, not typed yet. */
        composing : usize,
    }

    /** WindowError.System's code for a window opened from a thread that isn't the program's first. */
    ERROR_NOT_FIRST_THREAD : u32 : 1
    /** And for AppKit missing, or not making a window. */
    ERROR_APPKIT : u32 : 2

    // SPEC: AppKit's NSWindowStyleMask
    STYLE_TITLED         : usize : 1
    STYLE_CLOSABLE       : usize : 2
    STYLE_MINIATURIZABLE : usize : 4
    STYLE_RESIZABLE      : usize : 8
    /** NSBackingStoreBuffered. */
    BACKING_BUFFERED : usize : 2
    /** NSNormalWindowLevel and NSFloatingWindowLevel. */
    LEVEL_NORMAL : int : 0
    LEVEL_FLOATING : int : 3
    /** NSWindowAbove, for orderWindow:relativeTo:. */
    ORDER_ABOVE : int : 1
    /** NSWindowCollectionBehaviorIgnoresCycle: Command+` passes over it. */
    BEHAVIOR_IGNORES_CYCLE : int : 64
    /** NSApplicationActivationPolicy: in the Dock with a menu bar, in neither, and with no windows. */
    POLICY_REGULAR : int : 0
    POLICY_ACCESSORY : int : 1
    POLICY_PROHIBITED : int : 2
    /**
     * NSTrackingArea's options: entering and leaving, moves, whether or not the program's in front, all of the view.
     */
    TRACKING_OPTIONS : usize : 0x01 | 0x02 | 0x80 | 0x200

    // SPEC: AppKit's NSEventType
    EVENT_LEFT_DOWN     : int : 1
    EVENT_LEFT_UP       : int : 2
    EVENT_RIGHT_DOWN    : int : 3
    EVENT_RIGHT_UP      : int : 4
    EVENT_LEFT_DRAGGED  : int : 6
    EVENT_RIGHT_DRAGGED : int : 7
    EVENT_KEY_UP        : int : 11
    EVENT_OTHER_DOWN    : int : 25
    EVENT_OTHER_UP      : int : 26
    EVENT_OTHER_DRAGGED : int : 27

    /** NSDefaultRunLoopMode. */
    DEFAULT_MODE :: "kCFRunLoopDefaultMode"
    /** NSPasteboardTypeString. */
    PASTEBOARD_TEXT :: "public.utf8-plain-text"

    // ---- The application, and what its windows share

    /** Whether this is the program's first thread, the only one AppKit works on. */
    on_first_thread :: fn() -> bool {
        return pthread_main_np() != 0
    }

    /** The key a MacWindow's associated with its NSWindow and view by; for the application, its windows' order. */
    window_key :: fn() -> rawptr {
        return sel_registerName("hemera_window")
    }

    /** The key the application has the window with a passed capture by. */
    capture_key :: fn() -> rawptr {
        return sel_registerName("hemera_capture")
    }

    /** NSApp; null before a window's opened. */
    application :: fn() -> rawptr {
        class :: objc_getClass("NSApplication")
        return if class == null { null } else { send(class, "sharedApplication") }
    }

    /**
     * Give the open windows' NSWindows, an NSMutableArray from the bottom of their order to the top, hidden ones too;
     * one opened, shown or focused goes to the top, with those it owns above it.
     */
    ordered_windows :: fn() -> rawptr {
        app :: application()
        return if app == null { null } else { objc_getAssociatedObject(app, window_key()) }
    }

    /** How many windows are open. */
    window_count :: fn() -> int {
        windows :: ordered_windows()
        return if windows == null { 0 } else { give_int(windows, "count") }
    }

    /** The open window at a place in the order, 0 for the bottom; None past the top. */
    window_in_order :: fn(index : int) -> ptr[mut MacWindow]? {
        if index < 0 || index >= window_count() {
            return null
        }
        return record_of(send_int(ordered_windows(), "objectAtIndex:", index))
    }

    /** The MacWindow of an NSWindow or a view; None for null, or one that isn't of this package's, or is closed. */
    record_of :: fn(object : rawptr) -> ptr[mut MacWindow]? {
        if object == null {
            return null
        }
        found :: objc_getAssociatedObject(object, window_key())
        return if found == null { null } else { cast[ptr[mut MacWindow]](found) }
    }

    /** A Window's MacWindow; None when it has no native window. */
    record_of_window :: fn(window : ptr[Window]) -> ptr[mut MacWindow]? {
        return match window.native {
            case AppKit(handles) => record_of(handles.window)
            case _ => null
        }
    }

    /** The MacWindow of the window that owns those of a style; None for no owner, or one that's closed. */
    owner_of :: fn(style : Style) -> ptr[mut MacWindow]? {
        owner :: style.owner or_return null
        return record_of_window(owner)
    }

    /** Get the application ready for its first window: its classes, settings, and what it tells of. */
    start_application :: fn() {
        app :: application()
        if objc_getAssociatedObject(app, window_key()) != null {
            return void
        }
        make_classes()
        objc_setAssociatedObject(app, window_key(), send(objc_getClass("NSMutableArray"), "array"), ASSOCIATION_RETAIN)
        // A key held repeats, rather than offering its accents
        held :: message[SendObjects]()(
            objc_getClass("NSDictionary"),
            sel_registerName("dictionaryWithObject:forKey:"),
            message[SendBool]()(objc_getClass("NSNumber"), sel_registerName("numberWithBool:"), false),
            ns_string("ApplePressAndHoldEnabled")
        )
        _ = send_object(send(objc_getClass("NSUserDefaults"), "standardUserDefaults"), "registerDefaults:", held)
        listener :: send(send(objc_getClass("HemeraApplicationDelegate"), "alloc"), "init")
        if send(app, "delegate") == null {
            _ = send_object(app, "setDelegate:", listener)
        }
        // The listener's kept for as long as the program runs, as what it listens to is
        _ = message[SendObjects4]()(
            send(objc_getClass("NSNotificationCenter"), "defaultCenter"),
            sel_registerName("addObserver:selector:name:object:"),
            listener,
            sel_registerName("screensChanged:"),
            ns_string("NSApplicationDidChangeScreenParametersNotification"),
            null
        )
        _ = send(app, "finishLaunching")
    }

    /**
     * Have the program be one that shows windows: in the Dock with a menu bar for one that's on the taskbar or takes
     * the keys, and otherwise in neither, unless it is already.
     */
    show_application :: fn(in_dock : bool) {
        app :: application()
        policy :: give_int(app, "activationPolicy")
        if in_dock && policy != POLICY_REGULAR {
            _ = send_int(app, "setActivationPolicy:", POLICY_REGULAR)
        }
        else if policy == POLICY_PROHIBITED {
            _ = send_int(app, "setActivationPolicy:", POLICY_ACCESSORY)
        }
        if in_dock && send(app, "mainMenu") == null {
            make_menu(app)
        }
    }

    /** Make an object of a class whose initializer takes a title, an action, and a key with Command, for the menu. */
    menu_item :: fn(title : string, action #escaping : rawptr, key : string) -> rawptr {
        made :: message[SendObjects3]()(
            send(objc_getClass("NSMenuItem"), "alloc"),
            sel_registerName("initWithTitle:action:keyEquivalent:"),
            ns_string(title),
            action,
            ns_string(key)
        )
        return send(made, "autorelease")
    }

    /** Give the program the menu every Mac program has, to hide it and to quit, which asks its windows to close. */
    make_menu :: fn(app : rawptr) {
        name :: text_of_ns_string(
            send(send(objc_getClass("NSProcessInfo"), "processInfo"), "processName"),
            context.allocator
        )
            or_else ""
        hide_title :: joined("Hide ", name)
        quit_title :: joined("Quit ", name)
        bar :: send(send(send(objc_getClass("NSMenu"), "alloc"), "init"), "autorelease")
        first :: menu_item("", null, "")
        items :: send(send(send(objc_getClass("NSMenu"), "alloc"), "init"), "autorelease")
        _ = send_object(items, "addItem:", menu_item(hide_title, sel_registerName("hide:"), "h"))
        _ = send_object(items, "addItem:", menu_item(quit_title, sel_registerName("terminate:"), "q"))
        _ = send_object(bar, "addItem:", first)
        _ = send_object(first, "setSubmenu:", items)
        _ = send_object(app, "setMainMenu:", bar)
        for text in string.[name, hide_title, quit_title] {
            if text.count > 0 {
                runtime.free_array(bit_cast[u8[]](text), context.allocator)
            }
        }
    }

    /** Two texts, one after the other, from the context's allocator; "" when there's no memory. */
    joined :: fn(first : string, second : string) -> string {
        bytes, error :: runtime.new_array(u8, first.count + second.count, context.allocator)
        if error != null {
            return ""
        }
        for byte, i in string_bytes(first) {
            if i < bytes.count {
                bytes[i] = byte
            }
        }
        for byte, i in string_bytes(second) {
            if first.count + i < bytes.count {
                bytes[first.count + i] = byte
            }
        }
        return string_of_bytes(bytes)
    }

    // ---- Where things are

    /** An NSRect with its top left in place of its bottom left, y down from the primary screen's top; and back. */
    flipped :: fn(frame : Frame, primary_height : f64) -> Frame {
        return Frame.{
            x = frame.x,
            y = primary_height - (frame.y + frame.height),
            width = frame.width,
            height = frame.height,
        }
    }

    /** The height of the primary screen in points, which AppKit's places are from the bottom of; 0 for no screen. */
    primary_height :: fn() -> f64 {
        screens :: send(objc_getClass("NSScreen"), "screens")
        if give_int(screens, "count") == 0 {
            return 0
        }
        return give_frame(send_int(screens, "objectAtIndex:", 0), "frame").height
    }

    /** The screens, the primary first, in a new array from the context's allocator; empty when there's no memory. */
    list_screens :: fn() -> Screen[..] {
        made : Screen[..]
        screens :: send(objc_getClass("NSScreen"), "screens")
        height :: primary_height()
        for i in 0..<give_int(screens, "count") {
            screen :: send_int(screens, "objectAtIndex:", i)
            place :: flipped(give_frame(screen, "frame"), height)
            if runtime.array_try_add(
                &made,
                Screen.{
                    x = place.x,
                    y = place.y,
                    width = place.width,
                    height = place.height,
                    scale = give_double(screen, "backingScaleFactor"),
                }
            )
                != null {
                break
            }
        }
        return made
    }

    /** Convert a place in AppKit's points, y up, to the desktop's pixels. */
    desktop_pixels :: fn(place : Place) -> Point {
        screens := list_screens()
        defer runtime.array_free(&screens)
        return pixels_of(screens, place.x, primary_height() - place.y)
    }

    /** Convert a place in the desktop's pixels to AppKit's points, y up. */
    desktop_points :: fn(point : Point) -> Place {
        screens := list_screens()
        defer runtime.array_free(&screens)
        place :: points_of(screens, point)
        return Place.{x = place.x, y = primary_height() - place.y}
    }

    /** A window's drawing area, in AppKit's points. */
    content_of :: fn(handle : rawptr) -> Frame {
        return give_frame_of(handle, "contentRectForFrameRect:", give_frame(handle, "frame"))
    }

    /** A window's drawing area's top left, in the desktop's pixels. */
    origin_of :: fn(handle : rawptr) -> Point {
        content :: content_of(handle)
        return desktop_pixels(Place.{x = content.x, y = content.y + content.height})
    }

    /** A window's drawing area's size in pixels, at its display's scale. */
    pixel_size_of :: fn(handle : rawptr) -> Size {
        content :: content_of(handle)
        scale :: give_double(handle, "backingScaleFactor")
        return Size.{
            width = cast[u32](max(rounded(content.width * scale), 0)),
            height = cast[u32](max(rounded(content.height * scale), 0)),
        }
    }

    /** Put a window's drawing area at a rectangle, in AppKit's points, its frame going around it. */
    place_content :: fn(record : ptr[mut MacWindow], content : Frame) {
        window :: record.window
        was_moving :: window.moving
        window.moving = true
        frame :: give_frame_of(record.handle, "frameRectForContentRect:", content)
        _ = message[SendFrameBool]()(record.handle, sel_registerName("setFrame:display:"), frame, false)
        // AppKit has told of it already, or will; what it tells later isn't news
        note_place(record)
        note_size(record)
        window.moving = was_moving
    }

    /** Say a window Moved if it isn't where it was, unless the program's moving it. */
    note_place :: fn(record : ptr[mut MacWindow]) {
        window :: record.window
        place :: origin_of(record.handle)
        if place.x == window.position.x && place.y == window.position.y {
            return void
        }
        window.position = place
        if !window.moving {
            add_event(window, .Moved(place))
        }
    }

    /** Say a window's Resized if its size isn't what it was. */
    note_size :: fn(record : ptr[mut MacWindow]) {
        window :: record.window
        size :: pixel_size_of(record.handle)
        if size.width == 0 || size.height == 0 || size == window.size {
            return void
        }
        window.size = size
        add_event(window, .Resized(size))
    }

    // ---- Opening and closing

    /** The NSWindowStyleMask for a style. */
    style_mask :: fn(resizable : bool, style : Style) -> usize {
        if !style.decorated {
            return 0
        }
        return STYLE_TITLED | STYLE_CLOSABLE | STYLE_MINIATURIZABLE | (if resizable { STYLE_RESIZABLE } else { 0 })
    }

    /**
     * Open an NSWindow for a Window, on the program's first thread.
     *
     * @param window The Window, whose native handle, size, scale and place are set, and which AppKit's calls find.
     * @param options How it's opened.
     * @return Why it couldn't open; None once it's open.
     */
    system_open :: fn(window #escaping : ptr[mut Window], options : Options) -> WindowError? {
        if !on_first_thread() {
            return .System(ERROR_NOT_FIRST_THREAD)
        }
        if !load_appkit() {
            return .System(ERROR_APPKIT)
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        start_application()
        record, error :: runtime.new_aligned(MacWindow, align_of(MacWindow), window.allocator)
        if error is_some {
            return .OutOfMemory
        }
        window.resizable = options.resizable
        window.style = unowned(options.style)
        window.moving = true
        area := Frame.{width = cast[f64](max(options.width, 1)), height = cast[f64](max(options.height, 1))}
        match options.position {
            case Some(asked) => {
                place :: desktop_points(asked)
                area.x = place.x
                area.y = place.y - area.height
            }
            case None => {}
        }
        handle :: message[SendWindow]()(
            send(objc_getClass("HemeraWindow"), "alloc"),
            sel_registerName("initWithContentRect:styleMask:backing:defer:"),
            area,
            style_mask(options.resizable, options.style),
            BACKING_BUFFERED,
            false
        )
        if handle == null {
            runtime.free(record, window.allocator)
            window.moving = false
            return .System(ERROR_APPKIT)
        }
        // close is what releases it
        send_bool(handle, "setReleasedWhenClosed:", false)
        // NSWindowAnimationBehaviorNone, and NSWindowTabbingModeDisallowed
        _ = send_int(handle, "setAnimationBehavior:", 2)
        _ = send_int(handle, "setTabbingMode:", 2)
        view :: make_view(handle, area)
        record.window = window
        record.handle = handle
        record.view = view
        record.alpha = 1
        record.owner = owner_of(options.style)
        objc_setAssociatedObject(handle, window_key(), record, ASSOCIATION_ASSIGN)
        objc_setAssociatedObject(view, window_key(), record, ASSOCIATION_ASSIGN)
        _ = send_object(handle, "setDelegate:", handle)
        window.native = .AppKit(AppKitHandle.{window = handle, view = view})
        _ = send_object(ordered_windows(), "addObject:", handle)
        apply_style(record)
        system_set_title(window, options.title)
        if options.position is_some {
            // Now it's on its screen, whose scale the place was for
            place_content(record, area)
        }
        else {
            _ = send(handle, "center")
        }
        window.scale = cast[f32](give_double(handle, "backingScaleFactor"))
        window.size = pixel_size_of(handle)
        window.position = origin_of(handle)
        // What making it and placing it told isn't news
        runtime.array_reset(&window.events)
        window.returned = 0
        window.moving = false
        if options.visible {
            system_show(window, options.focus_on_show)
        }
        return null
    }

    /** Make a window's view, which has its events and a layer present draws in, and make it the window's content. */
    make_view :: fn(handle : rawptr, area : Frame) -> rawptr {
        bounds :: Frame.{width = area.width, height = area.height}
        view :: message[SendFrame]()(
            send(objc_getClass("HemeraView"), "alloc"),
            sel_registerName("initWithFrame:"),
            bounds
        )
        send_bool(view, "setWantsLayer:", true)
        // NSViewLayerContentsRedrawNever: the layer's contents are present's
        _ = send_int(view, "setLayerContentsRedrawPolicy:", 0)
        tracking :: message[SendTracking]()(
            send(objc_getClass("NSTrackingArea"), "alloc"),
            sel_registerName("initWithRect:options:owner:userInfo:"),
            bounds,
            TRACKING_OPTIONS,
            view,
            null
        )
        _ = send_object(view, "addTrackingArea:", tracking)
        _ = send(tracking, "release")
        _ = send_object(handle, "setContentView:", view)
        _ = send_object(handle, "makeFirstResponder:", view)
        // The window has it now
        _ = send(view, "release")
        return view
    }

    /**
     * Close a Window's NSWindow, after which AppKit's calls no longer find the Window.
     *
     * @param window The Window.
     */
    system_close :: fn(window : ptr[mut Window]) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        handle :: record.handle
        for i in 0..<window_count() {
            match window_in_order(i) {
                case Some(other) => {
                    if other.owner == record {
                        other.owner = null
                    }
                }
                case None => {}
            }
        }
        if captured() == handle {
            set_captured(null)
        }
        objc_setAssociatedObject(handle, window_key(), null, ASSOCIATION_ASSIGN)
        objc_setAssociatedObject(record.view, window_key(), null, ASSOCIATION_ASSIGN)
        _ = send_object(handle, "setDelegate:", null)
        _ = send_object(ordered_windows(), "removeObject:", handle)
        window.native = .None
        runtime.free(record, window.allocator)
        _ = send_object(handle, "orderOut:", null)
        _ = send(handle, "close")
        _ = send(handle, "release")
    }

    // ---- Events

    /** Take the application's next event, without waiting; null for none. */
    next_event :: fn(app : rawptr) -> rawptr {
        return message[SendNextEvent]()(
            app,
            sel_registerName("nextEventMatchingMask:untilDate:inMode:dequeue:"),
            0xFFFF_FFFF_FFFF_FFFF,
            null,
            ns_string(DEFAULT_MODE),
            true
        )
    }

    /**
     * Handle every event waiting for the program, which adds them to their windows'.
     *
     * @param window The window being read; the program's others' are handled too.
     */
    system_pump :: fn(window : ptr[mut Window]) {
        if record_of_window(window) is_none {
            return void
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        app :: application()
        loop {
            event :: next_event(app)
            if event == null {
                break
            }
            dispatch(app, event)
        }
    }

    /** Hand an event to AppKit, or to where AppKit wouldn't. */
    dispatch :: fn(app : rawptr, event #escaping : rawptr) {
        type :: give_int(event, "type")
        if type == EVENT_KEY_UP && (cast[usize](give_int(event, "modifierFlags")) & FLAG_COMMAND) != 0 {
            // NSApplication keeps a key coming up while Command's held to itself
            _ = send_object(send(event, "window"), "sendEvent:", event)
            return void
        }
        held :: type == EVENT_LEFT_DRAGGED
            || type == EVENT_RIGHT_DRAGGED
            || type == EVENT_OTHER_DRAGGED
            || type == EVENT_LEFT_UP
            || type == EVENT_RIGHT_UP
            || type == EVENT_OTHER_UP
        if held {
            // A passed capture: AppKit still has them for the window the button went down in, which may be closed
            match record_of(captured()) {
                case Some(record) => {
                    pointer_event(record, event)
                    if record.window.buttons_held == 0 {
                        set_captured(null)
                    }
                    return void
                }
                case None => {}
            }
        }
        _ = send_object(app, "sendEvent:", event)
        if type == EVENT_LEFT_DOWN || type == EVENT_RIGHT_DOWN || type == EVENT_OTHER_DOWN {
            // A click brings a window in front of those it owns, whether or not it had the keys
            match record_of(send(event, "window")) {
                case Some(record) => stack_owned(record)
                case None => {}
            }
        }
    }

    /** Wait until an event comes for the program, and leave it there. */
    system_wait :: fn() {
        app :: application()
        if app == null {
            return void
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        _ = message[SendNextEvent]()(
            app,
            sel_registerName("nextEventMatchingMask:untilDate:inMode:dequeue:"),
            0xFFFF_FFFF_FFFF_FFFF,
            send(objc_getClass("NSDate"), "distantFuture"),
            ns_string(DEFAULT_MODE),
            false
        )
    }

    /** The NSWindow a pointer's capture was passed to; null for none. */
    captured :: fn() -> rawptr {
        app :: application()
        return if app == null { null } else { objc_getAssociatedObject(app, capture_key()) }
    }

    /** Pass the pointer's capture to an NSWindow, or null for none. */
    set_captured :: fn(handle #escaping : rawptr) {
        objc_setAssociatedObject(application(), capture_key(), handle, ASSOCIATION_ASSIGN)
    }

    /**
     * Pass the pointer's capture: a button held in a Window is the other's, as if it had gone down there.
     *
     * @param from The Window that may have the capture.
     * @param to The Window to have it.
     * @return Whether it was passed.
     */
    system_pass_pointer_capture :: fn(from : ptr[mut Window], to : ptr[mut Window]) -> bool {
        target :: record_of_window(to) or_return false
        if from == to || record_of_window(from) is_none || from.buttons_held == 0 {
            return false
        }
        to.buttons_held |= from.buttons_held
        from.buttons_held = 0
        set_captured(target.handle)
        return true
    }

    // ---- Drawing

    // SPEC: CoreGraphics' CGImage.h, CGDataProvider.h and CGColorSpace.h
    CGColorSpaceCreateDeviceRGB            :: alias fn() -> rawptr #calling_convention(.c) #no_context
    CGDataProviderCreateWithCFData         :: alias fn(data : rawptr) -> rawptr #calling_convention(.c) #no_context
    CGImageCreate                          :: alias fn(
        width : usize,
        height : usize,
        bits_per_component : usize,
        bits_per_pixel : usize,
        bytes_per_row : usize,
        space : rawptr,
        info : u32,
        provider : rawptr,
        decode : rawptr,
        interpolate : bool,
        intent : i32
    ) -> rawptr #calling_convention(.c) #no_context
    CFRelease                              :: alias fn(object : rawptr) #calling_convention(.c) #no_context
    CGWarpMouseCursorPosition              :: alias fn(place : Place) -> i32 #calling_convention(.c) #no_context
    CGAssociateMouseAndMouseCursorPosition :: alias fn(connected : bool) -> i32 #calling_convention(.c) #no_context
    /** Blue, green, red, then a byte that's ignored: kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little. */
    PIXELS_BGRX : u32 : 6 | (2 << 12)

    /**
     * Show pixels in a window's drawing area: as an image of exactly its size, black where there are none, that's its
     * view's layer's contents.
     *
     * @param window The Window; with no native window, nothing's drawn.
     * @param pixels At least stride × height bytes, as present checked.
     * @param width Columns drawn.
     * @param height Rows drawn.
     * @param stride Bytes from a row to the next.
     * @return Whether they're shown: false when there isn't the memory.
     */
    system_present :: fn(window : ptr[mut Window], pixels : u8[], width : u32, height : u32, stride : usize) -> bool {
        record :: record_of_window(window) or_return false
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        across :: cast[usize](window.size.width)
        down :: cast[usize](window.size.height)
        // Zeroed, so black
        data :: send_int(objc_getClass("NSMutableData"), "dataWithLength:", cast[int](across * down * 4))
        if data == null || across == 0 || down == 0 {
            return false
        }
        into :: view_of(cast[ptr[mut u8]](send(data, "mutableBytes")), across * down * 4)
        row :: min(across, cast[usize](width)) * 4
        for y in cast[usize](0)..<min(down, cast[usize](height)) {
            to :: y * across * 4
            from :: y * stride
            if to > into.count || from > pixels.count {
                break
            }
            line :: into[to..<into.count]
            drawn :: pixels[from..<pixels.count]
            intrinsics.mem_copy(cast[mut rawptr](line.data), drawn.data, min(row, min(line.count, drawn.count)))
        }
        image :: image_of(data, across, down)
        if image == null {
            return false
        }
        _ = send_object(send(record.view, "layer"), "setContents:", image)
        cast[CFRelease](appkit_function("CFRelease"))(image)
        /*
         * Shown now, rather than when the run loop next ends a turn, which a program drawing each frame may not have it
         * do
         */
        _ = send(objc_getClass("CATransaction"), "flush")
        return true
    }

    /** A CGImage of an NSData's pixels, for CFRelease; null when it can't be made. */
    image_of :: fn(data : rawptr, width : usize, height : usize) -> rawptr {
        release :: cast[CFRelease](appkit_function("CFRelease"))
        space :: cast[CGColorSpaceCreateDeviceRGB](appkit_function("CGColorSpaceCreateDeviceRGB"))()
        provider :: cast[CGDataProviderCreateWithCFData](appkit_function("CGDataProviderCreateWithCFData"))(data)
        if space == null || provider == null {
            return null
        }
        image :: cast[CGImageCreate](appkit_function(
            "CGImageCreate"
        ))(width, height, 8, 32, width * 4, space, PIXELS_BGRX, provider, null, false, 0)
        release(provider)
        release(space)
        return image
    }

    // ---- A program's own windows

    /** Where a Window's drawing area is; while it's minimized, where it was. */
    system_screen_position :: fn(window : ptr[Window]) -> Point {
        if window.minimized {
            return window.position
        }
        record :: record_of_window(window) or_return window.position
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        return origin_of(record.handle)
    }

    /** Move a Window so its drawing area's top left is at a place, in the desktop's pixels, without a Moved for it. */
    system_set_screen_position :: fn(window : ptr[mut Window], point : Point) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        area := content_of(record.handle)
        place :: desktop_points(point)
        area.x = place.x
        area.y = place.y - area.height
        place_content(record, area)
    }

    /** Resize a Window's drawing area, its top left staying. */
    system_set_size :: fn(window : ptr[mut Window], size : Size) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        area := content_of(record.handle)
        scale :: give_double(record.handle, "backingScaleFactor")
        top :: area.y + area.height
        area.width = cast[f64](size.width) / scale
        area.height = cast[f64](size.height) / scale
        area.y = top - area.height
        place_content(record, area)
    }

    /** Set a Window's title; one there's no memory to convert leaves it as it was. */
    system_set_title :: fn(window : ptr[mut Window], title : string) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        converted :: ns_string(title)
        if converted != null {
            _ = send_object(record.handle, "setTitle:", converted)
        }
    }

    /** Whether a window's to stay above those that aren't, by its own style or an owner's, which it's always above. */
    is_topmost :: fn(record : ptr[MacWindow]) -> bool {
        if record.window.style.topmost {
            return true
        }
        owner :: record.owner or_return false
        return is_topmost(owner)
    }

    /** Give a window what its Window's style says, but its frame. */
    apply_style :: fn(record : ptr[mut MacWindow]) {
        style :: record.window.style
        handle :: record.handle
        _ = send_int(handle, "setLevel:", if is_topmost(record) { LEVEL_FLOATING } else { LEVEL_NORMAL })
        send_bool(handle, "setIgnoresMouseEvents:", style.pass_through || record.alpha == 0)
        send_bool(handle, "setExcludedFromWindowsMenu:", !style.taskbar)
        _ = send_int(handle, "setCollectionBehavior:", if style.taskbar { 0 } else { BEHAVIOR_IGNORES_CYCLE })
        // Windows it owns are above it, so as high
        for i in 0..<window_count() {
            match window_in_order(i) {
                case Some(other) => {
                    if other.owner == record {
                        apply_style(other)
                    }
                }
                case None => {}
            }
        }
    }

    /**
     * Change how a Window looks and where it stands, its drawing area staying where it is.
     *
     * @param window The Window, whose style is still the old one.
     * @param style The new style.
     */
    system_set_style :: fn(window : ptr[mut Window], style : Style) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        reframed :: style.decorated != window.style.decorated
        window.style = unowned(style)
        record.owner = owner_of(style)
        if reframed {
            area :: content_of(record.handle)
            was_moving :: window.moving
            window.moving = true
            _ = send_int(record.handle, "setStyleMask:", cast[int](style_mask(window.resizable, style)))
            place_content(record, area)
            window.moving = was_moving
            // Another frame may leave the view without the keys
            _ = send_object(record.handle, "makeFirstResponder:", record.view)
        }
        apply_style(record)
        match record.owner {
            case Some(owner) => {
                raise(record)
                stack_owned(owner)
            }
            case None => {}
        }
    }

    /** Whether a window's shown, minimized or not. */
    is_shown :: fn(record : ptr[MacWindow]) -> bool {
        return give_bool(record.handle, "isVisible") || give_bool(record.handle, "isMiniaturized")
    }

    /** Put a window at the top of the order this package keeps, then those it owns above it, in the order they were. */
    raise :: fn(record : ptr[mut MacWindow]) {
        windows :: ordered_windows()
        // The order has the only other retain of it once it's closing, so not let go of between
        _ = send(record.handle, "retain")
        _ = send_object(windows, "removeObject:", record.handle)
        _ = send_object(windows, "addObject:", record.handle)
        _ = send(record.handle, "release")
        owned :: owned_by(record)
        for i in 0..<give_int(owned, "count") {
            match record_of(send_int(owned, "objectAtIndex:", i)) {
                case Some(other) => raise(other)
                case None => {}
            }
        }
    }

    /** The NSWindows a window owns, an NSArray in their order, bottom first. */
    owned_by :: fn(record : ptr[mut MacWindow]) -> rawptr {
        owned :: send(objc_getClass("NSMutableArray"), "array")
        for i in 0..<window_count() {
            match window_in_order(i) {
                case Some(other) => {
                    if other.owner == record {
                        _ = send_object(owned, "addObject:", other.handle)
                    }
                }
                case None => {}
            }
        }
        return owned
    }

    /** Put the shown windows a window owns just above it on the desktop, in their order, and theirs above them. */
    stack_owned :: fn(record : ptr[mut MacWindow]) {
        owned :: owned_by(record)
        number :: give_int(record.handle, "windowNumber")
        // Each goes just above it, below the one before, so the top one first
        count :: give_int(owned, "count")
        for i in 0..<count {
            match record_of(send_int(owned, "objectAtIndex:", count - 1 - i)) {
                case Some(other) => {
                    if give_bool(other.handle, "isVisible") {
                        _ = message[SendInts]()(
                            other.handle,
                            sel_registerName("orderWindow:relativeTo:"),
                            ORDER_ABOVE,
                            number
                        )
                        stack_owned(other)
                    }
                }
                case None => {}
            }
        }
    }

    /** Bring a window to the front and ask for the keys for it, its owner coming up just below it. */
    bring_to_front :: fn(record : ptr[mut MacWindow]) {
        match record.owner {
            case Some(owner) => {
                if is_shown(owner) {
                    raise(owner)
                    _ = send(owner.handle, "orderFrontRegardless")
                }
            }
            case None => {}
        }
        raise(record)
        record.taking_keys = true
        send_bool(application(), "activateIgnoringOtherApps:", true)
        _ = send_object(record.handle, "makeKeyAndOrderFront:", null)
        record.taking_keys = false
        stack_owned(record)
    }

    /**
     * Show a Window above the program's others but the topmost, giving it the keys or not.
     *
     * @param window The Window; one already shown stays as it is.
     * @param focus Whether it's given the keys.
     */
    system_show :: fn(window : ptr[mut Window], focus : bool) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        if is_shown(record) {
            return void
        }
        record.hidden_with_owner = false
        show_application(focus || window.style.taskbar)
        if focus {
            bring_to_front(record)
            return void
        }
        raise(record)
        _ = send(record.handle, "orderFrontRegardless")
        stack_owned(record)
    }

    /** Hide a Window. */
    system_hide :: fn(window : ptr[mut Window]) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        record.hidden_with_owner = false
        _ = send_object(record.handle, "orderOut:", null)
    }

    /** Bring a Window to the front and give it the keys: whether it has them now. */
    system_focus :: fn(window : ptr[mut Window]) -> bool {
        record :: record_of_window(window) or_return false
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        if !give_bool(record.handle, "isVisible") {
            return false
        }
        show_application(true)
        bring_to_front(record)
        return system_is_foreground(window) && window.focused
    }

    /** Whether a Window's the one keys go to: the program's key window, with the program in front. */
    system_is_foreground :: fn(window : ptr[Window]) -> bool {
        record :: record_of_window(window) or_return false
        return give_bool(application(), "isActive") && give_bool(record.handle, "isKeyWindow")
    }

    /** Make a Window see-through; at 0, the pointer goes through it. */
    system_set_alpha :: fn(window : ptr[mut Window], alpha : f32) {
        record :: record_of_window(window) or_return void
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        step :: cast[u8](alpha * 255 + 0.5)
        record.alpha = cast[f32](step) / 255
        _ = message[SendDouble]()(record.handle, sel_registerName("setAlphaValue:"), cast[f64](step) / 255)
        send_bool(record.handle, "setIgnoresMouseEvents:", window.style.pass_through || step == 0)
    }

    /**
     * List the displays, the primary first.
     *
     * @param allocator Where the list comes from.
     * @return The displays, native their NSScreen; empty, with no memory, when allocating failed, from another thread
     *     than the first, or with none.
     */
    system_monitors :: fn(allocator : runtime.Allocator) -> Monitor[..] {
        found : Monitor[..]
        runtime.resizable(&found).allocator = allocator
        if !on_first_thread() || !load_appkit() {
            return found
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        // Which the screens are only known to
        _ = application()
        screens := list_screens()
        defer runtime.array_free(&screens)
        height :: primary_height()
        listed :: send(objc_getClass("NSScreen"), "screens")
        largest :: largest_scale(screens)
        for screen, i in screens {
            native :: send_int(listed, "objectAtIndex:", cast[int](i))
            work :: flipped(give_frame(native, "visibleFrame"), height)
            left :: rounded(screen.x * largest)
            top :: rounded(screen.y * largest)
            made :: Monitor.{
                position = Point.{x = left, y = top},
                size = Size.{
                    width = cast[u32](max(rounded(screen.width * screen.scale), 0)),
                    height = cast[u32](max(rounded(screen.height * screen.scale), 0)),
                },
                work_position = Point.{
                    x = left + rounded((work.x - screen.x) * screen.scale),
                    y = top + rounded((work.y - screen.y) * screen.scale),
                },
                work_size = Size.{
                    width = cast[u32](max(rounded(work.width * screen.scale), 0)),
                    height = cast[u32](max(rounded(work.height * screen.scale), 0)),
                },
                scale = cast[f32](screen.scale),
                primary = i == 0,
                native = native,
            }
            if runtime.array_try_add(&found, made) != null {
                runtime.array_free(&found)
                none : Monitor[..]
                return none
            }
        }
        return found
    }

    /** Where the pointer is on the desktop; None from another thread than the first. */
    system_screen_pointer_position :: fn() -> Point? {
        if !on_first_thread() || !load_appkit() {
            return null
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        _ = application()
        return desktop_pixels(give_place(objc_getClass("NSEvent"), "mouseLocation"))
    }

    /**
     * Find the program's window under a place, by asking the system for what's there, and below each window of the
     * program's that the pointer goes through.
     */
    system_window_at :: fn(point : Point) -> ptr[mut Window]? {
        if window_count() == 0 {
            return null
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        place :: desktop_points(point)
        below := 0
        // Each window's passed once at most
        for each in 0..<window_count() + 1 {
            below = message[SendPlaceInt]()(
                objc_getClass("NSWindow"),
                sel_registerName("windowNumberAtPoint:belowWindowWithWindowNumber:"),
                place,
                below
            )
            if below <= 0 {
                return null
            }
            record :: record_of(send_int(application(), "windowWithWindowNumber:", below)) or_return null
            if !record.window.style.pass_through && record.alpha > 0 {
                return record.window
            }
        }
        return null
    }

    /**
     * Find the program's window under a place as a SimulatedPointer has it: the topmost ones first, then the others,
     * each from the top of the order down, hidden or not, past those the pointer goes through and minimized ones.
     */
    system_simulated_window_at :: fn(point : Point) -> ptr[mut Window]? {
        if window_count() == 0 {
            return null
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        for topmost in bool.[true, false] {
            count :: window_count()
            for i in 0..<count {
                record :: window_in_order(count - 1 - i) or_continue
                window :: record.window
                if is_topmost(record) != topmost || window.style.pass_through || record.alpha == 0 || window.minimized {
                    continue
                }
                origin :: origin_of(record.handle)
                // In i64, so a window at the desktop's far edge doesn't overflow
                x :: cast[i64](point.x) - cast[i64](origin.x)
                y :: cast[i64](point.y) - cast[i64](origin.y)
                if x >= 0 && y >= 0 && x < cast[i64](window.size.width) && y < cast[i64](window.size.height) {
                    return window
                }
            }
        }
        return null
    }

    // ---- The pointer

    // SPEC: a GIF of one transparent pixel
    CLEAR_IMAGE :: u8.[
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF,
        0xFF, 0x21, 0xF9, 0x04, 0x01, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00,
        0x00, 0x02, 0x01, 0x44, 0x00, 0x3B
    ]

    /**
     * Give the NSCursor for a shape: AppKit's own, or for the shapes it has but doesn't declare, those it uses itself
     * if they're there, and an arrow if not.
     */
    cursor_for :: fn(shape : PointerShape) -> rawptr {
        class :: objc_getClass("NSCursor")
        if shape == .Hidden {
            data :: message[SendBytes]()(
                objc_getClass("NSData"),
                sel_registerName("dataWithBytes:length:"),
                &CLEAR_IMAGE[0],
                CLEAR_IMAGE.count
            )
            image :: send(send_object(send(objc_getClass("NSImage"), "alloc"), "initWithData:", data), "autorelease")
            made :: message[SendObjectPlace]()(
                send(class, "alloc"),
                sel_registerName("initWithImage:hotSpot:"),
                image,
                Place.{}
            )
            return send(made, "autorelease")
        }
        name : cstring = match shape {
            case .Text => "IBeamCursor"
            case .ResizeAll => "closedHandCursor"
            case .ResizeNS => "resizeUpDownCursor"
            case .ResizeEW => "resizeLeftRightCursor"
            case .ResizeNESW => "_windowResizeNorthEastSouthWestCursor"
            case .ResizeNWSE => "_windowResizeNorthWestSouthEastCursor"
            case .Hand => "pointingHandCursor"
            case .Wait, .Progress => "busyButClickableCursor"
            case .NotAllowed => "operationNotAllowedCursor"
            case .Arrow, .Hidden => "arrowCursor"
        }
        return send(class, if responds(class, name) { name } else { "arrowCursor" })
    }

    /** Show a Window's pointer shape now if the pointer's over it or captured by it, and whenever it comes back. */
    system_set_pointer_shape :: fn(window : ptr[mut Window]) {
        record :: record_of_window(window) or_return void
        if record.shape == window.pointer_shape {
            return void
        }
        record.shape = window.pointer_shape
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        // Which asks the view for its cursor again
        _ = send_object(record.handle, "invalidateCursorRectsForView:", record.view)
        if window.pointer_inside || window.buttons_held != 0 {
            _ = send(cursor_for(record.shape), "set")
        }
    }

    /** Move the pointer to a place in a Window's drawing area: whether the system let it. */
    system_set_pointer_position :: fn(window : ptr[mut Window], point : Point) -> bool {
        record :: record_of_window(window) or_return false
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        warp :: appkit_function("CGWarpMouseCursorPosition")
        associate :: appkit_function("CGAssociateMouseAndMouseCursorPosition")
        if warp == null || associate == null {
            return false
        }
        content :: content_of(record.handle)
        scale :: give_double(record.handle, "backingScaleFactor")
        place :: Place.{
            x = content.x + cast[f64](point.x) / scale,
            y = primary_height() - (content.y + content.height) + cast[f64](point.y) / scale,
        }
        moved :: cast[CGWarpMouseCursorPosition](warp)(place) == 0
        // Or the mouse does nothing for a quarter of a second after
        _ = cast[CGAssociateMouseAndMouseCursorPosition](associate)(true)
        return moved
    }

    // ---- The clipboard

    /** The desktop's clipboard, NSPasteboard's general one; null from another thread than the first. */
    general_pasteboard :: fn() -> rawptr {
        if !on_first_thread() || !load_appkit() {
            return null
        }
        return send(objc_getClass("NSPasteboard"), "generalPasteboard")
    }

    /** The text on a pasteboard, as clipboard_text gives it; None for null. */
    pasteboard_text :: fn(pasteboard : rawptr, allocator : runtime.Allocator) -> string? {
        if pasteboard == null {
            return null
        }
        return text_of_ns_string(send_object(pasteboard, "stringForType:", ns_string(PASTEBOARD_TEXT)), allocator)
    }

    /** Put text on a pasteboard in place of what's there: whether it is. */
    set_pasteboard_text :: fn(pasteboard : rawptr, text : string) -> bool {
        converted :: ns_string(text)
        if pasteboard == null || converted == null {
            return false
        }
        _ = send(pasteboard, "clearContents")
        return message[GiveBoolOfTwo]()(
            pasteboard,
            sel_registerName("setString:forType:"),
            converted,
            ns_string(PASTEBOARD_TEXT)
        )
    }

    /** The clipboard's text. */
    system_clipboard_text :: fn(allocator : runtime.Allocator) -> string? {
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        return pasteboard_text(general_pasteboard(), allocator)
    }

    /** Put text on the clipboard: whether it's there. */
    system_set_clipboard_text :: fn(text : string) -> bool {
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        return set_pasteboard_text(general_pasteboard(), text)
    }
}
