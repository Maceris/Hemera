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
}
