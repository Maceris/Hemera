package window

/*
 * Systems without a backend yet: opening a window fails with Unsupported, so nothing taking a window is reached; the
 * rest find no displays, pointer or window. Events posted to a Window made otherwise are its own, in std's queue, so
 * its poll_events gives them, and a SimulatedPointer's position is given as on any system.
 */
#if OS != .Windows && OS != .Mac && OS != .Linux {
    import runtime from "base:runtime"

    /**
     * Fail to open a window, as there's no backend here.
     *
     * @param window The Window, left as it is.
     * @param options How it would open, which isn't looked at.
     * @return Always Unsupported.
     */
    system_open :: fn(window #escaping : ptr[mut Window], options : Options) -> WindowError? {
        _ = window
        _ = options
        return .Unsupported
    }

    /** Nothing to close, as nothing opened. */
    system_close :: fn(window : ptr[mut Window]) {
        _ = window
    }

    /** Nothing to pump, as nothing opened. */
    system_pump :: fn(window : ptr[mut Window]) {
        _ = window
    }

    /** No clipboard to read here: always None, with nothing allocated. */
    system_clipboard_text :: fn(allocator : runtime.Allocator) -> string? {
        _ = allocator
        return null
    }

    /** No clipboard to change here: always false. */
    system_set_clipboard_text :: fn(text : string) -> bool {
        _ = text
        return false
    }

    /** Nothing to wait for, as nothing opened. */
    system_wait :: fn() {}

    /**
     * Show nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param pixels What would be shown, which isn't read.
     * @param width Its width in pixels, which isn't looked at.
     * @param height Its height in rows, which isn't looked at.
     * @param stride Its bytes from a row to the next, which aren't looked at.
     * @return Always false.
     */
    system_present :: fn(window : ptr[mut Window], pixels : u8[], width : u32, height : u32, stride : usize) -> bool {
        _ = window
        _ = pixels
        _ = width
        _ = height
        _ = stride
        return false
    }

    /**
     * Show no shape, as nothing opened.
     *
     * @param window The Window, whose pointer_shape isn't looked at.
     */
    system_set_pointer_shape :: fn(window : ptr[mut Window]) {
        _ = window
    }

    /**
     * Move nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param point Where the pointer would go, which isn't looked at.
     * @return Always false.
     */
    system_set_pointer_position :: fn(window : ptr[mut Window], point : Point) -> bool {
        _ = window
        _ = point
        return false
    }

    /**
     * Pass no capture, as nothing opened to have it.
     *
     * @param from The Window that would have it, left as it is.
     * @param to The Window that would get it, left as it is.
     * @return Always false.
     */
    system_pass_pointer_capture :: fn(from : ptr[mut Window], to : ptr[mut Window]) -> bool {
        _ = from
        _ = to
        return false
    }

    /**
     * Give no place, as nothing opened.
     *
     * @param window The Window, whose position is given as it is.
     * @return Its position field.
     */
    system_screen_position :: fn(window : ptr[Window]) -> Point {
        return window.position
    }

    /**
     * Move nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param point Where it would go, which isn't looked at.
     */
    system_set_screen_position :: fn(window : ptr[mut Window], point : Point) {
        _ = window
        _ = point
    }

    /**
     * Resize nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param size Its size to be, which isn't looked at.
     */
    system_set_size :: fn(window : ptr[mut Window], size : Size) {
        _ = window
        _ = size
    }

    /**
     * Title nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param title The title, which isn't read.
     */
    system_set_title :: fn(window : ptr[mut Window], title : string) {
        _ = window
        _ = title
    }

    /**
     * Restyle nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param style The style, which isn't looked at.
     */
    system_set_style :: fn(window : ptr[mut Window], style : Style) {
        _ = window
        _ = style
    }

    /**
     * Show nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param focus Whether it would be focused, which isn't looked at.
     */
    system_show :: fn(window : ptr[mut Window], focus : bool) {
        _ = window
        _ = focus
    }

    /**
     * Hide nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     */
    system_hide :: fn(window : ptr[mut Window]) {
        _ = window
    }

    /**
     * Focus nothing, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @return Always false.
     */
    system_focus :: fn(window : ptr[mut Window]) -> bool {
        _ = window
        return false
    }

    /**
     * Tell no window's in front, as nothing opened.
     *
     * @param window The Window, which isn't looked at.
     * @return Always false.
     */
    system_is_foreground :: fn(window : ptr[Window]) -> bool {
        _ = window
        return false
    }

    /**
     * Make nothing see-through, as nothing opened.
     *
     * @param window The Window, left as it is.
     * @param alpha How opaque, which isn't looked at.
     */
    system_set_alpha :: fn(window : ptr[mut Window], alpha : f32) {
        _ = window
        _ = alpha
    }

    /**
     * List no displays, as there's no backend to find them.
     *
     * @param allocator Where the list would come from, which isn't used.
     * @return An empty array, with no memory.
     */
    system_monitors :: fn(allocator : runtime.Allocator) -> Monitor[..] {
        _ = allocator
        none : Monitor[..]
        return none
    }

    /**
     * Give no pointer position, as there's no backend to ask.
     *
     * @return Always None.
     */
    system_screen_pointer_position :: fn() -> Point? {
        return null
    }

    /**
     * Find no window, as none opened.
     *
     * @param point The place, which isn't looked at.
     * @return Always None.
     */
    system_window_at :: fn(point : Point) -> ptr[mut Window]? {
        _ = point
        return null
    }

    /**
     * Find no window for a SimulatedPointer, as none opened.
     *
     * @param point The place, which isn't looked at.
     * @return Always None.
     */
    system_simulated_window_at :: fn(point : Point) -> ptr[mut Window]? {
        _ = point
        return null
    }
}
