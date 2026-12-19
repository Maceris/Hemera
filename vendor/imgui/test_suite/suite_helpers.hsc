package imgui_test_suite

import strings from "std:strings"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * What the suite's tests share that isn't an ImGuiTestContext method: gates for the sections a test needs, text
 * buffers read and written as upstream's char[] are, small widgets upstream's tests define for themselves (Splitter),
 * the tables helpers, and whether a test can check vertex offsets.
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
