package imgui

import testing from "std:testing"

/*
 * Tests of the Tables: Main code, Simple accessors and Row changes sections, upstream's behavior as the expectation:
 * a table in a window through frames of test_fixtures.hsc's UiFixture.
 */

TABLE_TEST_COLUMNS_MAX :: 4

TABLE_TEST_NAMES :: string.["Name", "Size", "Kind", "Date"]

/** A table's setup across frames, and what the last frame saw of it. */
TableTestState :: struct {
    flags : ImGuiTableFlags = ImGuiTableFlags_None,
    /** begin_table's columns_count */
    columns : i32 = 3,
    /** How many rows, each row_height high */
    rows : i32 = 4,
    row_height : f32 = 20.0,
    /** Whether to declare the columns with table_setup_column, named TABLE_TEST_NAMES */
    setup_columns : bool = true,
    /** The column flags and width each declared column gets */
    column_flags : ImGuiTableColumnFlags = ImGuiTableColumnFlags_None,
    column_width : f32 = 0.0,
    /** How many times the table is submitted in the frame, each an instance */
    instances : i32 = 1,
    /** A column to disable through table_set_column_enabled in the frame, -1 for none */
    disable_column : i32 = -1,
    /** What begin_table returned in the last frame */
    visible : bool,
    table : ptr[mut ImGuiTable]?,
    /** In the last frame: the accessors, read inside the table after its rows */
    column_count : i32,
    row_index    : i32,
    names        : string[TABLE_TEST_COLUMNS_MAX],
    flags_of     : ImGuiTableColumnFlags[TABLE_TEST_COLUMNS_MAX],
    /** In the last frame: each row's index as table_get_row_index read it after table_next_row */
    row_indices : i32[8],
    /** Where the window's cursor was before and after the table */
    cursor_before : ImVec2,
    cursor_after : ImVec2,
    /** The accessors outside any table */
    outside_count : i32,
    outside_name_is_null : bool,
    outside_row_index : i32,
}

/** A frame of a window "Tables" 400 wide, with a table "T" as state says. */
run_table_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut TableTestState], mouse : ImVec2) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, false)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[400, 300])
    _ = begin(g, "Tables")
    state.outside_count = table_get_column_count(g)
    state.outside_name_is_null = table_get_column_name(g, 0) == null
    state.outside_row_index = table_get_row_index(g)
    for instance in 0..<state.instances {
        state.cursor_before = get_current_window(g).dc.cursor_pos
        state.visible = begin_table(g, "T", state.columns, state.flags)
        if !state.visible {
            continue
        }
        state.table = g.current_table
        if state.setup_columns {
            for n in 0..<min(cast[usize](state.columns), TABLE_TEST_COLUMNS_MAX) {
                table_setup_column(g, TABLE_TEST_NAMES[n], state.column_flags, state.column_width)
            }
        }
        if state.disable_column >= 0 {
            table_set_column_enabled(g, state.disable_column, false)
        }
        for row in 0..<state.rows {
            table_next_row(g, ImGuiTableRowFlags_None, state.row_height)
            if row < 8 {
                state.row_indices[row] = table_get_row_index(g)
            }
        }
        state.column_count = table_get_column_count(g)
        state.row_index = table_get_row_index(g)
        for n in 0..<min(cast[usize](state.columns), TABLE_TEST_COLUMNS_MAX) {
            state.names[n] = table_get_column_name(g, cast[i32](n)) or_else "(null)"
            state.flags_of[n] = table_get_column_flags(g, cast[i32](n))
        }
        end_table(g)
        state.cursor_after = get_current_window(g).dc.cursor_pos
    }
    end(g)
    render(g)
}

a_table_lays_out_its_columns_and_rows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{flags = ImGuiTableFlags_Borders}
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    testing.expect(t, state.visible, "begin_table returns true")
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    testing.expect(t, g.current_table == null, "end_table leaves no current table")
    testing.expect_eq(t, g.tables_temp_data_stacked, 0, "nor any stacked temporary data")
    testing.expect_eq(t, table.columns_count, 3, "three columns")
    testing.expect_eq(t, table.columns.count, 3, "and storage for three")
    testing.expect_eq(t, table.columns_enabled_count, 3, "all enabled")
    testing.expect(t, table.is_layout_locked, "a row locks the layout")

    // The default policy is SizingStretchSame: three equal columns spread over the window's width
    c0 :: table_column(table, 0)
    c1 :: table_column(table, 1)
    c2 :: table_column(table, 2)
    testing.expect(t, (c0.flags & ImGuiTableColumnFlags_WidthStretch) != 0, "stretched columns by default")
    testing.expect(t, c0.max_x <= c1.min_x + 0.5 && c1.max_x <= c2.min_x + 0.5, "the columns side by side, in order")
    testing.expect(t, abs(c0.width_given - c1.width_given) <= 1.0, "equal widths")
    testing.expect(t, abs(c1.width_given - c2.width_given) <= 1.0, "all three")
    window :: window_must(table.outer_window)
    testing.expect(t, c0.min_x >= window.work_rect.min.x - 1.0, "starting at the window's left")
    testing.expect(t, abs(c2.max_x - table.work_rect.max.x) <= 2.0, "and filling it")

    // Four rows of 20 pixels each: the table's height, and the window's cursor below it
    testing.expect(t, abs(rect_get_height(&table.outer_rect) - 80.0) <= 1.0, "four rows of 20")
    testing.expect_eq(t, state.cursor_before.y, table.outer_rect.min.y, "the table at the cursor")
    testing.expect_eq(t, state.cursor_after.x, state.cursor_before.x, "the cursor back at the left")
    testing.expect(
        t,
        state.cursor_after.y >= table.outer_rect.max.y && state.cursor_after.y <= table.outer_rect.max.y + 10.0,
        "below the table"
    )
    return .Ok
}

the_accessors_read_the_current_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{}
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    testing.expect_eq(t, state.column_count, 3, "table_get_column_count")
    testing.expect_eq(t, state.names[0], "Name", "table_get_column_name of the first column")
    testing.expect_eq(t, state.names[2], "Kind", "and of the third")
    testing.expect(t, (state.flags_of[1] & ImGuiTableColumnFlags_IsEnabled) != 0, "the columns enabled")
    testing.expect(t, (state.flags_of[1] & ImGuiTableColumnFlags_IsVisible) != 0, "and visible")
    testing.expect_eq(t, state.row_index, 3, "table_get_row_index of the last of four rows")
    for row in 0..<cast[i32](4) {
        testing.expect_eq(t, state.row_indices[row], cast[i32](row), "each row's index as it began")
    }

    // Outside any table
    testing.expect_eq(t, state.outside_count, 0, "no columns outside a table")
    testing.expect(t, state.outside_name_is_null, "and no column name")
    testing.expect_eq(t, state.outside_row_index, 0, "row 0")

    // Unnamed columns read as ""
    state.setup_columns = false
    run_table_frame(g, &state, NOWHERE)
    testing.expect_eq(t, state.names[1], "", "a column without table_setup_column has no name")

    // table_get_column_resize_id and table_get_cell_bg_rect
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    testing.expect_eq(
        t,
        table_get_column_resize_id(table, 1),
        table.id + 2,
        "a column's resize ID is the table's + 1 + n"
    )
    cell :: table_get_cell_bg_rect(table, 1)
    testing.expect_eq(t, cell.min.x, table_column(table, 1).min_x, "a cell's rect starts at its column")
    testing.expect_eq(t, cell.max.y, table.row_pos_y2, "and ends at its row's bottom")
    return .Ok
}

fixed_columns_take_their_given_width #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{
        flags = ImGuiTableFlags_SizingFixedFit,
        column_flags = ImGuiTableColumnFlags_WidthFixed,
        column_width = 50.0,
    }
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    for n in 0..<cast[i32](3) {
        column :: table_column(table, n)
        testing.expect_eq(t, column.width_given, 50.0, "a fixed column 50 wide")
        testing.expect(t, (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0, "and fixed")
    }
    testing.expect(t, table_column(table, 0).max_x <= table_column(table, 1).min_x + 0.5, "side by side")
    return .Ok
}

a_disabled_column_drops_out_of_the_layout #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{flags = ImGuiTableFlags_Hideable | ImGuiTableFlags_NoSavedSettings}
    run_table_frame(g, &state, NOWHERE)
    state.disable_column = 1
    // table_set_column_enabled takes effect at the next layout
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    testing.expect_eq(t, table.columns_enabled_count, 2, "two columns left")
    testing.expect(t, (state.flags_of[1] & ImGuiTableColumnFlags_IsEnabled) == 0, "the second one not enabled")
    testing.expect(t, !table_column(table, 1).is_visible_x, "nor visible")
    testing.expect_eq(t, table_column(table, 0).next_enabled_column, 2, "the first column's next is the third")

    state.disable_column = -1
    table_column(table, 1).is_user_enabled_next_frame = true
    run_table_frame(g, &state, NOWHERE)
    testing.expect_eq(t, table.columns_enabled_count, 3, "and back")
    return .Ok
}

a_changed_column_count_recreates_the_storage #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{}
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    state.columns = 4
    run_table_frame(g, &state, NOWHERE)
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    testing.expect_eq(t, table.columns.count, 4, "storage for four columns")
    testing.expect_eq(t, table.columns_enabled_count, 4, "four enabled")
    testing.expect_eq(t, state.names[3], "Date", "the new column named")
    testing.expect_eq(t, table_get_temp_data_raw_count(table), 0, "the old storage freed in the layout")

    state.columns = 2
    run_table_frame(g, &state, NOWHERE)
    testing.expect_eq(t, table.columns.count, 2, "and down to two")
    testing.expect_eq(t, state.names[1], "Size", "keeping their names")
    return .Ok
}

/** How many bytes of old columns a table's temporary data still holds: 0 once its layout freed them. */
table_get_temp_data_raw_count :: fn(table : ptr[ImGuiTable]) -> usize {
    match table.temp_data {
        case Some(temp_data) => return temp_data.old_columns_raw_data.count
        case None => return 0
    }
}

a_table_twice_in_a_frame_is_two_instances #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{instances = 2}
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    testing.expect_eq(t, table.instance_current, 1, "the second is instance 1")
    testing.expect_eq(t, table.instance_data_extra.count, 1, "with its own instance data")
    testing.expect(t, table_get_instance_id(table, 1) != table.id, "and its own ID")
    testing.expect_eq(t, table_get_instance_id(table, 0), table.id, "the first instance's ID is the table's")
    testing.expect_eq(t, g.tables.buf.count, 1, "one table")
    testing.expect(t, table.outer_rect.min.y > state.cursor_before.y - 1.0, "the second below the first")
    return .Ok
}

a_scrolling_table_lays_out_in_a_child_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{flags = ImGuiTableFlags_ScrollY, rows = 30}
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    inner :: window_must(table.inner_window)
    outer :: window_must(table.outer_window)
    testing.expect(t, inner != outer, "a child window")
    testing.expect(t, inner.parent_window == outer, "of the table's window")
    testing.expect(t, inner.scrollbar_y, "scrolling 30 rows of 20")
    testing.expect_eq(t, inner.content_size.y, 600.0, "its contents the rows' height")
    testing.expect(t, g.current_window == null || g.current_window != inner, "and left by end_table")
    return .Ok
}

a_hovered_table_says_which_column #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TableTestState.{}
    run_table_frame(g, &state, NOWHERE)
    run_table_frame(g, &state, NOWHERE)
    table :: state.table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    c1 :: table_column(table, 1)
    inside :: f32.[im_floor((c1.min_x + c1.max_x) * 0.5), im_floor(table.outer_rect.min.y + 30.0)]
    run_table_frame(g, &state, inside)
    run_table_frame(g, &state, inside)
    testing.expect_eq(t, table.hovered_column_body, 1, "the second column hovered")
    testing.expect(t, (state.flags_of[1] & ImGuiTableColumnFlags_IsHovered) != 0, "its flags say so")
    testing.expect(t, (state.flags_of[0] & ImGuiTableColumnFlags_IsHovered) == 0, "and the first's don't")
    testing.expect_eq(
        t,
        table_get_instance_data(table, 0).hovered_row_last,
        1,
        "the second row of 20 under the mouse, a frame late"
    )

    run_table_frame(g, &state, NOWHERE)
    testing.expect_eq(t, table.hovered_column_body, -1, "none once the mouse leaves")
    return .Ok
}

table_set_bg_color_sets_the_row_colors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    io_add_mouse_pos_event(&g.io, NOWHERE.x, NOWHERE.y)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[400, 300])
    _ = begin(g, "Tables")
    testing.require(t, begin_table(g, "T", 2), "the table visible")
    table :: g.current_table or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "a current table")
        }
    table_next_row(g)
    testing.expect_eq(t, table.row_bg_color[0], IM_COL32_DISABLE, "no row color at first")
    table_set_bg_color(g, ImGuiTableBgTarget.RowBg0, 0xFF0000FF)
    table_set_bg_color(g, ImGuiTableBgTarget.RowBg1, IM_COL32_DISABLE)
    testing.expect_eq(t, table.row_bg_color[0], 0xFF0000FF, "RowBg0 set")
    testing.expect_eq(t, table.row_bg_color[1], 0, "IM_COL32_DISABLE reads as no color")
    table_next_row(g, ImGuiTableRowFlags_Headers)
    testing.expect_eq(t, table.row_bg_color[0], get_color_u32(g, ImGuiCol.TableHeaderBg), "a header row's color")
    testing.expect_eq(t, table.row_bg_color_counter, 1, "header rows don't count for alternating colors")
    end_table(g)
    end(g)
    render(g)
    return .Ok
}
