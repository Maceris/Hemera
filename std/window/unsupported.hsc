package window

/*
 * Systems without a backend yet: opening a window fails with Unsupported, so nothing else is reached.
 */
#if OS != .Windows {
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
}
