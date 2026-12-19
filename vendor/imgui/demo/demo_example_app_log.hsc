package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Debug Log / ShowExampleAppLog().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_LOG_PORTED :: true

// [SECTION] Example App: Debug Log / ShowExampleAppLog()

/*
 * Usage:
 *  static ExampleAppLog my_log;
 *  my_log.AddLog("Hello %d world\n", 123);
 *  my_log.Draw("title");
 *
 * Upstream's constructor runs before the log is first used; here example_app_log_init is it, which the first use
 * calls, and free_example_app_log is its destructor.
 */
ExampleAppLog :: struct {
    /** Its text is on the heap, freed with the log. */
    buf : imgui.ImGuiTextBuffer,
    /** Its items are on the heap, freed with the log. */
    filter : imgui.ImGuiTextFilter,
    /** Index to lines offset. We maintain this with AddLog() calls. */
    line_offsets : i32[..],
    /** Keep scrolling if already at the bottom. */
    auto_scroll : bool,
    /** The port's own: whether example_app_log_init ran, as upstream's constructor would have. */
    initialized : bool,
}

/** ExampleAppLog(): the log as upstream's constructor leaves it. */
example_app_log_init :: fn(g : ptr[mut imgui.ImGuiContext], log : ptr[mut ExampleAppLog]) {
    log.auto_scroll = true
    example_app_log_clear(g, log)
    log.initialized = true
}

/** Frees what the log holds; it can be used again after, as a new one. */
free_example_app_log :: fn(log : ptr[mut ExampleAppLog]) {
    array_free(&log.buf.buf)
    array_free(&log.filter.items)
    array_free(&log.line_offsets)
    log^ = .{}
}

example_app_log_clear :: fn(g : ptr[mut imgui.ImGuiContext], log : ptr[mut ExampleAppLog]) {
    imgui.text_buffer_clear(g, &log.buf)
    array_resize(&log.line_offsets, 0)
    array_add(&log.line_offsets, 0)
}

example_app_log_add_log :: fn(log : ptr[mut ExampleAppLog], format_string : string, args : any...) {
    old_size := imgui.text_buffer_size(&log.buf)
    imgui.text_buffer_appendf(&log.buf, format_string, args)
    new_size :: imgui.text_buffer_size(&log.buf)
    loop {
        // Bounds: the text's size is less than the buffer's count, its zero terminator after it
        at :: cast[usize](old_size)
        if at < log.buf.buf.count && log.buf.buf[at] == '\n' {
            array_add(&log.line_offsets, old_size + 1)
        }
        old_size += 1
    }
    while old_size < new_size
}

/** The port's own: the text of a line, as upstream's line_start and line_end, the line's '\n' left out. */
example_app_log_line :: fn(log : ptr[ExampleAppLog], buf : string, line_no : usize) -> string {
    // Bounds: the offsets are all within the text, which the checks can't see
    line_start := buf.count
    if line_no < log.line_offsets.count {
        line_start = min(cast[usize](log.line_offsets[line_no]), buf.count)
    }
    line_end := buf.count
    next :: line_no + 1
    if next < log.line_offsets.count {
        line_end = min(cast[usize](log.line_offsets[next] - 1), buf.count)
    }
    return buf[min(line_start, line_end)..<line_end]
}

/** @param p_open Set false when the window's close button is clicked; null for no close button. */
example_app_log_draw :: fn(
    g : ptr[mut imgui.ImGuiContext],
    log : ptr[mut ExampleAppLog],
    title : string,
    p_open : ptr[mut bool]? = null
) {
    if !imgui.begin(g, title, p_open) {
        imgui.end(g)
        return void
    }

    // Options menu
    if imgui.begin_popup(g, "Options") {
        _ = imgui.checkbox(g, "Auto-scroll", &log.auto_scroll)
        imgui.end_popup(g)
    }

    // Main window
    if imgui.button(g, "Options") {
        imgui.open_popup(g, "Options")
    }
    imgui.same_line(g)
    clear :: imgui.button(g, "Clear")
    imgui.same_line(g)
    copy :: imgui.button(g, "Copy")
    imgui.same_line(g)
    imgui.set_next_item_width(g, -imgui.FLT_MIN)
    _ = imgui.text_filter_draw_with_hint(g, &log.filter, "##Filter", "Filter (incl -excl)")

    imgui.separator(g)

    if imgui.begin_child(
        g,
        "scrolling",
        f32.[0, 0],
        imgui.ImGuiChildFlags_None,
        imgui.ImGuiWindowFlags_HorizontalScrollbar
    ) {
        if clear {
            example_app_log_clear(g, log)
        }
        // Until Logging/Capture is ported
        if copy && imgui.IMGUI_LOGGING_PORTED {
            imgui.log_to_clipboard(g, -1)
        }

        imgui.push_style_var(g, imgui.ImGuiStyleVar.ItemSpacing, f32.[0, 0])
        buf :: imgui.text_buffer_begin(&log.buf)
        if imgui.text_filter_is_active(&log.filter) {
            /*
             * In this example we don't use the clipper when Filter is enabled.
             * This is because we don't have random access to the result of our filter.
             * A real application processing logs with tens of thousands of entries may want to store the result of
             * search/filter.. especially if the filtering function is not trivial (e.g. reg-exp).
             */
            for line_no in 0..<log.line_offsets.count {
                line :: example_app_log_line(log, buf, line_no)
                if imgui.text_filter_pass_filter(&log.filter, line) {
                    imgui.text_unformatted(g, line)
                }
            }
        }
        else {
            /*
             * The simplest and easiest way to display the entire buffer:
             *   ImGui::TextUnformatted(buf_begin, buf_end);
             * And it'll just work. TextUnformatted() has a specialization for large blobs of text and will fast-forward
             * to skip non-visible lines. Here we instead demonstrate using the clipper to only process lines that are
             * within the visible area.
             * If you have tens of thousands of items and their processing cost is non-negligible, coarse clipping them
             * on your side is recommended. Using ImGuiListClipper requires
             * - A) random access into your data
             * - B) items all being the same height,
             * both of which we can handle since we have an array pointing to the beginning of each line of text.
             * When using the filter (in the block of code above) we don't have random access into the data to display
             * anymore, which is why we don't use the clipper. Storing or skimming through the search result would make
             * it possible (and would be recommended if you want to search through tens of thousands of entries).
             */
            clipper := imgui.ImGuiListClipper.{}
            imgui.list_clipper_begin(g, &clipper, cast[i32](log.line_offsets.count))
            loop {
                for line_no in clipper.display_start..<clipper.display_end {
                    imgui.text_unformatted(g, example_app_log_line(log, buf, cast[usize](line_no)))
                }
            }
            while imgui.list_clipper_step(g, &clipper)
            imgui.list_clipper_end(g, &clipper)
        }
        imgui.pop_style_var(g)

        /*
         * Keep up at the bottom of the scroll region if we were already at the bottom at the beginning of the frame.
         * Using a scrollbar or mouse-wheel will take away from the bottom edge.
         */
        if log.auto_scroll && imgui.get_scroll_y(g) >= imgui.get_scroll_max_y(g) {
            imgui.set_scroll_here_y(g, 1.0)
        }
    }
    imgui.end_child(g)
    imgui.end(g)
}

/** ShowExampleAppLog's statics. */
ShowExampleAppLogState :: struct {
    log : ExampleAppLog,
    counter : i32,
}

/** Frees what the state holds on the heap. */
free_show_example_app_log_state :: fn(state : ptr[mut ShowExampleAppLogState]) {
    free_example_app_log(&state.log)
}

EXAMPLE_APP_LOG_CATEGORIES :: string.["info", "warn", "error"]
EXAMPLE_APP_LOG_WORDS :: string.[
    "Bumfuzzled",
    "Cattywampus",
    "Snickersnee",
    "Abibliophobia",
    "Absquatulate",
    "Nincompoop",
    "Pauciloquent"
]

// Demonstrate creating a simple log window with basic filtering.
show_example_app_log :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppLogState],
    p_open : ptr[mut bool]
) {
    log :: &state.log
    // Upstream's static is constructed before its first use
    if !log.initialized {
        example_app_log_init(g, log)
    }

    /*
     * For the demo: add a debug button _BEFORE_ the normal log window contents
     * We take advantage of a rarely used feature: multiple calls to Begin()/End() are appending to the _same_ window.
     * Most of the contents of the window will be added by the log.Draw() call.
     */
    imgui.set_next_window_size(g, f32.[500, 400], imgui.ImGuiCond.FirstUseEver)
    _ = imgui.begin(g, "Example: Log", p_open)
    imgui_demo_marker(g, 9855, "Examples/Log")
    if imgui.small_button(g, "[Debug] Add 5 entries") {
        categories :: EXAMPLE_APP_LOG_CATEGORIES
        words :: EXAMPLE_APP_LOG_WORDS
        for n in 0..<5 {
            // Bounds: counter is never negative, so the remainders are indices
            category :: categories[min(cast[usize](state.counter) % categories.count, categories.count - 1)]
            word :: words[min(cast[usize](state.counter) % words.count, words.count - 1)]
            example_app_log_add_log(
                log,
                "[%{05}] [%] Hello, current time is %{.1}, here's a word: '%'\n",
                imgui.get_frame_count(g),
                category,
                imgui.get_time(g),
                word
            )
            state.counter += 1
        }
    }
    imgui.end(g)

    // Actually call in the regular Log helper (which will Begin() into the same window as we just did)
    example_app_log_draw(g, log, "Example: Log", p_open)
}
