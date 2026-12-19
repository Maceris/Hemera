package imgui_demo

import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Debug Console / ShowExampleAppConsole().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_CONSOLE_PORTED :: true

// [SECTION] Example App: Debug Console / ShowExampleAppConsole()

/*
 * Demonstrate creating a simple console window, with scrolling, filtering, completion and history.
 * For the console example, we are using a more C++ like approach of declaring a class to hold both data and functions.
 *
 * Upstream's constructor runs before ShowExampleAppConsole first draws it; here the first draw runs it
 * (example_app_console_init), and free_example_app_console is its destructor.
 */
ExampleAppConsole :: struct {
    input_buf : u8[256],
    /** Each on the heap, the console's own. */
    items : string[..],
    /** Constants, not owned. */
    commands : string[..],
    /** Each on the heap, the console's own. */
    history : string[..],
    /** -1: new line, 0..History.Size-1 browsing history. */
    history_pos : i32,
    /** Its items are on the heap, freed with the console. */
    filter : imgui.ImGuiTextFilter,
    auto_scroll : bool,
    scroll_to_bottom : bool,
    /** The port's own: whether example_app_console_init ran, as upstream's constructor would have. */
    initialized : bool,
}

/** ExampleAppConsole(): the console as upstream's constructor leaves it. */
example_app_console_init :: fn(console : ptr[mut ExampleAppConsole]) {
    example_app_console_clear_log(console)
    empty_input_buf : u8[256]
    console.input_buf = empty_input_buf
    console.history_pos = -1

    // "CLASSIFY" is here to provide the test case where "C"+[tab] completes to "CL" and display multiple matches.
    array_add(&console.commands, "HELP")
    array_add(&console.commands, "HISTORY")
    array_add(&console.commands, "CLEAR")
    array_add(&console.commands, "CLASSIFY")
    console.auto_scroll = true
    console.scroll_to_bottom = false
    example_app_console_add_log(console, "Welcome to Dear ImGui!")
    console.initialized = true
}

/** ~ExampleAppConsole(): frees what the console holds; it can be used again after, as a new one. */
free_example_app_console :: fn(console : ptr[mut ExampleAppConsole]) {
    example_app_console_clear_log(console)
    array_free(&console.items)
    for i in 0..<console.history.count {
        strings.free_string(console.history[i])
    }
    array_free(&console.history)
    array_free(&console.commands)
    array_free(&console.filter.items)
    console^ = .{}
}

// Portable helpers

/** toupper() of a byte, as an int. */
example_app_console_toupper :: fn(c : u8) -> i32 {
    if c >= 'a' && c <= 'z' {
        return cast[i32](c) - 32
    }
    return cast[i32](c)
}

/** The byte at i of s, or 0 past its end, where upstream reads the C string's terminator. */
example_app_console_char_at :: fn(s : string, i : usize) -> u8 {
    return if i < s.count { cast[u8](s[i]) } else { 0 }
}

example_app_console_stricmp :: fn(s1 : string, s2 : string) -> i32 {
    i : usize = 0
    d : i32 = 0
    loop {
        d = example_app_console_toupper(example_app_console_char_at(s1, i))
            - example_app_console_toupper(example_app_console_char_at(s2, i))
        if d != 0 || example_app_console_char_at(s1, i) == 0 {
            break
        }
        i += 1
    }
    return d
}

example_app_console_strnicmp :: fn(s1 : string, s2 : string, n_in : i32) -> i32 {
    n := n_in
    i : usize = 0
    d : i32 = 0
    loop {
        if n <= 0 {
            break
        }
        d = example_app_console_toupper(example_app_console_char_at(s1, i))
            - example_app_console_toupper(example_app_console_char_at(s2, i))
        if d != 0 || example_app_console_char_at(s1, i) == 0 {
            break
        }
        i += 1
        n -= 1
    }
    return d
}

/** A copy of s on the heap, the caller's, given back with strings.free_string. */
example_app_console_strdup :: fn(s : string) -> string {
    return strings.clone(s) or_else ""
}

/** Cuts the spaces at the end of the zero-terminated text in s. */
example_app_console_strtrimblanks :: fn(s : mut u8[]) {
    str_end := imgui.text_before_zero(s).count
    loop {
        // Bounds: the text before the zero is never longer than s
        if str_end == 0 || str_end > s.count || s[str_end - 1] != ' ' {
            break
        }
        str_end -= 1
    }
    if str_end < s.count {
        s[str_end] = 0
    }
}

example_app_console_clear_log :: fn(console : ptr[mut ExampleAppConsole]) {
    for i in 0..<console.items.count {
        strings.free_string(console.items[i])
    }
    array_resize(&console.items, 0)
}

example_app_console_add_log :: fn(console : ptr[mut ExampleAppConsole], format_string : string, args : any...) {
    // FIXME-OPT
    buf : u8[1024]
    text :: format_to_buffer(buf[..], format_string, args)
    array_add(&console.items, example_app_console_strdup(text))
}

example_app_console_draw :: fn(
    g : ptr[mut imgui.ImGuiContext],
    console : ptr[mut ExampleAppConsole],
    title : string,
    p_open : ptr[mut bool]
) {
    imgui.set_next_window_size(g, f32.[520, 600], imgui.ImGuiCond.FirstUseEver)
    if !imgui.begin(g, title, p_open) {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 9396, "Examples/Console")

    /*
     * As a specific feature guaranteed by the library, after calling Begin() the last Item represent the title bar.
     * So e.g. IsItemHovered() will return true when hovering the title bar.
     * Here we create a context menu only available from the title bar.
     */
    if imgui.begin_popup_context_item(g) {
        if imgui.menu_item(g, "Close Console") {
            p_open^ = false
        }
        imgui.end_popup(g)
    }

    imgui.text_wrapped(
        g,
        "This example implements a console with basic coloring, completion (TAB key) and history (Up/Down keys). A more elaborate "
            + "implementation may want to store entries along with extra data such as timestamp, emitter, etc."
    )
    imgui.text_wrapped(g, "Enter 'HELP' for help.")

    // TODO: display items starting from the bottom

    if imgui.small_button(g, "Add Debug Text") {
        example_app_console_add_log(console, "% some text", console.items.count)
        example_app_console_add_log(console, "some more text")
        example_app_console_add_log(console, "display very important message here!")
    }
    imgui.same_line(g)
    if imgui.small_button(g, "Add Debug Error") {
        example_app_console_add_log(console, "[error] something went wrong")
    }
    imgui.same_line(g)
    if imgui.small_button(g, "Clear") {
        example_app_console_clear_log(console)
    }
    imgui.same_line(g)
    copy_to_clipboard :: imgui.small_button(g, "Copy")
    // static float t = 0.0f; if (ImGui::GetTime() - t > 0.02f) { t = ImGui::GetTime(); AddLog("Spam %f", t); }

    imgui.separator(g)

    // Options menu
    if imgui.begin_popup(g, "Options") {
        _ = imgui.checkbox(g, "Auto-scroll", &console.auto_scroll)
        imgui.end_popup(g)
    }

    // Options, Filter
    imgui.set_next_item_shortcut(
        g,
        imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.O),
        imgui.ImGuiInputFlags_Tooltip
    )
    if imgui.button(g, "Options") {
        imgui.open_popup(g, "Options")
    }
    imgui.same_line(g)

    imgui.set_next_item_shortcut(
        g,
        imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.F),
        imgui.ImGuiInputFlags_Tooltip
    )
    imgui.set_next_item_width(g, -imgui.FLT_MIN)
    _ = imgui.text_filter_draw_with_hint(g, &console.filter, "##Filter", "Filter (incl -excl)")
    imgui.separator(g)

    // Reserve enough left-over height for 1 separator + 1 input text
    style :: imgui.get_style(g)
    footer_height_to_reserve :: style.separator_size + style.item_spacing.y + imgui.get_frame_height_with_spacing(g)
    if imgui.begin_child(
        g,
        "ScrollingRegion",
        f32.[0, -footer_height_to_reserve],
        imgui.ImGuiChildFlags_NavFlattened,
        imgui.ImGuiWindowFlags_HorizontalScrollbar
    ) {
        if imgui.begin_popup_context_window(g) {
            if imgui.selectable(g, "Clear") {
                example_app_console_clear_log(console)
            }
            imgui.end_popup(g)
        }

        /*
         * Display every line as a separate entry so we can change their color or add custom widgets.
         * If you only want raw text you can use ImGui::TextUnformatted(log.begin(), log.end());
         * NB- if you have thousands of entries this approach may be too inefficient and may require user-side clipping
         * to only process visible items. The clipper will automatically measure the height of your first item and then
         * "seek" to display only items in the visible area.
         * To use the clipper we can replace your standard loop:
         *      for (int i = 0; i < Items.Size; i++)
         *   With:
         *      ImGuiListClipper clipper;
         *      clipper.Begin(Items.Size);
         *      while (clipper.Step())
         *         for (int i = clipper.DisplayStart; i < clipper.DisplayEnd; i++)
         * - That your items are evenly spaced (same height)
         * - That you have cheap random access to your elements (you can access them given their index,
         *   without processing all the ones before)
         * You cannot use this code as-is if a filter is active because it breaks the 'cheap random-access' property.
         * We would need random-access on the post-filtered list.
         * A typical application wanting coarse clipping and filtering may want to pre-compute an array of indices
         * or offsets of items that passed the filtering test, recomputing this array when user changes the filter,
         * and appending new elements as they are inserted. This is left as a task to the user until we can manage
         * to improve this example code!
         * If your items are of variable height:
         * - Splitting them into same-height items would be simpler and facilitate random-seeking into your list.
         * - Consider using manual call to IsRectVisible() and skipping extraneous decoration from your items.
         */
        // Tighten spacing
        imgui.push_style_var(g, imgui.ImGuiStyleVar.ItemSpacing, f32.[4, 1])
        // Until Logging/Capture is ported
        if copy_to_clipboard && imgui.IMGUI_LOGGING_PORTED {
            imgui.log_to_clipboard(g, -1)
        }
        for item in console.items {
            if !imgui.text_filter_pass_filter(&console.filter, item) {
                continue
            }

            /*
             * Normally you would store more information in your item than just a string.
             * (e.g. make Items[] an array of structure, store color/type etc.)
             */
            color : imgui.ImVec4
            has_color := false
            if strings.contains(item, "[error]") {
                color = f32.[1.0, 0.4, 0.4, 1.0]
                has_color = true
            }
            else if strings.starts_with(item, "# ") {
                color = f32.[1.0, 0.8, 0.6, 1.0]
                has_color = true
            }
            if has_color {
                imgui.push_style_color(g, imgui.ImGuiCol.Text, color)
            }
            imgui.text_unformatted(g, item)
            if has_color {
                imgui.pop_style_color(g)
            }
        }
        // Until Logging/Capture is ported
        if copy_to_clipboard && imgui.IMGUI_LOGGING_PORTED {
            imgui.log_finish(g)
        }

        /*
         * Keep up at the bottom of the scroll region if we were already at the bottom at the beginning of the frame.
         * Using a scrollbar or mouse-wheel will take away from the bottom edge.
         */
        if console.scroll_to_bottom || (console.auto_scroll && imgui.get_scroll_y(g) >= imgui.get_scroll_max_y(g)) {
            imgui.set_scroll_here_y(g, 1.0)
        }
        console.scroll_to_bottom = false

        imgui.pop_style_var(g)
    }
    imgui.end_child(g)
    imgui.separator(g)

    // Command-line
    reclaim_focus := false
    input_text_flags :: imgui.ImGuiInputTextFlags_EnterReturnsTrue
        | imgui.ImGuiInputTextFlags_EscapeClearsAll
        | imgui.ImGuiInputTextFlags_CallbackCompletion
        | imgui.ImGuiInputTextFlags_CallbackHistory
    if imgui.input_text(
        g,
        "Input",
        console.input_buf[..],
        input_text_flags,
        example_app_console_text_edit_callback_stub,
        cast[rawptr](console)
    ) {
        s :: console.input_buf[..]
        example_app_console_strtrimblanks(s)
        if s[0] != 0 {
            example_app_console_exec_command(console, imgui.text_before_zero(s))
        }
        s[0] = 0
        reclaim_focus = true
    }

    // Auto-focus on window apparition
    imgui.set_item_default_focus(g)
    if reclaim_focus {
        // Auto focus previous widget
        imgui.set_keyboard_focus_here(g, -1)
    }

    imgui.end(g)
}

example_app_console_exec_command :: fn(console : ptr[mut ExampleAppConsole], command_line : string) {
    example_app_console_add_log(console, "# %\n", command_line)

    /*
     * Insert into history. First find match and delete it so it can be pushed to the back.
     * This isn't trying to be smart or optimal.
     */
    console.history_pos = -1
    for i in 0..<console.history.count #reverse {
        if example_app_console_stricmp(console.history[i], command_line) == 0 {
            strings.free_string(console.history[i])
            array_remove(&console.history, i)
            break
        }
    }
    array_add(&console.history, example_app_console_strdup(command_line))

    // Process command
    if example_app_console_stricmp(command_line, "CLEAR") == 0 {
        example_app_console_clear_log(console)
    }
    else if example_app_console_stricmp(command_line, "HELP") == 0 {
        example_app_console_add_log(console, "Commands:")
        for i in 0..<console.commands.count {
            // Bounds: adding to the log leaves the commands as they are, which the checks can't see through the call
            if i < console.commands.count {
                example_app_console_add_log(console, "- %", console.commands[i])
            }
        }
    }
    else if example_app_console_stricmp(command_line, "HISTORY") == 0 {
        first :: cast[i32](console.history.count) - 10
        for i in cast[usize](if first > 0 { first } else { 0 })..<console.history.count {
            // Bounds: adding to the log leaves the history as it is, which the checks can't see through the call
            if i < console.history.count {
                example_app_console_add_log(console, "%{3}: %\n", i, console.history[i])
            }
        }
    }
    else {
        example_app_console_add_log(console, "Unknown command: '%'\n", command_line)
    }

    // On command input, we scroll to bottom even if AutoScroll==false
    console.scroll_to_bottom = true
}

// In C++11 you'd be better off using lambdas for this sort of forwarding callbacks
example_app_console_text_edit_callback_stub :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    console :: cast[ptr[mut ExampleAppConsole]](data.user_data)
    return example_app_console_text_edit_callback(console, data)
}

example_app_console_text_edit_callback :: fn(
    console : ptr[mut ExampleAppConsole],
    data : ptr[mut imgui.ImGuiInputTextCallbackData]
) -> i32 {
    // AddLog("cursor: %d, selection: %d-%d", data->CursorPos, data->SelectionStart, data->SelectionEnd);
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackCompletion {
        // Example of TEXT COMPLETION

        // Locate beginning of current word
        word_end :: cast[usize](data.cursor_pos)
        word_start := word_end
        loop {
            if word_start == 0 || word_start > data.buf.count {
                break
            }
            c :: data.buf[word_start - 1]
            if c == ' ' || c == '\t' || c == ',' || c == ';' {
                break
            }
            word_start -= 1
        }
        // A copy of the word: deleting it below changes the buffer
        word_buf : u8[256]
        word_buf_end :: min(word_end, data.buf.count)
        word :: format_to_buffer(
            word_buf[..],
            "%",
            string_of_bytes(data.buf[min(word_start, word_buf_end)..<word_buf_end])
        )

        // Build a list of candidates
        candidates : string[..]
        defer array_free(&candidates)
        for command in console.commands {
            if example_app_console_strnicmp(command, word, cast[i32](word_end - word_start)) == 0 {
                array_add(&candidates, command)
            }
        }

        if candidates.count == 0 {
            // No match
            example_app_console_add_log(console, "No match for \"%\"!\n", word)
        }
        else if candidates.count == 1 {
            // Single match. Delete the beginning of the word and replace it entirely so we've got nice casing.
            imgui.input_text_callback_data_delete_chars(data, cast[i32](word_start), cast[i32](word_end - word_start))
            imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, candidates[0])
            imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, " ")
        }
        else {
            /*
             * Multiple matches. Complete as much as we can..
             * So inputting "C"+Tab will complete to "CL" then display "CLEAR" and "CLASSIFY" as matches.
             */
            match_len := word_end - word_start
            loop {
                c : i32 = 0
                all_candidates_matches := true
                for i in 0..<candidates.count {
                    if !all_candidates_matches {
                        break
                    }
                    if i == 0 {
                        c = example_app_console_toupper(example_app_console_char_at(candidates[i], match_len))
                    }
                    else if c == 0
                        || c != example_app_console_toupper(example_app_console_char_at(candidates[i], match_len)) {
                        all_candidates_matches = false
                    }
                }
                if !all_candidates_matches {
                    break
                }
                match_len += 1
            }

            if match_len > 0 {
                imgui.input_text_callback_data_delete_chars(
                    data,
                    cast[i32](word_start),
                    cast[i32](word_end - word_start)
                )
                imgui.input_text_callback_data_insert_chars(
                    data,
                    data.cursor_pos,
                    candidates[0][0..<min(match_len, candidates[0].count)]
                )
            }

            // List matches
            example_app_console_add_log(console, "Possible matches:\n")
            for candidate in candidates {
                example_app_console_add_log(console, "- %\n", candidate)
            }
        }
    }
    else if data.event_flag == imgui.ImGuiInputTextFlags_CallbackHistory {
        // Example of HISTORY
        prev_history_pos :: console.history_pos
        if data.event_key == imgui.ImGuiKey.UpArrow {
            if console.history_pos == -1 {
                console.history_pos = cast[i32](console.history.count) - 1
            }
            else if console.history_pos > 0 {
                console.history_pos -= 1
            }
        }
        else if data.event_key == imgui.ImGuiKey.DownArrow {
            if console.history_pos != -1 {
                console.history_pos += 1
                if console.history_pos >= cast[i32](console.history.count) {
                    console.history_pos = -1
                }
            }
        }

        // A better implementation would preserve the data on the current input line along with cursor position.
        if prev_history_pos != console.history_pos {
            history_str :: if console.history_pos >= 0 && cast[usize](console.history_pos) < console.history.count {
                console.history[cast[usize](console.history_pos)]
            }
            else {
                ""
            }
            imgui.input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
            imgui.input_text_callback_data_insert_chars(data, 0, history_str)
        }
    }
    return 0
}

show_example_app_console :: fn(
    g : ptr[mut imgui.ImGuiContext],
    console : ptr[mut ExampleAppConsole],
    p_open : ptr[mut bool]
) {
    // Upstream's static is constructed before its first use
    if !console.initialized {
        example_app_console_init(console)
    }
    example_app_console_draw(g, console, "Example: Console", p_open)
}
