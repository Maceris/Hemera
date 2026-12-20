package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section LOGGING/CAPTURING
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LOGGING_PORTED :: false

// [SECTION] LOGGING/CAPTURING

/**
 * LogTextV: text formatted into the log: written to g.log_file when logging to a file, else added to g.log_buffer.
 * Ported ahead of the section by docking, whose docked windows log their title through log_text every frame.
 */
log_text_v :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    match g.log_file {
        case Some(log_file) => {
            text_buffer_resize(g, &g.log_buffer, 0)
            text_buffer_appendf(&g.log_buffer, format_string, args)
            text :: text_buffer_c_str(&g.log_buffer)
            _ = im_file_write(cast[rawptr](text.data), 1, cast[u64](text_buffer_size(&g.log_buffer)), log_file)
        }
        case None => text_buffer_appendf(&g.log_buffer, format_string, args)
    }
}

/**
 * LogText: text formatted into the log (see log_text_v); nothing when logging is off. Ported ahead of the section by
 * docking, as log_text_v.
 */
log_text :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if !g.log_enabled {
        return void
    }
    log_text_v(g, format_string, args)
}

/*
 * Internal version that takes a position to decide on newline placement and pad items according to their depth.
 * We split text into individual lines to add current tree level padding
 * FIXME: This code is a little complicated perhaps, considering simplifying the whole system.
 */
log_rendered_text :: fn(g : ptr[mut ImGuiContext], ref_pos : ptr[ImVec2]?, text : string) {
    not_ported("LogRenderedText isn't ported")
}

// Start logging/capturing text output
log_begin :: fn(g : ptr[mut ImGuiContext], flags : ImGuiLogFlags, auto_open_depth : i32) {
    not_ported("LogBegin isn't ported")
}

/*
 * Important: doesn't copy underlying data, use carefully (prefix/suffix must be in scope at the time of the next
 * LogRenderedText)
 * Ported ahead of LOGGING/CAPTURING: the widgets call it whenever they draw, as upstream's do.
 */
log_set_next_text_decoration :: fn(g : ptr[mut ImGuiContext], prefix #escaping : string, suffix #escaping : string) {
    g.log_next_prefix = prefix
    g.log_next_suffix = suffix
}

log_to_tty :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1) {
    not_ported("LogToTTY isn't ported")
}

// Start logging/capturing text output to given file
log_to_file :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1, filename : string = "") {
    not_ported("LogToFile isn't ported")
}

// Start logging/capturing text output to clipboard
log_to_clipboard :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1) {
    not_ported("LogToClipboard isn't ported")
}

log_to_buffer :: fn(g : ptr[mut ImGuiContext], auto_open_depth : i32 = -1) {
    not_ported("LogToBuffer isn't ported")
}

log_finish :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("LogFinish isn't ported")
}

/*
 * Helper to display logging buttons
 * FIXME-OBSOLETE: We should probably obsolete this and let the user have their own helper (this is one of the oldest
 * function alive!)
 */
log_buttons :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("LogButtons isn't ported")
}
