package imgui_test_suite

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import strings from "std:strings"
import imgui from ".."

/*
 * What the tables tests (imgui_tests_tables.hsc) ask of the driver that the rest of it hasn't: the ImGuiTestContext
 * methods acting on a table (TableOpenContextMenu, TableClickHeader, TableResizeColumn, TableSetColumnEnabled,
 * TableGetSortSpecs), the suite's table and .ini helpers (TableDiscardInstance, TableDiscardSettings,
 * SaveIniSettingsToVector, ImParseFindIniSection), IsFirstTestFrame, and reads of a table's arrays that the bounds
 * checks can follow. They're the port's own, written from what the tests ask of them, as the rest of the driver is.
 *
 * A table given by reference is found by its ID, as begin_table hashes its name in its window ("Test Window/table1",
 * or "table1" from the reference set_ref set); a column by its index, or by the name table_setup_column gave it.
 */

// [SECTION] Frames

/**
 * IsFirstTestFrame(): whether the GUI function is on the first frame the test function runs in, frame 0, after the
 * warm-up frames.
 */
is_first_test_frame :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.frame_count == 0
}

// [SECTION] Reading a table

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
 * A column's index, by the name table_setup_column gave it: the first of that name. Not found, a failure is recorded
 * (unless flags has NoError) and -1 given.
 */
table_find_column_by_name :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    label : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None,
    location := #caller_location
) -> i32 {
    for column_n in 0..<table.columns_count {
        if strings.equal(imgui.table_get_column_name_table(table, column_n), label) {
            return column_n
        }
    }
    report(ctx, "the table has no column of that name", flags, location)
    return -1
}

/** A table, by its reference; null (and a failure recorded) if there's no such table. */
table_by_ref :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    location := #caller_location
) -> ptr[mut imgui.ImGuiTable]? {
    return table_by_id(ctx, get_id(ctx, ref), location)
}

/** A table, by its ID; null (and a failure recorded) if there's no such table. */
table_by_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    location := #caller_location
) -> ptr[mut imgui.ImGuiTable]? {
    table :: imgui.table_find_by_id(ctx.ui_context, table_id)
    if table == null {
        report(ctx, "no table of that reference", ImGuiTestOpFlags_None, location)
    }
    return table
}

// [SECTION] Acting on a table

/**
 * TableOpenContextMenu(): open a table's context menu by right-clicking a column's header, which the table's headers
 * row has to have submitted. The menu is the focused window after ("//$FOCUSED").
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param column_n Whose header: -1 for the first column shown (by display order), whose menu has what every column's
 *     has (Size All, Reset, the columns to show).
 */
table_open_context_menu :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, column_n : i32 = -1) {
    table :: table_by_ref(ctx, ref) or_return void
    table_open_context_menu_table(ctx, table, column_n)
}

/** TableOpenContextMenu(ImGuiID). */
table_open_context_menu_id :: fn(ctx : ptr[mut ImGuiTestContext], table_id : imgui.ImGuiID, column_n : i32 = -1) {
    table :: table_by_id(ctx, table_id) or_return void
    table_open_context_menu_table(ctx, table, column_n)
}

/** TableOpenContextMenu, on a table. */
table_open_context_menu_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32
) {
    target := column_n
    if target < 0 {
        for order_n in 0..<table.columns_count {
            candidate :: table_display_order_to_index(ctx, table, order_n)
            if candidate >= 0 && table_column(ctx, table, candidate).is_enabled {
                target = candidate
                break
            }
        }
    }
    if target < 0 {
        report(ctx, "TableOpenContextMenu: the table shows no column", ImGuiTestOpFlags_None)
        return void
    }
    item_click_id(ctx, table_get_header_id_int(ctx, table, target), .Right)
}

/**
 * TableClickHeader(): click a column's header with the left button, modifiers held (Shift to sort by more than one
 * column), and give the column's sort direction after.
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param label The column's name.
 * @param key_mods ImGuiMod_ flags held through the click; 0 for none.
 * @return The column's sort direction; None when it isn't sorted.
 */
table_click_header :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    label : string,
    key_mods : imgui.ImGuiKeyChord = 0
) -> imgui.ImGuiSortDirection {
    table :: table_by_ref(ctx, ref) or_return .None
    return table_click_header_table(ctx, table, label, key_mods)
}

/** TableClickHeader(ImGuiID). */
table_click_header_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    label : string,
    key_mods : imgui.ImGuiKeyChord = 0
) -> imgui.ImGuiSortDirection {
    table :: table_by_id(ctx, table_id) or_return .None
    return table_click_header_table(ctx, table, label, key_mods)
}

/** TableClickHeader, on a table. */
table_click_header_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    label : string,
    key_mods : imgui.ImGuiKeyChord
) -> imgui.ImGuiSortDirection {
    column_n :: table_find_column_by_name(ctx, table, label)
    if column_n < 0 {
        return .None
    }
    header_id :: table_get_header_id_int(ctx, table, column_n)
    if key_mods != 0 {
        key_down(ctx, key_mods)
    }
    item_click_id(ctx, header_id, .Left)
    if key_mods != 0 {
        key_up(ctx, key_mods)
    }
    return table_column_sort_direction(table_column(ctx, table, column_n))
}

/** A column's sort direction, None when it isn't sorted (its sort_order is -1). */
table_column_sort_direction :: fn(column : ptr[imgui.ImGuiTableColumn]) -> imgui.ImGuiSortDirection {
    if column.sort_order == -1 {
        return .None
    }
    return cast[imgui.ImGuiSortDirection](column.sort_direction)
}

/**
 * TableGetSortSpecs(): a table's sort specs, built if they changed, as table_get_sort_specs gives them inside the
 * table; null if the table isn't sortable (or there's no such table, a failure recorded).
 *
 * @return The specs, the table's own: good while it is, until its sort changes.
 */
table_get_sort_specs :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiTableSortSpecs]? {
    table :: table_by_ref(ctx, ref) or_return null
    return table_get_sort_specs_table(table)
}

/** TableGetSortSpecs(ImGuiID). */
table_get_sort_specs_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID
) -> ptr[mut imgui.ImGuiTableSortSpecs]? {
    table :: table_by_id(ctx, table_id) or_return null
    return table_get_sort_specs_table(table)
}

/**
 * TableGetSortSpecs, on a table. Out of its frame, the table's layout isn't updated first as table_get_sort_specs
 * would: the table was laid out in the frame its GUI ran.
 */
table_get_sort_specs_table :: fn(table : ptr[mut imgui.ImGuiTable]) -> ptr[mut imgui.ImGuiTableSortSpecs]? {
    if (table.flags & imgui.ImGuiTableFlags_Sortable) == 0 {
        return null
    }
    imgui.table_sort_specs_build(table)
    return &table.sort_specs
}

/**
 * TableResizeColumn(): drag a column's right border until the column is width wide, its resize handle (table_get_
 * column_resize_id) dragged by the difference from its width now. The table has to be resizable and the border shown.
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param column_n The column's index.
 * @param width The width wanted, in pixels, without the cell's padding (its width_request after).
 */
table_resize_column :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, column_n : i32, width : f32) {
    table :: table_by_ref(ctx, ref) or_return void
    table_resize_column_table(ctx, table, column_n, width)
}

/** TableResizeColumn(ImGuiID, int). */
table_resize_column_id :: fn(ctx : ptr[mut ImGuiTestContext], table_id : imgui.ImGuiID, column_n : i32, width : f32) {
    table :: table_by_id(ctx, table_id) or_return void
    table_resize_column_table(ctx, table, column_n, width)
}

/** TableResizeColumn(ImGuiID, const char*): the column by its name. */
table_resize_column_id_str :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    label : string,
    width : f32
) {
    table :: table_by_id(ctx, table_id) or_return void
    column_n :: table_find_column_by_name(ctx, table, label)
    if column_n < 0 {
        return void
    }
    table_resize_column_table(ctx, table, column_n, width)
}

/** TableResizeColumn, on a table. */
table_resize_column_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    width : f32
) {
    column :: table_column(ctx, table, column_n)
    resize_id :: imgui.table_get_column_resize_id(table, column_n, 0)
    item_drag_with_delta_held_id(ctx, resize_id, f32.[width - column.width_given, 0.0])
    if column.width_request != width {
        log_debug(ctx, "TableResizeColumn: column % is % wide, not %", column_n, column.width_request, width)
    }
}

/**
 * TableSetColumnEnabled(): show or hide a column through the table's context menu (the table has to be
 * ImGuiTableFlags_Hideable, with a headers row): its name's item there is clicked if the column isn't already as
 * wanted, then the menu closed, the change in effect from the frame after. The reference set_ref set is kept.
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param label The column's name.
 * @param enabled Whether to show it.
 */
table_set_column_enabled :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, label : string, enabled : bool) {
    table :: table_by_ref(ctx, ref) or_return void
    table_set_column_enabled_table(ctx, table, label, enabled)
}

/** TableSetColumnEnabled(ImGuiID). */
table_set_column_enabled_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    label : string,
    enabled : bool
) {
    table :: table_by_id(ctx, table_id) or_return void
    table_set_column_enabled_table(ctx, table, label, enabled)
}

/** TableSetColumnEnabled, on a table. */
table_set_column_enabled_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    label : string,
    enabled : bool
) {
    column_n :: table_find_column_by_name(ctx, table, label)
    if column_n < 0 {
        return void
    }
    if table_column(ctx, table, column_n).is_user_enabled == enabled {
        return void
    }
    saved_ref_id :: ctx.ref_id
    saved_ref_window_id :: ctx.ref_window_id
    table_open_context_menu_table(ctx, table, -1)
    set_ref(ctx, "//$FOCUSED")
    // The column's item, MenuItemForColumnReorder's, has the column's name as its ID in the menu
    item_click(ctx, label)
    popup_close_all(ctx)
    ctx.ref_id = saved_ref_id
    ctx.ref_window_id = saved_ref_window_id
    yield(ctx)
}

// [SECTION] Discarding a table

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

// [SECTION] Drags

/**
 * ItemDragWithDelta(ImGuiID), the button held a frame at the destination before it's let go: press an item, move the
 * mouse by delta, run a frame, and let go. What the drag's last move did (a column's new width) is then laid out
 * while the button is still down, so what's done on release sees it (a table scrolling the resized column into view
 * needs the scrollbar the wider column brought), and the host window's size reports it the frame after.
 * item_drag_with_delta_id lets go in the frame after the move, a frame earlier.
 *
 * @param ctx The test's context.
 * @param id The item's ID.
 * @param delta How far to move the mouse, in pixels.
 */
item_drag_with_delta_held_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, delta : imgui.ImVec2) {
    if !mouse_move_item(ctx, id) {
        return void
    }
    start :: ctx.mouse_pos
    mouse_down(ctx)
    mouse_move_to_pos(ctx, start + delta)
    yield(ctx)
    mouse_up(ctx)
}
