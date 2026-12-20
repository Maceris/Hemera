package imgui

import io from "std:io"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section LOGGING/CAPTURING. A log file is std:os's, through imgui_helpers_file.hsc's im_file_*; the TTY
 * is std:io's standard output, as std:os has no file for it (log_to_tty).
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LOGGING_PORTED :: true

// [SECTION] LOGGING/CAPTURING
/*
 * All text output from the interface can be captured into tty/file/clipboard.
 * By default, tree nodes are automatically opened during logging.
 */

/**
 * Pass text data straight to log (without being displayed). Upstream's static LogTextV(ImGuiContext&, ...): written to
 * g.log_file when logging to a file, to standard output when logging to the TTY, else added to g.log_buffer. It writes
 * whether or not logging is on; log_text is what checks.
 *
 * @param format_string The text, in Hemera's format syntax (docs/format_strings.md), as upstream's printf one.
 * @param args The values for the text.
 */
log_text_v :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    match g.log_file {
        case Some(log_file) => {
            text_buffer_resize(g, &g.log_buffer, 0)
            text_buffer_appendf(&g.log_buffer, format_string, args)
            text :: text_buffer_c_str(&g.log_buffer)
            _ = im_file_write(cast[rawptr](text.data), 1, cast[u64](text_buffer_size(&g.log_buffer)), log_file)
        }
        case None => {
            // Upstream: the TTY is g.log_file = stdout there; std:os has no file for it, so std:io writes it
            if (g.log_flags & ImGuiLogFlags_OutputTTY) != 0 {
                text_buffer_resize(g, &g.log_buffer, 0)
                text_buffer_appendf(&g.log_buffer, format_string, args)
                io.print(text_buffer_c_str(&g.log_buffer))
            }
            else {
                text_buffer_appendf(&g.log_buffer, format_string, args)
            }
        }
    }
}

/**
 * LogText and LogTextV: text formatted into the log (see log_text_v), without being displayed; nothing when logging
 * is off.
 *
 * @param format_string The text, in Hemera's format syntax (docs/format_strings.md), as upstream's printf one.
 * @param args The values for the text.
 */
log_text :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if !g.log_enabled {
        return void
    }
    log_text_v(g, format_string, args)
}

/** Spaces for log_rendered_text's indentation, written a slice of it at a time. The port's own. */
LOG_INDENTATION_SPACES :: "                                "

/*
 * Internal version that takes a position to decide on newline placement and pad items according to their depth.
 * We split text into individual lines to add current tree level padding
 * FIXME: This code is a little complicated perhaps, considering simplifying the whole system.
 */
/**
 * LogRenderedText: text the current window rendered, into the log: on a new line when ref_pos is below the last, its
 * lines indented by the tree depth, between the decoration log_set_next_text_decoration set (then cleared).
 *
 * @param ref_pos Where the text was rendered, which decides the new line; null to stay on the line.
 * @param text The text, all of it logged. Upstream's text_end of NULL logs up to a "##" (FindRenderedTextEnd), but
 *     its only callers passing NULL pass literals without one: callers here cut a label at its "##" themselves.
 */
log_rendered_text :: fn(g : ptr[mut ImGuiContext], ref_pos : ptr[ImVec2]?, text : string) {
    window :: current_window_must(g)

    prefix :: g.log_next_prefix
    suffix :: g.log_next_suffix
    g.log_next_prefix = ""
    g.log_next_suffix = ""

    log_new_line := false
    match ref_pos {
        case Some(pos) => {
            log_new_line = pos.y > g.log_line_pos_y + max(g.style.frame_padding.y, g.style.item_spacing.y) + 1
            g.log_line_pos_y = pos.y
        }
        case None => {}
    }
    if log_new_line {
        log_text(g, IM_NEWLINE)
        g.log_line_first_item = true
    }

    if prefix.count != 0 {
        // Calculate end ourself to ensure "##" are included here.
        log_rendered_text(g, ref_pos, prefix)
    }

    // Re-adjust padding if we have popped out of our starting depth
    if g.log_depth_ref > window.dc.tree_depth {
        g.log_depth_ref = window.dc.tree_depth
    }
    tree_depth :: window.dc.tree_depth - g.log_depth_ref

    text_remaining := text
    loop {
        /*
         * Split the string. Each new line (after a '\n') is followed by indentation corresponding to the current depth
         * of our log entry.
         * We don't add a trailing \n yet to allow a subsequent item on the same line to be captured.
         */
        line_start :: text_remaining
        line_end :: im_streol_range(line_start)
        is_last_line :: line_end.count == 0
        line_length :: line_start.count - line_end.count
        if line_length != 0 || !is_last_line {
            indentation := if g.log_line_first_item { tree_depth * 4 } else { 1 }
            // Upstream: "%*s" pads to a width given as a value, which Hemera's formats have no way to say
            loop {
                spaces := LOG_INDENTATION_SPACES.count
                if cast[usize](indentation) < spaces {
                    spaces = cast[usize](indentation)
                }
                log_text(g, "%", LOG_INDENTATION_SPACES[0..<spaces])
                indentation -= cast[i32](spaces)
            }
            while indentation > 0
            // Bounds: line_end is the rest of line_start, so it's no longer, which the checks don't carry
            if line_length > line_start.count {
                break
            }
            log_text(g, "%", line_start[0..<line_length])
            g.log_line_first_item = false
            if line_end.count != 0 {
                // *line_end == '\n'
                log_text(g, IM_NEWLINE)
                g.log_line_first_item = true
            }
        }
        // is_last_line, tested on line_end itself so the checks know it isn't empty after
        if line_end.count == 0 {
            break
        }
        text_remaining = line_end[1..]
    }

    if suffix.count != 0 {
        log_rendered_text(g, ref_pos, suffix)
    }
}

/**
 * Start logging/capturing text output. LogBegin: the log_to_* functions start through it.
 *
 * @param flags One of the ImGuiLogFlags_Output* flags, which says where the text goes.
 * @param auto_open_depth How deep tree nodes open by themselves while logging; below 0 for
 *     g.log_depth_to_expand_default.
 */
log_begin :: fn(g : ptr[mut ImGuiContext], flags : ImGuiLogFlags, auto_open_depth : i32) {
    window :: current_window_must(g)
    assert(g.log_enabled == false, "LogBegin: logging is off")
    assert(g.log_file == null && text_buffer_empty(&g.log_buffer), "LogBegin: no log file or text is left")
    // Check that only 1 type flag is used
    assert(im_is_power_of_two(flags & ImGuiLogFlags_OutputMask_), "LogBegin: one output flag")

    g.log_enabled = true
    g.item_unclip_by_log = true
    g.log_flags = flags
    g.log_window = window
    g.log_next_prefix = ""
    g.log_next_suffix = ""
    g.log_depth_ref = window.dc.tree_depth
    g.log_depth_to_expand = if auto_open_depth >= 0 { auto_open_depth } else { g.log_depth_to_expand_default }
    g.log_line_pos_y = FLT_MAX
    g.log_line_first_item = true
}

/*
 * Important: doesn't copy underlying data, use carefully (prefix/suffix must be in scope at the time of the next
 * LogRenderedText)
 */
/**
 * LogSetNextTextDecoration: text logged before and after the next log_rendered_text's.
 *
 * @param prefix Logged before it; "" for none, upstream's NULL.
 * @param suffix Logged after it; "" for none, upstream's NULL.
 */
log_set_next_text_decoration :: fn(g : ptr[mut ImGuiContext], prefix #escaping : string, suffix #escaping : string) {
    g.log_next_prefix = prefix
    g.log_next_suffix = suffix
}

/**
 * LogToTTY: start logging to standard output, each log_text written as it comes; nothing if logging is on already.
 *
 * @param auto_open_depth As log_begin's.
 */
log_to_tty :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1) {
    if g.log_enabled {
        return void
    }
    log_begin(g, ImGuiLogFlags_OutputTTY, auto_open_depth)
    // Upstream: g.LogFile = stdout. It stays null here, and log_text_v writes to std:io for ImGuiLogFlags_OutputTTY
}

/**
 * Start logging/capturing text output to given file. LogToFile: nothing if logging is on already, or there's no file
 * name.
 *
 * @param auto_open_depth As log_begin's.
 * @param filename The file, appended to and created if it isn't there; null for io.log_filename. "" logs nothing.
 */
log_to_file :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1, filename : string? = null) {
    if g.log_enabled {
        return void
    }

    /*
     * FIXME: We could probably open the file in text mode "at", however note that clipboard/buffer logging will still
     * be subject to outputting OS-incompatible carriage return if within strings the user doesn't use IM_NEWLINE.
     * By opening the file in binary mode "ab" we have consistent output everywhere.
     */
    name :: filename or_else g.io.log_filename
    if name.count == 0 {
        return void
    }
    f :: im_file_open(name, "ab") or_else {
        assert(false, "LogToFile: the file can't be opened")
        return void
    }

    log_begin(g, ImGuiLogFlags_OutputFile, auto_open_depth)
    g.log_file = f
}

/**
 * Start logging/capturing text output to clipboard. LogToClipboard: the text is set as the clipboard's by log_finish;
 * nothing if logging is on already.
 *
 * @param auto_open_depth As log_begin's.
 */
log_to_clipboard :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1) {
    if g.log_enabled {
        return void
    }
    log_begin(g, ImGuiLogFlags_OutputClipboard, auto_open_depth)
}

/**
 * LogToBuffer: start logging into g.log_buffer, which the caller reads before log_finish clears it; nothing if logging
 * is on already.
 *
 * @param auto_open_depth As log_begin's.
 */
log_to_buffer :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1) {
    if g.log_enabled {
        return void
    }
    log_begin(g, ImGuiLogFlags_OutputBuffer, auto_open_depth)
}

/**
 * LogFinish: stop logging, after a last newline: a log file is closed, and a clipboard log's text set as the
 * clipboard's. Nothing if logging is off.
 */
log_finish :: fn(g : ptr[mut ImGuiContext]) {
    if !g.log_enabled {
        return void
    }

    log_text(g, IM_NEWLINE)
    // A switch on the output flag, upstream's
    output :: g.log_flags & ImGuiLogFlags_OutputMask_
    if output == ImGuiLogFlags_OutputTTY {
        // Upstream: fflush(g.LogFile). std:io's print isn't buffered
    }
    else if output == ImGuiLogFlags_OutputFile {
        match g.log_file {
            case Some(log_file) => _ = im_file_close(log_file)
            case None => {}
        }
    }
    else if output == ImGuiLogFlags_OutputBuffer {}
    else if output == ImGuiLogFlags_OutputClipboard {
        if !text_buffer_empty(&g.log_buffer) {
            set_clipboard_text(g, text_buffer_begin(&g.log_buffer))
        }
    }
    else {
        assert(false, "LogFinish: one output flag")
    }

    g.log_enabled = false
    g.item_unclip_by_log = false
    g.log_flags = ImGuiLogFlags_None
    g.log_file = null
    text_buffer_clear(g, &g.log_buffer)
}

/*
 * Helper to display logging buttons
 * FIXME-OBSOLETE: We should probably obsolete this and let the user have their own helper (this is one of the oldest
 * function alive!)
 */
/** LogButtons: buttons that start logging to the TTY, the file io.log_filename or the clipboard, and the depth. */
log_buttons :: fn(g : ptr[mut ImGuiContext]) {
    push_id(g, "LogButtons")
    log_to_tty_clicked :: button(g, "Log To TTY")
    same_line(g)
    log_to_file_clicked :: button(g, "Log To File")
    same_line(g)
    log_to_clipboard_clicked :: button(g, "Log To Clipboard")
    same_line(g)
    push_item_flag(g, ImGuiItemFlags_NoTabStop, true)
    set_next_item_width(g, calc_text_size(g, "999").x)
    _ = slider_int(g, "Default Depth", &g.log_depth_to_expand_default, 0, 9)
    pop_item_flag(g)
    pop_id(g)

    // Start logging at the end of the function so that the buttons don't appear in the log
    if log_to_tty_clicked {
        log_to_tty(g)
    }
    if log_to_file_clicked {
        log_to_file(g)
    }
    if log_to_clipboard_clicked {
        log_to_clipboard(g)
    }
}
