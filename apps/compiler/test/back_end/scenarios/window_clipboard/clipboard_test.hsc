/*
 * std/window's clipboard: text put there comes back, empty, long, and of characters outside the first plane among it,
 * and what another program put there is read. On Windows the test runs in a window station of its own, which has a
 * clipboard of its own, so the user's is left alone.
 */

package clipboard_test

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import window from "std:window"

USER32 :: #library("user32")
KERNEL32 :: #library("kernel32")

CreateWindowStationW #foreign(USER32) : fn(name : rawptr, flags : u32, access : u32, security : rawptr) -> rawptr : ---
SetProcessWindowStation #foreign(USER32) : fn(station : rawptr) -> i32 : ---
OpenClipboard #foreign(USER32)           : fn(owner : rawptr) -> i32   : ---
CloseClipboard #foreign(USER32)          : fn() -> i32                 : ---
EmptyClipboard #foreign(USER32)          : fn() -> i32                 : ---
SetClipboardData #foreign(USER32) : fn(format : u32, memory #escaping : rawptr) -> rawptr : ---
GlobalAlloc #foreign(KERNEL32) : fn(flags : u32, size : usize) -> rawptr : ---

/** Everything a program may do with a window station (WINSTA_ALL_ACCESS). */
WINSTA_ALL_ACCESS : u32 : 0x37F
/** Text in the system's 8-bit code page (CF_TEXT), which Windows gives as Unicode too. */
CF_TEXT : u32 : 1
/** A picture (CF_DIB). */
CF_DIB : u32 : 8

/** Put bytes on the clipboard in a format, as another program would, in memory of exactly their size (GMEM_FIXED). */
put_bytes :: fn(format : u32, bytes : u8[]) -> bool {
    memory :: GlobalAlloc(0, bytes.count)
    if memory == null || OpenClipboard(null) == 0 {
        return false
    }
    into :: view_of(cast[ptr[mut u8]](memory), bytes.count)
    for byte, i in bytes {
        if i < into.count {
            into[i] = byte
        }
    }
    _ = EmptyClipboard()
    put :: SetClipboardData(format, memory) != null
    _ = CloseClipboard()
    return put
}

/** Expect the clipboard to have a text, or none. */
expect_text :: fn(t : ptr[mut testing.T], expected : string?, message : string, location := #caller_location) {
    got :: window.clipboard_text()
    testing.expect_eq(t, got, expected, message, location)
    match got {
        case Some(text) => strings.free_string(text)
        case None => {}
    }
}

keeps_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    station :: CreateWindowStationW(null, 0, WINSTA_ALL_ACCESS, null)
    testing.require(t, station != null && SetProcessWindowStation(station) != 0, "a clipboard of the test's own")?
    if OpenClipboard(null) == 0 {
        return testing.skip(t, "Windows won't let this process open a clipboard, as in a job without clipboard access")
    }
    _ = CloseClipboard()
    expect_text(t, null, "nothing there to begin with")
    for text in string.["Hello", "", "caf\u{E9} \u{1F3B2}\r\ntwo\tlines", "one"] {
        testing.expect(t, window.set_clipboard_text(text), "put there")
        expect_text(t, text, "and back")
        expect_text(t, text, "as often as it's asked for")
    }
    long : u8[..]
    defer array_free(&long)
    for each in 0..<100_000 {
        array_add(&long, cast[u8]('a') + cast[u8](each % 26))
    }
    testing.expect(t, window.set_clipboard_text(string_of_bytes(long)), "a long one")
    expect_text(t, string_of_bytes(long), "all of it")
    testing.expect(t, window.set_clipboard_text("a\u{0}b"), "one with a zero byte")
    expect_text(t, "a", "ends there")
    // What other programs put there: without a terminator, not UTF-16, in an older format, and not text
    testing.expect(t, put_bytes(13, u8.[0x41, 0, 0x42, 0]), "no terminator")
    // Windows makes the last unit the terminator as it takes it
    expect_text(t, "A", "ends within its memory")
    testing.expect(t, put_bytes(13, u8.[0x41, 0, 0x3C, 0xD8, 0, 0]), "half a pair")
    expect_text(t, "A\u{FFFD}", "is U+FFFD")
    testing.expect(t, put_bytes(CF_TEXT, u8.[0x68, 0x69, 0]), "8-bit text")
    expect_text(t, "hi", "is text too")
    testing.expect(t, put_bytes(CF_DIB, u8.[1, 2, 3, 4]), "a picture")
    expect_text(t, null, "isn't text")
    return .Ok
}
