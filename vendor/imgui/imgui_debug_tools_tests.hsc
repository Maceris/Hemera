package imgui

import testing from "std:testing"

/*
 * Tests of the DEBUG LOG WINDOW and OTHER DEBUG TOOLS sections, upstream's behavior as the expectation: the debug
 * log's lines and outputs, the ID stack tool's query, item locating and the item picker.
 */

/** Where nothing is: no window there, and no item. */
DEBUG_TOOLS_NOWHERE :: f32.[600, 400]

/** What the debug tools' tests keep between frames. */
DebugToolsState :: struct {
    /** The button's rectangle and ID, the last frame. */
    button_rect : ImRect,
    button_id : ImGuiID,
    /** The text's rectangle, the last frame; the hovered ID's when the mouse is over one. */
    text_rect : ImRect,
    /** The lines the test engine's log hook was given, joined, each with "|" after it. */
    hook_lines : u8[256],
    hook_lines_count : usize,
}

/**
 * A frame: the mouse as asked, and a window "W" at (20, 20), 300 by 200, with a button "a/b" in ID "Outer" and int 5,
 * and a text with an ID in it under it.
 */
debug_tools_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, state : ptr[mut DebugToolsState]) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[300, 200], .Always)
    _ = begin(g, "W")
    push_id(g, "Outer")
    push_id_int(g, 5)
    _ = button(g, "a/b")
    state.button_rect = g.last_item_data.rect
    state.button_id = g.last_item_data.id
    pop_id(g)
    pop_id(g)
    debug_text_unformatted_with_locate_item(g, "at 0x0000ABCD here")
    state.text_rect = g.last_item_data.rect
    end(g)
    render(g)
}

/** A context whose debug log goes nowhere but its buffer, so the tests print nothing. */
new_quiet_ui :: fn() -> ptr[mut UiFixture] {
    ui :: new_ui()
    ui.g.debug_log_flags &= ~(ImGuiDebugLogFlags_OutputToTTY | ImGuiDebugLogFlags_OutputToDebugger)
    return ui
}

/** The test engine's log hook for the tests: each line into the DebugToolsState that g.io.user_data points at. */
debug_tools_log_hook :: fn(g : ptr[mut ImGuiContext], text : string) {
    state :: cast[ptr[mut DebugToolsState]](g.io.user_data)
    for c in string_bytes(text) {
        debug_tools_hook_add(state, c)
    }
    debug_tools_hook_add(state, '|')
}

/** A byte to the lines the log hook was given, while there's room. */
debug_tools_hook_add :: fn(state : ptr[mut DebugToolsState], c : u8) {
    if state.hook_lines_count < state.hook_lines.count {
        state.hook_lines[state.hook_lines_count] = c
        state.hook_lines_count += 1
    }
}

the_debug_log_prefixes_each_line_with_its_frame_and_indexes_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    g.frame_count = 42
    debug_log(g, "first %\n", 1)
    set_context_name(g, "Ctx")
    debug_log(g, "second\n")
    testing.expect_eq(
        t,
        text_buffer_c_str(&g.debug_log_buf),
        "[00042] first 1\n[Ctx] [00042] second\n",
        "the frame with 5 digits, after the context's name when it has one"
    )
    testing.expect_eq(t, text_index_size(&g.debug_log_index), 2, "a line each")
    buf :: text_buffer_c_str(&g.debug_log_buf)
    testing.expect_eq(t, text_index_get_line_begin(&g.debug_log_index, buf, 1), "[Ctx] [00042] second\n", "line 1")
    return .Ok
}

the_debug_log_goes_to_the_test_engine_without_its_newline #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    // On the heap, as g.io.user_data keeps it
    state :: new(DebugToolsState)
    defer free(state)
    g.io.user_data = cast[rawptr](state)
    g.test_engine_hooks.log = debug_tools_log_hook
    debug_log(g, "not sent\n")
    g.debug_log_flags |= ImGuiDebugLogFlags_OutputToTestEngine
    debug_log(g, "sent\n")
    debug_log(g, "no newline")
    g.test_engine_hooks.log = null
    testing.expect_eq(
        t,
        string_of_bytes(state.hook_lines[0..<min(state.hook_lines_count, state.hook_lines.count)]),
        "[00000] sent|[00000] no newline|",
        "only with OutputToTestEngine, the trailing \"\\n\" dropped"
    )
    return .Ok
}

errors_are_counted_when_their_log_is_off #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    g.debug_log_flags &= ~ImGuiDebugLogFlags_EventError
    imgui_debug_log_error(g, "lost\n")
    testing.expect_eq(t, g.debug_log_skipped_errors, 1, "skipped and counted")
    testing.expect_eq(t, text_buffer_size(&g.debug_log_buf), 0, "nothing logged")
    g.debug_log_flags |= ImGuiDebugLogFlags_EventError
    imgui_debug_log_error(g, "kept\n")
    testing.expect_eq(t, text_buffer_c_str(&g.debug_log_buf), "[00000] kept\n", "logged once on")
    return .Ok
}

the_id_stack_tool_finds_the_hovered_items_path #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    state := DebugToolsState.{}
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    over :: (state.button_rect.min + state.button_rect.max) * 0.5
    for frame in 0..<16 {
        // What show_id_stack_tool_window does to keep the query going, without its window
        g.debug_id_stack_tool.last_active_frame = g.frame_count
        debug_tools_frame(g, over, false, &state)
    }
    query :: &g.debug_item_path_query
    testing.expect_eq(t, query.main_id, state.button_id, "the hovered button is queried")
    testing.expect(t, query.complete, "every level found")
    testing.expect_eq(t, query.results.count, 4, "the window, \"Outer\", 5 and the button")
    testing.expect_eq(
        t,
        debug_item_path_query_get_result_as_path(g, query, true),
        "//W/Outer/5/a\\/b",
        "the window's name, the pushed string and integer, then the label with its \"/\" escaped"
    )
    ui_text : u8[64]
    count :: debug_item_path_query_format_level_info(g, query, 1, true, ui_text[..])
    testing.expect_eq(t, string_of_bytes(ui_text[0..<min(cast[usize](count), 64)]), "\"Outer\"", "quoted in the tool")
    count_window :: debug_item_path_query_format_level_info(g, query, 0, true, ui_text[..])
    testing.expect_eq(
        t,
        string_of_bytes(ui_text[0..<min(cast[usize](count_window), 64)]),
        "\"W\" [window]",
        "the window, by its name"
    )

    // The tool closed: the query stops
    debug_tools_frame(g, over, false, &state)
    debug_tools_frame(g, over, false, &state)
    testing.expect_eq(t, g.debug_hook_id_info_id, 0, "no hook once the tool isn't shown")
    testing.expect_eq(t, query.results.count, 0, "and no results")
    return .Ok
}

the_id_stack_tools_path_hex_encodes_what_is_past_latin_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    query :: &g.debug_item_path_query
    // A query done by hand: one level, from a string hook
    query.main_id = 1
    query.step = 0
    query.complete = true
    array_add(&query.results, ImGuiStackLevelInfo.{id = 1, query_success = true, desc_offset = 0})
    text_buffer_append(&query.results_desc_buf, "a\u{e9}\u{2192}\0")
    testing.expect_eq(
        t,
        debug_item_path_query_get_result_as_path(g, query, true),
        "//a\u{e9}\\xe2\\x86\\x92",
        "a character past U+00FF as its bytes in hex"
    )
    testing.expect_eq(t, debug_item_path_query_get_result_as_path(g, query, false), "//a\u{e9}\u{2192}", "or as it is")
    return .Ok
}

hovering_an_id_in_a_text_locates_its_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    state := DebugToolsState.{}
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    // Over the "0x0000ABCD" after "at "
    text_rect :: state.text_rect
    x :: text_rect.min.x + calc_text_size(g, "at 0x0000").x
    over :: f32.[im_trunc(x), im_trunc((text_rect.min.y + text_rect.max.y) * 0.5)]
    debug_tools_frame(g, over, false, &state)
    debug_tools_frame(g, over, false, &state)
    testing.expect_eq(t, g.debug_locate_id, 0xABCD, "the ID under the mouse is located")
    testing.expect_eq(t, cast[i32](g.debug_locate_frames), 2, "for two frames")

    // Over "at ": nothing
    debug_locate_item(g, 0)
    left :: f32.[text_rect.min.x + 2, over.y]
    debug_tools_frame(g, left, false, &state)
    debug_tools_frame(g, left, false, &state)
    testing.expect_eq(t, g.debug_locate_id, 0, "nothing located off the ID")
    return .Ok
}

a_located_item_is_resolved_when_it_is_added #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    state := DebugToolsState.{}
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    debug_locate_item(g, state.button_id)
    testing.expect_eq(t, g.debug_locate_id, state.button_id, "set")
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    testing.expect_eq(t, g.debug_locate_id, 0, "cleared when item_add met the button")
    return .Ok
}

the_item_picker_picks_the_clicked_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    state := DebugToolsState.{}
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    debug_start_item_picker(g)
    over :: (state.button_rect.min + state.button_rect.max) * 0.5
    debug_tools_frame(g, over, false, &state)
    debug_tools_frame(g, over, false, &state)
    testing.expect(t, g.debug_item_picker_active, "picking")
    testing.expect_eq(t, g.mouse_cursor, ImGuiMouseCursor.Hand, "with the hand cursor")
    /*
     * The click's frame doesn't draw the button: item_add would break into the debugger on it (IM_DEBUG_BREAK, a
     * trap here)
     */
    io_add_mouse_button_event(&g.io, 0, true)
    new_frame(g)
    testing.expect(t, !g.debug_item_picker_active, "done on the click")
    testing.expect_eq(t, g.debug_item_picker_break_id, state.button_id, "the hovered button picked")
    render(g)
    io_add_mouse_button_event(&g.io, 0, false)
    new_frame(g)
    testing.expect_eq(t, g.debug_item_picker_break_id, 0, "for that frame only")
    render(g)
    return .Ok
}

the_debug_log_window_shows_the_log #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    g.debug_log_flags |= ImGuiDebugLogFlags_EventClipper
    for frame in 0..<3 {
        g.io.mouse_pos = DEBUG_TOOLS_NOWHERE
        new_frame(g)
        debug_log(g, "line in frame %\n", g.frame_count)
        open := true
        show_debug_log_window(g, &open)
        render(g)
    }
    window :: find_window_by_name(g, "Dear ImGui Debug Log") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window")
        }
    testing.expect(t, window.active || window.was_active, "shown")
    testing.expect_eq(t, text_index_size(&g.debug_log_index), 3, "a line each frame")
    testing.expect(
        t,
        (g.debug_log_flags & ImGuiDebugLogFlags_EventClipper) != 0,
        "the clipper's flag, off while the log is listed, restored"
    )
    return .Ok
}

the_id_stack_tool_window_keeps_the_query_going #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    state := DebugToolsState.{}
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    debug_tools_frame(g, DEBUG_TOOLS_NOWHERE, false, &state)
    over :: (state.button_rect.min + state.button_rect.max) * 0.5
    for frame in 0..<16 {
        io_add_mouse_pos_event(&g.io, over.x, over.y)
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], .Always)
        set_next_window_size(g, f32.[300, 200], .Always)
        _ = begin(g, "W")
        push_id(g, "Outer")
        push_id_int(g, 5)
        _ = button(g, "a/b")
        pop_id(g)
        pop_id(g)
        end(g)
        set_next_window_pos(g, f32.[340, 20], .Always)
        open := true
        show_id_stack_tool_window(g, &open)
        render(g)
    }
    testing.expect(t, find_window_by_name(g, "Dear ImGui ID Stack Tool") != null, "the tool's window")
    testing.expect_eq(t, g.debug_id_stack_tool.last_active_frame, g.frame_count, "marked active this frame")
    testing.expect(t, g.debug_item_path_query.complete, "the hovered button's query done")
    testing.expect_eq(
        t,
        debug_item_path_query_get_result_as_path(g, &g.debug_item_path_query, true),
        "//W/Outer/5/a\\/b",
        "its path"
    )
    return .Ok
}

/** A frame with the font selector in a window "Fonts" at (20, 20), the mouse as asked. */
font_selector_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], .Always)
    set_next_window_size(g, f32.[300, 200], .Always)
    _ = begin(g, "Fonts")
    show_font_selector(g, "Fonts##Selector")
    end(g)
    render(g)
}

/** A click at a point: a frame with the button down there, then one with it up. */
font_selector_click :: fn(g : ptr[mut ImGuiContext], at : ImVec2) {
    font_selector_frame(g, at, false)
    font_selector_frame(g, at, true)
    font_selector_frame(g, at, false)
}

the_font_selector_picks_the_default_font #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_quiet_ui()
    defer free_ui(ui)
    g :: ui.g
    font_selector_frame(g, DEBUG_TOOLS_NOWHERE, false)
    font_selector_frame(g, DEBUG_TOOLS_NOWHERE, false)
    window :: find_window_by_name(g, "Fonts") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window")
        }
    // The combo is the window's first item
    font_selector_click(g, window.dc.cursor_start_pos + f32.[5, 5])
    // The list appears hidden for a frame while it fits
    font_selector_frame(g, DEBUG_TOOLS_NOWHERE, false)
    font_selector_frame(g, DEBUG_TOOLS_NOWHERE, false)
    testing.expect_eq(t, g.open_popup_stack.count, 1, "the combo's list opened")
    popup_window :: if g.open_popup_stack.count == 1 { g.open_popup_stack[0].window } else { null }
    list :: popup_window or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the list's window")
        }
    testing.expect(t, g.io.font_default == null, "no font picked yet")
    // The atlas's one font, the list's first item
    font_selector_click(g, list.dc.cursor_start_pos + f32.[5, 5])
    testing.expect(t, g.io.font_default != null && g.io.font_default == get_font(g), "the font picked as the default")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "and the list closed")
    return .Ok
}
