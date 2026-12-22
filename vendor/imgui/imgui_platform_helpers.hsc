package imgui

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section PLATFORM DEPENDENT HELPERS. Upstream picks each handler by OS with #ifdefs, over Win32, Carbon
 * and POSIX; the port has only what Hemera's std offers, so:
 *
 * - The clipboard is upstream's own fallback on every OS, the text kept in g.clipboard_handler_data: the
 *   window backend (vendor:imgui/backends/window) installs handlers of its own for the system's.
 * - Open-in-shell runs a program through std:os's run_process and waits for it, as upstream's POSIX version does:
 *   "open -- path" on macOS, "xdg-open path" on Linux, and on Windows, where upstream calls ShellExecuteW, which std
 *   doesn't have, "rundll32 url.dll,FileProtocolHandler path", which opens it the same way. Where run_process can't
 *   run programs (OS == .None and other targets without processes) it returns false, as upstream's
 *   IMGUI_DISABLE_DEFAULT_SHELL_FUNCTIONS does. run_process collects what the program writes, so it also waits for
 *   anything the program starts that keeps its standard output open; upstream waits only for the program.
 * - IME is upstream's no-op on every OS: its Win32 version needs Imm32, which std doesn't have.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_PLATFORM_HELPERS_PORTED :: true

// [SECTION] PLATFORM DEPENDENT HELPERS
/*
 * - Default clipboard handlers
 * - Default shell function handlers
 * - Default IME handlers
 */

/*
 * Local Dear ImGui-only clipboard implementation, if user hasn't defined better clipboard handlers.
 * Upstream: on Windows (and macOS with IMGUI_ENABLE_OSX_DEFAULT_CLIPBOARD_FUNCTIONS) the default is the system's
 * clipboard; here that's the window backend's, over std/window, so this is the default everywhere.
 */
/**
 * Platform_GetClipboardTextFn_DefaultImpl: the text the last platform_set_clipboard_text_fn_default_impl kept.
 *
 * @return The text, good until the clipboard's next set or the context's end; "" when there's none, upstream's NULL.
 */
platform_get_clipboard_text_fn_default_impl :: fn(g : ptr[mut ImGuiContext]) -> string {
    return string_of_bytes(g.clipboard_handler_data[..])
}

/**
 * Platform_SetClipboardTextFn_DefaultImpl: keep a copy of text as the clipboard's, in g.clipboard_handler_data.
 *
 * @param text The text, any length; it may be the clipboard's own text, as get_clipboard_text gave it.
 */
platform_set_clipboard_text_fn_default_impl :: fn(g : ptr[mut ImGuiContext], text : string) {
    /*
     * Upstream: the text is kept without upstream's zero terminator, as a string needs none, and copied before the old
     * one is freed, as text may be the old one (upstream's clear() frees it first).
     */
    copy : u8[..]
    array_reserve(&copy, text.count)
    for c in string_bytes(text) {
        array_add(&copy, c)
    }
    runtime.array_free(&g.clipboard_handler_data)
    g.clipboard_handler_data = copy
}

/**
 * Platform_OpenInShellFn_DefaultImpl: open a file or a URL with the program the system has for it, waiting for the
 * program that opens it (rundll32, open or xdg-open) to finish; see this file's top.
 *
 * @param path_in The file's path or the URL, passed as one argument, never through a shell (on Windows, quoted as
 *     the C runtime splits arguments when it has spaces, tabs or quotes; rundll32 hands FileProtocolHandler the rest
 *     of its command line as it is).
 * @return Whether it was opened: the program ran and exited with 0. false where there are no processes. On Windows
 *     only whether rundll32 ran: its entry points return nothing, so it can't say the file didn't open, where
 *     upstream's ShellExecuteW result can.
 */
platform_open_in_shell_fn_default_impl :: fn(g : ptr[mut ImGuiContext], path_in : string) -> bool {
    // The arguments are a view of an array, which can't hold the caller's text, so it's copied
    path : string
    match strings.clone(path_in) {
        case Ok(copy) => path = copy
        case Error(_) => return false
    }
    defer strings.free_string(path)
    program : string
    arguments : string[2]
    count : usize = 0
    if OS == .Windows {
        // Upstream: ShellExecuteW(NULL, L"open", path, ...), which std doesn't have; FileProtocolHandler calls it
        program = "rundll32"
        arguments[0] = "url.dll,FileProtocolHandler"
        arguments[1] = path
        count = 2
    }
    else if OS == .Mac {
        program = "open"
        arguments[0] = "--"
        arguments[1] = path
        count = 2
    }
    else {
        program = "xdg-open"
        arguments[0] = path
        count = 1
    }
    match os.run_process(program, arguments[0..<count]) {
        case Ok(result) => {
            if result.output.count != 0 {
                runtime.free_array(string_bytes(result.output))
            }
            if result.error_output.count != 0 {
                runtime.free_array(string_bytes(result.error_output))
            }
            return result.exit_code == 0
        }
        case Error(_) => return false
    }
}

/*
 * Upstream: Win32 API IME support (for Asian languages, etc.) needs Imm32, which std doesn't have, so this is
 * upstream's no-op everywhere.
 */
/** Platform_SetImeDataFn_DefaultImpl: nothing, upstream's default where it has no IME support. */
platform_set_ime_data_fn_default_impl :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewport],
    data : ptr[mut ImGuiPlatformImeData]
) {}

/**
 * Setup default ImGuiPlatformIO clipboard/IME handlers. InitializeDefaultPlatformHandlers: the defaults above, which
 * a backend replaces with its own.
 */
initialize_default_platform_handlers :: fn(platform_io : ptr[mut ImGuiPlatformIO]) {
    platform_io.platform_get_clipboard_text_fn = platform_get_clipboard_text_fn_default_impl
    platform_io.platform_set_clipboard_text_fn = platform_set_clipboard_text_fn_default_impl
    platform_io.platform_open_in_shell_fn = platform_open_in_shell_fn_default_impl
    platform_io.platform_set_ime_data_fn = platform_set_ime_data_fn_default_impl
}
