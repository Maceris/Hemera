package imgui

import intrinsics from "base:intrinsics"
import text_buffer as std_text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section OTHER DEBUG TOOLS (ITEM PICKER, ID STACK TOOL), and ShowFontSelector after it.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DEBUG_TOOLS_PORTED :: true

// [SECTION] OTHER DEBUG TOOLS (ITEM PICKER, ID STACK TOOL)

/**
 * Draw a small cross at current CursorPos in current window's DrawList
 *
 * @param col The cross's color, an IM_COL32.
 */
debug_draw_cursor_pos :: fn(g : ptr[mut ImGuiContext], col : u32 = im_col32(255, 0, 0, 255)) {
    window :: current_window_must(g)
    pos :: window.dc.cursor_pos
    draw_list_add_line_v(window.draw_list, pos.x, pos.y - 3.0, pos.y + 4.0, col, 1.0)
    draw_list_add_line_h(window.draw_list, pos.x - 3.0, pos.x + 4.0, pos.y, col, 1.0)
}

/**
 * Draw a 10px wide rectangle around CurposPos.x using Line Y1/Y2 in current window's DrawList
 *
 * @param col The lines' color, an IM_COL32.
 */
debug_draw_line_extents :: fn(g : ptr[mut ImGuiContext], col : u32 = im_col32(255, 0, 0, 255)) {
    window :: current_window_must(g)
    curr_x :: window.dc.cursor_pos.x
    line_y1 :: if window.dc.is_same_line { window.dc.cursor_pos_prev_line.y } else { window.dc.cursor_pos.y }
    line_y2 :: line_y1 + (if window.dc.is_same_line { window.dc.prev_line_size.y } else { window.dc.curr_line_size.y })
    draw_list_add_line_h(window.draw_list, curr_x - 4.0, curr_x + 5.0, line_y1, col, 1.0)
    draw_list_add_line_v(window.draw_list, curr_x, line_y1, line_y2, col, 1.0)
    draw_list_add_line_h(window.draw_list, curr_x - 4.0, curr_x + 5.0, line_y2, col, 1.0)
}

/**
 * Draw last item rect in ForegroundDrawList (so it is always visible)
 *
 * @param col The rectangle's color, an IM_COL32.
 */
debug_draw_item_rect :: fn(g : ptr[mut ImGuiContext], col : u32 = im_col32(255, 0, 0, 255)) {
    window :: current_window_must(g)
    draw_list_add_rect(
        get_foreground_draw_list_window(g, window),
        g.last_item_data.rect.min,
        g.last_item_data.rect.max,
        col
    )
}

/*
 * [DEBUG] Locate item position/rectangle given an ID.
 * Green
 */
DEBUG_LOCATE_ITEM_COLOR : u32 : im_col32(0, 255, 0, 255)

/**
 * Call sparingly: only 1 at the same time!
 *
 * @param target_id The item to show, located when item_add next meets it; 0 for none.
 */
debug_locate_item :: fn(g : ptr[mut ImGuiContext], target_id : ImGuiID) {
    g.debug_locate_id = target_id
    g.debug_locate_frames = 2
    g.debug_break_in_locate_id = false
}

/**
 * FIXME: Doesn't work over through a modal window, because they clear HoveredWindow.
 * Only call on reaction to a mouse Hover: because only 1 at the same time!
 *
 * @param target_id The item to show while the last item is hovered; 0 for none.
 */
debug_locate_item_on_hover :: fn(g : ptr[mut ImGuiContext], target_id : ImGuiID) {
    if target_id == 0
        || !is_item_hovered(
            g,
            ImGuiHoveredFlags_AllowWhenBlockedByActiveItem | ImGuiHoveredFlags_AllowWhenBlockedByPopup
        ) {
        return void
    }
    debug_locate_item(g, target_id)
    draw_list_add_rect(
        get_foreground_draw_list_window(g, current_window_must(g)),
        g.last_item_data.rect.min - f32.[3.0, 3.0],
        g.last_item_data.rect.max + f32.[3.0, 3.0],
        DEBUG_LOCATE_ITEM_COLOR
    )

    // Can't easily use a context menu here because it will mess with focus, active id etc.
    if g.io.config_debug_is_debugger_present && g.mouse_stationary_timer > 1.0 {
        debug_break_button_tooltip(g, false, "in ItemAdd()")
        if is_key_chord_pressed(g, g.debug_break_key_chord) {
            g.debug_break_in_locate_id = true
        }
    }
}

/**
 * DebugLocateItemResolveWithLastItem: item_add's, when it meets g.debug_locate_id: outline the last item in the
 * foreground draw list, with a line to it from the mouse, and stop locating it. Traps first when the user asked to
 * break (g.debug_break_in_locate_id).
 */
debug_locate_item_resolve_with_last_item :: fn(g : ptr[mut ImGuiContext]) {
    // [DEBUG] Debug break requested by user
    if g.debug_break_in_locate_id {
        intrinsics.trap()
    }

    item_data :: g.last_item_data
    g.debug_locate_id = 0
    draw_list :: get_foreground_draw_list_window(g, current_window_must(g))
    r := item_data.rect
    rect_expand(&r, 3.0)
    p1 :: g.io.mouse_pos
    p2 :: f32.[
        if p1.x < r.min.x { r.min.x } else if p1.x > r.max.x { r.max.x } else { p1.x },
        if p1.y < r.min.y { r.min.y } else if p1.y > r.max.y { r.max.y } else { p1.y }
    ]
    draw_list_add_rect(draw_list, r.min, r.max, DEBUG_LOCATE_ITEM_COLOR)
    draw_list_add_line(draw_list, p1, p2, DEBUG_LOCATE_ITEM_COLOR)
}

/**
 * DebugStartItemPicker: start the item picker; the next click on an item sets g.debug_item_picker_break_id to its ID
 * for a frame, and Escape stops it.
 */
debug_start_item_picker :: fn(g : ptr[mut ImGuiContext]) {
    g.debug_item_picker_active = true
}

/** The item picker's mouse buttons' names, by g.debug_item_picker_mouse_button. */
DEBUG_ITEM_PICKER_MOUSE_BUTTON_NAMES :: string.["Left", "Right", "Middle"]

/*
 * [DEBUG] Item picker tool - start with DebugStartItemPicker() - useful to visually select an item and break into its
 * call-stack.
 */
/** UpdateDebugToolItemPicker: called by new_frame; the item picker's frame, its tooltip included, while it's on. */
update_debug_tool_item_picker :: fn(g : ptr[mut ImGuiContext]) {
    g.debug_item_picker_break_id = 0
    if !g.debug_item_picker_active {
        return void
    }

    hovered_id :: g.hovered_id_previous_frame
    set_mouse_cursor(g, .Hand)
    if is_key_pressed(g, .Escape) {
        g.debug_item_picker_active = false
    }
    change_mapping :: g.io.key_mods == (ImGuiMod_Ctrl | ImGuiMod_Shift)
    if !change_mapping
        && is_mouse_clicked(g, cast[ImGuiMouseButton](g.debug_item_picker_mouse_button))
        && hovered_id != 0 {
        g.debug_item_picker_break_id = hovered_id
        g.debug_item_picker_active = false
    }
    for mouse_button in 0..<3 {
        if change_mapping && is_mouse_clicked(g, cast[ImGuiMouseButton](mouse_button)) {
            g.debug_item_picker_mouse_button = cast[u8](mouse_button)
        }
    }
    set_next_window_bg_alpha(g, 0.70)
    if !begin_tooltip(g) {
        return void
    }
    text(g, "HoveredId: 0x%{08X}", hovered_id)
    text(g, "Press ESC to abort picking.")
    mouse_button_names :: DEBUG_ITEM_PICKER_MOUSE_BUTTON_NAMES
    if change_mapping {
        text(g, "Remap w/ Ctrl+Shift: click anywhere to select new mouse button.")
    }
    else {
        // Bounds: the button is one of the three the loop above sets, which the checks don't see
        button :: min(cast[usize](g.debug_item_picker_mouse_button), mouse_button_names.count - 1)
        text_colored(
            g,
            get_style_color_vec4(g, if hovered_id != 0 { ImGuiCol.Text } else { ImGuiCol.TextDisabled }),
            "Click % Button to break in debugger! (remap w/ Ctrl+Shift)",
            mouse_button_names[button]
        )
    }
    end_tooltip(g)
}

/*
 * Update queries. The steps are: -1: query Stack, >= 0: query each stack item
 * We can only perform 1 ID Info query every frame. This is designed so the GetID() tests are cheap and constant-time
 */
/**
 * DebugItemPathQuery_UpdateAndGetHookId: move a query on a step, restarting it when the ID queried changes.
 *
 * @param id The item to query; 0 for none, which leaves the query inactive.
 * @return The ID debug_hook_id_info waits for this frame (g.debug_hook_id_info_id); 0 for none.
 */
debug_item_path_query_update_and_get_hook_id :: fn(
    g : ptr[mut ImGuiContext],
    query : ptr[mut ImGuiDebugItemPathQuery],
    id : ImGuiID
) -> ImGuiID {
    // Update query. Clear hook when no active query
    if query.main_id != id {
        query.main_id = id
        query.step = -1
        query.complete = false
        array_resize(&query.results, 0)
        text_buffer_resize(g, &query.results_desc_buf, 0)
    }
    query.active = false
    if id == 0 {
        return 0
    }

    // Advance to next stack level when we got our result, or after 2 frames (in case we never get a result)
    if query.step >= 0 && cast[usize](query.step) < query.results.count {
        step_info :: query.results[cast[usize](query.step)]
        if step_info.query_success || step_info.query_frame_count > 2 {
            query.step += 1
        }
    }

    // Update status and hook
    query.complete = cast[i32](query.step) == cast[i32](query.results.count)
    if query.step == -1 {
        query.active = true
        return id
    }
    else if query.step >= 0 && cast[usize](query.step) < query.results.count {
        at :: cast[usize](query.step)
        query.results[at].query_frame_count += 1
        query.active = true
        return query.results[at].id
    }
    return 0
}

// [DEBUG] ID Stack Tool: update query. Called by NewFrame()
/**
 * UpdateDebugToolItemPathQuery: query the hovered item (else the active one) while the ID stack tool was shown last
 * frame, and none otherwise.
 */
update_debug_tool_item_path_query :: fn(g : ptr[mut ImGuiContext]) {
    id : ImGuiID = 0
    if g.debug_id_stack_tool.last_active_frame + 1 == g.frame_count {
        id = if g.hovered_id_previous_frame != 0 { g.hovered_id_previous_frame } else { g.active_id }
    }
    g.debug_hook_id_info_id = debug_item_path_query_update_and_get_hook_id(g, &g.debug_item_path_query, id)
}

/**
 * [DEBUG] ID Stack tool: hooks called by GetID() family functions
 *
 * @param id The ID just made, g.debug_hook_id_info_id.
 * @param data_type What it was made from: .S32, .String, .Pointer or .ID.
 * @param data_id For .S32, the integer as a rawptr, never read through; for .String, the text's first byte; for
 *     .Pointer, the pointer hashed, never read through; null for .ID.
 * @param data_id_end For .String, just past the text's last byte, or null when the text is zero-terminated; else null.
 */
debug_hook_id_info :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    data_type : ImGuiDataType,
    data_id : rawptr,
    data_id_end : rawptr
) {
    query :: &g.debug_item_path_query
    if query.active == false {
        assert(id == 0, "ImGui: the ID stack tool's hook was called with no query active")
        return void
    }
    window :: current_window_must(g)

    /*
     * Step -1: stack query
     * This assumes that the ID was computed with the current ID stack, which tends to be the case for our widget.
     */
    if query.step == -1 {
        assert(query.results.count == 0, "ImGui: the ID stack tool's query has results before its stack query")
        query.step += 1
        array_resize(&query.results, window.id_stack.count + 1)
        for n in 0..<query.results.count {
            query.results[n] = ImGuiStackLevelInfo.{
                id = if n < window.id_stack.count { window.id_stack[n] } else { id },
            }
        }
        return void
    }

    // Step 0+: query for individual level
    assert(query.step >= 0, "ImGui: the ID stack tool's query step is out of order")
    if cast[usize](query.step) != window.id_stack.count {
        return void
    }
    at :: cast[usize](query.step)
    // Bounds: the step is below the results' count while the query is active, which the checks don't see
    if at >= query.results.count {
        return void
    }
    info :: &query.results[at]
    assert(info.id == id && info.query_frame_count > 0, "ImGui: the ID stack tool's hook is for another level")

    if info.desc_offset == -1 {
        result : string = ""
        match data_type {
            case .S32 => {
                // The integer the ID was made from, which the ID stack passes as a rawptr (README, Writing the Code)
                result = im_format_string_to_temp_buffer(g, "%", cast[i32](cast[int](data_id)))
            }
            case .String => {
                result = im_format_string_to_temp_buffer(g, "%", debug_hook_id_info_text(data_id, data_id_end))
            }
            case .Pointer => {
                result = im_format_string_to_temp_buffer(g, "(void*)0x%{016X}", data_id)
            }
            case .ID => {
                /*
                 * PushOverrideID() is often used to avoid hashing twice, which would lead to 2 calls to
                 * DebugHookIdInfo(). We prioritize the first one.
                 */
                result = im_format_string_to_temp_buffer(g, "0x%{08X} [override]", id)
            }
            case _ => assert(false, "ImGui: the ID stack tool can't show this data type")
        }
        info.desc_offset = text_buffer_size(&query.results_desc_buf)
        // Include zero terminator
        text_buffer_append(&query.results_desc_buf, result)
        text_buffer_append(&query.results_desc_buf, "\0")
    }
    info.query_success = true
    if info.data_type == -1 {
        info.data_type = cast[i8](data_type)
    }
}

/**
 * The text an ID was made from, as debug_hook_id_info is given it. The port's own: upstream subtracts the pointers.
 *
 * @param data_id The text's first byte.
 * @param data_id_end Just past its last byte, or null when the text is zero-terminated.
 * @return The text, over its own bytes; good as long as they are.
 */
debug_hook_id_info_text :: fn(data_id : rawptr, data_id_end : rawptr) -> string {
    count : usize = 0
    if data_id_end == null {
        loop {
            count += 1
        }
        while cast[ptr[u8]](data_id + count)^ != 0
    }
    else {
        // Hemera has no pointer difference: the end is walked to (README, Writing the Code)
        loop {
            count += 1
        }
        while data_id + count != data_id_end
    }
    return string_of(cast[ptr[u8]](data_id), count)
}

/**
 * One level of the ID stack tool's result, as text.
 *
 * @param n The level, from 0 to the results' count less 1.
 * @param format_for_ui Whether to quote the text and say where it came from, for the tool's table.
 * @param buf Where the text goes, zero-terminated, cut to fit.
 * @return The text's count, without the terminator.
 */
debug_item_path_query_format_level_info :: fn(
    g : ptr[mut ImGuiContext],
    query : ptr[mut ImGuiDebugItemPathQuery],
    n : i32,
    format_for_ui : bool,
    buf : mut u8[]
) -> i32 {
    at :: cast[usize](n)
    // Bounds: n is one of the results', as the callers pass it
    if n < 0 || at >= query.results.count {
        return debug_item_path_query_format_into(buf, "")
    }
    info :: query.results[at]
    window :: if info.desc_offset == -1 && n == 0 { find_window_by_id(g, info.id) } else { null }
    match window {
        // Source: window name (because the root ID don't call GetID() and so doesn't get hooked)
        case Some(w) => {
            return debug_item_path_query_format_into(
                buf,
                if format_for_ui { "\"%\" [window]" } else { "%" },
                im_hash_skip_uncontributing_prefix(window_name(w))
            )
        }
        case None => {}
    }
    /*
     * Source: GetID() hooks (prioritize over ItemInfo() because we frequently use patterns like: PushID(str),
     * Button("") where they both have same id)
     */
    if info.query_success {
        desc_buf :: text_buffer_begin(&query.results_desc_buf)
        desc :: text_before_zero(string_bytes(string_rest(desc_buf, info.desc_offset)))
        return debug_item_path_query_format_into(
            buf,
            if format_for_ui && info.data_type == cast[i8](ImGuiDataType.String) { "\"%\"" } else { "%" },
            im_hash_skip_uncontributing_prefix(desc)
        )
    }
    // Only start using fallback below when all queries are done, so during queries we don't flickering ??? markers.
    if cast[i32](query.step) < cast[i32](query.results.count) {
        return debug_item_path_query_format_into(buf, "")
    }
    /*
     * Source: ImGuiTestEngine's ItemInfo()
     * Upstream asks it under IMGUI_ENABLE_TEST_ENGINE, as the port always has the engine's hooks
     */
    match imgui_test_engine_find_item_debug_label(g, info.id) {
        case Some(label) => {
            return debug_item_path_query_format_into(
                buf,
                if format_for_ui { "??? \"%\"" } else { "%" },
                im_hash_skip_uncontributing_prefix(label)
            )
        }
        case None => {}
    }
    return debug_item_path_query_format_into(buf, "???")
}

/**
 * ImFormatString: a text formatted into a buffer, zero-terminated, cut to fit. The port's own, for the ID stack tool.
 *
 * @param buf Where the text goes; empty writes nothing.
 * @param format_string Hemera's format, a % for each of args.
 * @return The text's count, without the terminator.
 */
debug_item_path_query_format_into :: fn(buf : mut u8[], format_string : string, args : any...) -> i32 {
    if buf.count == 0 {
        return 0
    }
    formatted := std_text_buffer.make(buf[0..<buf.count - 1])
    std_text_buffer.append_format(&formatted, format_string, args)
    count :: min(formatted.count, buf.count - 1)
    buf[count] = 0
    return cast[i32](count)
}

/**
 * The ID stack tool's result as a path, "//window/level/...", each level's "/" escaped as "\/".
 *
 * @param hex_encode_non_ascii_chars Whether characters past U+00FF are written as "\xNN" for each of their bytes.
 * @return The path, in query.result_path_buf; good until the query's next call.
 */
debug_item_path_query_get_result_as_path :: fn(
    g : ptr[mut ImGuiContext],
    query : ptr[mut ImGuiDebugItemPathQuery],
    hex_encode_non_ascii_chars : bool
) -> string {
    buf :: &query.result_path_buf
    text_buffer_resize(g, buf, 0)
    for stack_n in 0..<cast[i32](query.results.count) {
        level_desc_storage : u8[256]
        level_desc_count :: debug_item_path_query_format_level_info(g, query, stack_n, false, level_desc_storage[..])
        level_desc :: string_of_bytes(
            level_desc_storage[0..<min(cast[usize](level_desc_count), level_desc_storage.count)]
        )
        text_buffer_append(buf, if stack_n == 0 { "//" } else { "/" })
        p : usize = 0
        loop {
            c : u32 = 0
            p_next :: p + cast[usize](im_text_char_from_utf8(&c, level_desc[p..]))
            // Bounds: a character's bytes end at the text's, which the checks don't see
            char_end :: min(p_next, level_desc.count)
            char_bytes :: level_desc[min(p, char_end)..<char_end]
            if c == cast[u32]('/') {
                text_buffer_append(buf, "\\")
            }
            if c < 256 || !hex_encode_non_ascii_chars {
                text_buffer_append(buf, char_bytes)
            }
            else {
                for byte in string_bytes(char_bytes) {
                    text_buffer_appendf(buf, "\\x%{02x}", byte)
                }
            }
            p = p_next
        }
        while p < level_desc.count
    }
    return text_buffer_c_str(buf)
}

/**
 * ID Stack Tool: Display UI
 *
 * @param p_open Where the window's open state is, cleared when its close button is clicked; null for no close button.
 */
show_id_stack_tool_window :: fn(g : ptr[mut ImGuiContext], p_open : ptr[mut bool]? = null) {
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSize) == 0 {
        set_next_window_size(g, f32.[0.0, get_font_size(g) * 8.0], .FirstUseEver)
    }
    if !begin(g, "Dear ImGui ID Stack Tool", p_open) || get_current_window(g).begin_count > 1 {
        end(g)
        return void
    }

    query :: &g.debug_item_path_query
    tool :: &g.debug_id_stack_tool
    tool.last_active_frame = g.frame_count
    result_path :: debug_item_path_query_get_result_as_path(g, query, tool.opt_hex_encode_non_ascii_chars)
    text(g, "0x%{08X}", query.main_id)
    same_line(g)
    metrics_help_marker(
        g,
        "Hover an item with the mouse to display elements of the ID Stack leading to the item's final ID.\nEach level of the stack correspond to a PushID() call.\nAll levels of the stack are hashed together to make the final ID of a widget (ID displayed at the bottom level of the stack).\nRead FAQ entry about the ID stack for details."
    )

    // Ctrl+C to copy path
    time_since_copy :: cast[f32](g.time) - tool.copy_to_clipboard_last_time
    push_style_var_y(g, .FramePadding, 0.0)
    _ = checkbox(g, "Hex-encode non-ASCII", &tool.opt_hex_encode_non_ascii_chars)
    same_line(g)
    _ = checkbox(g, "Ctrl+C: copy path", &tool.opt_copy_to_clipboard_on_ctrl_c)
    pop_style_var(g)
    same_line(g)
    text_colored(
        g,
        if time_since_copy >= 0.0 && time_since_copy < 0.75 && im_mod(time_since_copy, 0.25) < 0.25 * 0.5 {
            f32.[1.0, 1.0, 0.3, 1.0]
        }
        else {
            f32.[0, 0, 0, 0]
        },
        "*COPIED*"
    )
    if tool.opt_copy_to_clipboard_on_ctrl_c
        && shortcut(
            g,
            ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.C),
            ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverFocused
        ) {
        tool.copy_to_clipboard_last_time = cast[f32](g.time)
        set_clipboard_text(g, result_path)
    }

    text(g, "- Path \"%\"", if query.complete { result_path } else { "" })
    // Upstream shows the label under IMGUI_ENABLE_TEST_ENGINE, as the port always has the engine's hooks
    label :: if query.main_id != 0 { imgui_test_engine_find_item_debug_label(g, query.main_id) or_else "" } else { "" }
    text(g, "- Label \"%\"", label)
    separator(g)

    // Display decorated stack
    if query.results.count > 0 && begin_table(g, "##table", 3, ImGuiTableFlags_Borders) {
        id_width :: calc_text_size(g, "0xDDDDDDDD").x
        table_setup_column(g, "Seed", ImGuiTableColumnFlags_WidthFixed, id_width)
        table_setup_column(g, "PushID", ImGuiTableColumnFlags_WidthStretch)
        table_setup_column(g, "Result", ImGuiTableColumnFlags_WidthFixed, id_width)
        table_headers_row(g)
        results_count :: query.results.count
        for n in 0..<results_count {
            // Bounds: n is below the count read before the loop, which drawing the table doesn't change
            if n >= query.results.count {
                break
            }
            info_id :: query.results[n].id
            seed_id :: if n > 0 { query.results[n - 1].id } else { 0 }
            _ = table_next_column(g)
            text(g, "0x%{08X}", seed_id)
            _ = table_next_column(g)
            count :: debug_item_path_query_format_level_info(g, query, cast[i32](n), true, g.temp_buffer[..])
            text_unformatted(g, string_of_bytes(g.temp_buffer[0..<min(cast[usize](count), g.temp_buffer.count)]))
            _ = table_next_column(g)
            text(g, "0x%{08X}", info_id)
            if n == results_count - 1 {
                table_set_bg_color(g, .CellBg, get_color_u32(g, .Header))
            }
        }
        end_table(g)
    }
    end(g)
}

/*
 * Demo helper function to select among loaded fonts.
 * Here we use the regular BeginCombo()/EndCombo() api which is the more flexible one.
 */
/**
 * ShowFontSelector: a combo of io.Fonts's fonts, the current one shown; picking one makes it io.FontDefault.
 *
 * @param label The combo's label, and its ID.
 */
show_font_selector :: fn(g : ptr[mut ImGuiContext], label : string) {
    io :: get_io(g)
    font_current :: get_font(g) or_else trap()
    if begin_combo(g, label, font_get_debug_name(font_current)) {
        atlas :: io.fonts or_else trap()
        for font in atlas.fonts {
            push_id_ptr(g, cast[rawptr](font))
            if selectable(g, font_get_debug_name(font), font == font_current, ImGuiSelectableFlags_SelectOnNav) {
                io.font_default = font
            }
            if font == font_current {
                set_item_default_focus(g)
            }
            pop_id(g)
        }
        end_combo(g)
    }
    same_line(g)
    if (io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0 {
        metrics_help_marker(
            g,
            "- Load additional fonts with io.Fonts->AddFontXXX() functions.\n"
                + "- Read FAQ and docs/FONTS.md for more details."
        )
    }
    else {
        metrics_help_marker(
            g,
            "- Load additional fonts with io.Fonts->AddFontXXX() functions.\n"
                + "- The font atlas is built when calling io.Fonts->GetTexDataAsXXXX() or io.Fonts->Build().\n"
                + "- Read FAQ and docs/FONTS.md for more details.\n"
                + "- Legacy backend: if you need to add/remove fonts at runtime (e.g. for DPI change), do it before calling NewFrame()."
        )
    }
}
