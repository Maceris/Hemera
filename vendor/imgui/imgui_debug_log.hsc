package imgui

import io from "std:io"
import linear_algebra as linalg from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DEBUG LOG WINDOW.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DEBUG_LOG_PORTED :: true

// [SECTION] DEBUG LOG WINDOW

/**
 * DebugLog and DebugLogV: a line to the debug log, g.debug_log_buf, with the frame (and the context's name) before
 * it, indexed in g.debug_log_index, and to the outputs g.debug_log_flags names. Call through imgui_debug_log and its
 * siblings (IMGUI_DEBUG_LOG and the like), which check the event's flag.
 *
 * @param format_string Hemera's format, a % for each of args; the text ends with its own "\n".
 */
debug_log :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    old_size :: text_buffer_size(&g.debug_log_buf)
    context_name :: text_before_zero(g.context_name[..])
    if context_name.count != 0 {
        text_buffer_appendf(&g.debug_log_buf, "[%] [%{05}] ", context_name, g.frame_count)
    }
    else {
        text_buffer_appendf(&g.debug_log_buf, "[%{05}] ", g.frame_count)
    }
    text_buffer_appendf(&g.debug_log_buf, format_string, args)
    text_index_append(
        &g.debug_log_index,
        text_buffer_c_str(&g.debug_log_buf),
        old_size,
        text_buffer_size(&g.debug_log_buf)
    )

    str :: string_rest(text_buffer_begin(&g.debug_log_buf), old_size)
    if (g.debug_log_flags & ImGuiDebugLogFlags_OutputToTTY) != 0 {
        // IMGUI_DEBUG_PRINTF, printf by default
        io.print(str)
    }
    #if OS == .Windows {
        if (g.debug_log_flags & ImGuiDebugLogFlags_OutputToDebugger) != 0 {
            /*
             * The log's buffer keeps a zero after its text, so str is a C string, as OutputDebugStringA takes; the
             * prefix has its own
             */
            OutputDebugStringA(cast[rawptr](DEBUG_LOG_DEBUGGER_PREFIX.data))
            OutputDebugStringA(cast[rawptr](str.data))
        }
    }
    /*
     * IMGUI_TEST_ENGINE_LOG() adds a trailing \n automatically
     * Upstream logs to the test engine under IMGUI_ENABLE_TEST_ENGINE, as the port always has the engine's hooks
     */
    line := str
    if str.count != 0 && str[str.count - 1] == '\n' {
        line = str[0..<str.count - 1]
    }
    if (g.debug_log_flags & ImGuiDebugLogFlags_OutputToTestEngine) != 0 {
        imgui_test_engine_log(g, "%", line)
    }
}

/** What debug_log writes before each line to the debugger, zero-terminated for OutputDebugStringA. */
DEBUG_LOG_DEBUGGER_PREFIX :: "[imgui] \0"

/*
 * Upstream calls the Win32 API directly here. std has no debugger output, so the port declares the one function itself,
 * on Windows only, as upstream's #if defined(_WIN32) has it.
 */
#if OS == .Windows {
    /** kernel32.dll, where OutputDebugStringA is. */
    DEBUG_LOG_KERNEL32 :: #library("kernel32")

    /**
     * Send a text to the debugger, which shows it; nothing happens when no debugger is attached.
     *
     * @param text The text, ANSI, zero-terminated; only read during the call.
     */
    OutputDebugStringA #foreign(DEBUG_LOG_KERNEL32) #writes_nothing : fn(text : rawptr) : ---
}

// FIXME-LAYOUT: To be done automatically via layout mode once we rework ItemSize/ItemAdd into ItemLayout.
/**
 * SameLineOrWrap: stay on the line when an item of a size fits on it in the current window's work rect.
 *
 * @param size The next item's size, in pixels.
 */
same_line_or_wrap :: fn(g : ptr[mut ImGuiContext], size : ImVec2) {
    window :: current_window_must(g)
    pos :: f32.[window.dc.cursor_pos_prev_line.x + g.style.item_spacing.x, window.dc.cursor_pos_prev_line.y]
    if rect_contains_rect(&window.work_rect, ImRect.{min = pos, max = pos + size}) {
        same_line(g)
    }
}

/**
 * ShowDebugLogFlag: a checkbox for some of g.debug_log_flags, on the line when it fits; Shift-clicking it on enables
 * them for 2 frames only. Errors are shown red while some were skipped.
 *
 * @param name The checkbox's label.
 * @param flags The flags it sets and clears, ImGuiDebugLogFlags_Event*.
 */
show_debug_log_flag :: fn(g : ptr[mut ImGuiContext], name : string, flags : ImGuiDebugLogFlags) {
    size :: f32.[get_frame_height(g) + g.style.item_inner_spacing.x + calc_text_size(g, name).x, get_frame_height(g)]
    // FIXME-LAYOUT: To be done automatically once we rework ItemSize/ItemAdd into ItemLayout.
    same_line_or_wrap(g, size)

    highlight_errors :: flags == ImGuiDebugLogFlags_EventError && g.debug_log_skipped_errors > 0
    if highlight_errors {
        push_style_color(
            g,
            .Text,
            linalg.lerp(g.style.colors[cast[usize](ImGuiCol.Text)], f32.[1.0, 0.0, 0.0, 1.0], 0.30)
        )
    }
    if checkbox_flags(g, name, &g.debug_log_flags, flags) && g.io.key_shift && (g.debug_log_flags & flags) != 0 {
        g.debug_log_auto_disable_frames = 2
        g.debug_log_auto_disable_flags |= flags
    }
    if highlight_errors {
        pop_style_color(g)
        set_item_tooltip(g, "% past errors skipped.", g.debug_log_skipped_errors)
    }
    else {
        set_item_tooltip(g, "Hold Shift when clicking to enable for 2 frames only (useful for spammy log entries)")
    }
}

/**
 * ShowDebugLogWindow: create Debug Log window. display a simplified log of important dear imgui events.
 *
 * @param p_open Where the window's open state is, cleared when its close button is clicked; null for no close button.
 */
show_debug_log_window :: fn(g : ptr[mut ImGuiContext], p_open : ptr[mut bool]? = null) {
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSize) == 0 {
        set_next_window_size(g, f32.[0.0, get_font_size(g) * 12.0], .FirstUseEver)
    }
    if !begin(g, "Dear ImGui Debug Log", p_open) || get_current_window(g).begin_count > 1 {
        end(g)
        return void
    }

    all_enable_flags :: ImGuiDebugLogFlags_EventMask_ & ~ImGuiDebugLogFlags_EventInputRouting
    _ = checkbox_flags(g, "All", &g.debug_log_flags, all_enable_flags)
    set_item_tooltip(g, "(except InputRouting which is spammy)")

    show_debug_log_flag(g, "Errors", ImGuiDebugLogFlags_EventError)
    show_debug_log_flag(g, "ActiveId", ImGuiDebugLogFlags_EventActiveId)
    show_debug_log_flag(g, "Clipper", ImGuiDebugLogFlags_EventClipper)
    show_debug_log_flag(g, "Docking", ImGuiDebugLogFlags_EventDocking)
    show_debug_log_flag(g, "Focus", ImGuiDebugLogFlags_EventFocus)
    show_debug_log_flag(g, "IO", ImGuiDebugLogFlags_EventIO)
    show_debug_log_flag(g, "Font", ImGuiDebugLogFlags_EventFont)
    show_debug_log_flag(g, "Nav", ImGuiDebugLogFlags_EventNav)
    show_debug_log_flag(g, "Popup", ImGuiDebugLogFlags_EventPopup)
    show_debug_log_flag(g, "Selection", ImGuiDebugLogFlags_EventSelection)
    show_debug_log_flag(g, "Table", ImGuiDebugLogFlags_EventTable)
    show_debug_log_flag(g, "Viewport", ImGuiDebugLogFlags_EventViewport)
    show_debug_log_flag(g, "InputRouting", ImGuiDebugLogFlags_EventInputRouting)

    if small_button(g, "Clear") {
        text_buffer_clear(g, &g.debug_log_buf)
        text_index_clear(g, &g.debug_log_index)
        g.debug_log_skipped_errors = 0
    }
    same_line(g)
    if small_button(g, "Copy") {
        set_clipboard_text(g, text_buffer_c_str(&g.debug_log_buf))
    }
    same_line(g)
    if small_button(g, "Configure Outputs..") {
        _ = open_popup(g, "Outputs")
    }
    if begin_popup(g, "Outputs") {
        _ = checkbox_flags(g, "OutputToTTY", &g.debug_log_flags, ImGuiDebugLogFlags_OutputToTTY)
        _ = checkbox_flags(g, "OutputToDebugger", &g.debug_log_flags, ImGuiDebugLogFlags_OutputToDebugger)
        /*
         * Upstream disables this checkbox without IMGUI_ENABLE_TEST_ENGINE; the port always has the test engine's
         * hooks (g.test_engine_hooks), as upstream does with it.
         */
        _ = checkbox_flags(g, "OutputToTestEngine", &g.debug_log_flags, ImGuiDebugLogFlags_OutputToTestEngine)
        end_popup(g)
    }

    _ = begin_child(
        g,
        "##log",
        f32.[0.0, 0.0],
        ImGuiChildFlags_Borders,
        ImGuiWindowFlags_AlwaysVerticalScrollbar | ImGuiWindowFlags_AlwaysHorizontalScrollbar
    )

    backup_log_flags :: g.debug_log_flags
    g.debug_log_flags &= ~ImGuiDebugLogFlags_EventClipper

    clipper := ImGuiListClipper.{}
    list_clipper_begin(g, &clipper, text_index_size(&g.debug_log_index))
    loop {
        for line_no in clipper.display_start..<clipper.display_end {
            buf :: text_buffer_c_str(&g.debug_log_buf)
            line_begin :: text_index_get_line_begin(&g.debug_log_index, buf, line_no)
            line_end :: text_index_get_line_end(&g.debug_log_index, buf, line_no)
            // Bounds: the line's end is in the rest of the text from its start, which the checks don't see
            line_count :: min(line_begin.count - min(line_end.count, line_begin.count), line_begin.count)
            debug_text_unformatted_with_locate_item(g, line_begin[0..<line_count])
        }
    }
    while list_clipper_step(g, &clipper)
    free_list_clipper(g, &clipper)
    g.debug_log_flags = backup_log_flags
    if get_scroll_y(g) >= get_scroll_max_y(g) {
        set_scroll_here_y(g, 1.0)
    }
    end_child(g)

    end(g)
}

/**
 * Display line, search for 0xXXXXXXXX identifiers and call debug_locate_item_on_hover when hovered.
 *
 * @param line The line, upstream's (line_begin, line_end).
 */
debug_text_unformatted_with_locate_item :: fn(g : ptr[mut ImGuiContext], line : string) {
    text_unformatted(g, line)
    if !is_item_hovered(g, ImGuiHoveredFlags_AllowWhenBlockedByPopup | ImGuiHoveredFlags_AllowWhenBlockedByActiveItem) {
        return void
    }
    text_rect :: g.last_item_data.rect
    p : usize = 0
    loop {
        // sscanf(p + 2, "%X", &id) != 1
        id : i64 = 0
        if str_char_at(line, p) != '0'
            || (str_char_at(line, p + 1) != 'x' && str_char_at(line, p + 1) != 'X')
            || settings_scan_integer(line[p + 2..], 16, &id) == 0
            || im_char_is_xdigit_a(str_char_at(line, p + 10)) {
            p += 1
            continue
        }
        p0 :: calc_text_size(g, line[0..<p])
        p1 :: calc_text_size(g, line[p..<p + 10])
        g.last_item_data.rect = ImRect.{
            min = text_rect.min + f32.[p0.x, 0.0],
            max = text_rect.min + f32.[p0.x + p1.x, p1.y],
        }
        if is_mouse_hovering_rect(g, g.last_item_data.rect.min, g.last_item_data.rect.max, true) {
            debug_locate_item_on_hover(g, cast[ImGuiID](id))
        }
        p += 10
        p += 1
    }
    while p + 10 <= line.count
}
