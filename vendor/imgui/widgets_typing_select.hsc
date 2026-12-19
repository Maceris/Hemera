package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Typing-Select support.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TYPING_SELECT_PORTED :: true

// [SECTION] Widgets: Typing-Select support

/*
 * [Experimental] Currently not exposed in public API.
 * Consume character inputs and return search request, if any.
 * This would typically only be called on the focused window or location you want to grab inputs for, e.g.
 *   if (ImGui::IsWindowFocused(...))
 *       if (ImGuiTypingSelectRequest* req = ImGui::GetTypingSelectRequest())
 *           focus_idx = ImGui::TypingSelectFindMatch(req, my_items.size(), [](void*, int n) { return my_items[n]->Name; }, &my_items, -1);
 * However the code is written in a way where calling it from multiple locations is safe (e.g. to obtain buffer).
 */
/**
 * GetTypingSelectRequest: takes this frame's typed characters (g.io.input_queue_characters, emptied) into the search
 * buffer, which it first clears when the search is stale (another focus scope, 1.8 seconds since the last character,
 * a navigation request, an active item, Escape, Enter, or Backspace without AllowBackspace).
 *
 * @param flags ImGuiTypingSelectFlags_AllowBackspace lets Backspace remove the last character;
 *     ImGuiTypingSelectFlags_AllowSingleCharMode reports a repeated character as a single-character search.
 * @return The request, in g.typing_select_state and good until this is next called; null when the buffer is empty.
 *     Its search_buffer is a view of g.typing_select_state.search_buffer.
 */
get_typing_select_request :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiTypingSelectFlags = ImGuiTypingSelectFlags_None
) -> ptr[mut ImGuiTypingSelectRequest]? {
    data :: &g.typing_select_state
    out_request :: &data.request

    /*
     * Clear buffer
     * FIXME: Potentially move to IO config.
     */
    TYPING_SELECT_RESET_TIMER :: 1.80
    // Lock single char matching when repeating same char 4 times
    TYPING_SELECT_SINGLE_CHAR_COUNT_FOR_LOCK :: 4
    if data.search_buffer[0] != 0 {
        clear_buffer := false
        clear_buffer |= g.nav_focus_scope_id != data.focus_scope
        clear_buffer |= cast[f64](data.last_request_time + TYPING_SELECT_RESET_TIMER) < g.time
        clear_buffer |= g.nav_any_request
        // Allow temporary SPACE activation to not interfere
        clear_buffer |= g.active_id != 0 && g.nav_activate_id == 0
        clear_buffer |= is_key_pressed(g, .Escape) || is_key_pressed(g, .Enter)
        clear_buffer |= is_key_pressed(g, .Backspace) && (flags & ImGuiTypingSelectFlags_AllowBackspace) == 0
        // if (clear_buffer) { IMGUI_DEBUG_LOG("GetTypingSelectRequest(): Clear SearchBuffer.\n"); }
        if clear_buffer {
            typing_select_state_clear(g, data)
        }
    }

    // Append to buffer
    buffer_max_len :: cast[i32](data.search_buffer.count) - 1
    buffer_len := typing_select_buffer_len(data)
    select_request := false
    for w in g.io.input_queue_characters {
        w_len :: im_text_count_utf8_bytes_from_char(w)
        // Ignore leading blanks
        if w < 32 || (buffer_len == 0 && im_char_is_blank_w(w)) || buffer_len + w_len > buffer_max_len {
            continue
        }
        w_buf : u8[5]
        _ = im_text_char_to_utf8(&w_buf, w)
        if data.single_char_mode_lock
            && w_len == cast[i32](out_request.single_char_size)
            && typing_select_bytes_equal(w_buf[..], data.search_buffer[..], w_len) {
            // Same character: don't need to append to buffer.
            select_request = true
            continue
        }
        if data.single_char_mode_lock {
            // Different character: clear
            typing_select_state_clear(g, data)
            buffer_len = 0
        }
        // Append
        for n in 0..<cast[usize](w_len + 1) {
            at :: cast[usize](buffer_len) + n
            // Bounds: buffer_len + w_len is at most buffer_max_len, checked above, which the checks don't carry
            if at < data.search_buffer.count && n < w_buf.count {
                data.search_buffer[at] = w_buf[n]
            }
        }
        buffer_len += w_len
        select_request = true
    }
    runtime.array_reset(&g.io.input_queue_characters)

    // Handle backspace
    if (flags & ImGuiTypingSelectFlags_AllowBackspace) != 0
        && is_key_pressed_input_flags(g, .Backspace, ImGuiInputFlags_Repeat) {
        buffer :: typing_select_buffer_view(data, buffer_len)
        p :: im_text_find_previous_utf8_codepoint(buffer, "")
        buffer_len = cast[i32](buffer.count - p.count)
        data.search_buffer[min(cast[usize](buffer_len), data.search_buffer.count - 1)] = 0
    }

    // Return request if any
    if buffer_len == 0 {
        return null
    }
    if select_request {
        data.focus_scope = g.nav_focus_scope_id
        data.last_request_frame = g.frame_count
        data.last_request_time = cast[f32](g.time)
    }
    out_request.flags = flags
    out_request.search_buffer_len = buffer_len
    /*
     * Hemera: a view of g's own buffer stored in g is rejected as a pointer into the stack escaping (g may be on the
     * stack, but then so is what holds the view), so the view is made unchecked.
     */
    view :: typing_select_buffer_view(data, buffer_len)
    out_request.search_buffer = bit_cast[string](usize.[view.count, cast[usize](cast[rawptr](&data.search_buffer))])
    out_request.select_request = data.last_request_frame == g.frame_count
    out_request.single_char_mode = false
    out_request.single_char_size = 0

    /*
     * Calculate if buffer contains the same character repeated.
     * - This can be used to implement a special search mode on first character.
     * - Performed on UTF-8 codepoint for correctness.
     * - SingleCharMode is always set for first input character, because it usually leads to a "next".
     */
    if (flags & ImGuiTypingSelectFlags_AllowSingleCharMode) != 0 {
        buf :: out_request.search_buffer
        c0_len :: cast[usize](im_text_count_utf8_bytes_from_char_str(buf))
        p := c0_len
        loop {
            if !typing_select_bytes_equal(string_bytes(buf), string_bytes(buf[p..]), cast[i32](c0_len)) {
                break
            }
            p += c0_len
        }
        while p < buf.count
        single_char_count :: if p >= buf.count { out_request.search_buffer_len / cast[i32](c0_len) } else { 0 }
        out_request.single_char_mode = single_char_count > 0 || data.single_char_mode_lock
        out_request.single_char_size = cast[i8](c0_len)
        // From now on we stop search matching to lock to single char mode.
        data.single_char_mode_lock |= single_char_count >= TYPING_SELECT_SINGLE_CHAR_COUNT_FOR_LOCK
    }

    return out_request
}

/** The search buffer's first len bytes (at most all of it), as a string. The port's own. */
typing_select_buffer_view :: fn(data : ptr[ImGuiTypingSelectState], len : i32) -> string {
    return string_of_bytes(data.search_buffer[..<min(cast[usize](max(len, 0)), data.search_buffer.count)])
}

/** The search buffer's length in bytes, up to its 0, as upstream's ImStrlen(data->SearchBuffer). The port's own. */
typing_select_buffer_len :: fn(data : ptr[ImGuiTypingSelectState]) -> i32 {
    for c, n in data.search_buffer {
        if c == 0 {
            return cast[i32](n)
        }
    }
    return cast[i32](data.search_buffer.count)
}

/**
 * Whether the first count bytes of a and b are the same, as upstream's memcmp(a, b, count) == 0; false when either is
 * shorter than count. The port's own.
 */
typing_select_bytes_equal :: fn(a : u8[], b : u8[], count : i32) -> bool {
    n :: cast[usize](max(count, 0))
    if a.count < n || b.count < n {
        return false
    }
    for i in 0..<n {
        if a[i] != b[i] {
            return false
        }
    }
    return true
}

/**
 * ImStrimatchlen: how many of s1's bytes match s2's from the start, ASCII letters compared case-insensitively.
 *
 * @param s1 The text to match, all of it (upstream's s1 to s1_end).
 * @param s2 The text matched against; it ends at its end, or a 0 byte, as upstream's zero-terminated one.
 * @return The count of leading bytes that match, 0 to s1.count.
 */
im_strimatchlen :: fn(s1 : string, s2 : string) -> i32 {
    match_len : i32 = 0
    at : usize = 0
    loop {
        if im_to_upper(str_char_at(s1, at)) != im_to_upper(str_char_at(s2, at)) {
            break
        }
        at += 1
        match_len += 1
    }
    while at < s1.count
    return match_len
}

/*
 * Default handler for finding a result for typing-select. You may implement your own.
 * You might want to display a tooltip to visualize the current request SearchBuffer
 * When SingleCharMode is set:
 * - it is better to NOT display a tooltip or other on-screen display indicator.
 * - the index of the currently focused item is required.
 *   if your SetNextItemSelectionUserData() values are indices, you can obtain it from ImGuiMultiSelectIO::NavIdItem,
 *   otherwise from g.NavLastValidSelectionUserData.
 */
/**
 * TypingSelectFindMatch: the item a typing-select request picks.
 *
 * @param req The request from get_typing_select_request; null (as when there's none) gives -1.
 * @param items_count The items, 0 or more.
 * @param get_item_name_func Given user_data and an index from 0 to items_count - 1, that item's name.
 * @param user_data Passed to get_item_name_func.
 * @param nav_item_idx The index of the item navigation is on, or -1 for none: in single-character mode, the match after
 *     it is picked.
 * @return The item's index, or -1 when the request isn't new this frame or nothing matches.
 */
typing_select_find_match :: fn(
    g : ptr[mut ImGuiContext],
    req : ptr[mut ImGuiTypingSelectRequest]?,
    items_count : i32,
    get_item_name_func : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr,
    nav_item_idx : i32
) -> i32 {
    // Support NULL parameter so both calls can be done from same spot.
    r :: match req {
        case Some(it) => it
        case None => return -1
    }
    if r.select_request == false {
        return -1
    }
    idx : i32 = -1
    if r.single_char_mode && (r.flags & ImGuiTypingSelectFlags_AllowSingleCharMode) != 0 {
        idx = typing_select_find_next_single_char_match(r, items_count, get_item_name_func, user_data, nav_item_idx)
    }
    else {
        idx = typing_select_find_best_leading_match(r, items_count, get_item_name_func, user_data)
    }
    if idx != -1 {
        // Until Keyboard/Gamepad Navigation is ported
        if IMGUI_NAVIGATION_PORTED {
            set_nav_cursor_visible_after_move(g)
        }
    }
    return idx
}

// Special handling when a single character is repeated: perform search on a single letter and goes to next.
/**
 * TypingSelectFindNextSingleCharMatch: the next item, after nav_item_idx and wrapping around, whose name starts with
 * the request's character.
 *
 * @return The item's index; the first match when nav_item_idx is -1; -1 when none matches.
 */
typing_select_find_next_single_char_match :: fn(
    req : ptr[mut ImGuiTypingSelectRequest],
    items_count : i32,
    get_item_name_func : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr,
    nav_item_idx : i32
) -> i32 {
    /*
     * FIXME: Assume selection user data is index. Would be extremely practical.
     * if (nav_item_idx == -1)
     *    nav_item_idx = (int)g.NavLastValidSelectionUserData;
     */

    single_char :: req.search_buffer[..<min(cast[usize](max(req.single_char_size, 0)), req.search_buffer.count)]
    first_match_idx : i32 = -1
    return_next_match := false
    for idx in 0..<items_count {
        item_name :: get_item_name_func(user_data, idx)
        if im_strimatchlen(single_char, item_name) < cast[i32](req.single_char_size) {
            continue
        }
        // Return next matching item after current item.
        if return_next_match {
            return idx
        }
        // Return first match immediately if we don't have a nav_item_idx value.
        if first_match_idx == -1 && nav_item_idx == -1 {
            return idx
        }
        // Record first match for wrapping.
        if first_match_idx == -1 {
            first_match_idx = idx
        }
        // Record that we encountering nav_item so we can return next match.
        if nav_item_idx == idx {
            return_next_match = true
        }
    }
    // First result
    return first_match_idx
}

/**
 * TypingSelectFindBestLeadingMatch: the first item whose name starts with the most of the request's text.
 *
 * @return The item's index, or -1 when no name starts with even its first character.
 */
typing_select_find_best_leading_match :: fn(
    req : ptr[mut ImGuiTypingSelectRequest],
    items_count : i32,
    get_item_name_func : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr
) -> i32 {
    longest_match_idx : i32 = -1
    longest_match_len : i32 = 0
    for idx in 0..<items_count {
        item_name :: get_item_name_func(user_data, idx)
        match_len :: im_strimatchlen(req.search_buffer, item_name)
        if match_len <= longest_match_len {
            continue
        }
        longest_match_idx = idx
        longest_match_len = match_len
        if match_len == req.search_buffer_len {
            break
        }
    }
    return longest_match_idx
}

/** DebugNodeTypingSelectState: the typing-select state as text, for the metrics window. */
debug_node_typing_select_state :: fn(g : ptr[mut ImGuiContext], data : ptr[mut ImGuiTypingSelectState]) {
    text(g, "SearchBuffer = \"%\"", typing_select_buffer_view(data, typing_select_buffer_len(data)))
    text(
        g,
        "SingleCharMode = %, Size = %, Lock = %",
        if data.request.single_char_mode { 1 } else { 0 },
        data.request.single_char_size,
        if data.single_char_mode_lock { 1 } else { 0 }
    )
    text(g, "LastRequest = time: %{.2}, frame: %", data.last_request_time, data.last_request_frame)
}
