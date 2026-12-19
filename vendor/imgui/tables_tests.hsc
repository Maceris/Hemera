package imgui

import math from "std:math"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"

/*
 * Tests of the tables' sorting, column widths, context menu, settings and legacy columns sections, upstream's behavior
 * as the expectation: a table in a window through frames of test_fixtures.hsc's UiFixture, driven by the mouse.
 */

TABLES_TESTS_NAMES :: string.["Name", "Size", "Kind"]

/** The most frames a test waits for something to show before it fails. */
TABLES_TESTS_MAX_FRAMES :: 10

/** A table "T" of three columns across frames, and what the last frame saw of it. */
TablesTestState :: struct {
    flags : ImGuiTableFlags = ImGuiTableFlags_None,
    /** The flags of each column, as table_setup_column declares it */
    column_flags : ImGuiTableColumnFlags[3],
    /** Each column's initial width (fixed) or weight (stretched), 0 for the default */
    column_width : f32 = 0.0,
    /** Whether to submit a headers row */
    headers : bool = true,
    /** Calls to make in the next frame, once: a column width (column -1 for none), a sort, a column to hide */
    set_width_column   : i32                = -1,
    set_width          : f32,
    set_sort_column    : i32                = -1,
    set_sort_direction : ImGuiSortDirection = .Ascending,
    hide_column        : i32                = -1,
    table              : ptr[mut ImGuiTable]?,
    /** The sort specs table_get_sort_specs gave in the last frame: their count, whether dirty, and the first two */
    sort_count      : i32,
    sort_dirty      : bool,
    sort_columns    : i16[2],
    sort_directions : ImGuiSortDirection[2],
}

/** A frame of a window "Tables" 400 wide with the table, the mouse at mouse and its buttons as asked. */
tables_test_frame :: fn(
    g : ptr[mut ImGuiContext],
    state : ptr[mut TablesTestState],
    mouse : ImVec2,
    left_down : bool = false,
    right_down : bool = false
) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, left_down)
    io_add_mouse_button_event(&g.io, 1, right_down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[400, 300])
    _ = begin(g, "Tables")
    if begin_table(g, "T", 3, state.flags) {
        state.table = g.current_table
        for n in 0..<3 {
            table_setup_column(g, TABLES_TESTS_NAMES[n], state.column_flags[n], state.column_width)
        }
        if state.set_width_column != -1 {
            table_set_column_width(g, state.set_width_column, state.set_width)
            state.set_width_column = -1
        }
        if state.headers {
            table_headers_row(g)
        }
        if state.set_sort_column != -1 {
            table_set_column_sort_direction(g, state.set_sort_column, state.set_sort_direction, false)
            state.set_sort_column = -1
        }
        if state.hide_column != -1 {
            table_set_column_enabled(g, state.hide_column, false)
            state.hide_column = -1
        }
        state.sort_count = 0
        match table_get_sort_specs(g) {
            case Some(sort_specs) => {
                state.sort_count = sort_specs.specs_count
                state.sort_dirty = sort_specs.specs_dirty
                match sort_specs.specs {
                    case Some(first) => {
                        specs :: view_of(first, cast[usize](sort_specs.specs_count))
                        for spec, n in specs {
                            if n < 2 {
                                state.sort_columns[n] = spec.column_index
                                state.sort_directions[n] = spec.sort_direction
                            }
                        }
                    }
                    case None => {}
                }
                // As a user does once it has sorted
                sort_specs.specs_dirty = false
            }
            case None => {}
        }
        for row in 0..<4 {
            table_next_row(g, ImGuiTableRowFlags_None, 20.0)
            for column in cast[i32](0)..<3 {
                if table_set_column_index(g, column) {
                    text(g, "% %", row, column)
                }
            }
        }
        end_table(g)
    }
    end(g)
    render(g)
}

/** The table the frames submitted, failing the test without one. */
tables_test_table :: fn(state : ptr[TablesTestState]) -> ptr[mut ImGuiTable]? {
    return state.table
}

/** Where a column's header is: its middle, a few pixels below the table's top. */
tables_test_header_pos :: fn(table : ptr[mut ImGuiTable], column_n : i32) -> ImVec2 {
    column :: table_column(table, column_n)
    return f32.[(column.min_x + column.max_x) * 0.5, table.outer_rect.min.y + 6.0]
}

/** Whether the top popup's window shows: open, active and past its first, hidden, frame. */
tables_test_popup_shown :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if g.open_popup_stack.count == 0 {
        return false
    }
    window :: g.open_popup_stack[g.open_popup_stack.count - 1].window or_return false
    return window.active && !window.hidden
}

/** A left click at pos over three frames: the mouse moved there, pressed, then released. */
tables_test_click :: fn(g : ptr[mut ImGuiContext], state : ptr[mut TablesTestState], pos : ImVec2) {
    tables_test_frame(g, state, pos)
    tables_test_frame(g, state, pos, true)
    tables_test_frame(g, state, pos)
}

sorting_by_the_headers_builds_the_sort_specs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TablesTestState.{flags = ImGuiTableFlags_Sortable | ImGuiTableFlags_SortMulti}
    state.column_flags[0] = ImGuiTableColumnFlags_DefaultSort
    tables_test_frame(g, &state, NOWHERE)
    testing.expect_eq(t, state.sort_count, 1, "the default sort: one spec")
    testing.expect_eq(t, state.sort_columns[0], 0, "on the DefaultSort column")
    testing.expect_eq(t, state.sort_directions[0], ImGuiSortDirection.Ascending, "ascending, its first direction")
    testing.expect(t, state.sort_dirty, "dirty the first frame")
    tables_test_frame(g, &state, NOWHERE)
    testing.expect(t, !state.sort_dirty, "and not after, once sorted")
    table :: tables_test_table(&state) or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }

    // A click on Size's header sorts by it alone
    tables_test_click(g, &state, tables_test_header_pos(table, 1))
    testing.expect_eq(t, state.sort_count, 1, "one spec")
    testing.expect_eq(t, state.sort_columns[0], 1, "by the clicked column")
    testing.expect_eq(t, state.sort_directions[0], ImGuiSortDirection.Ascending, "ascending")
    testing.expect(t, state.sort_dirty, "dirty again")

    // Again: the other way
    tables_test_click(g, &state, tables_test_header_pos(table, 1))
    testing.expect_eq(t, state.sort_columns[0], 1, "still by Size")
    testing.expect_eq(t, state.sort_directions[0], ImGuiSortDirection.Descending, "descending now")

    /*
     * Shift and a click on Name's header adds it after Size, with SortMulti. The input queue gives the shift key its
     * own frame, before the mouse moves; a header allows overlap, so it's hovered the frame after the mouse gets there
     */
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Shift), true)
    tables_test_frame(g, &state, tables_test_header_pos(table, 0))
    tables_test_click(g, &state, tables_test_header_pos(table, 0))
    io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Shift), false)
    tables_test_frame(g, &state, NOWHERE)
    testing.expect_eq(t, state.sort_count, 2, "two specs")
    testing.expect_eq(t, state.sort_columns[0], 1, "Size first")
    testing.expect_eq(t, state.sort_directions[0], ImGuiSortDirection.Descending, "as it was")
    testing.expect_eq(t, state.sort_columns[1], 0, "then Name")
    testing.expect_eq(t, state.sort_directions[1], ImGuiSortDirection.Ascending, "ascending")
    testing.expect_eq(t, cast[i32](table_column(table, 0).sort_order), 1, "Name's sort order")

    // Sorting from code replaces them
    state.set_sort_column = 2
    state.set_sort_direction = .Descending
    tables_test_frame(g, &state, NOWHERE)
    tables_test_frame(g, &state, NOWHERE)
    testing.expect_eq(t, state.sort_count, 1, "table_set_column_sort_direction without appending: one spec")
    testing.expect_eq(t, state.sort_columns[0], 2, "Kind")
    testing.expect_eq(t, state.sort_directions[0], ImGuiSortDirection.Descending, "descending")
    return .Ok
}

resizing_a_column_by_its_border #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TablesTestState.{
        flags = ImGuiTableFlags_Resizable | ImGuiTableFlags_SizingFixedFit | ImGuiTableFlags_BordersInnerV,
        column_width = 100.0,
    }
    tables_test_frame(g, &state, NOWHERE)
    tables_test_frame(g, &state, NOWHERE)
    table :: tables_test_table(&state) or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    name :: table_column(table, 0)
    size :: table_column(table, 1)
    testing.expect_eq(t, name.width_given, 100.0, "Name is 100 wide, as declared")
    size_width :: size.width_given

    // Drag Name's right border 30 pixels right, in the rows below the headers
    border :: f32.[name.max_x, table.outer_rect.min.y + 40.0]
    // The border shows hovered once the mouse has been on it for TABLE_RESIZE_SEPARATOR_FEEDBACK_TIMER
    frames := 0
    loop {
        tables_test_frame(g, &state, border)
        frames += 1
    }
    while table.hovered_column_border == -1 && frames < TABLES_TESTS_MAX_FRAMES
    testing.expect_eq(t, cast[i32](table.hovered_column_border), 0, "the border is hovered")
    tables_test_frame(g, &state, border, true)
    tables_test_frame(g, &state, border + f32.[30, 0], true)
    tables_test_frame(g, &state, border + f32.[30, 0], true)
    tables_test_frame(g, &state, border + f32.[30, 0])
    tables_test_frame(g, &state, NOWHERE)
    testing.expect(t, abs(name.width_request - 130.0) <= 1.0, "Name is 30 wider")
    testing.expect(t, abs(name.width_given - 130.0) <= 1.0, "and given it")
    testing.expect_eq(t, size.width_given, size_width, "Size keeps its width")
    testing.expect(
        t,
        abs(size.min_x - (name.max_x + table.cell_spacing_x1 + table.cell_spacing_x2)) <= 1.0,
        "after Name"
    )
    testing.expect(t, g.settings_dirty_timer > 0, "and the settings are to be saved")
    return .Ok
}

/** What tables_tests_item_info saw of the item labelled label: its rectangle, and whether it showed checked. */
TablesTestCapture :: struct {
    label   : string,
    found   : bool,
    rect    : ImRect,
    checked : bool,
}

/**
 * A test engine hook: records the item that capture, in g.io.user_data, is looking for: a checkable one, as the
 * context menu's are, not the header of the same label.
 */
tables_tests_item_info :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, label : string, flags : ImGuiItemStatusFlags) {
    capture :: cast[ptr[mut TablesTestCapture]](g.io.user_data)
    if label == capture.label && (flags & ImGuiItemStatusFlags_Checkable) != 0 {
        capture.found = true
        capture.rect = g.last_item_data.rect
        capture.checked = (flags & ImGuiItemStatusFlags_Checked) != 0
    }
}

hiding_a_column_through_the_context_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    capture :: new(TablesTestCapture)
    defer free(capture)
    capture.label = "Size"
    g.io.user_data = cast[rawptr](capture)
    g.test_engine_hooks.item_info = tables_tests_item_info
    g.test_engine_hook_items = true

    state := TablesTestState.{flags = ImGuiTableFlags_Hideable | ImGuiTableFlags_Resizable}
    tables_test_frame(g, &state, NOWHERE)
    tables_test_frame(g, &state, NOWHERE)
    table :: tables_test_table(&state) or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted")
        }
    testing.expect_eq(t, table.columns_enabled_count, 3, "three columns shown")

    // A right click on a header opens the context menu
    header :: tables_test_header_pos(table, 1)
    tables_test_frame(g, &state, header)
    tables_test_frame(g, &state, header, false, true)
    tables_test_frame(g, &state, header)
    testing.expect(t, table.is_context_popup_open, "the context menu is open")

    // Its items show once the popup has fitted itself
    frames := 0
    loop {
        capture.found = false
        tables_test_frame(g, &state, header)
        frames += 1
    }
    while !(capture.found && tables_test_popup_shown(g)) && frames < TABLES_TESTS_MAX_FRAMES
    testing.require(t, capture.found, "the menu lists Size")?
    testing.expect(t, capture.checked, "checked, as it's shown")

    // Choosing it hides the column; the menu stays open
    item :: rect_get_center(&capture.rect)
    tables_test_click(g, &state, item)
    tables_test_frame(g, &state, item)
    testing.expect(t, !table_column(table, 1).is_user_enabled, "Size is hidden")
    testing.expect_eq(t, table.columns_enabled_count, 2, "two columns shown")
    testing.expect(t, table.is_context_popup_open, "the menu is still open")
    testing.expect(t, capture.found && !capture.checked, "Size unchecked in it")

    // Choosing it again shows it
    tables_test_click(g, &state, item)
    tables_test_frame(g, &state, item)
    testing.expect(t, table_column(table, 1).is_user_enabled, "Size is back")
    testing.expect_eq(t, table.columns_enabled_count, 3, "three columns again")
    return .Ok
}

round_trips_a_tables_settings_through_ini_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    flags :: ImGuiTableFlags_Resizable
        | ImGuiTableFlags_Reorderable
        | ImGuiTableFlags_Hideable
        | ImGuiTableFlags_Sortable
        | ImGuiTableFlags_SizingFixedFit
    first :: new_ui()
    state := TablesTestState.{flags = flags, column_width = 100.0}
    tables_test_frame(first.g, &state, NOWHERE)
    state.set_width_column = 0
    state.set_width = 150.0
    state.set_sort_column = 1
    state.set_sort_direction = .Descending
    state.hide_column = 2
    tables_test_frame(first.g, &state, NOWHERE)
    tables_test_frame(first.g, &state, NOWHERE)
    saved :: strings.clone(save_ini_settings_to_memory(first.g)) or_else compute[string] {
            free_ui(first)
            return testing.require(t, false, "a copy of the text")
        }
    defer free_string(saved)
    first_table :: tables_test_table(&state) or_else compute[ptr[mut ImGuiTable]] {
            free_ui(first)
            return testing.require(t, false, "the table was submitted")
        }
    entry_buf : u8[64]
    entry := text_buffer_make_for_tests(entry_buf[..], first_table.id)
    free_ui(first)
    testing.expect(t, strings.contains(saved, entry), "a [Table][0x<id>,3] entry")
    testing.expect(t, strings.contains(saved, "Column 0  Width=150 Visible=1 Order=0 ID=0x"), "Name's width")
    testing.expect(t, strings.contains(saved, "Column 1  Width=100 Visible=1 Order=1 Sort=0^ ID=0x"), "Size's sort")
    testing.expect(t, strings.contains(saved, "Column 2  Width=100 Visible=0 Order=2 ID=0x"), "Kind hidden")

    second :: new_ui()
    defer free_ui(second)
    g :: second.g
    load_ini_settings_from_memory(g, saved)
    state = TablesTestState.{flags = flags, column_width = 100.0}
    tables_test_frame(g, &state, NOWHERE)
    tables_test_frame(g, &state, NOWHERE)
    table :: tables_test_table(&state) or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table was submitted again")
        }
    testing.expect_eq(t, table_column(table, 0).width_request, 150.0, "Name as wide as it was")
    testing.expect(t, !table_column(table, 2).is_user_enabled, "Kind hidden as it was")
    testing.expect_eq(t, state.sort_count, 1, "one sort spec")
    testing.expect_eq(t, state.sort_columns[0], 1, "by Size")
    testing.expect_eq(t, state.sort_directions[0], ImGuiSortDirection.Descending, "descending")
    testing.expect_eq(t, save_ini_settings_to_memory(g), saved, "and saving again writes the same text")
    return .Ok
}

/** "[Table][0x<id>,3]", as the settings write a table of three columns' entry; in buf. */
text_buffer_make_for_tests :: fn(buf : mut u8[], id : ImGuiID) -> string {
    text := text_buffer.make(buf)
    text_buffer.append_format(&text, "[Table][0x%{08X},3]\n", id)
    return text_buffer.as_string(&text)
}

/** A frame of a window "Columns" with three legacy columns of a line each, borders on. */
legacy_columns_frame :: fn(
    g : ptr[mut ImGuiContext],
    mouse : ImVec2,
    left_down : bool,
    widths : ptr[mut f32[3]],
    indexes : ptr[mut i32[3]]
) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, left_down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[400, 300])
    _ = begin(g, "Columns")
    columns(g, 3)
    for n in 0..<3 {
        indexes[n] = get_column_index(g)
        widths[n] = get_column_width(g)
        text(g, "Line %", n)
        text(g, "Line %", n)
        next_column(g)
    }
    columns(g, 1)
    end(g)
    render(g)
}

legacy_columns_lay_out_and_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    widths : f32[3]
    indexes : i32[3]
    legacy_columns_frame(g, NOWHERE, false, &widths, &indexes)
    legacy_columns_frame(g, NOWHERE, false, &widths, &indexes)
    testing.expect(t, indexes[0] == 0 && indexes[1] == 1 && indexes[2] == 2, "next_column moves through them in order")
    testing.expect(t, abs(widths[0] - widths[1]) <= 1.0 && abs(widths[1] - widths[2]) <= 1.0, "equal widths")
    window :: find_window_by_name(g, "Columns") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window")
        }
    testing.expect(t, window.dc.current_columns == null, "columns(1) ends them")
    if window.columns_storage.count != 1 {
        return testing.require(t, false, "one set of columns kept")
    }
    stored :: &window.columns_storage[0]
    testing.expect_eq(t, stored.count, 3, "of three")
    if stored.columns.count != 4 {
        return testing.require(t, false, "four offsets, the last the right edge")
    }
    // Where get_column_offset puts the first border, from the window's left
    border_offset :: math.lerp(stored.off_min_x, stored.off_max_x, stored.columns[1].offset_norm)
    border :: f32.[window.pos.x + border_offset, window.pos.y + 40.0]
    testing.expect_eq(t, stored.id, legacy_columns_test_id(g, window), "its ID: no name, so the count hashed in")

    // Drag the first border 40 pixels right
    width_0 :: widths[0]
    width_1 :: widths[1]
    legacy_columns_frame(g, border, false, &widths, &indexes)
    testing.expect_eq(t, g.hovered_id, stored.id + 1, "the border is hovered")
    legacy_columns_frame(g, border, true, &widths, &indexes)
    legacy_columns_frame(g, border + f32.[40, 0], true, &widths, &indexes)
    legacy_columns_frame(g, border + f32.[40, 0], true, &widths, &indexes)
    legacy_columns_frame(g, border + f32.[40, 0], false, &widths, &indexes)
    testing.expect(t, abs(widths[0] - (width_0 + 40.0)) <= 1.0, "the first column 40 wider")
    testing.expect(t, abs(widths[1] - width_1) <= 1.0, "the second keeps its width, as columns preserve widths")
    return .Ok
}

/** The ID begin_columns gives unnamed columns of three in window: the count hashed in. */
legacy_columns_test_id :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImGuiID {
    seed_bytes :: bit_cast[u8[4]](cast[i32](0x11223347 + 3))
    seed :: im_hash_data(seed_bytes[..], window.id)
    return im_hash_str("columns", seed)
}
