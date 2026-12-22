package window

/*
 * The desktop's clipboard, text only: what the user copies in one program and pastes in another. It's the whole
 * desktop's, not a window's, and needs no window open. Each system's file gives system_clipboard_text and
 * system_set_clipboard_text.
 */

/**
 * Give the clipboard's text.
 *
 * @param allocator Where the text comes from.
 * @return The text, UTF-8, in new memory from allocator that the caller frees (std:strings' free_string), with its
 *     lines ended as the program that copied it ended them, on Windows often with \r\n; what isn't Unicode in it
 *     becomes U+FFFD. None when the clipboard holds no text (nothing, or a picture), another program keeps it from
 *     being read or, on Linux, doesn't answer in 2 seconds, there's no memory for it, or std/window has no backend on
 *     the system. On a Mac, None too from any thread but the program's first.
 */
clipboard_text :: fn(allocator := context.allocator) -> string? {
    return system_clipboard_text(allocator)
}

/**
 * Put text on the clipboard, in place of whatever's there. It stays after the program ends.
 *
 * On Linux the text stays in the program, which gives it to others as they paste it, while it reads a window's events:
 * so one that copies must go on polling, and one that has no window open, or closes its last one, hands the text to
 * the desktop's clipboard manager. Desktops like GNOME and KDE have one; without, the text goes with the program.
 *
 * @param text The text, UTF-8, copied; "" puts an empty text there. Its lines are left as they are. On Windows it ends
 *     at its first zero byte, if it has one, since that's how other programs read it.
 * @return Whether it's there: false, when another program keeps the clipboard from being changed, there's no memory for
 *     it, or std/window has no backend on the system, on a Mac from any thread but the program's first, and on Linux
 *     with no window open on this thread and no clipboard manager. The clipboard may have been emptied then.
 */
set_clipboard_text :: fn(text : string) -> bool {
    return system_set_clipboard_text(text)
}
