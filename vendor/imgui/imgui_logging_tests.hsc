package imgui

import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of imgui.cpp's LOGGING/CAPTURING and PLATFORM DEPENDENT HELPERS: logging to a buffer, the clipboard and a file,
 * log_finish, and the default clipboard handlers, upstream's behavior as the expectation.
 */

/** Start a frame with a window "Log" at (20, 20), 300 by 300, current. */
begin_log_frame :: fn(g : ptr[mut ImGuiContext]) {
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[300, 300], .Always)
    _ = begin(g, "Log")
}

/** End the frame begin_log_frame started. */
end_log_frame :: fn(g : ptr[mut ImGuiContext]) {
    end(g)
    render(g)
}

/** A copy of the log buffer's text, the caller's to free with strings.free_string. */
log_buffer_copy :: fn(g : ptr[mut ImGuiContext]) -> string {
    match strings.clone(text_buffer_c_str(&g.log_buffer)) {
        case Ok(copy) => return copy
        case Error(_) => return ""
    }
}

logs_widgets_to_a_buffer_with_their_decorations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    begin_log_frame(g)

    log_to_buffer(g)
    testing.expect(t, g.log_enabled, "logging is on")
    testing.expect(t, g.log_window == g.current_window, "for the current window")
    testing.expect_eq(t, g.log_depth_to_expand, g.log_depth_to_expand_default, "with the default depth")
    _ = button(g, "Button")
    text_unformatted(g, "Hello")
    // A buffer's text stays for the caller to read until log_finish
    logged :: log_buffer_copy(g)
    defer strings.free_string(logged)
    log_finish(g)
    testing.expect_eq(t, logged, "[ Button ]" + IM_NEWLINE + "Hello", "each item on its own line, a button in brackets")
    testing.expect(t, !g.log_enabled, "log_finish stops logging")
    testing.expect(t, text_buffer_empty(&g.log_buffer), "and clears the buffer")
    testing.expect_eq(t, g.log_flags, ImGuiLogFlags_None, "and its flags")

    // Not logging, log_text and log_finish do nothing
    log_text(g, "ignored")
    log_finish(g)
    testing.expect(t, text_buffer_empty(&g.log_buffer), "log_text writes nothing with logging off")
    end_log_frame(g)
    return .Ok
}

log_rendered_text_indents_lines_by_tree_depth #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    begin_log_frame(g)

    log_to_buffer(g, 3)
    testing.expect_eq(t, g.log_depth_to_expand, 3, "the depth asked for")
    tree_push(g, "Node")
    pos :: current_window_must(g).dc.cursor_pos
    log_rendered_text(g, &pos, "a\nb")
    log_rendered_text(g, &pos, "c")
    tree_pop(g)
    log_text(g, "!")
    logged :: log_buffer_copy(g)
    defer strings.free_string(logged)
    log_finish(g)
    testing.expect_eq(
        t,
        logged,
        "    a" + IM_NEWLINE + "    b c!",
        "a line's first item is indented 4 spaces a level, the next on the line one space"
    )
    end_log_frame(g)
    return .Ok
}

logs_to_the_clipboard_on_log_finish #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    begin_log_frame(g)

    log_to_clipboard(g)
    // Already logging, another log_to_* is ignored
    log_to_buffer(g)
    testing.expect_eq(t, g.log_flags, ImGuiLogFlags_OutputClipboard, "the first log_to_* holds")
    log_text(g, "Hello, %!", "world")
    testing.expect_eq(t, get_clipboard_text(g), "", "nothing on the clipboard before log_finish")
    log_finish(g)
    testing.expect_eq(t, get_clipboard_text(g), "Hello, world!" + IM_NEWLINE, "the log, then a newline")

    // An empty log still has log_finish's newline
    log_to_clipboard(g)
    log_finish(g)
    testing.expect_eq(t, get_clipboard_text(g), IM_NEWLINE, "all an empty log has")
    end_log_frame(g)
    return .Ok
}

logs_to_a_file_appending #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    folder : string
    match os.make_temporary_directory("imgui_logging") {
        case Ok(made) => folder = made
        case Error(_) => return testing.skip(t, "no temporary folder")
    }
    defer {
        _ = os.remove_directory(folder)
        strings.free_string(folder)
    }
    path : string
    match os.path_join(folder, "log.txt") {
        case Ok(joined) => path = joined
        case Error(_) => return testing.require(t, false, "the path is made")
    }
    defer {
        _ = os.delete_file(path)
        strings.free_string(path)
    }

    begin_log_frame(g)
    log_to_file(g, -1, path)
    testing.expect(t, g.log_file != null, "the file is open")
    log_text(g, "first")
    log_finish(g)
    testing.expect(t, g.log_file == null, "and closed by log_finish")
    log_to_file(g, -1, path)
    log_text(g, "second")
    log_finish(g)
    // An empty name logs nothing
    log_to_file(g, -1, "")
    testing.expect(t, !g.log_enabled, "no file, no logging")
    end_log_frame(g)

    contents :: testing.require_ok(t, os.read_entire_file(path), "the log is there")?
    defer strings.free_string(contents)
    testing.expect_eq(t, contents, "first" + IM_NEWLINE + "second" + IM_NEWLINE, "each log appended to the file")
    return .Ok
}

the_default_clipboard_keeps_text_in_the_context #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    testing.expect(t, g.platform_io.platform_get_clipboard_text_fn != null, "create_context installs the defaults")
    testing.expect(t, g.platform_io.platform_open_in_shell_fn != null, "open-in-shell among them")
    testing.expect(t, g.platform_io.platform_set_ime_data_fn != null, "and IME")
    testing.expect_eq(t, get_clipboard_text(g), "", "empty at the start, upstream's NULL")

    set_clipboard_text(g, "copied")
    testing.expect_eq(t, get_clipboard_text(g), "copied", "the text set")
    // Set from its own text, it's copied before the old is freed
    own :: get_clipboard_text(g)
    set_clipboard_text(g, if own.count > 0 { own[1..] } else { own })
    testing.expect_eq(t, get_clipboard_text(g), "opied", "set from itself")
    set_clipboard_text(g, "")
    testing.expect_eq(t, get_clipboard_text(g), "", "and emptied")

    // A backend's shutdown clearing its handlers gets the defaults back
    platform_io_clear_platform_handlers(&g.platform_io)
    testing.expect(t, g.platform_io.platform_set_clipboard_text_fn != null, "the defaults reinstalled")
    return .Ok
}
