package imgui_test_suite

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * What the suite's tests share that isn't an ImGuiTestContext method: gates for the sections a test needs, text
 * buffers read and written as upstream's char[] are, small widgets upstream's tests define for themselves (Splitter),
 * the tables helpers (with reads of a table's arrays that the bounds checks can follow), the .ini helpers, whether a
 * test can check vertex offsets, and a growable string the InputText tests edit, as
 * upstream's suite edits the test engine's Str. The string and its InputText wrapper are the port's own, written from
 * what the tests ask of them and from Dear ImGui's misc/cpp/imgui_stdlib.cpp (MIT), which wraps std::string the same
 * way.
 */

// [SECTION] Gates

/** Whether every section of the tables (imgui_tables.cpp) is ported, for a test that draws a table. */
TABLES_PORTED :: imgui.TABLES_MAIN_PORTED
    && imgui.TABLES_ACCESSORS_PORTED
    && imgui.TABLES_COLUMN_CHANGES_PORTED
    && imgui.TABLES_COLUMN_WIDTHS_PORTED
    && imgui.TABLES_CONTEXT_MENU_PORTED
    && imgui.TABLES_DRAWING_PORTED
    && imgui.TABLES_GARBAGE_COLLECTION_PORTED
    && imgui.TABLES_HEADERS_PORTED
    && imgui.TABLES_ROWS_PORTED
    && imgui.TABLES_SETTINGS_PORTED
    && imgui.TABLES_SORTING_PORTED

// [SECTION] Text buffers

/**
 * A zero-terminated text buffer as a string, as upstream's char[] is read: the bytes before the first zero, or all of
 * them if there's none. Good while the buffer is.
 */
c_string :: fn(buffer : u8[]) -> string {
    for c, i in buffer {
        if c == 0 {
            return string_of_bytes(buffer[0..<i])
        }
    }
    return string_of_bytes(buffer)
}

/**
 * ImStrncpy(buf, text, count): copy text into a byte buffer as a C string, cut to leave room for its 0, and zero what
 * follows.
 */
buffer_set :: fn(buf : mut u8[], text : string) {
    if buf.count == 0 {
        return void
    }
    bytes :: string_bytes(text)
    count :: min(bytes.count, buf.count - 1)
    for i in 0..<buf.count {
        buf[i] = if i < count { bytes[i] } else { 0 }
    }
}

/**
 * Str30f(format, ...).c_str(): text formatted into storage the caller owns, cut to its size.
 *
 * @param storage Where the text is written; the result is a view of it.
 * @param format_string A format string, Hemera's, as the port's are.
 * @param args The format's values.
 * @return The formatted text, in storage.
 */
format_into :: fn(storage : mut u8[], format_string : string, args : any...) -> string {
    buffer := text_buffer.make(storage)
    text_buffer.append_format(&buffer, format_string, args)
    return text_buffer.as_string(&buffer)
}

// [SECTION] Widgets

/** How thick splitter's bar is, in pixels. */
SPLITTER_THICKNESS : f32 : 8.0

/**
 * Splitter(): a bar between two sizes laid along an axis, dragging which moves size from one to the other, their sum
 * kept. The bar sits at the cursor, size_1 along the axis, across the space left on the other axis; it adds no layout.
 *
 * @param g The context, in a window.
 * @param str_id The bar's ID, in the window's ID stack.
 * @param size_1 The first size, in pixels, which dragging toward the axis's end grows.
 * @param size_2 The second size, which dragging toward the axis's end shrinks.
 * @param axis The axis the sizes are along.
 * @param anchor Which size the bar follows when the window resizes: +1 the first, -1 the second. Only +1 is laid out
 *     here, with the bar after size_1.
 * @param min_size_1 The least the first size may be dragged to.
 * @param min_size_2 The least the second may be.
 * @return Whether it was dragged this frame.
 */
splitter :: fn(
    g : ptr[mut imgui.ImGuiContext],
    str_id : string,
    size_1 : ptr[mut f32],
    size_2 : ptr[mut f32],
    axis : imgui.ImGuiAxis,
    anchor : i32 = 0,
    min_size_1 : f32 = 0.0,
    min_size_2 : f32 = 0.0
) -> bool {
    window :: imgui.get_current_window(g)
    id :: imgui.window_get_id(g, window, str_id)
    origin :: window.dc.cursor_pos
    avail :: imgui.get_content_region_avail(g)
    bb := imgui.ImRect.{}
    if axis == .X {
        bb.min = origin + f32.[size_1^, 0]
        bb.max = bb.min + f32.[SPLITTER_THICKNESS, avail.y]
    }
    else {
        bb.min = origin + f32.[0, size_1^]
        bb.max = bb.min + f32.[avail.x, SPLITTER_THICKNESS]
    }
    return imgui.splitter_behavior(g, bb, id, axis, size_1, size_2, min_size_1, min_size_2, 0.0, 0.0, 0)
}

// [SECTION] Tables

/**
 * TableDiscardInstanceAndSettings(): forget a table, as if it had never been submitted: its instance is removed and
 * its saved settings, if any, are discarded (their ID cleared, so no table finds them), so the next begin_table makes
 * it anew from its flags.
 *
 * @param g The context.
 * @param table_id The table's ID, as begin_table's str_id hashes it in its window.
 */
table_discard_instance_and_settings :: fn(g : ptr[mut imgui.ImGuiContext], table_id : imgui.ImGuiID) {
    match imgui.table_find_by_id(g, table_id) {
        case Some(table) => imgui.table_remove(g, table)
        case None => {}
    }
    match imgui.table_settings_find_by_id(g, table_id) {
        case Some(settings) => settings.id = 0
        case None => {}
    }
}

/**
 * TableGetHeaderID(): the ID of a table's column header, as table_headers_row submits it (the column's index pushed,
 * then its name), by the column's name.
 *
 * @param ctx The test's context; a failure is recorded if the table has no such column.
 * @param table The table.
 * @param column The column's name, as table_setup_column gave it.
 * @param instance_no Which of the table's instances, 0 for the first.
 * @return The header's ID; 0 if there's no such column.
 */
table_get_header_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column : string,
    instance_no : i32 = 0
) -> imgui.ImGuiID {
    for column_n in 0..<table.columns_count {
        if strings.equal(imgui.table_get_column_name_table(table, column_n), column) {
            return table_get_header_id_int(ctx, table, column_n, instance_no)
        }
    }
    report(ctx, "TableGetHeaderID: the table has no column of that name", ImGuiTestOpFlags_None)
    return 0
}

/** TableGetHeaderID(table, column_n, instance_no): a header's ID by its column's index. */
table_get_header_id_int :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    instance_no : i32 = 0
) -> imgui.ImGuiID {
    g :: ctx.ui_context
    seed :: if instance_no > 0 { imgui.table_get_instance_id(table, instance_no) } else { table.id }
    column_id :: imgui.get_id_with_seed_int(g, column_n, seed)
    return imgui.im_hash_str(imgui.table_get_column_name_table(table, column_n), column_id)
}

/**
 * table->Columns[column_n]: a table's column, by its index. Out of range (upstream would read past the array), a
 * failure is recorded and the first column is given, so the test goes on to fail its own checks.
 *
 * @param ctx The test's context.
 * @param table The table.
 * @param column_n The column's index, 0 to table.columns_count - 1.
 * @return The column; good while the table is.
 */
table_column :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    location := #caller_location
) -> ptr[mut imgui.ImGuiTableColumn] {
    // Bounds: the table's columns are as many as columns_count, which the checks can't follow
    if column_n >= 0 && cast[usize](column_n) < table.columns.count {
        return cast[ptr[mut imgui.ImGuiTableColumn]](&table.columns[cast[usize](column_n)])
    }
    report(ctx, "table->Columns[]: no column of that index", ImGuiTestOpFlags_None, location)
    if table.columns.count == 0 {
        // begin_table makes at least one column
        assert(false, "a table with no columns")
        intrinsics.trap()
    }
    return cast[ptr[mut imgui.ImGuiTableColumn]](&table.columns[0])
}

/**
 * table->DisplayOrderToIndex[order_n]: which column is shown at a place, by the place's index. Out of range, a failure
 * is recorded and -1 given.
 *
 * @param ctx The test's context.
 * @param table The table.
 * @param order_n The place, 0 for the leftmost, to table.columns_count - 1.
 * @return The column's index.
 */
table_display_order_to_index :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    order_n : i32,
    location := #caller_location
) -> i32 {
    if order_n >= 0 && cast[usize](order_n) < table.display_order_to_index.count {
        return cast[i32](table.display_order_to_index[cast[usize](order_n)])
    }
    report(ctx, "table->DisplayOrderToIndex[]: no place of that index", ImGuiTestOpFlags_None, location)
    return -1
}

/**
 * sort_specs->Specs[n]: one of a table's sort specs, by its index. Out of range, a failure is recorded and a spec of
 * all zeroes (column 0, no direction) given.
 *
 * @param ctx The test's context.
 * @param sort_specs The specs, as table_get_sort_specs gives them.
 * @param n Which, 0 to sort_specs.specs_count - 1.
 * @return The spec, a copy.
 */
table_sort_spec :: fn(
    ctx : ptr[mut ImGuiTestContext],
    sort_specs : ptr[imgui.ImGuiTableSortSpecs],
    n : i32,
    location := #caller_location
) -> imgui.ImGuiTableColumnSortSpecs {
    match sort_specs.specs {
        case Some(specs) => {
            if n >= 0 && n < sort_specs.specs_count {
                all :: view_of(specs, cast[usize](sort_specs.specs_count))
                if cast[usize](n) < all.count {
                    return all[cast[usize](n)]
                }
            }
        }
        case None => {}
    }
    report(ctx, "sort_specs->Specs[]: no spec of that index", ImGuiTestOpFlags_None, location)
    return imgui.ImGuiTableColumnSortSpecs.{}
}

/**
 * TableDiscardInstance(): forget a table's instance, as if it had never been submitted, keeping its saved settings,
 * which the next begin_table loads.
 *
 * @param g The context.
 * @param table_id The table's ID.
 */
table_discard_instance :: fn(g : ptr[mut imgui.ImGuiContext], table_id : imgui.ImGuiID) {
    match imgui.table_find_by_id(g, table_id) {
        case Some(table) => imgui.table_remove(g, table)
        case None => {}
    }
}

/**
 * TableDiscardSettings(): discard a table's saved settings, if it has any (their ID cleared, so no table finds them),
 * keeping its instance.
 *
 * @param g The context.
 * @param table_id The table's ID.
 */
table_discard_settings :: fn(g : ptr[mut imgui.ImGuiContext], table_id : imgui.ImGuiID) {
    match imgui.table_settings_find_by_id(g, table_id) {
        case Some(settings) => settings.id = 0
        case None => {}
    }
}

// [SECTION] .ini data

/**
 * SaveIniSettingsToVector(): every setting as .ini text, as save_ini_settings_to_memory gives it, copied into an array
 * with a 0 after (upstream's ImVector<char> holds the terminator).
 *
 * @param g The context.
 * @param out Where it goes, what it held before replaced; from the default allocator, which the caller frees.
 */
save_ini_settings_to_vector :: fn(g : ptr[mut imgui.ImGuiContext], out : ptr[mut u8[..]]) {
    text :: imgui.save_ini_settings_to_memory(g)
    runtime.array_reset(out)
    for c in string_bytes(text) {
        runtime.array_add(out, c)
    }
    runtime.array_add(out, 0)
}

/** An array from save_ini_settings_to_vector or im_parse_find_ini_section as text, to the 0 after it. */
ini_vector_text :: fn(data : ptr[u8[..]]) -> string {
    return c_string(data^)
}

/**
 * ImParseFindIniSection(): find a section of .ini text by its header line, like "[Table][0x1234ABCD,4]", and copy it,
 * its header and lines to the next section's header or the end, with a 0 after.
 *
 * @param ini The .ini text.
 * @param header The section's header, without its line end.
 * @param out Where the section goes, what it held before replaced; from the default allocator, which the caller frees.
 * @return Whether it was found; out is empty if not.
 */
im_parse_find_ini_section :: fn(ini : string, header : string, out : ptr[mut u8[..]]) -> bool {
    runtime.array_reset(out)
    bytes :: string_bytes(ini)
    line_start : usize = 0
    found := false
    for c, i in bytes {
        // A line ends after its '\n', or at the end of the text
        if c != 0x0A && i + 1 < bytes.count {
            continue
        }
        if line_start > i {
            continue
        }
        line :: bytes[line_start..=i]
        line_start = i + 1
        is_header :: line.count > 0 && line[0] == 0x5B
        if found && is_header {
            break
        }
        if !found && is_header {
            found = ini_line_is(line, header)
        }
        if found {
            for b in line {
                runtime.array_add(out, b)
            }
        }
    }
    if found {
        runtime.array_add(out, 0)
    }
    return found
}

/** Whether a line of .ini text is text, its line end ("\n" or "\r\n") aside. */
ini_line_is :: fn(line : u8[], text : string) -> bool {
    count := line.count
    if count > 0 && line[count - 1] == 0x0A {
        count -= 1
    }
    if count > 0 && line[count - 1] == 0x0D {
        count -= 1
    }
    return strings.equal(string_of_bytes(line[0..<count]), text)
}

/**
 * table->Columns[n].SortDirection, as the enumeration it holds (ImGuiTableColumn keeps it in a byte), whether or not
 * the column is sorted; table_column_sort_direction gives None for a column that isn't.
 */
column_sort_direction :: fn(column : ptr[imgui.ImGuiTableColumn]) -> imgui.ImGuiSortDirection {
    return cast[imgui.ImGuiSortDirection](column.sort_direction)
}

/**
 * table->InnerWindow, read when called: the table's own child window when it scrolls, else its outer window, so it
 * changes when the table's scroll flags do. A table that hasn't begun yet has none: that traps.
 *
 * @param table The table, begun at least once.
 * @return The window its cells are in.
 */
table_inner_window :: fn(table : ptr[mut imgui.ImGuiTable]) -> ptr[mut imgui.ImGuiWindow] {
    match table.inner_window {
        case Some(window) => return window
        case None => {
            assert(false, "table->InnerWindow: the table hasn't begun")
            intrinsics.trap()
        }
    }
}

// [SECTION] Rendering

/**
 * CanTestVtxOffset(): whether the backend renders draw commands with a vertex offset (ImGuiBackendFlags_
 * RendererHasVtxOffset), so a draw list past 64K vertices starts a command at an offset, and indices are 16 bits.
 * Upstream's suite app's renderer has it; the driver has no renderer, so this sets the flag the first time, which
 * new_frame passes to the draw lists the frame after: it's false on that first frame.
 */
can_test_vtx_offset :: fn(ctx : ptr[mut ImGuiTestContext]) -> bool {
    io :: &ctx.ui_context.io
    if (io.backend_flags & imgui.ImGuiBackendFlags_RendererHasVtxOffset) == 0 {
        io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasVtxOffset
        log_info(ctx, "Skipping this frame: the backend's RendererHasVtxOffset is set from the next")
        return false
    }
    if size_of(imgui.ImDrawIdx) != 2 {
        log_info(ctx, "sizeof(ImDrawIdx) != 2")
        return false
    }
    return true
}

// [SECTION] Strings

/**
 * Str: a growable string, as the suite's tests use the test engine's (the port's own type, not the engine's). Its
 * capacity, the text it holds without growing, is exactly what was last reserved, as the tests check it.
 */
TestStr :: struct {
    /**
     * The text, its terminating 0, then spare room, every byte after the text 0: its count is the capacity + 1, or 0
     * while nothing is reserved (a capacity of 0). From the context's allocator; test_str_free frees it.
     */
    data : u8[..],
}

/** A string holding text, with a capacity of its length (Str's constructor from a C string). */
make_test_str :: fn(text : string) -> TestStr {
    str := TestStr.{}
    test_str_set(&str, text)
    return str
}

/** Free a string's memory: it's empty, with a capacity of 0, after. */
test_str_free :: fn(str : ptr[mut TestStr]) {
    runtime.array_free(&str.data)
}

/** Str::capacity(): how many bytes of text it holds without growing, its terminating 0 not counted. */
test_str_capacity :: fn(str : ptr[TestStr]) -> i32 {
    if str.data.count == 0 {
        return 0
    }
    return cast[i32](str.data.count - 1)
}

/** Str::c_str(): the text, the bytes before the first 0; good until the string next grows or is freed. */
test_str_c_str :: fn(str : ptr[TestStr]) -> string {
    return c_string(str.data[0..<str.data.count])
}

/** Str::length(): the text's length in bytes. */
test_str_length :: fn(str : ptr[TestStr]) -> i32 {
    return cast[i32](test_str_c_str(str).count)
}

/** Str::empty(): whether the text is "". */
test_str_empty :: fn(str : ptr[TestStr]) -> bool {
    return test_str_length(str) == 0
}

/**
 * Str::reserve(): grow the capacity to at least capacity bytes of text (exactly that, if it grows), the text kept.
 * A smaller capacity than it has changes nothing.
 */
test_str_reserve :: fn(str : ptr[mut TestStr], capacity : i32) {
    if capacity <= test_str_capacity(str) && str.data.count > 0 {
        return void
    }
    // array_resize zeroes the bytes it adds, so the text stays terminated
    runtime.array_resize(&str.data, cast[usize](max(capacity, 0)) + 1)
}

/** Str::set(): the text replaced by another, the capacity grown to its length if it's short of it. */
test_str_set :: fn(str : ptr[mut TestStr], text : string) {
    bytes :: string_bytes(text)
    test_str_reserve(str, cast[i32](bytes.count))
    buffer_set(str.data[0..<str.data.count], text)
}

/** Str::clear(): the text made "", the capacity kept. */
test_str_clear :: fn(str : ptr[mut TestStr]) {
    for i in 0..<str.data.count {
        str.data[i] = 0
    }
}

/** Str::append(): text added after the text, the capacity grown to the new length if it's short of it. */
test_str_append :: fn(str : ptr[mut TestStr], text : string) {
    length :: cast[usize](test_str_length(str))
    bytes :: string_bytes(text)
    test_str_reserve(str, cast[i32](length + bytes.count))
    for c, i in bytes {
        at :: length + i
        // Bounds: reserved above, past the text and its new length
        if at < str.data.count {
            str.data[at] = c
        }
    }
}

/**
 * The bytes InputText edits a string in: the text, its 0 and the spare room (capacity + 1 bytes), at least one byte.
 * Good until the string next grows or is freed.
 */
test_str_buf :: fn(str : ptr[mut TestStr]) -> mut u8[] {
    if str.data.count == 0 {
        test_str_reserve(str, 0)
    }
    return str.data[0..<str.data.count]
}

/** What input_text_str gives InputText's callback: the string, and the caller's own callback and user data. */
InputTextStrCallbackUserData :: struct #scoped {
    str : ptr[mut TestStr],
    chain_callback : imgui.ImGuiInputTextCallback?,
    chain_callback_user_data : rawptr,
}

/**
 * InputText's callback for input_text_str: on ImGuiInputTextFlags_CallbackResize, grow the string to the length
 * InputText asks for and hand it the string's bytes; any other event goes to the caller's own callback, with its own
 * user data.
 */
input_text_str_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    user_data :: cast[ptr[mut InputTextStrCallbackUserData]](data.user_data)
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackResize {
        // Resize string callback: InputText asks for room for buf_text_len bytes of text
        str :: user_data.str
        test_str_reserve(str, data.buf_text_len)
        data.buf = test_str_buf(str)
        return 0
    }
    match user_data.chain_callback {
        case Some(callback) => {
            // Forward to the caller's callback, as it was given
            data.user_data = user_data.chain_callback_user_data
            return callback(data)
        }
        case None => return 0
    }
}

/**
 * ImGui::InputText(label, Str*, flags, callback, user_data), the suite's InputText over its Str: the string grows as
 * the text does (ImGuiInputTextFlags_CallbackResize, which flags mustn't have already).
 *
 * @param g The context, in a window.
 * @param label The field's label and ID, as input_text's.
 * @param str The string edited, which stays the caller's; it may grow while the call runs.
 * @param flags As input_text's.
 * @param callback The caller's own callback, given every event but the resize; null for none.
 * @param user_data What the caller's callback gets as data.user_data.
 * @return As input_text's.
 */
input_text_str :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    str : ptr[mut TestStr],
    flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_None,
    callback : imgui.ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    assert((flags & imgui.ImGuiInputTextFlags_CallbackResize) == 0, "input_text_str's flags have no CallbackResize")
    cb_user_data := InputTextStrCallbackUserData.{
        str = str,
        chain_callback = callback,
        chain_callback_user_data = user_data,
    }
    return imgui.input_text(
        g,
        label,
        test_str_buf(str),
        flags | imgui.ImGuiInputTextFlags_CallbackResize,
        input_text_str_callback,
        &cb_user_data
    )
}

/** ImGui::InputTextMultiline(label, Str*, size, flags, callback, user_data), as input_text_str. */
input_text_multiline_str :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    str : ptr[mut TestStr],
    size : imgui.ImVec2 = f32.[0, 0],
    flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_None,
    callback : imgui.ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    assert(
        (flags & imgui.ImGuiInputTextFlags_CallbackResize) == 0,
        "input_text_multiline_str's flags have no CallbackResize"
    )
    cb_user_data := InputTextStrCallbackUserData.{
        str = str,
        chain_callback = callback,
        chain_callback_user_data = user_data,
    }
    return imgui.input_text_multiline(
        g,
        label,
        test_str_buf(str),
        size,
        flags | imgui.ImGuiInputTextFlags_CallbackResize,
        input_text_str_callback,
        &cb_user_data
    )
}

// [SECTION] InputText's state

/** state->TextA.Data as a C string: the text the active field edits, to its first 0. */
input_text_state_text_a :: fn(state : ptr[imgui.ImGuiInputTextState]) -> string {
    return c_string(state.text_a[0..<state.text_a.count])
}
