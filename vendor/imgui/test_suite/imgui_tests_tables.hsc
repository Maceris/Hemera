package imgui_test_suite

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import imgui_demo from "vendor:imgui/demo"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_tables.cpp: Copyright (c) 2018-2026 Omar Cornut,
 * MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of, and what's under IMGUI_BROKEN_TESTS is left out.
 * The ImGuiTestContext methods acting on tables are in context_items.hsc; the table helpers this file doesn't define
 * itself are in suite_helpers.hsc. A table's columns are read through table_column(ctx, table, n), upstream's
 * table->Columns[n].
 *
 * Ideas/Specs for future tests, from upstream. It is important we take the habit to write those down.
 * - Even if we don't implement the test right away: they allow us to remember edge cases and interesting things to
 *   test.
 * - Even if they will be hard to actually implement/automate, they still allow us to manually check things.
 *
 * TODO: Tests: Tables: shouldn't be able to hover resize line under frozen section (#3678)
 * TODO: Tests: Tables: Test that stuck resize is non-destructive
 * TODO: Tests: Tables: test the RefScale change path (change font, verify that fixed columns are scaled accordingly)
 * TODO: Tests: Tables: Test late 'table->ColumnsAutoFitWidth' update.
 * TODO: Tests: Tables: explicit outer-size + non-scrolling + double tables with SameLine()
 * TODO: Tests: Tables: outer_size.x == 0.0f (~NoHostExtendX) + sameline, NoHostExtendX tests auto-fit
 * TODO: Tests: Tables: test that clipped table doesn't emit any vertices/draw calls (amend "table_draw_calls")
 * TODO: Tests: Tables: test that clicking on a column and dragging up (to remove drag threshold) doesn't change its
 *   width, with all 4 borders combination
 */

// [SECTION] Gates

/**
 * What every table test needs: the window tests' sections (imgui_tests_core.hsc), the IO queue the driver acts
 * through, every section of the tables a table's frame reaches (all but the legacy Columns and the debug views; the
 * garbage collection for TableDiscardInstanceAndSettings), and the widgets a table and its context menu draw (buttons
 * and checkboxes, text, separators, selectables, menus, popups, tooltips).
 */
TABLE_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && DRIVER_INPUT_PORTED
    && TABLES_PORTED
    && imgui.TABLES_ACCESSORS_PORTED
    && imgui.TABLES_ROWS_PORTED
    && imgui.TABLES_COLUMN_CHANGES_PORTED
    && imgui.TABLES_COLUMN_WIDTHS_PORTED
    && imgui.TABLES_CONTEXT_MENU_PORTED
    && imgui.TABLES_DRAWING_PORTED
    && imgui.TABLES_GARBAGE_COLLECTION_PORTED
    && imgui.TABLES_HEADERS_PORTED
    && imgui.TABLES_SETTINGS_PORTED
    && imgui.TABLES_SORTING_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && imgui.WIDGETS_TEXT_PORTED
    && imgui.WIDGETS_LAYOUT_PORTED
    && imgui.WIDGETS_SELECTABLE_PORTED
    && imgui.WIDGETS_MENU_PORTED
    && imgui.IMGUI_POPUPS_PORTED
    && imgui.IMGUI_TOOLTIPS_PORTED

/** What a test saving or loading a table's settings needs: the .ini settings. */
TABLE_SETTINGS_TESTS_PORTED :: TABLE_TESTS_PORTED && imgui.IMGUI_SETTINGS_PORTED

/**
 * What a test showing TableSpecsVars's editor needs: InputInt, sliders, InputTextWithHint, and the settings'
 * debug view (DebugNodeTableSettings, with its tree nodes).
 */
TABLE_SPECS_TESTS_PORTED :: TABLE_SETTINGS_TESTS_PORTED
    && imgui.WIDGETS_INPUT_TEXT_PORTED
    && imgui.WIDGETS_INPUT_SCALAR_PORTED
    && imgui.WIDGETS_SLIDER_PORTED
    && imgui.WIDGETS_TREE_NODE_PORTED
    && imgui.TABLES_DEBUGGING_PORTED

/** What a columns test needs (imgui_tables.cpp's legacy Columns API, with collapsing headers). */
COLUMNS_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && DRIVER_INPUT_PORTED
    && imgui.TABLES_LEGACY_COLUMNS_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && imgui.WIDGETS_TEXT_PORTED
    && imgui.WIDGETS_LAYOUT_PORTED
    && imgui.WIDGETS_SELECTABLE_PORTED
    && imgui.WIDGETS_TREE_NODE_PORTED

// [SECTION] Helpers

/** TableTestingVars: the variables most table tests share. */
TableTestingVars :: struct {
    table_flags       : imgui.ImGuiTableFlags  = imgui.ImGuiTableFlags_None,
    outer_size        : imgui.ImVec2           = f32.[-imgui.FLT_MIN, 0.0],
    window_flags      : imgui.ImGuiWindowFlags = imgui.ImGuiWindowFlags_None,
    window_size       : imgui.ImVec2           = f32.[0.0, 0.0],
    item_size         : imgui.ImVec2           = f32.[0.0, 0.0],
    columns_count     : i32                    = 3,
    column_flags      : imgui.ImGuiTableColumnFlags[6],
    widths            : f32[6],
    debug_show_bounds : bool                   = true,

    out_table_item_rect                   : imgui.ImRect,
    out_table_layout_size                 : imgui.ImVec2,
    out_outer_cursor_max_pos_on_end_table : imgui.ImVec2,
    out_outer_ideal_max_pos_on_end_table  : imgui.ImVec2,
    out_table_is_item_hovered             : bool,

    step : i32,
}

/** TableColumnSpecs: a column TableSpecsVars shows. */
TableColumnSpecs :: struct {
    /** The column's name, a C string; "" submits no table_setup_column for it. */
    label : u8[32],
    /** Unused but helpful during debugging. */
    id                      : imgui.ImGuiID,
    flags                   : imgui.ImGuiTableColumnFlags,
    width_or_weight         : f32,
    queue_set_display_order : i32 = -1,
}

/** TableColumnSpecs(label, flags, width_or_weight). */
make_table_column_specs :: fn(
    label : string,
    flags : imgui.ImGuiTableColumnFlags = 0,
    width_or_weight : f32 = 0.0
) -> TableColumnSpecs {
    specs := TableColumnSpecs.{}
    buffer_set(specs.label, label)
    specs.id = imgui.im_hash_str(c_string(specs.label), 0)
    specs.flags = flags
    specs.width_or_weight = width_or_weight
    return specs
}

/** TableSpecs: a table TableSpecsVars shows, its flags and columns. */
TableSpecs :: struct {
    table_flags : imgui.ImGuiTableFlags = 0,
    columns : TableColumnSpecs[..],
}

/**
 * TableSpecsVars: two specs of a table, one of them shown, which a test edits to change the table's columns between
 * frames, as an application changing its build would.
 */
TableSpecsVars :: struct {
    specs : TableSpecs[2],
    active_spec_no : i32,
    /** Upstream's TableName, a const char*: the table's name, a C string. */
    table_name : u8[32],
    /** ShowEditor's statics: the label and offset of a column to add. */
    add_label : u8[128],
    add_offset : i32,
}

/** TableSpecsVars(): its first values, as upstream's defaults and statics are. */
make_table_specs_vars :: fn() -> TableSpecsVars {
    vars := TableSpecsVars.{}
    buffer_set(vars.add_label, "label")
    return vars
}

/** ~TableSpecsVars(): free what its specs hold. */
free_table_specs_vars :: fn(vars : ptr[mut TableSpecsVars]) {
    for n in 0..<vars.specs.count {
        runtime.array_free(&vars.specs[n].columns)
    }
}

/** TableSpecsVars::GetActiveSpecs(). */
table_specs_vars_get_active_specs :: fn(vars : ptr[mut TableSpecsVars]) -> ptr[mut TableSpecs] {
    return &vars.specs[if vars.active_spec_no == 1 { 1 } else { 0 }]
}

/** TableSpecsVars::Clear(). */
table_specs_vars_clear :: fn(vars : ptr[mut TableSpecsVars]) {
    // ctx->LogInfo("Specs: AddColumn('%s')");
    for n in 0..<vars.specs.count {
        runtime.array_reset(&vars.specs[n].columns)
    }
}

/**
 * TableSpecsVars::AddColumn().
 *
 * @param label The column's name; null (upstream's nullptr) for none, the same as "".
 * @param offset_in Where it goes among the active specs' columns; -1 for after the last.
 */
table_specs_vars_add_column :: fn(
    vars : ptr[mut TableSpecsVars],
    label : string?,
    flags : imgui.ImGuiTableColumnFlags = 0,
    width_or_weight : f32 = 0.0,
    offset_in : i32 = -1
) {
    // IMGUI_DEBUG_LOG(ctx->LogInfo("Specs: AddColumn('%s')", label);
    specs :: table_specs_vars_get_active_specs(vars)
    offset := offset_in
    if offset == -1 {
        offset = cast[i32](specs.columns.count)
    }
    assert(offset >= 0 && cast[usize](offset) <= specs.columns.count, "an offset among the columns")
    runtime.array_insert(
        &specs.columns,
        cast[usize](offset),
        make_table_column_specs(label or_else "", flags, width_or_weight)
    )
}

/** TableSpecsVars::RemoveColumn(). */
table_specs_vars_remove_column :: fn(vars : ptr[mut TableSpecsVars], column_n : i32) {
    specs :: table_specs_vars_get_active_specs(vars)
    runtime.array_remove(&specs.columns, cast[usize](column_n))
}

/** TableSpecsVars::SwapColumns(). */
table_specs_vars_swap_columns :: fn(vars : ptr[mut TableSpecsVars], column_n0 : i32, column_n1 : i32) {
    specs :: table_specs_vars_get_active_specs(vars)
    assert(column_n0 != column_n1, "two different columns")
    n0 :: cast[usize](column_n0)
    n1 :: cast[usize](column_n1)
    if n0 >= specs.columns.count || n1 >= specs.columns.count {
        return void
    }
    column_0 :: specs.columns[n0]
    specs.columns[n0] = specs.columns[n1]
    specs.columns[n1] = column_0
}

/** TableSpecsVars::LogDebug(). */
table_specs_vars_log_debug :: fn(vars : ptr[mut TableSpecsVars], ctx : ptr[mut ImGuiTestContext]) {
    storage : u8[256]
    buf := text_buffer.make(storage)
    text_buffer.append_format(&buf, "Spec = { ")
    for column_spec in table_specs_vars_get_active_specs(vars).columns {
        text_buffer.append_format(&buf, "\"%\", ", c_string(column_spec.label))
    }
    text_buffer.append_format(&buf, "}")
    driver.log_debug(ctx, "%", text_buffer.as_string(&buf))
}

/** TableSpecsVars::ShowTable(): the active specs' table, if it has columns; null if not shown. */
table_specs_vars_show_table :: fn(
    g : ptr[mut imgui.ImGuiContext],
    vars : ptr[mut TableSpecsVars],
    name : string
) -> ptr[mut imgui.ImGuiTable]? {
    table : ptr[mut imgui.ImGuiTable]? = null
    specs :: table_specs_vars_get_active_specs(vars)
    columns_count :: cast[i32](specs.columns.count)
    if columns_count > 0 && imgui.begin_table(g, name, columns_count, specs.table_flags) {
        table = imgui.get_current_table(g)
        for column_spec in specs.columns {
            if column_spec.label[0] != 0 {
                // != nullptr)
                imgui.table_setup_column(g, c_string(column_spec.label), column_spec.flags, column_spec.width_or_weight)
            }
        }
        match table {
            case Some(current) => {
                for column_spec_value, n in specs.columns {
                    column_spec :: &specs.columns[n]
                    if column_spec.queue_set_display_order != -1 {
                        imgui.table_queue_set_column_display_order(
                            current,
                            cast[i32](n),
                            column_spec.queue_set_display_order
                        )
                        column_spec.queue_set_display_order = -1
                    }
                }
            }
            case None => {}
        }
        imgui.table_headers_row(g)
        for row in 0..<8 {
            imgui.table_next_row(g)
            for col in 0..<columns_count {
                if imgui.table_next_column(g) {
                    imgui.text(g, "%", col)
                }
            }
        }
        imgui.end_table(g)
    }
    return table
}

/** TableSpecsVars::ShowEditor(): edit the active specs' columns and flags. */
table_specs_vars_show_editor :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut TableSpecsVars]) {
    specs :: table_specs_vars_get_active_specs(vars)
    remove_idx : i32 = -1
    move_idx : i32 = -1
    move_dir : i32 = 0
    for n in 0..<specs.columns.count {
        // Bounds: the loop's calls may change the array, as far as the checks know
        if n >= specs.columns.count {
            break
        }
        column_spec :: &specs.columns[n]
        imgui.push_id_int(g, cast[i32](n))
        imgui.align_text_to_frame_padding(g)
        imgui.text(g, "%: 0x%{08X}", n, imgui.im_hash_str(c_string(column_spec.label), 0))
        imgui.same_line(g)
        imgui.set_next_item_width(g, imgui.calc_text_size(g, "999").x)
        _ = imgui.input_int(g, "##QueueSetDisplayOrder", &column_spec.queue_set_display_order, 0, 0)
        imgui.same_line(g)
        if imgui.button(g, "Del") {
            remove_idx = cast[i32](n)
        }
        imgui.same_line(g)
        imgui.begin_disabled(g, n == 0)
        if imgui.arrow_button(g, "##MoveUp", .Up) {
            move_idx = cast[i32](n)
            move_dir = -1
        }
        imgui.end_disabled(g)
        imgui.same_line(g)
        imgui.begin_disabled(g, n + 1 == specs.columns.count)
        if imgui.arrow_button(g, "##MoveDown", .Down) {
            move_idx = cast[i32](n)
            move_dir = 1
        }
        imgui.end_disabled(g)
        imgui.same_line(g)
        imgui.text(g, "%", c_string(column_spec.label))
        imgui.pop_id(g)
    }
    if remove_idx != -1 {
        table_specs_vars_remove_column(vars, remove_idx)
    }
    if move_idx != -1 {
        table_specs_vars_swap_columns(vars, move_idx, move_idx + move_dir)
    }

    if imgui.button(g, "Add") {
        table_specs_vars_add_column(
            vars,
            c_string(vars.add_label),
            0,
            0.0,
            min(cast[i32](specs.columns.count), vars.add_offset)
        )
    }
    imgui.same_line(g)
    imgui.set_next_item_width(g, imgui.get_font_size(g) * 9)
    _ = imgui.input_text_with_hint(g, "##label", "Label", vars.add_label)
    imgui.same_line(g)
    imgui.set_next_item_width(g, imgui.get_font_size(g) * 5)
    _ = imgui.slider_int(g, "offset", &vars.add_offset, 0, 12)

    _ = imgui.checkbox_flags(g, "_Reorderable", &specs.table_flags, imgui.ImGuiTableFlags_Reorderable)
    _ = imgui.checkbox_flags(g, "_NoSavedSettings", &specs.table_flags, imgui.ImGuiTableFlags_NoSavedSettings)
    /*
     * ImGui::CheckboxFlags("_Resizable", &specs.TableFlags, ImGuiTableFlags_Resizable);
     * ImGui::CheckboxFlags("_Hidable", &specs.TableFlags, ImGuiTableFlags_Hideable);
     * ImGui::CheckboxFlags("_Sortable", &specs.TableFlags, ImGuiTableFlags_Sortable);
     */
}

/** TableSpecsVars::ShowEditors(): both specs' editors, and buttons choosing and copying them. */
table_specs_vars_show_editors :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut TableSpecsVars]) {
    next_active_spec_no :: vars.active_spec_no
    for n in 0..<cast[i32](2) {
        imgui.push_id_int(g, n)
        vars.active_spec_no = n
        specs :: table_specs_vars_get_active_specs(vars)
        storage : u8[64]
        imgui.separator_text(
            g,
            format_into(
                storage,
                "Specs %1%2: %3 columns",
                n,
                if n == next_active_spec_no { " (Active)" } else { "" },
                specs.columns.count
            )
        )
        table_specs_vars_show_editor(g, vars)
        imgui.pop_id(g)
    }
    vars.active_spec_no = next_active_spec_no

    imgui.separator_text(g, "Controls")
    button_w :: imgui.calc_text_size(g, "Make Spec XX active").x

    if imgui.button(g, "Make Spec 0 active", f32.[button_w, 0.0]) {
        vars.active_spec_no = 0
    }
    imgui.same_line(g)
    if imgui.button(g, "Make Spec 1 active", f32.[button_w, 0.0]) {
        vars.active_spec_no = 1
    }

    if imgui.button(g, "Copy Spec 0 to 1", f32.[button_w, 0.0]) {
        table_specs_copy(&vars.specs[0], &vars.specs[1])
    }
    imgui.same_line(g)
    if imgui.button(g, "Copy Spec 1 to 0", f32.[button_w, 0.0]) {
        table_specs_copy(&vars.specs[1], &vars.specs[0])
    }
}

/** TableSpecs's operator=: dst made a copy of src, columns included. */
table_specs_copy :: fn(src : ptr[TableSpecs], dst : ptr[mut TableSpecs]) {
    dst.table_flags = src.table_flags
    runtime.array_reset(&dst.columns)
    runtime.array_copy(src.columns, &dst.columns)
}

/** TableSpecsVars::ShowActionButtons(): buttons resetting or discarding the table's settings and instance. */
table_specs_vars_show_action_buttons :: fn(
    g : ptr[mut imgui.ImGuiContext],
    vars : ptr[mut TableSpecsVars],
    table_id : imgui.ImGuiID
) {
    want_swap := false
    button_sz :: f32.[imgui.calc_text_size(g, "Discard Settings + SwapXX").x, 0.0]

    if imgui.button(g, "Reset Settings", button_sz) {
        table_reset_settings_by_id(g, table_id)
    }
    imgui.same_line(g)
    if imgui.button(g, "Reset Settings + Swap", button_sz) {
        table_reset_settings_by_id(g, table_id)
        want_swap = true
    }

    if imgui.button(g, "Discard Settings", button_sz) {
        table_discard_settings(g, table_id)
    }
    imgui.same_line(g)
    if imgui.button(g, "Discard Settings + Swap", button_sz) {
        table_discard_settings(g, table_id)
        want_swap = true
    }

    if imgui.button(g, "Discard Instance", button_sz) {
        table_discard_instance(g, table_id)
    }
    imgui.same_line(g)
    if imgui.button(g, "Discard Instance + Swap", button_sz) {
        table_discard_instance(g, table_id)
        want_swap = true
    }

    if imgui.button(g, "Discard Both", button_sz) {
        table_discard_instance_and_settings(g, table_id)
    }
    imgui.same_line(g)
    if imgui.button(g, "Discard Both + Swap", button_sz) {
        table_discard_instance_and_settings(g, table_id)
        want_swap = true
    }

    if want_swap {
        vars.active_spec_no ~= 1
    }
}

/**
 * ImGui::TableResetSettings(ImGui::TableFindByID(table_id)): upstream passes the table, null if there's none, which
 * would crash; here nothing happens then.
 */
table_reset_settings_by_id :: fn(g : ptr[mut imgui.ImGuiContext], table_id : imgui.ImGuiID) {
    match imgui.table_find_by_id(g, table_id) {
        case Some(table) => imgui.table_reset_settings(table)
        case None => {}
    }
}

/** TableSpecsVars::ShowIniData(): the settings' state, and the table's bound settings. */
table_specs_vars_show_ini_data :: fn(g : ptr[mut imgui.ImGuiContext], table_id : imgui.ImGuiID) {
    imgui.separator_text(g, ".ini settings")
    imgui.text(g, "SettingsDirtyTimer %{.2}", g.settings_dirty_timer)
    imgui.same_line(g)
    if imgui.small_button(g, "Save now") {
        _ = imgui.save_ini_settings_to_memory(g)
    }
    match imgui.table_find_by_id(g, table_id) {
        case Some(table) => {
            match imgui.table_get_bound_settings(g, table) {
                case Some(settings) => imgui.debug_node_table_settings(g, settings, table)
                case None => {}
            }
        }
        case None => {}
    }
}

/**
 * HelperDrawAndFillBounds(): after end_table, record the table's item rectangle and the outer window's cursor
 * positions in vars, and draw them (DebugShowBounds).
 */
helper_draw_and_fill_bounds :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut TableTestingVars]) {
    outer_window :: imgui.get_current_window(g)

    COL_CURSOR_MAX_POS :: imgui.im_col32(255, 0, 255, 200)
    COL_IDEAL_MAX_POS :: imgui.im_col32(0, 255, 0, 200)
    COL_ITEM_RECT :: imgui.im_col32(255, 255, 0, 255)
    // const ImU32 COL_ROW_BG = IM_COL32(0, 255, 0, 20);

    // Display item rect, output cursor position and last line position
    vars.out_table_is_item_hovered = imgui.is_item_hovered(g)
    vars.out_table_item_rect.min = imgui.get_item_rect_min(g)
    vars.out_table_item_rect.max = imgui.get_item_rect_max(g)
    vars.out_table_layout_size = imgui.rect_get_size(&vars.out_table_item_rect)
    vars.out_outer_cursor_max_pos_on_end_table = outer_window.dc.cursor_max_pos
    vars.out_outer_ideal_max_pos_on_end_table = f32.[
        max(outer_window.dc.cursor_max_pos.x, outer_window.dc.ideal_max_pos.x),
        max(outer_window.dc.cursor_max_pos.y, outer_window.dc.ideal_max_pos.y)
    ]

    if vars.debug_show_bounds {
        draw_list :: imgui.get_foreground_draw_list(g)
        imgui.draw_list_add_rect(
            draw_list,
            imgui.get_item_rect_min(g),
            vars.out_outer_ideal_max_pos_on_end_table,
            COL_IDEAL_MAX_POS,
            0.0,
            7.0
        )
        imgui.draw_list_add_rect(
            draw_list,
            imgui.get_item_rect_min(g),
            vars.out_outer_cursor_max_pos_on_end_table,
            COL_CURSOR_MAX_POS,
            0.0,
            4.0
        )
        imgui.draw_list_add_rect(
            draw_list,
            imgui.get_item_rect_min(g),
            imgui.get_item_rect_max(g),
            COL_ITEM_RECT,
            0.0,
            1.0
        )
        imgui.draw_list_add_circle_filled(draw_list, imgui.get_cursor_screen_pos(g), 3.0, COL_ITEM_RECT)
        imgui.draw_list_add_circle_filled(
            draw_list,
            imgui.get_current_window(g).dc.cursor_pos_prev_line,
            3.0,
            COL_ITEM_RECT
        )
    }
}

/** What HelperTableSubmitCellsCustom calls for each cell; ctx is null where upstream passes NULL. */
TableCellFunc :: alias fn(
    g : ptr[mut imgui.ImGuiContext],
    ctx : ptr[mut ImGuiTestContext]?,
    column : i32,
    line : i32
) -> void

/**
 * HelperTableSubmitCellsCustom(): count_h rows of count_w cells, cell_cb called in each, but in a column after the
 * first that's clipped.
 */
helper_table_submit_cells_custom :: fn(
    g : ptr[mut imgui.ImGuiContext],
    ctx : ptr[mut ImGuiTestContext]?,
    count_w : i32,
    count_h : i32,
    cell_cb : TableCellFunc
) {
    for line in 0..<count_h {
        imgui.table_next_row(g)
        for column_n in 0..<count_w {
            if !imgui.table_set_column_index(g, column_n) && column_n > 0 {
                continue
            }
            cell_cb(g, ctx, column_n, line)
        }
    }
}

/** HelperTableSubmitCellsButtonFill's cell: a button "line,column" filling the cell's width. */
helper_cell_button_fill :: fn(
    g : ptr[mut imgui.ImGuiContext],
    ctx : ptr[mut ImGuiTestContext]?,
    column : i32,
    line : i32
) {
    storage : u8[16]
    _ = imgui.button(g, format_into(storage, "%,%", line, column), f32.[-imgui.FLT_MIN, 0.0])
}

/** HelperTableSubmitCellsButtonFix's cell: a button "line,column" 100 pixels wide. */
helper_cell_button_fix :: fn(
    g : ptr[mut imgui.ImGuiContext],
    ctx : ptr[mut ImGuiTestContext]?,
    column : i32,
    line : i32
) {
    storage : u8[16]
    _ = imgui.button(g, format_into(storage, "%,%", line, column), f32.[100.0, 0.0])
}

/** HelperTableSubmitCellsText's cell: the text "line,column". */
helper_cell_text :: fn(g : ptr[mut imgui.ImGuiContext], ctx : ptr[mut ImGuiTestContext]?, column : i32, line : i32) {
    imgui.text(g, "%,%", line, column)
}

/** HelperTableSubmitCellsButtonFill(). */
helper_table_submit_cells_button_fill :: fn(g : ptr[mut imgui.ImGuiContext], count_w : i32, count_h : i32) {
    helper_table_submit_cells_custom(g, null, count_w, count_h, helper_cell_button_fill)
}

/** HelperTableSubmitCellsButtonFix(). */
helper_table_submit_cells_button_fix :: fn(g : ptr[mut imgui.ImGuiContext], count_w : i32, count_h : i32) {
    helper_table_submit_cells_custom(g, null, count_w, count_h, helper_cell_button_fix)
}

/** HelperTableSubmitCellsText(). */
helper_table_submit_cells_text :: fn(g : ptr[mut imgui.ImGuiContext], count_w : i32, count_h : i32) {
    helper_table_submit_cells_custom(g, null, count_w, count_h, helper_cell_text)
}

/**
 * HelperTableWithResizingPolicies(): a table whose columns' policies columns_desc gives, a letter each ("WWW", "FFW",
 * "FAA"...): F fixed, W stretch; lower case starts it hidden (ImGuiTableColumnFlags_DefaultHide).
 */
helper_table_with_resizing_policies :: fn(
    g : ptr[mut imgui.ImGuiContext],
    table_id : string,
    table_flags : imgui.ImGuiTableFlags,
    columns_desc : string
) {
    desc :: string_bytes(columns_desc)
    columns_count :: cast[i32](desc.count)
    assert(columns_count < 26, "fewer than 26 columns") // Because we are using alphabetical letters for names
    if !imgui.begin_table(g, table_id, columns_count, table_flags) {
        return void
    }
    for policy, column in desc {
        column_flags := imgui.ImGuiTableColumnFlags_None
        if policy >= 0x61 && policy <= 0x7A {
            column_flags |= imgui.ImGuiTableColumnFlags_DefaultHide
        }
        if policy == 0x66 || policy == 0x46 {
            column_flags |= imgui.ImGuiTableColumnFlags_WidthFixed
        }
        else if policy == 0x77 || policy == 0x57 {
            column_flags |= imgui.ImGuiTableColumnFlags_WidthStretch
        }
        else // else if (policy == 'a' || policy == 'A') { column_flags |= ImGuiTableColumnFlags_WidthAuto; }
        {
            assert(false, "a policy of F or W")
        }
        storage : u8[16]
        imgui.table_setup_column(
            g,
            format_into(storage, "%1%2", string_of_bytes(desc[column..=column]), column + 1),
            column_flags
        )
    }
    /*
     * Upstream: ImGui::FindFontByPrefix(TEST_SUITE_ALT_FONT_NAME), checked not null. The driver loads only the default
     * font, so null pushes the current one, as other ports of the suite's alt font do.
     */
    imgui.push_font(g, null, 0.0)
    imgui.table_headers_row(g)
    imgui.pop_font(g)
    for row in 0..<2 {
        imgui.table_next_row(g)
        for policy, column in desc {
            _ = imgui.table_set_column_index(g, cast[i32](column))
            column_desc := "Unknown"
            if policy == 0x46 || policy == 0x66 {
                column_desc = "Fixed"
            }
            if policy == 0x57 || policy == 0x77 {
                column_desc = "Stretch"
            }
            // if (policy == 'A' || policy == 'a') { column_desc = "Auto"; }
            imgui.text(g, "% %,%", column_desc, row, column)
        }
    }
    imgui.end_table(g)
}

/**
 * EditTableSizingFlags(): a combo choosing a table's sizing policy. Its policies are the demo's (upstream's two
 * tables are the same).
 */
edit_table_sizing_flags :: fn(g : ptr[mut imgui.ImGuiContext], p_flags : ptr[mut imgui.ImGuiTableFlags]) {
    policies :: imgui_demo.EDIT_TABLE_SIZING_FLAGS_POLICIES
    idx : usize = 0
    loop {
        if policies[idx].value == (p_flags^ & imgui.ImGuiTableFlags_SizingMask_) {
            break
        }
        idx += 1
    }
    while idx < policies.count
    preview_text := ""
    if idx < policies.count {
        preview_text = policies[idx].name
        if idx > 0 {
            preview_text = strings.slice(preview_text, "ImGuiTableFlags".count, preview_text.count)
        }
    }
    if imgui.begin_combo(g, "Sizing Policy", preview_text) {
        for n in 0..<policies.count {
            if imgui.selectable(g, policies[n].name, idx == n) {
                p_flags^ = (p_flags^ & ~imgui.ImGuiTableFlags_SizingMask_) | policies[n].value
            }
        }
        imgui.end_combo(g)
    }
}

// [SECTION] table_draw_calls

/**
 * Table: measure draw calls count.
 * FIXME-TESTS: Resize window width to e.g. ideal size first, then resize down
 * Important: HelperTableSubmitCells uses Button() with -1 width which will CPU clip text, so we don't have interference
 * from the contents here.
 */
table_draw_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_draw_calls",
            gui_func = table_draw_calls_gui,
            test_func = table_draw_calls_test,
        }
    )
}

table_draw_calls_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    imgui.push_style_var(g, .WindowMinSize, f32.[8, 8])
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    _ = imgui.checkbox(g, "Enable checks", &vars.bool_1)
    _ = imgui.checkbox(g, "Enable borders", &vars.bool_2)
    draw_list :: imgui.get_window_draw_list(g)

    // #4843, #4844 horizontal border had accidental effect on stripping draw commands.
    border_flags :: if vars.bool_2 { imgui.ImGuiTableFlags_Borders } else { imgui.ImGuiTableFlags_None }

    imgui.text(g, "Text before")
    {
        cmd_size_before :: draw_list.cmd_buffer.count
        if imgui.begin_table(g, "table1", 4, imgui.ImGuiTableFlags_NoClip | border_flags, f32.[400, 0]) {
            helper_table_submit_cells_button_fill(g, 4, 5)
            imgui.end_table(g)
        }
        imgui.text(g, "Some text after")
        cmd_size_after :: draw_list.cmd_buffer.count
        imgui.text(g, "% -> %", cmd_size_before, cmd_size_after)
        if vars.bool_1 {
            im_check_eq(ctx, cmd_size_before, cmd_size_after)?
        }
    }
    {
        cmd_size_before :: draw_list.cmd_buffer.count
        if imgui.begin_table(g, "table2", 4, border_flags, f32.[400, 0]) {
            helper_table_submit_cells_button_fill(g, 4, 4)
            imgui.end_table(g)
        }
        cmd_size_after :: draw_list.cmd_buffer.count
        imgui.text(g, "% -> %", cmd_size_before, cmd_size_after)
        if vars.bool_1 {
            im_check_eq(ctx, cmd_size_before, cmd_size_after)?
        }
    }
    {
        cmd_size_before :: draw_list.cmd_buffer.count
        if imgui.begin_table(g, "table3", 4, border_flags, f32.[400, 0]) {
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "TwoTwo")
            imgui.table_setup_column(g, "ThreeThreeThree")
            imgui.table_setup_column(g, "FourFourFourFour")
            imgui.table_headers_row(g)
            helper_table_submit_cells_button_fill(g, 4, 4)
            imgui.end_table(g)
        }
        cmd_size_after :: draw_list.cmd_buffer.count
        imgui.text(g, "% -> %", cmd_size_before, cmd_size_after)
        if vars.bool_1 {
            im_check_eq(ctx, cmd_size_before, cmd_size_after)?
        }
    }
    {
        cmd_size_before :: draw_list.cmd_buffer.count
        if imgui.begin_table(g, "table4", 3, border_flags) {
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "TwoTwo")
            imgui.table_setup_column(g, "ThreeThreeThree")
            imgui.table_headers_row(g)
            helper_table_submit_cells_button_fill(g, 3, 4)
            imgui.end_table(g)
        }
        cmd_size_after :: draw_list.cmd_buffer.count
        imgui.text(g, "% -> %", cmd_size_before, cmd_size_after)
        if vars.bool_1 {
            im_check_eq(ctx, cmd_size_before, cmd_size_after)?
        }
    }
    {
        cmd_size_before :: draw_list.cmd_buffer.count
        if imgui.begin_table(g, "table5", 3, border_flags | imgui.ImGuiTableFlags_RowBg) {
            imgui.table_setup_column(g, "One")
            imgui.table_setup_column(g, "TwoTwo")
            imgui.table_setup_column(g, "ThreeThreeThree")
            imgui.table_headers_row(g)
            for line in 0..<4 {
                imgui.table_next_row(g)
                _ = imgui.table_set_column_index(g, 0)
                _ = imgui.selectable(g, "Selectable Spanning", false, imgui.ImGuiSelectableFlags_SpanAllColumns)
                _ = imgui.table_set_column_index(g, 1)
                imgui.text(g, "Column 1")
                _ = imgui.table_set_column_index(g, 2)
                imgui.text(g, "Column 2")
            }
            imgui.end_table(g)
        }
        cmd_size_after :: draw_list.cmd_buffer.count
        imgui.text(g, "% -> %", cmd_size_before, cmd_size_after)
        if vars.bool_1 {
            im_check_eq(ctx, cmd_size_before, cmd_size_after)?
        }
    }
    imgui.end(g)
    imgui.pop_style_var(g)
    return .Ok
}

table_draw_calls_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Test with/without clipping
    vars :: &ctx.generic_vars
    vars.bool_2 = true // With border
    vars.bool_1 = false

    width :: imgui.calc_text_size(g, "Selectable Spanning").x * 4.0
    window_resize(ctx, "Test window 1", f32.[width, 800])
    vars.bool_1 = true
    yield(ctx)
    yield(ctx)
    vars.bool_2 = false // Without border
    yield(ctx)
    yield(ctx)

    vars.bool_2 = true // With border
    vars.bool_1 = false
    window_resize(ctx, "Test window 1", f32.[imgui.get_style(g).window_padding.x, 800])
    vars.bool_1 = true
    yield(ctx)
    yield(ctx)
    vars.bool_2 = false // Without border
    yield(ctx)
    yield(ctx)
    return .Ok
}

// [SECTION] table_draw_calls_2

/** Table: NoHostExtendY backgrounds should merge without extra Bg0/border clip transitions. */
table_draw_calls_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_draw_calls_2",
            gui_func = table_draw_calls_2_gui,
            test_func = table_draw_calls_2_test,
        }
    )
}

table_draw_calls_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    font_size :: imgui.get_font_size(g)
    imgui.set_next_window_size(g, f32.[font_size * 40, font_size * 22], .Always)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    imgui.text(g, "Text before")
    draw_list :: imgui.get_window_draw_list(g)
    cmd_size_before :: draw_list.cmd_buffer.count
    if imgui.begin_table(
        g,
        "table",
        2,
        imgui.ImGuiTableFlags_NoHostExtendY | imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_RowBg,
        f32.[0, font_size * 6]
    ) {
        for row in 0..<cast[i32](4) {
            imgui.push_id_int(g, row)
            imgui.table_next_row(g)
            _ = imgui.table_set_column_index(g, 0)
            _ = imgui.selectable(g, "Selected", true, imgui.ImGuiSelectableFlags_SpanAllColumns, f32.[0, font_size * 2])
            _ = imgui.table_set_column_index(g, 1)
            imgui.text(g, "Cell")
            imgui.pop_id(g)
        }
        imgui.end_table(g)
    }
    cmd_size_after :: draw_list.cmd_buffer.count
    imgui.text(g, "Text after")
    imgui.text(g, "Draw calls % --> %", cmd_size_before, cmd_size_after)

    /*
     * Bg0 row backgrounds and borders merge with the preceding host command.
     * Bg2 highlights and column contents share a tighter clip; subsequent host text adds one more command.
     * Clamping Bg0 as well adds two unnecessary transitions around the borders.
     */
    imgui.end(g)
    if ctx.generic_vars.bool_1 {
        im_check_eq(ctx, cmd_size_after, cmd_size_before + 2)?
    }
    return .Ok
}

table_draw_calls_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_move(ctx, "Test window 1", get_main_monitor_work_pos(ctx)) // Visible
    yield(ctx, 2)
    ctx.generic_vars.bool_1 = true
    yield(ctx, 2)
    return .Ok
}

// [SECTION] table_width_explicit

/**
 * Table: test effect of specifying or not a width in TableSetupColumn(), the effect of toggling _Resizable or setting
 * _Fixed/_Auto widths.
 */
table_width_explicit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_width_explicit",
            gui_func = table_width_explicit_gui,
            test_func = table_width_explicit_test,
        },
        TableTestingVars.{}
    )
}

table_width_explicit_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    imgui.set_next_window_size(g, f32.[800.0, 0.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &vars.table_flags, imgui.ImGuiTableFlags_Resizable)
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }
    if imgui.begin_table(
        g,
        "table1",
        5,
        vars.table_flags | imgui.ImGuiTableFlags_SizingFixedFit | imgui.ImGuiTableFlags_BordersV
    ) {
        cf :: imgui.ImGuiTableColumnFlags_NoHeaderWidth
        imgui.table_setup_column(g, "Set100", cf, 150.0) // Contents: 80.0f
        imgui.table_setup_column(g, "Def", cf) // Contents: 90.0f
        imgui.table_setup_column(g, "Fix", cf | imgui.ImGuiTableColumnFlags_WidthFixed) // Contents: 100.0f
        imgui.table_setup_column(
            g,
            "Auto",
            cf | (if vars.column_flags[3] != 0 { vars.column_flags[3] } else { imgui.ImGuiTableColumnFlags_NoResize })
        ) // Contents: 110.0f
        imgui.table_setup_column(g, "Stretch", cf | imgui.ImGuiTableColumnFlags_WidthStretch)
        imgui.table_headers_row(g)
        for row_n in 0..<cast[i32](5) {
            imgui.table_next_row(g)
            imgui.push_id_int(g, row_n)

            for column_n in 0..<cast[i32](4) {
                _ = imgui.table_next_column(g)
                if row_n == 0 {
                    imgui.text(g, "%{.1}", imgui.get_content_region_avail(g).x)
                }
                else /*
                 * else if (column_n == 4)
                 *     ImGui::Button(Str16f("Fill %d,%d", row_n, column_n).c_str(), ImVec2(-FLT_MIN, 0.0f));
                 */
                {
                    storage : u8[16]
                    _ = imgui.button(
                        g,
                        format_into(storage, "W %", 80 + column_n * 10),
                        f32.[80.0 + cast[f32](column_n) * 10.0, 0.0]
                    )
                }
            }
            imgui.pop_id(g)
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_width_explicit_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    set_ref(ctx, "Test window 1")
    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)

    for n in 0..<2 {
        if n == 0 {
            vars.table_flags = imgui.ImGuiTableFlags_None
        }
        else if n == 1 {
            vars.table_flags |= imgui.ImGuiTableFlags_Resizable
        }
        yield(ctx)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 150.0)?
        if (vars.table_flags & imgui.ImGuiTableFlags_Resizable) != 0 {
            im_check_eq(ctx, driver.table_column(ctx, table, 0).width_auto, 80.0)?
        }
        else {
            im_check_eq(ctx, driver.table_column(ctx, table, 0).width_auto, 150.0)?
        }
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_given, 150.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_auto, 90.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_given, 90.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_auto, 100.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_given, 100.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_auto, 110.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, 110.0)?
        im_check_gt(ctx, driver.table_column(ctx, table, 4).width_auto, 1.0)?
    }

    // Resize down, check for restored widths after clearing the _Resizable flag
    vars.column_flags[3] = imgui.ImGuiTableColumnFlags_WidthFixed
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 0, 0), f32.[-20.0, 0])
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 1, 0), f32.[-30.0, 0])
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 2, 0), f32.[-40.0, 0])
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 3, 0), f32.[-50.0, 0])
    im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 150.0 - 20.0)? // Verify resizes
    im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 90.0 - 30.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 100.0 - 40.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 110.0 - 50.0)?
    vars.column_flags[3] = imgui.ImGuiTableColumnFlags_WidthFixed | imgui.ImGuiTableColumnFlags_NoResize
    yield(ctx)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).width_given, 110.0) // Auto: restore
    vars.table_flags &= ~imgui.ImGuiTableFlags_Resizable
    yield(ctx)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 0).width_given, 150.0) // Explicit: restore
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 1).width_given, 90.0) // Default: restore
    /*
     * IM_CHECK_EQ_NO_RET(table->Columns[2].WidthGiven, 70.0f - 40.0f);// Fixed: keep whatever width it had (would
     * allow e.g. explicit call to TableSetColumnWidth)
     */
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).width_given, 100.0) // Fixed: restore
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).width_given, 110.0) // Auto: restore

    // Resize up, check for restored widths after clearing the _Resizable flag
    vars.table_flags |= imgui.ImGuiTableFlags_Resizable
    vars.column_flags[3] = imgui.ImGuiTableColumnFlags_WidthFixed
    yield(ctx)
    item_double_click_id(ctx, imgui.table_get_column_resize_id(table, 2, 0))
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_given, 100.0)? // Fixed: restore
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 0, 0), f32.[20.0, 0])
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 1, 0), f32.[30.0, 0])
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 2, 0), f32.[40.0, 0])
    item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 3, 0), f32.[50.0, 0])
    im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 150.0 + 20.0)? // Verify resizes
    im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 90.0 + 30.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 100.0 + 40.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 110.0 + 50.0)?
    vars.column_flags[3] = imgui.ImGuiTableColumnFlags_WidthFixed | imgui.ImGuiTableColumnFlags_NoResize
    yield(ctx)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).width_given, 110.0) // Auto: restore
    vars.table_flags &= ~imgui.ImGuiTableFlags_Resizable
    yield(ctx)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 0).width_given, 150.0) // Explicit: restore
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 1).width_given, 90.0) // Default: restore
    /*
     * IM_CHECK_EQ_NO_RET(table->Columns[2].WidthGiven, 100.0f + 40.0f);// Fixed: keep whatever width it had (would
     * allow e.g. explicit call to TableSetColumnWidth)
     */
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).width_given, 100.0) // Fixed: restore
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).width_given, 110.0) // Auto: restore
    return .Ok
}

// [SECTION] table_width_explicit_weight

/** Table: test effect of specifying a weight in TableSetupColumn() */
table_width_explicit_weight #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_width_explicit_weight",
            gui_func = table_width_explicit_weight_gui,
            test_func = table_width_explicit_weight_test,
        },
        TableTestingVars.{}
    )
}

table_width_explicit_weight_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    imgui.set_next_window_size(g, f32.[600.0, 0.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &vars.table_flags, imgui.ImGuiTableFlags_Resizable)
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }
    if imgui.begin_table(g, "table1", 3, 0 | imgui.ImGuiTableFlags_BordersV) {
        imgui.table_setup_column(g, "1.0f", imgui.ImGuiTableColumnFlags_WidthStretch, 1.0)
        imgui.table_setup_column(g, "2.0f", imgui.ImGuiTableColumnFlags_WidthStretch, 2.0)
        imgui.table_setup_column(g, "3.0f", imgui.ImGuiTableColumnFlags_WidthStretch, 3.0)
        imgui.table_headers_row(g)
        for row_n in 0..<4 * 3 {
            _ = imgui.table_next_column(g)
            imgui.text(g, "%{.1}", imgui.get_content_region_avail(g).x)
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_width_explicit_weight_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    set_ref(ctx, "Test window 1")
    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)

    for n in 0..<2 {
        if n == 0 {
            vars.table_flags = imgui.ImGuiTableFlags_None
        }
        else if n == 1 {
            vars.table_flags |= imgui.ImGuiTableFlags_Resizable
        }
        yield(ctx)
        column_0 :: driver.table_column(ctx, table, 0)
        column_1 :: driver.table_column(ctx, table, 1)
        column_2 :: driver.table_column(ctx, table, 2)
        im_check_eq(ctx, column_0.stretch_weight, 1.0)?
        im_check_eq(ctx, column_1.stretch_weight, 2.0)?
        im_check_eq(ctx, column_2.stretch_weight, 3.0)?
        im_check(
            ctx,
            (column_0.width_request / column_0.stretch_weight) - (column_1.width_request / column_1.stretch_weight)
                <= 1.0
        )?
        im_check(
            ctx,
            (column_1.width_request / column_1.stretch_weight) - (column_2.width_request / column_2.stretch_weight)
                <= 1.0
        )?
    }
    return .Ok
}

// [SECTION] table_width_distrib

/** table_width_distrib's TestCase. */
TableWidthDistribTestCase :: struct {
    column_count : i32,
    flags : imgui.ImGuiTableFlags,
}

/** table_width_distrib's test_cases. */
TABLE_WIDTH_DISTRIB_TEST_CASES :: TableWidthDistribTestCase.[
    TableWidthDistribTestCase.{1, imgui.ImGuiTableFlags_None},
    TableWidthDistribTestCase.{2, imgui.ImGuiTableFlags_None},
    TableWidthDistribTestCase.{3, imgui.ImGuiTableFlags_None},
    TableWidthDistribTestCase.{9, imgui.ImGuiTableFlags_None},
    TableWidthDistribTestCase.{1, imgui.ImGuiTableFlags_BordersInnerV},
    TableWidthDistribTestCase.{2, imgui.ImGuiTableFlags_BordersInnerV},
    TableWidthDistribTestCase.{3, imgui.ImGuiTableFlags_BordersInnerV},
    TableWidthDistribTestCase.{1, imgui.ImGuiTableFlags_BordersOuterV},
    TableWidthDistribTestCase.{2, imgui.ImGuiTableFlags_BordersOuterV},
    TableWidthDistribTestCase.{3, imgui.ImGuiTableFlags_BordersOuterV},
    TableWidthDistribTestCase.{1, imgui.ImGuiTableFlags_Borders},
    TableWidthDistribTestCase.{2, imgui.ImGuiTableFlags_Borders},
    TableWidthDistribTestCase.{3, imgui.ImGuiTableFlags_Borders},
    TableWidthDistribTestCase.{9, imgui.ImGuiTableFlags_Borders}
]

/** Table: measure equal width */
table_width_distrib #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_width_distrib",
            gui_func = table_width_distrib_gui,
            test_func = table_width_distrib_test,
        }
    )
}

table_width_distrib_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_pos(g, main_viewport_pos(g) + f32.[10, 10], .FirstUseEver)
    imgui.set_next_window_size(g, f32.[400, 0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    test_cases :: TABLE_WIDTH_DISTRIB_TEST_CASES

    vars :: &ctx.generic_vars
    _ = imgui.checkbox(g, "ImGuiTableFlags_PreciseStretchWidths", &vars.bool_1)

    max_variance : f32 = if vars.bool_1 { 0.0 } else { 1.0 }

    imgui.text(g, "(width variance should be <= %{.2})", max_variance)
    style :: imgui.get_style(g)
    imgui.push_style_var(g, .ItemSpacing, f32.[style.item_spacing.x, imgui.im_trunc(style.item_spacing.y * 0.80)])
    for tc, test_case_n in test_cases {
        imgui.push_id_int(g, cast[i32](test_case_n))

        imgui.spacing(g)
        // ImGui::Spacing();
        _ = imgui.button(g, "..", f32.[-imgui.FLT_MIN, 5.0])
        table_flags := tc.flags | imgui.ImGuiTableFlags_BordersOuterH
        if vars.bool_1 {
            table_flags |= imgui.ImGuiTableFlags_PreciseWidths
        }
        if imgui.begin_table(g, "table1", tc.column_count, table_flags) {
            imgui.table_next_row(g)

            min_w := imgui.FLT_MAX
            max_w := -imgui.FLT_MAX
            for n in 0..<tc.column_count {
                _ = imgui.table_set_column_index(g, n)
                w :: imgui.get_content_region_avail(g).x
                min_w = min(w, min_w)
                max_w = max(w, max_w)
                imgui.align_text_to_frame_padding(g)
                imgui.text(g, "Width %{.2}", w)
                _ = imgui.button(g, "..", f32.[-imgui.FLT_MIN, 5.0])
            }
            w_variance :: max_w - min_w
            im_check_le_no_ret(ctx, w_variance, max_variance)
            imgui.end_table(g)

            if w_variance > max_variance {
                imgui.push_style_color_u32(g, .Text, imgui.im_col32(255, 100, 100, 255))
            }
            imgui.text(
                g,
                "#%1{02}: variance %2{.2} (min %3{.2} max %4{.2})%5%6",
                test_case_n,
                w_variance,
                min_w,
                max_w,
                if (tc.flags & imgui.ImGuiTableFlags_BordersOuterV) != 0 { " OuterV" } else { "" },
                if (tc.flags & imgui.ImGuiTableFlags_BordersInnerV) != 0 { " InnerV" } else { "" }
            )
            if w_variance > max_variance {
                imgui.pop_style_color(g)
            }
        }
        imgui.pop_id(g)
    }
    imgui.pop_style_var(g)

    imgui.end(g)
    return .Ok
}

table_width_distrib_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    ctx.generic_vars.bool_1 = false
    yield(ctx, 2)
    ctx.generic_vars.bool_1 = true
    yield(ctx, 2)
    return .Ok
}

// [SECTION] table_width_keep_visible

/** Table: test code keeping columns visible keep visible */
table_width_keep_visible #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_DRAG_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "table", name = "table_width_keep_visible", gui_func = table_width_keep_visible_gui}
    )
}

table_width_keep_visible_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if vars.width == 0.0 {
        vars.width = 150.0
    }

    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    if is_first_gui_frame(ctx) {
        for test_n in 0..<cast[i32](5) {
            storage : u8[16]
            table_discard_instance_and_settings(g, imgui.get_id(g, format_into(storage, "table%", test_n)))
        }
    }

    // First test is duplicate of table_width_distrib
    driver.log_debug(ctx, "TEST CASE 0")
    if imgui.begin_table(g, "table0", 2) {
        for row in 0..<2 {
            _ = imgui.table_next_column(g)
            imgui.text(g, "Width %{.2}", imgui.get_content_region_avail(g).x)
            p := imgui.get_cursor_screen_pos(g)
            imgui.draw_list_add_line(
                imgui.get_foreground_draw_list(g),
                p,
                p + f32.[imgui.get_content_region_avail(g).x, 0.0],
                imgui.im_col32(0, 200, 0, 128)
            )
            /*
             * ImGui::TableSetBgColor(row == 0 ? ImGuiTableBgTarget_CellBg : ImGuiTableBgTarget_RowBg0, IM_COL32(0, 128,
             * 0, 100));
             */
            _ = imgui.table_next_column(g)
            imgui.text(g, "Width %{.2}", imgui.get_content_region_avail(g).x)
            p = imgui.get_cursor_screen_pos(g)
            imgui.draw_list_add_line(
                imgui.get_foreground_draw_list(g),
                p,
                p + f32.[imgui.get_content_region_avail(g).x, 0.0],
                imgui.im_col32(0, 200, 0, 128)
            )
            /*
             * ImGui::TableSetBgColor(row == 0 ? ImGuiTableBgTarget_CellBg : ImGuiTableBgTarget_RowBg0, IM_COL32(0, 128,
             * 0, 100));
             */
        }
        table :: g.current_table or_return im_check(ctx, false)
        im_check_le_no_ret(
            ctx,
            abs(driver.table_column(ctx, table, 0).width_given - driver.table_column(ctx, table, 1).width_given),
            1.0
        )
        imgui.end_table(g)
    }

    _ = imgui.drag_float(g, "Width", &vars.width, 1.0, 10.0, 500.0)
    test_flags :: imgui.ImGuiTableFlags.[
        imgui.ImGuiTableFlags_Borders,
        imgui.ImGuiTableFlags_BordersOuter,
        imgui.ImGuiTableFlags_BordersInner,
        imgui.ImGuiTableFlags_None
    ]
    for flags, test_n in test_flags {
        storage : u8[16]
        // Total width smaller than sum of all columns width
        if imgui.begin_table(g, format_into(storage, "table%", test_n + 1), 4, flags, f32.[vars.width, 100]) {
            driver.log_debug(ctx, "TEST CASE %", test_n + 1)
            imgui.table_setup_column(g, "One", imgui.ImGuiTableColumnFlags_WidthFixed, 200.0)
            imgui.table_setup_column(g, "Two", imgui.ImGuiTableColumnFlags_WidthFixed, 50.0)
            imgui.table_setup_column(g, "Three", imgui.ImGuiTableColumnFlags_WidthFixed, 70.0)
            imgui.table_setup_column(g, "Four", imgui.ImGuiTableColumnFlags_WidthFixed, 80.0)
            helper_table_submit_cells_text(g, 4, 4)
            table :: g.current_table or_return im_check(ctx, false)
            // Check that all allocated width are smaller than requested
            for n in 0..<cast[i32](4) {
                column :: driver.table_column(ctx, table, n)
                if (column.width_given < column.width_request) == false {
                    im_check_lt_no_ret(ctx, column.width_given, column.width_request)
                }
            }
            column_1 :: driver.table_column(ctx, table, 1)
            column_2 :: driver.table_column(ctx, table, 2)
            column_3 :: driver.table_column(ctx, table, 3)
            // Check that widths are equals for columns 1-3
            im_check_eq_no_ret(ctx, column_1.width_given, column_2.width_given)
            // But also that visible areas width will match for columns 1-3
            im_check_eq_no_ret(
                ctx,
                imgui.rect_get_width(&column_1.clip_rect),
                imgui.rect_get_width(&column_2.clip_rect)
            )
            im_check_eq_no_ret(ctx, column_1.width_given, column_3.width_given)
            // #if 0: IM_CHECK_EQ_NO_RET(table->Columns[1].ClipRect.GetWidth(), table->Columns[3].ClipRect.GetWidth());
            imgui.end_table(g)
        }
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_width_same

/** Table: test ImGuiTableFlags_SameWidths */
table_width_same #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(t, ImGuiTest.{category = "table", name = "table_width_same", gui_func = table_width_same_gui})
}

table_width_same_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[500, 300], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    for test_n in 0..<cast[i32](3) {
        table_flags := imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_Resizable * 0
        if test_n == 0 || test_n == 2 {
            table_flags |= imgui.ImGuiTableFlags_SizingFixedSame
        }
        if test_n == 1 {
            table_flags |= imgui.ImGuiTableFlags_SizingStretchSame
        }

        imgui.text(g, "TEST CASE %", test_n)
        storage : u8[16]
        if imgui.begin_table(g, format_into(storage, "table%", test_n), 4, table_flags) {
            if test_n == 2 {
                // Mixed: this is not very well defined.
                imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed)
                imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch)
                imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed)
                imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch)
            }

            _ = imgui.table_next_column(g)
            imgui.text(g, "AAA")
            _ = imgui.table_next_column(g)
            imgui.text(g, "AAAA")
            _ = imgui.table_next_column(g)
            _ = imgui.table_next_column(g)
            imgui.text(g, "AA")

            // FIXME-TESTS: Should WidthAuto be set as well?
            table :: g.current_table or_return im_check(ctx, false)
            if !is_first_gui_frame(ctx) {
                if test_n == 0 {
                    for n in 0..<cast[i32](4) {
                        im_check_eq(
                            ctx,
                            driver.table_column(ctx, table, n).width_given,
                            imgui.calc_text_size(g, "AAAA").x
                        )?
                    }
                }

                if test_n == 0 || test_n == 1 {
                    for n in 1..<cast[i32](4) {
                        im_check_le(
                            ctx,
                            abs(
                                driver.table_column(ctx, table, 0).width_given
                                    - driver.table_column(ctx, table, n).width_given
                            ),
                            1.0
                        )?
                    }
                }

                if test_n == 2 {
                    im_check_eq(ctx, driver.table_column(ctx, table, 0).width_given, imgui.calc_text_size(g, "AAA").x)?
                    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_given, imgui.calc_text_size(g, "AAA").x)?
                    im_check_le(
                        ctx,
                        abs(
                            driver.table_column(ctx, table, 0).width_given
                                - driver.table_column(ctx, table, 2).width_given
                        ),
                        1.0
                    )?
                    im_check_le(
                        ctx,
                        abs(
                            driver.table_column(ctx, table, 1).width_given
                                - driver.table_column(ctx, table, 3).width_given
                        ),
                        1.0
                    )?
                }
            }

            imgui.end_table(g)
            imgui.spacing(g)
        }
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_width_autofit

/** table_width_autofit's variables. */
TableWidthAutofitVars :: struct {
    table2_flags : imgui.ImGuiTableFlags = 0,
}

/** Table: test auto-fit functions */
table_width_autofit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_width_autofit",
            gui_func = table_width_autofit_gui,
            test_func = table_width_autofit_test,
        },
        TableWidthAutofitVars.{}
    )
}

table_width_autofit_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableWidthAutofitVars](ctx)
    imgui.set_next_window_size(g, f32.[500, 300], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table0"))
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(
        g,
        "table0",
        4,
        imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_SizingFixedFit
    ) {
        imgui.table_setup_column(g, "A")
        imgui.table_setup_column(g, "B")
        imgui.table_setup_column(g, "C")
        imgui.table_setup_column(g, "F99", imgui.ImGuiTableColumnFlags_WidthFixed, 99.0) // Initial width
        imgui.table_headers_row(g)
        _ = imgui.table_next_column(g)
        imgui.text(g, "AA")
        _ = imgui.table_next_column(g)
        imgui.text(g, "AAAA")
        _ = imgui.table_next_column(g)
        imgui.text(g, "AAAAAA")
        _ = imgui.table_next_column(g)
        imgui.text(g, "AAAAAAAA")
        imgui.end_table(g)
    }

    if imgui.begin_table(
        g,
        "table1",
        4,
        imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_SizingStretchSame
    ) {
        imgui.table_setup_column(g, "A")
        imgui.table_setup_column(g, "B")
        imgui.table_setup_column(g, "C")
        imgui.table_setup_column(g, "F99", imgui.ImGuiTableColumnFlags_WidthFixed, 99.0) // Initial width
        imgui.table_headers_row(g)
        _ = imgui.table_next_column(g)
        imgui.text(g, "AA")
        _ = imgui.table_next_column(g)
        imgui.text(g, "AAAA")
        _ = imgui.table_next_column(g)
        imgui.text(g, "AAAAAA")
        _ = imgui.table_next_column(g)
        imgui.text(g, "AAAAAAAA")
        imgui.end_table(g)
    }

    if imgui.begin_table(g, "table2", 3, vars.table2_flags) {
        imgui.table_setup_column(g, "A")
        imgui.table_setup_column(g, "B")
        imgui.table_setup_column(g, "C")
        imgui.table_headers_row(g)
        _ = imgui.table_next_column(g)
        imgui.text_unformatted(g, "Short text.")
        _ = imgui.table_next_column(g)
        imgui.text_unformatted(g, "A very long text that may not fit.")
        _ = imgui.table_next_column(g)
        imgui.text_unformatted(g, "Short text.")
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_width_autofit_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // FIXME-TESTS: fix inconsistent references/pointers all over the place
    vars :: get_vars[TableWidthAutofitVars](ctx)

    // Test "Size All" on fixed columns
    {
        set_ref(ctx, "Test window 1")
        table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table0")) or_return im_check(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, 99.0)?
        item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 0, 0), f32.[50.0, 0])
        item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 1, 0), f32.[-20.0, 0])
        item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 2, 0), f32.[20.0, 0])
        driver.table_open_context_menu(ctx, "table0")
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeAll")
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_given, imgui.calc_text_size(g, "AA").x)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_given, imgui.calc_text_size(g, "AAAA").x)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_given, imgui.calc_text_size(g, "AAAAAA").x)?
        /*
         * IM_CHECK_EQ(table->Columns[3].WidthGiven, 99.0f); // SizeAll here is a best-fit size, not a revert to
         * default
         */
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, imgui.calc_text_size(g, "AAAAAAAA").x)?

        // Test double click
        item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 0, 0), f32.[50.0, 0])
        mouse_double_click(ctx)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_given, imgui.calc_text_size(g, "AA").x)?
    }

    // Test "Size One" and "Size All" on stretch columns
    {
        set_ref(ctx, "Test window 1")
        table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
        im_check_le(
            ctx,
            abs(driver.table_column(ctx, table, 0).width_given - driver.table_column(ctx, table, 2).width_given),
            1.0
        )?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, 99.0)?
        item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 0, 0), f32.[50.0, 0])
        item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table, 1, 0), f32.[-20.0, 0])

        set_ref(ctx, "Test window 1")
        driver.table_open_context_menu(ctx, "table1", 0)
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeOne")
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_given, imgui.calc_text_size(g, "AA").x)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, 99.0)?

        set_ref(ctx, "Test window 1")
        driver.table_open_context_menu(ctx, "table1", 1)
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeOne")
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_given, imgui.calc_text_size(g, "AAAA").x)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, 99.0)?

        set_ref(ctx, "Test window 1")
        driver.table_open_context_menu(ctx, "table1", 2)
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeOne")
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_given, imgui.calc_text_size(g, "AAAAAA").x)?

        set_ref(ctx, "Test window 1")
        driver.table_open_context_menu(ctx, "table1", 0)
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeAll")
        im_check_eq(ctx, driver.table_column(ctx, table, 0).stretch_weight, 1.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).stretch_weight, 1.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).stretch_weight, 1.0)?
        /*
         * IM_CHECK_EQ(table->Columns[3].WidthGiven, 99.0f); // FIXME: SizeAll mixed is a best-fit size, not a revert
         * to default
         */
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_given, imgui.calc_text_size(g, "AAAAAAAA").x)?
    }

    // Test auto-sizing a window containing a table with stretch columns with equal weights (#5276)
    for i in 0..<2 {
        if i == 0 {
            vars.table2_flags = imgui.ImGuiTableFlags_Borders
        }
        else if i == 1 {
            // IMGUI_BROKEN_TESTS: vars.Table2Flags = ImGuiTableFlags_Borders | ImGuiTableFlags_Resizable;
            break
        }
        yield(ctx)
        very_long_text :: "A very long text that may not fit."
        set_ref(ctx, "Test window 1")
        table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table2")) or_return im_check(ctx, false)
        window_resize(ctx, "", f32.[800, 200])
        // IM_CHECK_GT(table->Columns[1].WidthGiven, ImGui::CalcTextSize(very_long_text).x);
        window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
        item_double_click_id(ctx, imgui.get_window_resize_handle_id(window, 7))
        // FIXME-TESTS: This will fail if host viewport is too small to host table
        im_check_ge(ctx, driver.table_column(ctx, table, 1).width_given, imgui.calc_text_size(g, very_long_text).x)?
    }
    return .Ok
}

// [SECTION] table_width_autofit_stretch_prop

/**
 * With ImGuiTableFlags_SizingStretchProp: provisional stretch weights shouldn't increase the reported ideal width.
 * (#9647)
 */
table_width_autofit_stretch_prop #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_width_autofit_stretch_prop",
            gui_func = table_width_autofit_stretch_prop_gui,
            test_func = table_width_autofit_stretch_prop_test,
        }
    )
}

table_width_autofit_stretch_prop_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    step :: vars.step
    show_b :: (step != 1)
    auto_fit_width : f32 = -1.0
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table_new"))
        table_discard_instance_and_settings(g, imgui.get_id(g, "table_enable"))
    }
    imgui.push_style_var(g, .CellPadding, f32.[0, 0])
    if imgui.begin_table(
        g,
        if step == 0 { "table_new" } else { "table_enable" },
        2,
        imgui.ImGuiTableFlags_SizingStretchProp | imgui.ImGuiTableFlags_NoSavedSettings
    ) {
        imgui.table_setup_column(g, "A", imgui.ImGuiTableColumnFlags_WidthStretch)
        imgui.table_setup_column(
            g,
            "B",
            imgui.ImGuiTableColumnFlags_WidthStretch
                | (if show_b { imgui.ImGuiTableColumnFlags_None } else { imgui.ImGuiTableColumnFlags_Disabled })
        )
        imgui.table_next_row(g)
        _ = imgui.table_set_column_index(g, 0)
        imgui.dummy(g, f32.[100, 20])
        if imgui.table_set_column_index(g, 1) {
            imgui.dummy(g, f32.[20, 20])
        }
        table :: g.current_table or_return im_check(ctx, false)
        imgui.end_table(g)

        auto_fit_width = table.columns_auto_fit_width
    }
    imgui.pop_style_var(g)
    imgui.end(g)

    /*
     * Without the fix, the table reports an ideal width of 200 when both columns
     * are unmeasured, or 150 when enabling B after A has been measured.
     */
    im_check_eq(ctx, auto_fit_width, if show_b { 120.0 } else { 100.0 })?
    return .Ok
}

table_width_autofit_stretch_prop_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    yield(ctx, 2) // Both columns initially unmeasured, then measured.
    vars.step = 1
    yield(ctx, 2) // A new table with only A enabled; allow A to be measured.
    vars.step = 2
    yield(ctx, 2) // Enable the still-unmeasured B, then let its weight settle.
    return .Ok
}

// [SECTION] table_padding

/** Test Padding */
table_padding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_padding",
            gui_func = table_padding_gui,
            test_func = table_padding_test,
        }
    )
}

table_padding_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    cell_padding :: g.style.cell_padding.x
    border_size : f32 : 1.0

    _ = imgui.begin(g, "Test window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.set_next_item_width(g, 30.0)
    _ = imgui.slider_int(g, "Step", &vars.step, 0, 3)

    table_flags := imgui.ImGuiTableFlags_SizingFixedFit
    if vars.step == 0 {
        vars.width = 120.0 + 150.0 + cell_padding * 2.0
    }
    if vars.step == 1 {
        table_flags |= imgui.ImGuiTableFlags_BordersInnerV
        vars.width = 120.0 + 150.0 + cell_padding * 2.0 + border_size
    }
    if vars.step == 2 {
        table_flags |= imgui.ImGuiTableFlags_BordersOuterV
        vars.width = 120.0 + 150.0 + cell_padding * 4.0 + border_size * 2.0
    }
    if vars.step == 3 {
        table_flags |= imgui.ImGuiTableFlags_BordersInnerV | imgui.ImGuiTableFlags_BordersOuterV
        vars.width = 120.0 + 150.0 + cell_padding * 4.0 + border_size * 3.0
    }
    if imgui.begin_table(g, "table1", 2, table_flags) {
        imgui.table_setup_column(g, "0", imgui.ImGuiTableColumnFlags_WidthFixed, 120.0)
        imgui.table_setup_column(g, "1", imgui.ImGuiTableColumnFlags_WidthFixed, 150.0)
        imgui.table_next_row(g)
        _ = imgui.table_set_column_index(g, 0)
        _ = imgui.button(g, "120", f32.[120, 0])
        imgui.text(g, "(%{.1})", imgui.get_content_region_avail(g).x)
        _ = imgui.button(g, "...", f32.[imgui.get_content_region_avail(g).x, 0])

        _ = imgui.table_set_column_index(g, 1)
        _ = imgui.button(g, "150", f32.[150, 0])
        imgui.text(g, "(%{.1})", imgui.get_content_region_avail(g).x)
        _ = imgui.button(g, "...", f32.[imgui.get_content_region_avail(g).x, 0])

        imgui.end_table(g)
    }
    // IMGUI_DEBUG_LOG("%f\n", ImGui::GetWindowContentRegionWidth());

    imgui.end(g)
    return .Ok
}

table_padding_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test window 1")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    for step in 0..<cast[i32](4) {
        driver.log_info(ctx, "STEP %", step)
        vars.step = step
        /*
         * previous step previously submitted, window contents width reflect old step, outer rect reflects old step,
         * reported ideal width reflects new step
         */
        yield(ctx)
        column_0 :: driver.table_column(ctx, table, 0)
        column_1 :: driver.table_column(ctx, table, 1)
        im_check_eq(ctx, column_0.content_max_x_unfrozen - column_0.work_min_x, 120.0)?
        im_check_eq(ctx, column_1.content_max_x_unfrozen - column_1.work_min_x, 150.0)?
        im_check_eq(ctx, table.columns_auto_fit_width, vars.width)?
        yield(ctx) // inner-window update to correct ideal width and auto-resize to it
        im_check_eq(ctx, window.content_size_ideal.x, vars.width)?
        yield(ctx) // inner-window update to correct contents width
        im_check_eq(ctx, window.content_size.x, vars.width)?
    }
    return .Ok
}

// [SECTION] table_functions_without_table

/** Test behavior of some Table functions without BeginTable */
table_functions_without_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_functions_without_table",
            test_func = table_functions_without_table_test,
        }
    )
}

table_functions_without_table_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    im_check_eq(ctx, imgui.table_get_column_index(g), 0)?
    im_check_eq(ctx, imgui.table_set_column_index(g, 42), false)?
    im_check_eq(ctx, imgui.table_next_column(g), false)?
    im_check_eq(ctx, imgui.table_get_column_flags(g, 0), imgui.ImGuiTableColumnFlags_None)?
    im_check(ctx, imgui.table_get_column_name(g, -1) == null)?
    imgui.end(g)
    return .Ok
}

// [SECTION] table_sizing_policies

table_sizing_policies #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED && imgui.WIDGETS_COMBO_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_sizing_policies",
            gui_func = table_sizing_policies_gui,
            test_func = table_sizing_policies_test,
        },
        TableTestingVars.{}
    )
}

table_sizing_policies_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    imgui.set_next_window_size(g, f32.[500.0, 500.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    {
        _ = imgui.begin(g, "Table Options")
        imgui.set_next_item_width(g, 200.0)
        _ = imgui.slider_int(g, "Step", &vars.step, 0, 1, "%")
        imgui.set_next_item_width(g, 200.0)
        edit_table_sizing_flags(g, &vars.table_flags)
        // vars.TableFlags = ImGuiTableFlags_SizingFixedFit;
        if vars.step == 1 {
            imgui.same_line(g)
            imgui.text(g, "Column 1 Fixed to 99.0f")
        }
        imgui.end(g)
    }

    if imgui.begin_table(g, "table1", 3, vars.table_flags, vars.outer_size) {
        vars.widths[0] = imgui.calc_text_size(g, "Oh dear").x + 9.0 // Wider than longest label
        if vars.step == 1 {
            imgui.table_setup_column(g, "", 0)
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, vars.widths[0])
            imgui.table_setup_column(g, "", 0)
        }
        for row in 0..<3 {
            imgui.table_next_row(g)
            _ = imgui.table_next_column(g)
            imgui.text(g, "Oh dear")
            _ = imgui.table_next_column(g)
            imgui.text(g, "Oh dear")
            _ = imgui.table_next_column(g)
            imgui.text(g, "Oh dear")
        }
        imgui.end_table(g)
        // HelperDrawAndFillBounds(&vars);
    }
    if imgui.begin_table(g, "table2", 3, vars.table_flags, vars.outer_size) {
        vars.widths[1] = imgui.calc_text_size(g, "CCCCCCCC").x + 9.0 // Wider than longest label
        if vars.step == 1 {
            imgui.table_setup_column(g, "", 0)
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, vars.widths[1])
            imgui.table_setup_column(g, "", 0)
        }
        for row in 0..<3 {
            imgui.table_next_row(g)
            _ = imgui.table_next_column(g)
            imgui.text(g, "AAA")
            _ = imgui.table_next_column(g)
            imgui.text(g, "BBBBBB")
            _ = imgui.table_next_column(g)
            imgui.text(g, "CCCCCCCC")
        }
        imgui.end_table(g)
        // HelperDrawAndFillBounds(&vars);
    }
    imgui.end(g)
    return .Ok
}

table_sizing_policies_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    sizing_policy_flags :: imgui.ImGuiTableFlags.[
        imgui.ImGuiTableFlags_SizingFixedFit,
        imgui.ImGuiTableFlags_SizingFixedSame,
        imgui.ImGuiTableFlags_SizingStretchProp,
        imgui.ImGuiTableFlags_SizingStretchSame
    ]
    set_ref(ctx, "Test window 1")
    for step_n in 0..<4 * 2 {
        if test_is_error(ctx) {
            break
        }
        fixed_fill :: (step_n & 1) != 0
        sizing_policy :: sizing_policy_flags[step_n / 2]
        vars.table_flags = sizing_policy
        vars.outer_size = f32.[if fixed_fill { -imgui.FLT_MIN } else { 0.0 }, 0.0]
        vars.step = 0

        table1 :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
        table2 :: imgui.table_find_by_id(g, driver.get_id(ctx, "table2")) or_return im_check(ctx, false)

        for resize_n in 0..<2 {
            if test_is_error(ctx) {
                break
            }
            driver.log_info(ctx, "Step % resize %", step_n, resize_n)

            if resize_n == 1 {
                vars.table_flags |= imgui.ImGuiTableFlags_Resizable
                yield(ctx, 2)
                item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table1, 0, 0), f32.[20.0, 0])
                item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table1, 1, 0), f32.[20.0, 0])
                item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table2, 0, 0), f32.[20.0, 0])
                item_drag_with_delta_id(ctx, imgui.table_get_column_resize_id(table2, 1, 0), f32.[20.0, 0])
                if test_is_error(ctx) {
                    break
                }
                vars.table_flags &= ~imgui.ImGuiTableFlags_Resizable
            }
            yield(ctx, 2)

            if sizing_policy == imgui.ImGuiTableFlags_SizingFixedFit
                || sizing_policy == imgui.ImGuiTableFlags_SizingFixedSame {
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table1, 0).width_request,
                    imgui.calc_text_size(g, "Oh dear").x
                )?
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table1, 1).width_request,
                    imgui.calc_text_size(g, "Oh dear").x
                )?
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table1, 2).width_request,
                    imgui.calc_text_size(g, "Oh dear").x
                )?
            }
            if sizing_policy == imgui.ImGuiTableFlags_SizingFixedFit {
                im_check_eq(ctx, driver.table_column(ctx, table2, 0).width_request, imgui.calc_text_size(g, "AAA").x)?
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table2, 1).width_request,
                    imgui.calc_text_size(g, "BBBBBB").x
                )?
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table2, 2).width_request,
                    imgui.calc_text_size(g, "CCCCCCCC").x
                )?
            }
            if sizing_policy == imgui.ImGuiTableFlags_SizingFixedSame {
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table2, 0).width_request,
                    imgui.calc_text_size(g, "CCCCCCCC").x
                )?
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table2, 1).width_request,
                    imgui.calc_text_size(g, "CCCCCCCC").x
                )?
                im_check_eq(
                    ctx,
                    driver.table_column(ctx, table2, 2).width_request,
                    imgui.calc_text_size(g, "CCCCCCCC").x
                )?
            }
            if sizing_policy == imgui.ImGuiTableFlags_SizingStretchSame
                || sizing_policy == imgui.ImGuiTableFlags_SizingStretchProp {
                im_check_eq(ctx, driver.table_column(ctx, table1, 0).stretch_weight, 1.0)?
                im_check_eq(ctx, driver.table_column(ctx, table1, 1).stretch_weight, 1.0)?
                im_check_eq(ctx, driver.table_column(ctx, table1, 1).stretch_weight, 1.0)?
            }
            if sizing_policy == imgui.ImGuiTableFlags_SizingStretchSame {
                im_check_eq(ctx, driver.table_column(ctx, table2, 0).stretch_weight, 1.0)?
                im_check_eq(ctx, driver.table_column(ctx, table2, 1).stretch_weight, 1.0)?
                im_check_eq(ctx, driver.table_column(ctx, table2, 1).stretch_weight, 1.0)?
            }
            if sizing_policy == imgui.ImGuiTableFlags_SizingStretchProp {
                im_check_float_near_eq(
                    ctx,
                    driver.table_column(ctx, table2, 1).stretch_weight
                        / driver.table_column(ctx, table2, 0).stretch_weight,
                    imgui.calc_text_size(g, "BBBBBB").x / imgui.calc_text_size(g, "AAA").x,
                    0.001
                )?
                im_check_float_near_eq(
                    ctx,
                    driver.table_column(ctx, table2, 2).stretch_weight
                        / driver.table_column(ctx, table2, 0).stretch_weight,
                    imgui.calc_text_size(g, "CCCCCCCC").x / imgui.calc_text_size(g, "AAA").x,
                    0.001
                )?
                im_check_float_near_eq(
                    ctx,
                    driver.table_column(ctx, table2, 2).stretch_weight
                        / driver.table_column(ctx, table2, 1).stretch_weight,
                    imgui.calc_text_size(g, "CCCCCCCC").x / imgui.calc_text_size(g, "BBBBBB").x,
                    0.001
                )?
            }
        }

        sleep(ctx, 0.5)
        vars.step = 1
        sleep(ctx, 0.5)
        im_check_eq(ctx, driver.table_column(ctx, table1, 1).width_request, vars.widths[0])?
        im_check_eq(ctx, driver.table_column(ctx, table2, 1).width_request, vars.widths[1])?
    }
    return .Ok
}

// [SECTION] table_resizing_behaviors

/** Resizing test-bed (not an actual automated test) */
table_resizing_behaviors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_resizing_behaviors",
            gui_func = table_resizing_behaviors_gui,
            test_func = table_resizing_behaviors_test,
        }
    )
}

table_resizing_behaviors_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_pos(g, main_viewport_pos(g) + f32.[20, 5], .Appearing)
    imgui.set_next_window_size(g, f32.[500.0, 0.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        for n in 0..<cast[i32](10) {
            storage : u8[16]
            table_discard_instance_and_settings(g, imgui.get_id(g, format_into(storage, "table%", n)))
        }
        ctx.generic_vars.table_flags = imgui.ImGuiTableFlags_Resizable
            | imgui.ImGuiTableFlags_Hideable
            | imgui.ImGuiTableFlags_Reorderable
            | imgui.ImGuiTableFlags_Borders
            | imgui.ImGuiTableFlags_NoSavedSettings
    }

    _ = imgui.checkbox_flags(
        g,
        "ImGuiTableFlags_Resizable",
        &ctx.generic_vars.table_flags,
        imgui.ImGuiTableFlags_Resizable
    )
    flags :: ctx.generic_vars.table_flags

    // ok: alter ->WidthRequested of Fixed column. Subsequent columns will be offset.
    imgui.bullet_text(g, "OK: Resize from F1| or F2|")
    // ok: alter ->WidthRequested of Fixed column. If active, ScrollX extent can be altered.
    imgui.bullet_text(g, "OK: Resize from F3|")
    helper_table_with_resizing_policies(g, "table1", flags, "FFFff")
    imgui.spacing(g)

    /*
     * ok: alter ->WidthRequested of Fixed column. If active, ScrollX extent can be altered, but it doesn't make much
     * sense as the Weighted column will always be minimal size.
     */
    imgui.bullet_text(g, "OK: Resize from F1| or F2|")
    imgui.bullet_text(g, "OK: Resize from W3| (off)") // ok: no-op (disabled by Rule A)
    helper_table_with_resizing_policies(g, "table2", flags, "FFW")
    imgui.spacing(g)

    imgui.bullet_text(g, "ok: Resize from W1| or W2|") // ok-ish
    imgui.bullet_text(g, "OK: Resize from W3| (off)") // ok: no-op (disabled by Rule A)
    helper_table_with_resizing_policies(g, "table3", flags, "WWWw")
    imgui.spacing(g)

    /*
     * Need F2w + F3w to be stable to avoid moving W1
     * lock F2L
     * move F2R
     * move F3L
     * lock F3R
     */
    imgui.bullet_text(g, "OK: Resize from W1| (fwd)") // ok: forward to resizing |F2. F3 will not move.
    /*
     * FIXME should resize F2, F3 and not have effect on W1 (Weighted columns are _before_ the Fixed column).
     */
    imgui.bullet_text(g, "KO: Resize from F2| or F3|")
    imgui.bullet_text(g, "OK: Resize from F4| (off)") // ok: no-op (disabled by Rule A)
    helper_table_with_resizing_policies(g, "table4", flags, "WFFF")
    imgui.spacing(g)

    imgui.bullet_text(g, "OK: Resize from W1| (fwd)") // ok: forward to resizing |F2
    imgui.bullet_text(g, "OK: Resize from F2| (off)") // ok: no-op (disabled by Rule A)
    helper_table_with_resizing_policies(g, "table5", flags, "WF")
    imgui.spacing(g)

    imgui.bullet_text(g, "KO: Resize from W1|") // FIXME
    imgui.bullet_text(g, "KO: Resize from W2|") // FIXME
    helper_table_with_resizing_policies(g, "table6", flags, "WWF")
    imgui.spacing(g)

    imgui.bullet_text(g, "KO: Resize from W1|") // FIXME
    imgui.bullet_text(g, "KO: Resize from F2|") // FIXME
    helper_table_with_resizing_policies(g, "table7", flags, "WFW")
    imgui.spacing(g)

    imgui.bullet_text(g, "OK: Resize from W2| (fwd)") // ok: forward
    helper_table_with_resizing_policies(g, "table8", flags, "FWF")
    imgui.spacing(g)

    imgui.bullet_text(g, "OK: Resize from ?")
    helper_table_with_resizing_policies(g, "table9", flags, "WWWFFWWW")
    imgui.spacing(g)

    imgui.end(g)
    return .Ok
}

/** table->InnerWindow->ContentRegionRect.GetWidth(); 0 when the table has no inner window. */
table_inner_content_region_width :: fn(table : ptr[imgui.ImGuiTable]) -> f32 {
    match table.inner_window {
        case Some(inner_window) => return imgui.rect_get_width(&inner_window.content_region_rect)
        case None => return 0.0
    }
}

/** A column given by an index that may be -1 (PrevEnabledColumn, NextEnabledColumn): null for -1. */
table_column_or_null :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32
) -> ptr[mut imgui.ImGuiTableColumn]? {
    if column_n < 0 {
        return null
    }
    return driver.table_column(ctx, table, column_n)
}

/**
 * values[n] of an ImVector<float> the size of a table's columns. Out of range, a failure is recorded and a value
 * given that fails the checks against it.
 */
column_widths_at :: fn(ctx : ptr[mut ImGuiTestContext], values : ptr[mut f32[..]], n : i32) -> ptr[mut f32] {
    if n >= 0 && cast[usize](n) < values.count {
        return &values[cast[usize](n)]
    }
    driver.report(ctx, "a column's index past the widths saved", ImGuiTestOpFlags_None)
    runtime.array_add(values, -1.0)
    return &values[values.count - 1]
}

table_resizing_behaviors_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    initial_column_width : f32[..]
    defer runtime.array_free(&initial_column_width)

    set_ref(ctx, "Test window 1")
    // Columns: FFF, do not span entire width of the table
    table := imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    im_check_lt(ctx, table.columns_given_width + 1.0, table_inner_content_region_width(table))?
    runtime.array_resize(&initial_column_width, cast[usize](table.columns_count))
    column_n : i32 = 0
    loop {
        col_curr :: driver.table_column(ctx, table, column_n)
        col_prev :: table_column_or_null(ctx, table, cast[i32](col_curr.prev_enabled_column))
        col_next :: table_column_or_null(ctx, table, cast[i32](col_curr.next_enabled_column))
        width_curr :: col_curr.width_given
        width_prev :: match col_prev {
            case Some(column) => column.width_given
            case None => 0.0
        }
        width_next :: match col_next {
            case Some(column) => column.width_given
            case None => 0.0
        }
        width_total :: table.columns_given_width
        // Save initial column size for next test
        column_widths_at(ctx, &initial_column_width, column_n)^ = col_curr.width_given

        // Resize a column
        move_by : f32 : -30.0
        handle_id :: imgui.table_get_column_resize_id(table, column_n, 0)
        item_drag_with_delta_id(ctx, handle_id, f32.[move_by, 0])

        // Previous column width does not change
        im_check(ctx, match col_prev {
            case Some(column) => column.width_given == width_prev
            case None => true
        })?
        im_check(ctx, col_curr.width_given == width_curr + move_by)? // Current column expands
        // Next column width does not change
        im_check(ctx, match col_next {
            case Some(column) => column.width_given == width_next
            case None => true
        })?
        im_check(ctx, table.columns_given_width == width_total + move_by)? // Empty space after last column shrinks
        column_n = cast[i32](driver.table_column(ctx, table, column_n).next_enabled_column)
    }
    while column_n >= 0
    // All columns span entire width of the table
    im_check(ctx, table.columns_given_width + 1 < table_inner_content_region_width(table))?

    // Test column fitting
    {
        // Ensure columns are smaller than their contents due to previous tests on table1
        column_n = 0
        loop {
            im_check(
                ctx,
                driver.table_column(ctx, table, column_n).width_given
                    < column_widths_at(ctx, &initial_column_width, column_n)^
            )?
            column_n = cast[i32](driver.table_column(ctx, table, column_n).next_enabled_column)
        }
        while column_n >= 0

        // Fit right-most column
        column_n = cast[i32](table.right_most_enabled_column)
        col_curr :: driver.table_column(ctx, table, column_n)

        // Fit column.
        set_ref(ctx, "Test window 1")
        item_click_id(ctx, table_get_header_id(ctx, table, "F3"), .Right)
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeOne")
        // Column restored original size
        im_check(ctx, col_curr.width_given == column_widths_at(ctx, &initial_column_width, column_n)^)?

        // Ensure columns other than right-most one were not affected
        column_n = 0
        loop {
            if !(column_n >= 0 && column_n < cast[i32](table.right_most_enabled_column)) {
                break
            }
            im_check(
                ctx,
                driver.table_column(ctx, table, column_n).width_given
                    < column_widths_at(ctx, &initial_column_width, column_n)^
            )?
            column_n = cast[i32](driver.table_column(ctx, table, column_n).next_enabled_column)
        }

        // Test fitting rest of the columns
        set_ref(ctx, "Test window 1")
        item_click_id(ctx, table_get_header_id(ctx, table, "F3"), .Right)
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, "###SizeAll")

        // Ensure all columns fit to contents
        column_n = 0
        loop {
            im_check(
                ctx,
                driver.table_column(ctx, table, column_n).width_given
                    == column_widths_at(ctx, &initial_column_width, column_n)^
            )?
            column_n = cast[i32](driver.table_column(ctx, table, column_n).next_enabled_column)
        }
        while column_n >= 0
    }

    set_ref(ctx, "Test window 1")
    // Columns: FFW, do span entire width of the table
    table = imgui.table_find_by_id(g, driver.get_id(ctx, "table2")) or_return im_check(ctx, false)
    im_check(ctx, table.columns_given_width == table_inner_content_region_width(table))?

    // Iterate visible columns and check existence of resize handles
    column_n = 0
    loop {
        handle_id :: imgui.table_get_column_resize_id(table, column_n, 0)
        if column_n == cast[i32](table.right_most_enabled_column) {
            im_check(ctx, item_info_id(ctx, handle_id, ImGuiTestOpFlags_NoError).id == 0)? // W
        }
        else {
            im_check(ctx, item_info_id(ctx, handle_id, ImGuiTestOpFlags_NoError).id != 0)? // FF
        }
        column_n = cast[i32](driver.table_column(ctx, table, column_n).next_enabled_column)
    }
    while column_n >= 0
    im_check(ctx, table.columns_given_width == table_inner_content_region_width(table))?
    return .Ok
}

// [SECTION] table_clip

/** Test Visible flag */
table_clip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_clip",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = table_clip_gui,
        }
    )
}

table_clip_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.begin_table(
        g,
        "table1",
        4,
        imgui.ImGuiTableFlags_ScrollX | imgui.ImGuiTableFlags_SizingFixedFit | imgui.ImGuiTableFlags_Borders,
        f32.[200, 200]
    ) {
        imgui.table_setup_column(g, "One", 0, 80)
        imgui.table_setup_column(g, "Two", 0, 80)
        imgui.table_setup_column(g, "Three", 0, 80)
        imgui.table_setup_column(g, "Four", 0, 80)
        for row in 0..<2 {
            imgui.table_next_row(g)
            visible_0 :: imgui.table_set_column_index(g, 0)
            imgui.text(g, if visible_0 { "1" } else { "0" })
            visible_1 :: imgui.table_set_column_index(g, 1)
            imgui.text(g, if visible_1 { "1" } else { "0" })
            visible_2 :: imgui.table_set_column_index(g, 2)
            imgui.text(g, if visible_2 { "1" } else { "0" })
            visible_3 :: imgui.table_set_column_index(g, 3)
            imgui.text(g, if visible_3 { "1" } else { "0" })
            if ctx.frame_count > 1 {
                im_check_eq(ctx, visible_0, true)?
                im_check_eq(ctx, visible_1, true)?
                im_check_eq(ctx, visible_2, true)? // Half Visible
                im_check_eq(ctx, visible_3, false)?
                finish(ctx)
            }
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_clip_auto_resize

/** Test that host AlwaysAutoResize doesn't prevent table coarse clipping */
table_clip_auto_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_clip_auto_resize",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = table_clip_auto_resize_gui,
        }
    )
}

table_clip_auto_resize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    viewport :: imgui.get_main_viewport(g)
    imgui.set_next_window_pos(g, viewport.pos + f32.[0.0, viewport.size.y - 80.0])
    // #ifdef IMGUI_HAS_DOCK: ImGui::SetNextWindowViewport(ImGui::GetMainViewport()->ID); the port has no docking
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.dummy(g, f32.[100, 100])
    if imgui.begin_table(
        g,
        "table1",
        4,
        imgui.ImGuiTableFlags_ScrollX | imgui.ImGuiTableFlags_SizingFixedFit | imgui.ImGuiTableFlags_Borders,
        f32.[200, 200]
    ) {
        vars.int_1 += 1
        _ = imgui.table_next_column(g)
        imgui.text(g, "Hello")
        imgui.end_table(g)
    }
    imgui.end(g)
    if ctx.frame_count >= 10 {
        im_check_le(ctx, vars.int_1, 1)? // 0 or 1
        finish(ctx)
    }
    return .Ok
}

// [SECTION] table_clip_all_columns

/** table_clip_all_columns's variables. */
TableClipAllColumnsVars :: struct {
    table_is_visible : bool = false,
    columns_visible_mask : i32 = 0x00,
}

/** Test using Clipper with a Table which is small enough to only have visible scrollbar. Fixed 2023/09/12. */
table_clip_all_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_clip_all_columns",
            gui_func = table_clip_all_columns_gui,
            test_func = table_clip_all_columns_test,
        },
        TableClipAllColumnsVars.{}
    )
}

table_clip_all_columns_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableClipAllColumnsVars](ctx)
    vars.table_is_visible = false
    vars.columns_visible_mask = 0x00

    imgui.set_next_window_size(g, f32.[500, 500], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    // Clipper Step() used to assert in this case because of zero Y advance.
    imgui.push_style_var(g, .CellPadding, f32.[0, 0])
    imgui.set_cursor_screen_pos(g, imgui.get_cursor_screen_pos(g) + imgui.get_style(g).window_min_size) // Offset all
    if imgui.begin_table(g, "table_scrolly", 3, imgui.ImGuiTableFlags_ScrollY) {
        vars.table_is_visible = true
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, 100)
        loop {
            for row in clipper.display_start..<clipper.display_end {
                for column in 0..<3 {
                    if !imgui.table_next_column(g) {
                        // User eagerly/correct always testing this.
                        continue
                    }
                    vars.columns_visible_mask |= (1 << cast[u32](imgui.table_get_column_index(g)))
                    imgui.text(g, "Hello %,%", column, row)
                }
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        imgui.end_table(g)
    }
    imgui.pop_style_var(g)
    imgui.end(g)
    return .Ok
}

table_clip_all_columns_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)
    vars :: get_vars[TableClipAllColumnsVars](ctx)
    set_ref(ctx, "Test Window")
    window_resize(ctx, "", f32.[500, 500]) // All visible
    im_check_eq(ctx, vars.table_is_visible, true)?
    im_check_eq(ctx, vars.columns_visible_mask, 0x07)?
    window_resize(ctx, "", style.window_min_size) // Nothing visible
    im_check_eq(ctx, vars.table_is_visible, false)?
    im_check_eq(ctx, vars.columns_visible_mask, 0x00)?

    // Only scrollbar visible: this crashed with clipper and zero CellPadding prior to 18992
    window_resize(ctx, "", style.window_min_size + f32.[style.window_padding.x * 2 + style.scrollbar_size, 500.0])
    im_check_eq(ctx, vars.table_is_visible, true)?
    // Per spec BeginTable() always makes column visible if none should be.
    im_check_eq(ctx, vars.columns_visible_mask, 0x01)?
    return .Ok
}

// [SECTION] table_clipped_outer_query

/** table_clipped_outer_query's variables. */
TableClippedOuterContainerQueryVars :: struct {
    empty_inside : bool = false,
    multi_instances : bool = false,
}

/** Test that BeginTable/EndTable can be queried with ItemInfo() even when clipped. */
table_clipped_outer_query #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_clipped_outer_query",
            gui_func = table_clipped_outer_query_gui,
            test_func = table_clipped_outer_query_test,
        },
        TableClippedOuterContainerQueryVars.{}
    )
}

table_clipped_outer_query_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableClippedOuterContainerQueryVars](ctx)
    imgui.set_next_window_size(g, f32.[300.0, 500.0])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    _ = imgui.checkbox(g, "EmptyInside", &vars.empty_inside)
    _ = imgui.checkbox(g, "Multi-instances", &vars.multi_instances)

    for n in 0..<cast[i32](6) {
        imgui.text(g, "table%", n)

        storage : u8[32]
        _ = imgui.begin_child(
            g,
            format_into(storage, "child%", n),
            f32.[-imgui.FLT_MIN, 100],
            imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_FrameStyle
        )
        if !vars.empty_inside {
            // This affects EndChild() submission path
            _ = imgui.button(g, "Button")
        }
        imgui.end_child(g)

        instances_count :: if vars.multi_instances { 3 } else { 1 }
        for instance in 0..<instances_count {
            if imgui.begin_table(
                g,
                format_into(storage, "table%", n),
                3,
                imgui.ImGuiTableFlags_ScrollY | imgui.ImGuiTableFlags_Borders,
                f32.[-imgui.FLT_MIN, 200]
            ) {
                if !vars.empty_inside {
                    // This affects EndChild() submission path
                    _ = imgui.table_next_column(g)
                    _ = imgui.button(g, "Button")
                }
                imgui.end_table(g)
            }
        }
    }
    imgui.end(g)
    return .Ok
}

table_clipped_outer_query_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TableClippedOuterContainerQueryVars](ctx)
    set_ref(ctx, "Test Window")
    for step in 0..<3 {
        driver.log_info(ctx, "STEP %", step)
        vars.empty_inside = (step == 1)
        vars.multi_instances = (step == 2)
        /*
         * FIXME-TESTS: Investigate why yielding for 3 frames makes EndTable()'s child NavLayersActiveMask != 0,
         * needed to stress both paths
         */
        yield(ctx, 4)
        for n in 0..<6 {
            /*
             * ImGuiTestItemInfo info1 = ctx->WindowInfo(Str30f("child%d", n).c_str());
             * ImGuiTestItemInfo info2 = ctx->ItemInfo(Str30f("table%d", n).c_str());
             */
            storage : u8[32]
            im_check_eq(ctx, item_exists(ctx, format_into(storage, "table%", n)), true)?
        }
        // Double down as a child test
        for n in 0..<6 {
            storage : u8[32]
            im_check_eq(ctx, item_exists(ctx, format_into(storage, "child%", n)), true)?
        }
    }
    scroll_to_item_y(ctx, "table4")
    return .Ok
}

// [SECTION] table_empty

/** Test that BeginTable/EndTable with no contents doesn't fail */
table_empty #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(t, ImGuiTest.{category = "table", name = "table_empty", gui_func = table_empty_gui})
}

table_empty_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    if imgui.begin_table(g, "table1", 3) {
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_default_sort_order

/** Test default sort order assignment */
table_default_sort_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "table", name = "table_default_sort_order", gui_func = table_default_sort_order_gui}
    )
}

table_default_sort_order_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }
    _ = imgui.begin_table(g, "table1", 4, imgui.ImGuiTableFlags_Sortable | imgui.ImGuiTableFlags_SortMulti)
    imgui.table_setup_column(g, "0", imgui.ImGuiTableColumnFlags_None)
    imgui.table_setup_column(g, "1", imgui.ImGuiTableColumnFlags_DefaultSort)
    imgui.table_setup_column(
        g,
        "1",
        imgui.ImGuiTableColumnFlags_DefaultSort | imgui.ImGuiTableColumnFlags_PreferSortAscending
    )
    imgui.table_setup_column(
        g,
        "2",
        imgui.ImGuiTableColumnFlags_DefaultSort | imgui.ImGuiTableColumnFlags_PreferSortDescending
    )
    sort_specs :: imgui.table_get_sort_specs(g) or_return im_check(ctx, false)
    imgui.table_headers_row(g)
    im_check_eq(ctx, sort_specs.specs_count, 3)?
    im_check_eq(ctx, table_sort_spec(ctx, sort_specs, 0).column_index, 1)?
    im_check_eq(ctx, table_sort_spec(ctx, sort_specs, 1).column_index, 2)?
    im_check_eq(ctx, table_sort_spec(ctx, sort_specs, 2).column_index, 3)?
    im_check_eq(ctx, table_sort_spec(ctx, sort_specs, 0).sort_direction, imgui.ImGuiSortDirection.Ascending)?
    im_check_eq(ctx, table_sort_spec(ctx, sort_specs, 1).sort_direction, imgui.ImGuiSortDirection.Ascending)?
    im_check_eq(ctx, table_sort_spec(ctx, sort_specs, 2).sort_direction, imgui.ImGuiSortDirection.Descending)?
    /*
     * ImGuiTable* table = ctx->UiContext->CurrentTable;
     * IM_CHECK_EQ(table->SortSpecsCount, 3);
     */
    imgui.end_table(g)
    imgui.end(g)
    return .Ok
}

// [SECTION] table_max_columns

/** Test using the maximum of columns (#3058, #6094) */
table_max_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_max_columns",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = table_max_columns_gui,
        }
    )
}

table_max_columns_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 400])
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    columns_count :: cast[i32](imgui.IMGUI_TABLE_MAX_COLUMNS) - 1
    _ = imgui.begin_table(g, "table1", columns_count, imgui.ImGuiTableFlags_ScrollX | imgui.ImGuiTableFlags_ScrollY)
    imgui.table_setup_scroll_freeze(g, 0, 10)
    for n in 0..<columns_count {
        storage : u8[16]
        imgui.table_setup_column(g, format_into(storage, "C%{03}", n))
    }
    imgui.table_headers_row(g)
    for i in 0..<20 {
        imgui.table_next_row(g)
        for n in 0..<columns_count {
            _ = imgui.table_next_column(g)
            imgui.text(g, "Data")
        }
    }

    if ctx.frame_count < 1 {
        imgui.set_scroll_here_y(g, 1.0)
    }
    if ctx.frame_count == 2 {
        /*
         * #if IMGUI_VERSION_NUM >= 18923
         *     const int IMGUI_TABLE_MAX_DRAW_CHANNELS = 4 + columns_count * 2;
         * #endif
         * IM_CHECK_EQ(ImGui::GetCurrentTable()->DrawSplitter->_Channels.Size, IMGUI_TABLE_MAX_DRAW_CHANNELS);
         */
        finish(ctx)
    }
    imgui.end_table(g)
    imgui.end(g)
    return .Ok
}

// [SECTION] table_synced_1

/** table_synced_1's variables. */
MultiInstancesVars :: struct {
    multi_window   : bool = false,
    side_by_side   : bool = false,
    differ_sizes   : bool = false,
    retest         : bool = false,
    click_counters : i32[3],
}

/**
 * Test rendering two tables with same ID (multi-instance, synced tables) (#5557)
 * Test resizing with different X position. (#7933)
 */
table_synced_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_synced_1",
            gui_func = table_synced_1_gui,
            test_func = table_synced_1_test,
        },
        MultiInstancesVars.{}
    )
}

table_synced_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MultiInstancesVars](ctx)
    col_count :: 3
    column_widths : f32[3]
    first_instance_width : f32 = 0.0
    first_window : ptr[mut imgui.ImGuiWindow]? = null

    for instance_n in 0..<2 {
        width :: 400.0 + cast[f32](if vars.differ_sizes { instance_n } else { 0 }) * 50.0
        imgui.set_next_window_size(g, f32.[width, if vars.multi_window { 210.0 } else { 320.0 }], .Always)

        if vars.multi_window && instance_n == 1 {
            match first_window {
                case Some(window) => {
                    rect :: imgui.window_rect(window)
                    if vars.side_by_side {
                        imgui.set_next_window_pos(g, imgui.rect_get_tr(&rect) + f32.[10.0, 0.0], .Always)
                    }
                    else {
                        imgui.set_next_window_pos(g, imgui.rect_get_bl(&rect) + f32.[0.0, 10.0], .Always)
                    }
                }
                case None => {}
            }
        }

        if vars.multi_window || instance_n == 0 {
            storage : u8[16]
            _ = imgui.begin(g, format_into(storage, "Test window - %", instance_n), null, NO_SAVED)
            _ = imgui.checkbox(g, "Multi-window table", &vars.multi_window)
            _ = imgui.checkbox(g, "Windows side by side", &vars.side_by_side)
            _ = imgui.checkbox(g, "Windows of different sizes", &vars.differ_sizes)
        }

        if instance_n == 0 {
            first_window = imgui.get_current_window(g)
        }

        // Use a shared is
        if vars.multi_window {
            imgui.push_override_id(g, 123)
        }

        _ = imgui.begin_table(
            g,
            "table",
            col_count,
            imgui.ImGuiTableFlags_NoSavedSettings
                | imgui.ImGuiTableFlags_Resizable
                | imgui.ImGuiTableFlags_Borders
                | imgui.ImGuiTableFlags_Reorderable
        )
        for c in 0..<col_count {
            imgui.table_setup_column(
                g,
                "Header",
                if c != 0 { imgui.ImGuiTableColumnFlags_WidthFixed } else { imgui.ImGuiTableColumnFlags_WidthStretch }
            )
        }
        imgui.table_headers_row(g)
        for r in 0..<5 {
            imgui.table_next_row(g)

            for c in 0..<col_count {
                // Second table contains larger data, attempting to confuse column sync.
                _ = imgui.table_next_column(g)
                imgui.text(g, if instance_n != 0 { "Long Data" } else { "Data" })

                if r == 0 && c == 0 {
                    if imgui.button(g, "Button") {
                        vars.click_counters[instance_n] += 1
                    }
                }
            }
        }

        if is_first_test_frame(ctx) || vars.retest {
            // Perform actual test.
            table :: g.current_table or_return im_check(ctx, false)

            if instance_n == 0 {
                // Save column widths of table during first iteration.
                for c in 0..<col_count {
                    column_widths[c] = driver.table_column(ctx, table, cast[i32](c)).width_given
                }
                first_instance_width = imgui.rect_get_width(&table.work_rect)
            }
            else {
                /*
                 * Verify column widths match during second iteration.
                 * Columns preserve proportions across instances.
                 */
                table_width :: imgui.rect_get_width(&table.work_rect)
                for c in 0..<col_count {
                    im_check_eq(
                        ctx,
                        first_instance_width / column_widths[c],
                        table_width / driver.table_column(ctx, table, cast[i32](c)).width_given
                    )?
                }
            }
        }

        imgui.end_table(g)

        if vars.multi_window {
            imgui.pop_id(g)
        }

        if vars.multi_window || instance_n == 1 {
            imgui.end(g)
        }
    }

    vars.retest = false
    return .Ok
}

table_synced_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[MultiInstancesVars](ctx)
    for variant in 0..<2 * 2 * 2 {
        vars.multi_window = (variant & (1 << 0)) != 0
        vars.side_by_side = (variant & (1 << 1)) != 0
        vars.differ_sizes = (variant & (1 << 2)) != 0

        if !vars.multi_window && (vars.side_by_side || vars.differ_sizes) {
            continue // Not applicable.
        }

        /*
         * #if !IMGUI_BROKEN_TESTS
         * FIXME-TABLE: Column resize for multiple instances is not perfect. (e.g. #7933)
         */
        if vars.differ_sizes {
            continue
        }
        driver.log_debug(ctx, "Multi-window: %{d}", vars.multi_window)
        driver.log_debug(ctx, "Side by side: %{d}", vars.side_by_side)
        driver.log_debug(ctx, "Differ sizes: %{d}", vars.differ_sizes)
        yield(ctx, 2)
        table :: imgui.table_find_by_id(
            ctx.ui_context,
            get_id_seed(ctx, "table", if vars.multi_window { 123 } else { driver.get_id(ctx, "//Test window - 0") })
        )
            or_return im_check(ctx, false)
        for instance_no in 0..<cast[i32](2) {
            // Click header
            item_click_id(ctx, table_get_header_id_int(ctx, table, 2, instance_no))

            /*
             * Resize a column in the second table. It is not important whether we increase or reduce column size.
             * Changing direction ensures resize happens around the first third of the table and does not stick to
             * either side of the table across multiple test runs.
             */
            direction : f32 = if (table.columns_given_width * 0.3) < driver.table_column(ctx, table, 0).width_given {
                -1.0
            }
            else {
                1.0
            }
            length : f32 = 30.0 + 10.0 * cast[f32](instance_no) // Different length for different table instances
            column_width :: driver.table_column(ctx, table, 0).width_given
            item_drag_with_delta_id(
                ctx,
                imgui.table_get_column_resize_id(table, 0, instance_no),
                f32.[length * direction, 0.0]
            )
            vars.retest = true // Retest again
            yield(ctx) // Render one more frame to retest column widths
            im_check_eq(ctx, driver.table_column(ctx, table, 0).width_given, column_width + length * direction)?
        }

        // Test references
        vars.click_counters[0] = 0
        vars.click_counters[1] = 0
        item_click_id(ctx, get_id_seed(ctx, "Button", imgui.table_get_instance_id(table, 0)))
        im_check(ctx, vars.click_counters[0] == 1 && vars.click_counters[1] == 0)?
        item_click_id(ctx, get_id_seed(ctx, "Button", imgui.table_get_instance_id(table, 1)))
        im_check(ctx, vars.click_counters[0] == 1 && vars.click_counters[1] == 1)?
        if !vars.multi_window {
            vars.click_counters[0] = 0
            vars.click_counters[1] = 0
            item_click(ctx, "//Test window - 0/table/Button")
            im_check(ctx, vars.click_counters[0] == 1 && vars.click_counters[1] == 0)?
            item_click(ctx, "//Test window - 0/table/##Instances/$$1/Button")
            im_check(ctx, vars.click_counters[0] == 1 && vars.click_counters[1] == 1)?
        }
    }
    return .Ok
}

// [SECTION] table_synced_2

/**
 * Test shared decoration width in synced instance (#5920)
 * FIXME-TESTS: currently only testing a subset for a fix done for #6619. Should test more.
 */
table_synced_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_synced_2",
            gui_func = table_synced_2_gui,
            test_func = table_synced_2_test,
        }
    )
}

table_synced_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.begin_table(g, "tab", 2, imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_ScrollY, f32.[0.0, 0.0]) {
        imgui.table_next_row(g)
        _ = imgui.table_next_column(g)
        if vars.step == 1 {
            vars.width = imgui.get_content_region_avail(g).x
        }
        if vars.step == 2 {
            im_check_eq(ctx, vars.width, imgui.get_content_region_avail(g).x)?
        }
        // in IMGUI_VERSION_NUM < 18974 this leads to parent column width flickering.
        _ = imgui.begin_child(g, "foo", f32.[0, -2])
        imgui.end_child(g)
        _ = imgui.table_next_column(g)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_synced_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    window_resize(ctx, "", f32.[300, 300])
    vars.step = 1 // write
    yield(ctx, 2)
    vars.step = 2 // Check
    window_resize(ctx, "", f32.[300, 200]) // Resize on Y axis only
    window_resize(ctx, "", f32.[300, 100])
    return .Ok
}

// [SECTION] table_synced_3_autofit

/** Test auto-fit with synced instance (#7218) */
table_synced_3_autofit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_synced_3_autofit",
            gui_func = table_synced_3_autofit_gui,
            test_func = table_synced_3_autofit_test,
        }
    )
}

table_synced_3_autofit_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    // bool do_checks = !ctx->IsFirstGuiFrame();

    style :: imgui.get_style(g)
    indent : f32 : 40.0
    width_0 :: imgui.calc_text_size(g, "Very very long text 1").x
    width_1 :: if vars.step == 0 { imgui.calc_text_size(g, "Text 1").x } else { width_0 }
    cellspacing : f32 : 2 // FIXME
    window_width :: (width_0 * 2)
        + (style.cell_padding.x * 4)
        + (cellspacing * 2) * indent
        + (style.window_padding.x * 2.0)

    // Appearing); // FIXME-TESTS FIXME-TABLE: Auto or too small width has effect on indented table instance
    imgui.set_next_window_size(g, f32.[window_width, 0.0], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    _ = imgui.checkbox(g, "Do checks", &vars.bool_1)
    _ = imgui.slider_int(g, "Step", &vars.step, 0, 1)

    do_checks :: vars.bool_1

    if imgui.begin_table(g, "test_table", 2, imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_SizingFixedFit) {
        _ = imgui.table_next_column(g)
        imgui.text(g, "Very very long text 1")
        if do_checks {
            im_check_eq_no_ret(ctx, imgui.get_content_region_avail(g).x, width_0)
        }
        _ = imgui.table_next_column(g)
        imgui.text(g, "Text 1")
        if do_checks {
            im_check_eq_no_ret(ctx, imgui.get_content_region_avail(g).x, width_1)
        }
        imgui.end_table(g)
    }
    for n in 0..<2 {
        /*
         * Third table is indented. Because our table width computation logic stores absolute coordinates
         * for efficiency, it makes sense to double-check this case as well.
         */
        if n == 1 {
            imgui.indent(g, indent)
        }
        // float avail = ImGui::GetContentRegionAvail().x;
        if imgui.begin_table(g, "test_table", 2, imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_SizingFixedFit) {
            _ = imgui.table_next_column(g)
            if do_checks {
                im_check_eq_no_ret(ctx, imgui.get_content_region_avail(g).x, width_0)
            }
            imgui.text(g, "Text 1")
            _ = imgui.table_next_column(g)
            if do_checks {
                im_check_eq_no_ret(ctx, imgui.get_content_region_avail(g).x, width_1)
            }
            imgui.text(g, "Text 2")
            imgui.end_table(g)
        }
    }
    imgui.unindent(g, indent)
    if vars.step == 1 {
        if imgui.begin_table(g, "test_table", 2, imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_SizingFixedFit) {
            _ = imgui.table_next_column(g)
            if do_checks {
                im_check_eq_no_ret(ctx, imgui.get_content_region_avail(g).x, width_0)
            }
            imgui.text(g, "Text 1")
            _ = imgui.table_next_column(g)
            imgui.text(g, "Very very long text 1")
            if do_checks {
                im_check_eq_no_ret(ctx, imgui.get_content_region_avail(g).x, width_1)
            }
            imgui.end_table(g)
        }
    }
    imgui.end(g)
    return .Ok
}

table_synced_3_autofit_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    for step in 0..<cast[i32](2) {
        driver.log_info(ctx, "STEP %", step)
        vars.step = step
        vars.bool_1 = false // do_checks
        yield(ctx, 2)
        vars.bool_1 = true
        yield(ctx, 2)
    }
    return .Ok
}

// [SECTION] table_two_tables_in_tooltip

/** Test two tables in a tooltip continuously expanding tooltip size (#3162) */
table_two_tables_in_tooltip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_two_tables_in_tooltip",
            gui_func = table_two_tables_in_tooltip_gui,
            test_func = table_two_tables_in_tooltip_test,
        }
    )
}

table_two_tables_in_tooltip_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Bug Report", null, NO_SAVED)
    _ = imgui.button(g, "Test Tooltip")
    if imgui.is_item_hovered(g) {
        _ = imgui.begin_tooltip(g)
        for i in 0..<cast[i32](2) {
            storage : u8[16]
            if imgui.begin_table(g, format_into(storage, "table%", i), 2) {
                imgui.table_setup_column(g, "Header1")
                imgui.table_setup_column(g, "Header2")
                imgui.table_headers_row(g)
                imgui.table_next_row(g)
                _ = imgui.table_set_column_index(g, 0)
                imgui.text_unformatted(g, "Test1")
                _ = imgui.table_set_column_index(g, 1)
                imgui.text_unformatted(g, "Test2")
                imgui.end_table(g)
            }
        }
        ctx.generic_vars.float_1 = imgui.get_current_window(g).size.x
        imgui.end_tooltip(g)
    }
    imgui.end(g)
    return .Ok
}

table_two_tables_in_tooltip_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Bug Report")
    mouse_move(ctx, "Test Tooltip")
    sleep_standard(ctx)
    tooltip_width :: ctx.generic_vars.float_1
    for n in 0..<3 {
        im_check_eq(ctx, ctx.generic_vars.float_1, tooltip_width)?
    }
    return .Ok
}

// [SECTION] table_settings_1

/** The variables of table_settings_1 and table_settings_3. */
TableSettingsVars :: struct {
    window_flags : imgui.ImGuiWindowFlags = imgui.ImGuiWindowFlags_NoSavedSettings,
    call_get_sort_specs : bool = false,
    show_contents : bool = true,
}

/** Test saving and loading table settings. */
table_settings_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SETTINGS_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_settings_1",
            gui_func = table_settings_1_gui,
            test_func = table_settings_1_test,
        },
        TableSettingsVars.{}
    )
}

table_settings_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSettingsVars](ctx)

    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Table Settings", null, vars.window_flags)
    if imgui.begin_table(
        g,
        "table1",
        4,
        imgui.ImGuiTableFlags_Resizable
            | imgui.ImGuiTableFlags_Hideable
            | imgui.ImGuiTableFlags_Reorderable
            | imgui.ImGuiTableFlags_Sortable
    ) {
        imgui.table_setup_column(g, "Col0")
        imgui.table_setup_column(g, "Col1", imgui.ImGuiTableColumnFlags_DefaultHide)
        imgui.table_setup_column(g, "Col2", imgui.ImGuiTableColumnFlags_WidthFixed, 50.0)
        imgui.table_setup_column(g, "Col3", imgui.ImGuiTableColumnFlags_WidthStretch)
        imgui.table_headers_row(g)
        if vars.call_get_sort_specs {
            // Test against TableGetSortSpecs() having side effects
            _ = imgui.table_get_sort_specs(g)
        }
        helper_table_submit_cells_button_fill(g, 4, 3)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

/** table_settings_1's check_initial_settings: verify that settings were indeed reset. */
table_settings_1_check_initial_settings :: fn(ctx : ptr[mut ImGuiTestContext], table : ptr[mut imgui.ImGuiTable]) {
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 0).sort_order, 0)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 1).sort_order, -1)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).sort_order, -1)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).sort_order, -1)
    im_check_eq_no_ret(
        ctx,
        column_sort_direction(driver.table_column(ctx, table, 0)),
        imgui.ImGuiSortDirection.Ascending
    )

    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 0).is_enabled, true)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 1).is_enabled, false)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).is_enabled, true)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).is_enabled, true)

    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 0).display_order, 0)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 1).display_order, 1)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).display_order, 2)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).display_order, 3)

    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).width_request, 50.0)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).width_given, 50.0)
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).stretch_weight, 1.0)
}

/** table_settings_1's check_modified_settings. */
table_settings_1_check_modified_settings :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    col0_sorted_desc : bool,
    col1_hidden : bool,
    col0_reordered : bool,
    col2_resized : bool,
    col3_resized : bool
) {
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 0).sort_order, 0)
    im_check_eq_no_ret(
        ctx,
        column_sort_direction(driver.table_column(ctx, table, 0)),
        if col0_sorted_desc { imgui.ImGuiSortDirection.Descending } else { imgui.ImGuiSortDirection.Ascending }
    )
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 1).is_enabled, !col1_hidden) // Fixed an issue in #7934
    im_check_eq_no_ret(ctx, cast[i32](driver.table_column(ctx, table, 0).display_order), if col0_reordered {
        if col1_hidden {
            2
        }
        else {
            1
        }
    }
    else {
        0
    })
    im_check_eq_no_ret(
        ctx,
        cast[i32](driver.table_column(ctx, table, 1).display_order),
        if col0_reordered { 0 } else { 1 }
    )
    im_check_eq_no_ret(ctx, cast[i32](driver.table_column(ctx, table, 2).display_order), if col0_reordered {
        if col1_hidden {
            1
        }
        else {
            2
        }
    }
    else {
        2
    })
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).width_request, if col2_resized { 60.0 } else { 50.0 })
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 2).width_given, if col2_resized { 60.0 } else { 50.0 })
    im_check_eq_no_ret(ctx, driver.table_column(ctx, table, 3).stretch_weight, if col3_resized { 0.2 } else { 1.0 })
}

table_settings_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSettingsVars](ctx)

    imgui.table_gc_compact_settings(g)

    set_ref(ctx, "Table Settings")
    table_id :: driver.get_id(ctx, "table1")
    table := imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)

    // Ensure table settings do not leak in case of errors.
    defer {
        imgui.table_gc_compact_settings(g)
        table_discard_instance_and_settings(g, table_id)
    }

    // Number of tested settings == number of bits used in the mask for iterating all combinations.
    number_of_settings :: 6
    for mask in 0..<cast[u32](1 << number_of_settings) {
        if test_is_error(ctx) {
            break
        }
        vars.call_get_sort_specs = ((mask >> 0) & 1) == 0
        col0_sorted_desc :: ((mask >> 1) & 1) != 0
        col1_hidden :: ((mask >> 2) & 1) != 0
        col0_reordered :: ((mask >> 3) & 1) != 0
        col2_resized :: ((mask >> 4) & 1) != 0
        col3_resized :: ((mask >> 5) & 1) != 0

        // Discard previous table state.
        table_discard_instance_and_settings(g, table_id)
        yield(ctx) // Rebuild a table on next frame

        driver.log_info(
            ctx,
            "Permutation %: col0_sorted_desc:%{d} col1_hidden:%{d} col0_reordered:%{d} col2_resized:%{d} col3_resized:%{d}",
            mask,
            col0_sorted_desc,
            col1_hidden,
            col0_reordered,
            col2_resized,
            col3_resized
        )

        // Check initial settings
        driver.log_info(ctx, "1/4 Check initial settings")
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        table_settings_1_check_initial_settings(ctx, table)

        /*
         * Modify table. Each bit in the mask corresponds to a single tested function.
         * Modify number_of_settings when new tests are added.
         * Modify expected_test_states adding new test states when new tests are added.
         */
        if col0_sorted_desc {
            // FIXME-TESTS: Later we should try to simulate inputs at user level
            driver.table_column(ctx, table, 0).sort_order = 0
            driver.table_column(ctx, table, 0).sort_direction = cast[u8](imgui.ImGuiSortDirection.Descending)
        }

        /*
         * FIXME-TESTS: Later we should try to simulate inputs at user level.. Cannot use TableSetColumnIsEnabled()
         * from pointer.
         */
        driver.table_column(ctx, table, 1).is_user_enabled_next_frame = !col1_hidden
        driver.table_column(ctx, table, 1).is_enabled = !col1_hidden
        yield(ctx) // Must come into effect before reordering.

        if col0_reordered {
            // FIXME-TESTS: Later we should try to simulate inputs at user level
            imgui.table_queue_set_column_display_order(table, 0, if col1_hidden { 2 } else { 1 })
            yield(ctx)
        }

        if col2_resized {
            // FIXME-TESTS: Later we should try to simulate inputs at user level
            driver.table_column(ctx, table, 2).width_request = 60
            driver.table_column(ctx, table, 2).auto_fit_queue = 0x00
        }

        if col3_resized {
            // FIXME-TESTS: Later we should try to simulate inputs at user level
            driver.table_column(ctx, table, 3).stretch_weight = 0.2
            driver.table_column(ctx, table, 3).auto_fit_queue = 0x00
        }

        yield(ctx)

        driver.log_info(ctx, "2/4 Check modified settings")
        table_settings_1_check_modified_settings(
            ctx,
            table,
            col0_sorted_desc,
            col1_hidden,
            col0_reordered,
            col2_resized,
            col3_resized
        )

        // Save table settings and destroy the table.
        table.flags &= ~imgui.ImGuiTableFlags_NoSavedSettings
        imgui.table_save_settings(g, table)
        all_settings :: imgui.save_ini_settings_to_memory(g)
        storage : u8[64]
        table_ini_section :: format_into(storage, "[Table][0x%{08X},%]", table.id, table.columns_count)
        table_settings : u8[..]
        defer runtime.array_free(&table_settings)
        im_check_no_ret(ctx, im_parse_find_ini_section(all_settings, table_ini_section, &table_settings) == true)

        // Recreate table with no settings.
        table_discard_instance_and_settings(g, table_id)
        yield(ctx)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)

        // Verify that settings were indeed reset.
        driver.log_info(ctx, "3/4 Check initial settings (after clear)")
        table_settings_1_check_initial_settings(ctx, table)
        if test_is_error(ctx) {
            break
        }

        // Load saved settings.
        imgui.load_ini_settings_from_memory(g, ini_vector_text(&table_settings))
        vars.window_flags = imgui.ImGuiWindowFlags_None // Allow loading settings for test window and table.
        yield(ctx) // Load settings, also a chance to mess up loaded state.
        // Prevent saving settings for test window and table when testing is done.
        vars.window_flags = imgui.ImGuiWindowFlags_NoSavedSettings
        yield(ctx) // One more frame, so _NoSavedSettings get saved.

        // Verify that table has settings that were saved.
        driver.log_info(ctx, "4/4 Check modified settings (after reload)")
        table_settings_1_check_modified_settings(
            ctx,
            table,
            col0_sorted_desc,
            col1_hidden,
            col0_reordered,
            col2_resized,
            col3_resized
        )
    }
    return .Ok
}

// [SECTION] table_settings_2

/** Test saving and loading table settings (more) */
table_settings_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SETTINGS_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_settings_2",
            gui_func = table_settings_2_gui,
            test_func = table_settings_2_test,
        }
    )
}

table_settings_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Table Settings", null, NO_SAVED)
    if imgui.begin_table(
        g,
        "table1",
        3,
        imgui.ImGuiTableFlags_Resizable
            | imgui.ImGuiTableFlags_Hideable
            | imgui.ImGuiTableFlags_Reorderable
            | imgui.ImGuiTableFlags_Sortable
    ) {
        imgui.table_setup_column(g, "Col0")
        imgui.table_setup_column(g, "Col1")
        imgui.table_setup_column(g, "Col2", imgui.ImGuiTableColumnFlags_DefaultHide)
        imgui.table_headers_row(g)
        helper_table_submit_cells_button_fix(g, 3, 3)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_settings_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Table Settings")
    table_id :: driver.get_id(ctx, "table1")

    table_discard_instance_and_settings(g, table_id)
    yield(ctx)
    table := imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
    im_check_eq(ctx, driver.table_column(ctx, table, 0).is_enabled, true)?
    im_check_eq(ctx, driver.table_column(ctx, table, 1).is_enabled, true)?
    im_check_eq(ctx, driver.table_column(ctx, table, 2).is_enabled, false)?
    yield(ctx)
    im_check_eq(ctx, driver.table_column(ctx, table, 0).width_auto, 100.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 1).width_auto, 100.0)?
    im_check_le(ctx, driver.table_column(ctx, table, 2).width_request, 0.0)?
    im_check_le(ctx, driver.table_column(ctx, table, 2).width_auto, 0.0)?
    driver.table_column(ctx, table, 2).is_user_enabled_next_frame = true
    yield(ctx)
    im_check_le(ctx, driver.table_column(ctx, table, 2).width_auto, 0.0)?
    yield(ctx)
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_auto, 100.0)?

    // Check that WidthAuto is preserved on Reset
    imgui.table_reset_settings(table)
    yield(ctx)
    im_check_eq(ctx, driver.table_column(ctx, table, 2).is_enabled, false)?
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_auto, 100.0)?
    driver.table_column(ctx, table, 2).is_user_enabled_next_frame = true
    yield(ctx)
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_auto, 100.0)?

    // Full discard: WidthAuto is lost but AutoFit should kick-in as soon as columns is re-enabled
    table_discard_instance_and_settings(g, table_id)
    yield(ctx, 10) // Make sure we are way past traces of auto-fitting
    table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
    im_check_eq(ctx, driver.table_column(ctx, table, 2).is_enabled, false)?
    im_check_lt(ctx, driver.table_column(ctx, table, 2).width_request, 0.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_auto, 0.0)?
    driver.table_column(ctx, table, 2).is_user_enabled_next_frame = true
    yield(ctx)
    im_check_le(ctx, driver.table_column(ctx, table, 2).width_auto, 0.0)?
    yield(ctx)
    im_check_eq(ctx, driver.table_column(ctx, table, 2).width_auto, 100.0)?
    return .Ok
}

// [SECTION] table_settings_3

/**
 * Test that a tables with default settings gets an entry in the .ini file (#7934)
 * This is a bit awkwardly written but does the job.
 */
table_settings_3 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SETTINGS_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_settings_3",
            gui_func = table_settings_3_gui,
            test_func = table_settings_3_test,
        },
        // Ensure windows are not displayed before we tell them so.
        TableSettingsVars.{show_contents = false}
    )
}

table_settings_3_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSettingsVars](ctx)
    if vars.show_contents == false {
        return .Ok
    }

    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Table Settings", null, vars.window_flags)
    if imgui.begin_table(
        g,
        "table1",
        3,
        imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_Hideable | imgui.ImGuiTableFlags_Reorderable
    ) {
        imgui.table_setup_column(g, "Col0", imgui.ImGuiTableColumnFlags_WidthStretch, 1.0)
        imgui.table_setup_column(g, "Col1", imgui.ImGuiTableColumnFlags_WidthStretch, 1.0)
        imgui.table_setup_column(g, "Col2", imgui.ImGuiTableColumnFlags_WidthStretch, 1.0)
        imgui.table_headers_row(g)
        helper_table_submit_cells_button_fix(g, 3, 3)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_settings_3_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSettingsVars](ctx)
    table_id :: driver.get_id(ctx, "//Table Settings/table1")
    table_discard_instance_and_settings(g, table_id)
    im_check(ctx, imgui.table_find_by_id(g, table_id) == null)?

    vars.show_contents = true
    vars.window_flags &= ~imgui.ImGuiWindowFlags_NoSavedSettings
    yield(ctx)
    table :: imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
    im_check_eq(ctx, table.is_settings_dirty, false)?
    _ = imgui.save_ini_settings_to_memory(g)
    yield(ctx)
    im_check_eq(ctx, table.settings_loaded_flags, 0)?
    im_check_ne(ctx, table.settings_offset, -1)? // Verify settings are bound
    // FIXME-TESTS: It would be nice to look into ini data.

    settings :: imgui.table_get_bound_settings(g, table) or_return im_check(ctx, false)
    im_check(ctx, settings.save_flags == 0)?
    return .Ok
}

// [SECTION] table_settings_4

/** The TableSpecsVars of table_settings_4, table_settings_5 and table_topology_change_1. */
make_table_specs_vars_for_settings :: fn() -> TableSpecsVars {
    vars := make_table_specs_vars()
    vars.specs[0].table_flags |= imgui.ImGuiTableFlags_Resizable
        | imgui.ImGuiTableFlags_Reorderable
        | imgui.ImGuiTableFlags_Hideable
        | imgui.ImGuiTableFlags_Sortable
    vars.specs[0].table_flags |= imgui.ImGuiTableFlags_RowBg | imgui.ImGuiTableFlags_Borders
    vars.specs[0].table_flags |= imgui.ImGuiTableFlags_SizingFixedFit
    vars.specs[1].table_flags = vars.specs[0].table_flags
    return vars
}

/** Test loading incomplete .ini data without _TrackTopologyChanges (#4046, #9108) */
table_settings_4 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SPECS_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_settings_4",
            gui_func = table_settings_4_gui,
            test_func = table_settings_4_test,
        },
        make_table_specs_vars_for_settings(),
        free_table_specs_vars
    )
}

table_settings_4_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSpecsVars](ctx)

    imgui.set_next_window_size(g, f32.[imgui.get_font_size(g) * 35, imgui.get_font_size(g) * 50], .Appearing)
    _ = imgui.begin(g, "Test Window", null) // WITHOUT ImGuiWindowFlags_NoSavedSettings);
    table_id :: imgui.get_id(g, "Table1")

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, table_id)
    }
    if is_first_gui_frame(ctx) && is_gui_func_only(ctx) {
        table_specs_vars_add_column(vars, "One")
        table_specs_vars_add_column(vars, "Two")
        table_specs_vars_add_column(vars, "Three")
    }

    // Show table, Edit specs
    table_specs_vars_show_action_buttons(g, vars, table_id)
    _ = table_specs_vars_show_table(g, vars, "Table1")
    table_specs_vars_show_editors(g, vars)
    table_specs_vars_show_ini_data(g, table_id)

    imgui.end(g)
    return .Ok
}

table_settings_4_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSpecsVars](ctx)
    set_ref(ctx, "Test Window")
    table_id :: driver.get_id(ctx, "Table1")

    /*
     * ImGuiContext& g = *GImGui;
     * g.DebugLogFlags |= ImGuiDebugLogFlags_EventTable;
     */

    table_specs_vars_clear(vars)
    table_specs_vars_add_column(vars, "AAA")
    table_specs_vars_add_column(vars, "BBB")
    table_specs_vars_add_column(vars, "CCC")
    yield(ctx, 2)
    table := imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)

    ini_data : u8[..]
    defer runtime.array_free(&ini_data)
    save_ini_settings_to_vector(g, &ini_data)
    table_discard_instance_and_settings(g, table_id)
    table_specs_vars_add_column(vars, "DDD", 0, 55.0)
    yield(ctx, 2)
    /*
     * Upstream keeps the table pointer from before TableDiscardInstanceAndSettings(), which the pool hands back to the
     * table recreated with the same ID; it is found again here, the same.
     */
    table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
    im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 55.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 3).is_user_enabled, true)?

    table_resize_column_id_str(ctx, table_id, "DDD", 199.0)
    table_set_column_enabled_id(ctx, table_id, "DDD", false)
    im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 199.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 3).is_user_enabled, false)?

    // Data for column 3 is missing: should be reset.
    imgui.load_ini_settings_from_memory(g, ini_vector_text(&ini_data))
    yield(ctx, 2)
    im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 55.0)?
    im_check_eq(ctx, driver.table_column(ctx, table, 3).is_user_enabled, true)?
    return .Ok
}

// [SECTION] table_settings_5

/** Basic test for GC */
table_settings_5 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SETTINGS_TESTS_PORTED && imgui.TABLES_GARBAGE_COLLECTION_PORTED)?
    vars := make_table_specs_vars_for_settings()
    buffer_set(vars.table_name, "TestTable1")
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_settings_5",
            gui_func = table_settings_5_gui,
            test_func = table_settings_5_test,
        },
        vars,
        free_table_specs_vars
    )
}

table_settings_5_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSpecsVars](ctx)
    imgui.set_next_window_size(
        g,
        f32.[max(500.0, imgui.get_font_size(g) * 35), imgui.get_font_size(g) * 50],
        .Appearing
    )
    _ = imgui.begin(g, "Test Window", null) // WITHOUT ImGuiWindowFlags_NoSavedSettings);
    _ = table_specs_vars_show_table(g, vars, c_string(vars.table_name))
    imgui.end(g)
    return .Ok
}

table_settings_5_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TableSpecsVars](ctx)
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    table_specs_vars_add_column(vars, "A")
    table_specs_vars_add_column(vars, "B")
    table_specs_vars_add_column(vars, "C")

    g.gc_compact_all = true
    yield(ctx, 2)

    TABLES_TO_GC : i32 = 10

    for n in 0..<TABLES_TO_GC {
        _ = format_into(vars.table_name, "Test %", n)
        yield(ctx, 2)
        table_resize_column_id(ctx, driver.get_id(ctx, c_string(vars.table_name)), 1, 109.0) // Mark dirty
        table_resize_column_id(ctx, driver.get_id(ctx, c_string(vars.table_name)), 1, 111.0)
    }
    _ = imgui.save_ini_settings_to_memory(g)
    for n in 0..<TABLES_TO_GC {
        _ = format_into(vars.table_name, "Test %", n)
        table_discard_settings(g, driver.get_id(ctx, c_string(vars.table_name)))
    }
    // IM_SUSPEND_TESTFUNC();

    // Create a table that will stay
    buffer_set(vars.table_name, "table_settings_5")
    table_discard_settings(g, driver.get_id(ctx, c_string(vars.table_name)))
    yield(ctx, 2)
    table_resize_column_id(ctx, driver.get_id(ctx, c_string(vars.table_name)), 1, 109.0) // Mark dirty
    table_resize_column_id(ctx, driver.get_id(ctx, c_string(vars.table_name)), 1, 111.0)
    yield(ctx)
    _ = imgui.save_ini_settings_to_memory(g)
    // IM_SUSPEND_TESTFUNC();

    // GC others
    sz_before :: imgui.chunk_stream_size(&g.settings_tables)
    g.gc_compact_all = true
    yield(ctx, 2)
    sz_after :: imgui.chunk_stream_size(&g.settings_tables)
    im_check_le(ctx, sz_after, sz_before)?
    im_check_le(ctx, sz_after, sz_before - TABLES_TO_GC * 3 * cast[i32](size_of(imgui.ImGuiTableColumnSettings)))?

    // Mark our remaining table dirty again
    table_resize_column_id(ctx, driver.get_id(ctx, c_string(vars.table_name)), 1, 109.0) // Mark dirty
    table_resize_column_id(ctx, driver.get_id(ctx, c_string(vars.table_name)), 1, 111.0)
    return .Ok
}

// [SECTION] table_topology_change_1

/** Test tracking topology changes (#9108) */
table_topology_change_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SPECS_TESTS_PORTED)?
    // vars.Specs[0].TableFlags |= ImGuiTableFlags_TrackTopologyChanges;
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_topology_change_1",
            gui_func = table_topology_change_1_gui,
            test_func = table_topology_change_1_test,
        },
        make_table_specs_vars_for_settings(),
        free_table_specs_vars
    )
}

table_topology_change_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSpecsVars](ctx)

    imgui.set_next_window_size(g, f32.[imgui.get_font_size(g) * 35, imgui.get_font_size(g) * 50], .Appearing)
    _ = imgui.begin(g, "Test Window", null) // WITHOUT ImGuiWindowFlags_NoSavedSettings);
    table_id :: imgui.get_id(g, "Table1")

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, table_id)
    }
    if is_first_gui_frame(ctx) && is_gui_func_only(ctx) {
        table_specs_vars_add_column(vars, "One")
        table_specs_vars_add_column(vars, "Two")
        table_specs_vars_add_column(vars, "Three")
    }

    // Show table, Edit specs
    table_specs_vars_show_action_buttons(g, vars, table_id)
    // auto& specs = vars.GetActiveSpecs();
    _ = table_specs_vars_show_table(g, vars, "Table1")
    table_specs_vars_show_editors(g, vars)
    table_specs_vars_show_ini_data(g, table_id)

    imgui.end(g)
    return .Ok
}

/** table_topology_change_1's disturb: simulate the topology change happening "offline" (depending on step). */
table_topology_change_1_disturb :: fn(
    ctx : ptr[mut ImGuiTestContext],
    step : i32,
    table_id : imgui.ImGuiID,
    ini_data : ptr[mut u8[..]]
) {
    g :: ctx.ui_context
    if step == 1 {
        table_discard_instance(g, table_id)
    }
    else if step == 2 {
        /*
         * This should in theory be very close to TableDiscardInstance() version above.
         * But for safety/completeness we do it this way too.
         */
        save_ini_settings_to_vector(g, ini_data)
        table_discard_instance_and_settings(g, table_id)
        imgui.load_ini_settings_from_memory(g, ini_vector_text(ini_data))
    }
}

/** IM_CHECK_EQ(table_settings->ColumnsCount, count) on the table's bound settings, there when use_settings. */
table_topology_change_1_check_settings :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    use_settings : bool,
    count : i32
) -> testing.Outcome {
    if use_settings {
        table_settings :: imgui.table_get_bound_settings(ctx.ui_context, table) or_return im_check_silent(ctx, false)
        im_check_eq(ctx, cast[i32](table_settings.columns_count), count)?
    }
    return .Ok
}

table_topology_change_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableSpecsVars](ctx)
    set_ref(ctx, "Test Window")
    table_id :: driver.get_id(ctx, "Table1")

    // GImGui->DebugLogFlags |= ImGuiDebugLogFlags_EventTable;

    for step in 0..<cast[i32](4) {
        /*
         * Step 0: change specs while table is active: mostly exercise TableReconcileColumns()
         * Step 1: change specs after discarding table instance (reload from settings): exercise
         *   TableLoadSettingsForColumns()
         * Step 2: change specs after saving .ini data and discarding both instance and settings (simulate app restart
         *   with a modified build)
         * Step 3: change specs while table is active, with ImGuiTableFlags_NoSavedSettings (preservation via runtime
         *   reconcile only)
         */
        driver.log_info(ctx, "STEP %", step)
        table_discard_instance_and_settings(g, table_id)
        use_settings :: (step != 3)
        for n in 0..<vars.specs.count {
            specs :: &vars.specs[n]
            specs.table_flags |= imgui.ImGuiTableFlags_Reorderable
            specs.table_flags = if use_settings {
                specs.table_flags & ~imgui.ImGuiTableFlags_NoSavedSettings
            }
            else {
                specs.table_flags | imgui.ImGuiTableFlags_NoSavedSettings
            }
        }

        // Simulate the topology change happening "offline" (depending on step)
        ini_data : u8[..]
        defer runtime.array_free(&ini_data)

        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "One")
        table_specs_vars_add_column(vars, "Two")
        table_specs_vars_add_column(vars, "Three")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table := imgui.table_find_by_id(g, table_id) or_return im_check_silent(ctx, false)
        table_topology_change_1_check_settings(ctx, table, use_settings, 3)?
        _ = table_click_header_id(ctx, table_id, "One")

        // Resize "Two", sort by "Two", hide "Three"
        table_resize_column_id_str(ctx, table_id, "Two", 200.0)
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 200.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).display_order, 1)?
        im_check_ne(ctx, driver.table_column(ctx, table, 1).sort_order, 0)?
        im_check_eq(ctx, table_click_header_id(ctx, table_id, "Two"), imgui.ImGuiSortDirection.Ascending)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).sort_order, 0)?
        im_check_eq(ctx, column_sort_direction(driver.table_column(ctx, table, 1)), imgui.ImGuiSortDirection.Ascending)?
        table_set_column_enabled_id(ctx, table_id, "Three", false)
        im_check_eq(ctx, driver.table_column(ctx, table, 2).is_user_enabled, false)?

        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)

        // Reordering columns
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "One")
        table_specs_vars_add_column(vars, "Three")
        table_specs_vars_add_column(vars, "Two")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check_silent(ctx, false)
        im_check_ne(ctx, driver.table_column(ctx, table, 1).width_request, 200.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).display_order, 2)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).is_user_enabled, false)? // "Three" kept hidden state
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 200.0)? // "Two" kept resize
        im_check_eq(ctx, driver.table_column(ctx, table, 2).display_order, 1)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).sort_order, 0)? // "Two" kept sort state
        im_check_eq(
            ctx,
            cast[i32](column_sort_direction(driver.table_column(ctx, table, 2))),
            cast[i32](imgui.ImGuiSortDirection.Ascending)
        )?
        table_topology_change_1_check_settings(ctx, table, use_settings, 3)?

        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)

        // Reducing count
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "Two")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check_silent(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 200.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 0).display_order, 0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 0).sort_order, 0)?
        table_topology_change_1_check_settings(ctx, table, use_settings, 1)?

        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)

        // Growing count, reintroducing "Three"
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "AAA")
        table_specs_vars_add_column(vars, "BBB")
        table_specs_vars_add_column(vars, "Three")
        table_specs_vars_add_column(vars, "Two")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check_silent(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 200.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).display_order, 0)? // Order preserved!
        im_check_eq(ctx, driver.table_column(ctx, table, 3).sort_order, 0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 0).is_user_enabled, true)? // New columns are visible
        im_check_eq(ctx, driver.table_column(ctx, table, 1).is_user_enabled, true)?
        /*
         * Settings of "Three" were discarded when removed from submitted columns: hidden state is lost, this is the
         * same as a new column.
         */
        im_check_eq(ctx, driver.table_column(ctx, table, 2).is_user_enabled, true)?
        table_topology_change_1_check_settings(ctx, table, use_settings, 4)?

        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)

        // Remove labels / stop submitting TableSetupColumns() entirely.
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, null)
        table_specs_vars_add_column(vars, null)
        table_specs_vars_add_column(vars, null)
        table_specs_vars_add_column(vars, null)
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check_silent(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 200.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).display_order, 0)? // Order preserved!
        im_check_eq(ctx, driver.table_column(ctx, table, 3).sort_order, 0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 0).is_user_enabled, true)? // New columns are visible
        im_check_eq(ctx, driver.table_column(ctx, table, 1).is_user_enabled, true)?
        /*
         * Settings of "Three" were discarded when removed from submitted columns: hidden state is lost, this is the
         * same as a new column.
         */
        im_check_eq(ctx, driver.table_column(ctx, table, 2).is_user_enabled, true)?

        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)

        // Restore with duplicates
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "A")
        table_specs_vars_add_column(vars, "V1###V")
        table_specs_vars_add_column(vars, "V2###V")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        table_resize_column_id(ctx, table_id, 0, 100.0)
        table_resize_column_id(ctx, table_id, 1, 110.0)
        table_resize_column_id(ctx, table_id, 2, 120.0)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 100.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 110.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 120.0)?
        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "A", 0, 66.0)
        table_specs_vars_add_column(vars, "NEW", 0, 66.0)
        table_specs_vars_add_column(vars, "V1###V", 0, 66.0)
        table_specs_vars_add_column(vars, "V2###V", 0, 66.0)
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 100.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 66.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 110.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 120.0)? // Pick first available by ID match

        /*
         * Restore with duplicates (alt)
         * This tends to check for subtle differences between TableReconcileColumns() and the
         * TableLoadSettingsForColumns() path.
         */
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "x")
        table_specs_vars_add_column(vars, "y")
        table_specs_vars_add_column(vars, "z")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        table_resize_column_id(ctx, table_id, 0, 100.0)
        table_resize_column_id(ctx, table_id, 1, 110.0)
        table_resize_column_id(ctx, table_id, 2, 120.0)
        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "y", 0, 66.0)
        table_specs_vars_add_column(vars, "y", 0, 67.0)
        table_specs_vars_add_column(vars, "y", 0, 68.0)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 110.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 100.0)? // Remaining
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 120.0)? // Remaining

        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)

        // Duplicates
        table_specs_vars_clear(vars)
        table_specs_vars_add_column(vars, "AA")
        table_specs_vars_add_column(vars, "AA")
        table_specs_vars_add_column(vars, "BB")
        table_specs_vars_add_column(vars, "BB")
        table_specs_vars_log_debug(vars, ctx)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        table_resize_column_id(ctx, table_id, 0, 70.0)
        table_resize_column_id(ctx, table_id, 1, 80.0)
        table_resize_column_id(ctx, table_id, 2, 90.0)
        table_resize_column_id(ctx, table_id, 3, 100.0)
        table_topology_change_1_disturb(ctx, step, table_id, &ini_data)
        yield(ctx, 2)
        table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
        im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 70.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 80.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 2).width_request, 90.0)?
        im_check_eq(ctx, driver.table_column(ctx, table, 3).width_request, 100.0)?
        // FIXME-TESTS: Is there something to detect?

        // Non-reorderable tables (#9570)
        for n in 0..<vars.specs.count {
            vars.specs[n].table_flags &= ~imgui.ImGuiTableFlags_Reorderable
        }

        for sub_step in 0..<2 {
            table_specs_vars_clear(vars)
            table_specs_vars_add_column(vars, "Months")
            table_specs_vars_add_column(vars, "CC")
            table_specs_vars_add_column(vars, "DD")
            yield(ctx, 2)
            table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
            for n in 0..<cast[i32](3) {
                im_check_eq(ctx, cast[i32](driver.table_column(ctx, table, n).display_order), n)?
            }
            if sub_step == 1 {
                table_resize_column_id(ctx, table_id, 0, 70.0)
                table_resize_column_id(ctx, table_id, 1, 72.0)
            }

            table_specs_vars_clear(vars)
            table_specs_vars_add_column(vars, "Months")
            table_specs_vars_add_column(vars, "AA")
            table_specs_vars_add_column(vars, "BB")
            table_specs_vars_add_column(vars, "CC")
            table_specs_vars_add_column(vars, "DD")
            yield(ctx, 2)
            table = imgui.table_find_by_id(g, table_id) or_return im_check(ctx, false)
            for n in 0..<cast[i32](3) {
                im_check_eq(ctx, cast[i32](driver.table_column(ctx, table, n).display_order), n)?
            }
        }
    }
    return .Ok
}

// [SECTION] table_item_width

/** Test table behavior with ItemWidth */
table_item_width #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_DRAG_PORTED)?
    return run_test(t, ImGuiTest.{category = "table", name = "table_item_width", gui_func = table_item_width_gui})
}

table_item_width_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    imgui.set_next_window_size(g, f32.[300, 200])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    window :: imgui.get_current_window(g)
    imgui.push_item_width(g, 50.0)
    im_check_eq(ctx, window.dc.item_width, 50.0)?
    if imgui.begin_table(g, "table1", 2, imgui.ImGuiTableFlags_Borders) {
        imgui.table_next_row(g)
        _ = imgui.table_set_column_index(g, 0)
        column_width :: imgui.get_content_region_avail(g).x
        _ = imgui.drag_int(g, "row 1 item 1", &vars.int_1)
        imgui.push_item_width(g, -imgui.FLT_MIN)
        im_check_eq(ctx, imgui.calc_item_width(g), column_width)?
        _ = imgui.drag_int(g, "##row 1 item 2", &vars.int_1)
        im_check_eq(ctx, imgui.rect_get_width(&g.last_item_data.rect), column_width)?

        imgui.table_next_row(g)
        _ = imgui.table_set_column_index(g, 0)
        _ = imgui.drag_int(g, "##row 1 item 1", &vars.int_1)
        im_check_eq(ctx, imgui.calc_item_width(g), column_width)?
        im_check_eq(ctx, imgui.rect_get_width(&g.last_item_data.rect), column_width)?
        // ImGui::PopItemWidth(); // Intentionally left out as we currently allow this to be ignored

        imgui.end_table(g)
    }
    im_check_eq(ctx, window.dc.item_width, 50.0)?
    im_check_eq(ctx, window.dc.item_width_stack.count, 1)?
    imgui.pop_item_width(g)

    // Test for #3760 that PopItemWidth() on bottom of the stack doesn't restore a wrong default
    if imgui.begin_table(g, "table2", 2, imgui.ImGuiTableFlags_Borders) {
        imgui.table_next_row(g)
        _ = imgui.table_set_column_index(g, 0)

        default_column_width :: window.dc.item_width

        imgui.push_item_width(g, 60.0)
        im_check_eq(ctx, imgui.calc_item_width(g), 60.0)?
        _ = imgui.drag_int2(g, "##row 1 item 1", cast[ptr[mut i32[2]]](&vars.int_array[0]))
        im_check_eq(ctx, imgui.rect_get_width(&g.last_item_data.rect), 60.0)?
        im_check_eq(ctx, window.dc.item_width, 60.0)?

        imgui.table_next_row(g)
        _ = imgui.table_set_column_index(g, 0)
        im_check_eq(ctx, window.dc.item_width, 60.0)?
        imgui.pop_item_width(g)
        im_check_eq(ctx, default_column_width, window.dc.item_width)?

        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_sorting

/** Test table sorting behaviors. */
table_sorting #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_sorting",
            gui_func = table_sorting_gui,
            test_func = table_sorting_test,
        },
        TableTestingVars.{}
    )
}

table_sorting_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)

    imgui.set_next_window_size(g, f32.[600, 80], .Appearing) // FIXME-TESTS: Why?
    _ = imgui.begin(g, "Test window", null, NO_SAVED)
    if is_first_test_frame(ctx) {
        vars.table_flags = imgui.ImGuiTableFlags_Sortable | imgui.ImGuiTableFlags_SortMulti
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(g, "table1", 6, vars.table_flags) {
        imgui.table_setup_column(g, "Default", vars.column_flags[0])
        imgui.table_setup_column(g, "PreferSortAscending", imgui.ImGuiTableColumnFlags_PreferSortAscending)
        imgui.table_setup_column(g, "PreferSortDescending", imgui.ImGuiTableColumnFlags_PreferSortDescending)
        imgui.table_setup_column(g, "NoSort", imgui.ImGuiTableColumnFlags_NoSort)
        imgui.table_setup_column(g, "NoSortAscending", imgui.ImGuiTableColumnFlags_NoSortAscending)
        imgui.table_setup_column(g, "NoSortDescending", imgui.ImGuiTableColumnFlags_NoSortDescending)
        imgui.table_headers_row(g)
        helper_table_submit_cells_button_fill(g, 6, 1)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

/** sort_specs->SpecsCount, -1 for null sort specs (upstream's sort_specs && sort_specs->SpecsCount == n). */
sort_specs_count :: fn(sort_specs : ptr[mut imgui.ImGuiTableSortSpecs]?) -> i32 {
    match sort_specs {
        case Some(specs) => return specs.specs_count
        case None => return -1
    }
}

table_sorting_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test window")

    table_ref :: "table1"
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, table_ref)) or_return im_check(ctx, false)
    vars :: get_vars[TableTestingVars](ctx)
    vars.table_flags = imgui.ImGuiTableFlags_Sortable | imgui.ImGuiTableFlags_SortMulti
    yield(ctx)

    sort_specs : ptr[mut imgui.ImGuiTableSortSpecs]? = null

    // Table has no default sorting flags. Check for implicit default sorting.
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    specs := sort_specs or_return im_check(ctx, false)
    im_check_eq(ctx, specs.specs_count, 1)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).column_index, 0)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).sort_order, 0)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).sort_direction, imgui.ImGuiSortDirection.Ascending)?

    // Sorted implicitly by calling TableGetSortSpecs().
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Descending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Ascending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "PreferSortAscending"), imgui.ImGuiSortDirection.Ascending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "PreferSortAscending"), imgui.ImGuiSortDirection.Descending)?

    // Not holding shift does not perform multi-sort.
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    specs = sort_specs or_return im_check(ctx, false)
    im_check_eq(ctx, specs.specs_count, 1)?

    // Holding shift includes all sortable columns in multi-sort.
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "PreferSortDescending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Descending
    )?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "PreferSortDescending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Ascending
    )?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 2)?

    im_check_eq(ctx, table_click_header(ctx, table_ref, "NoSort", imgui.ImGuiMod_Shift), imgui.ImGuiSortDirection.None)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "NoSort", imgui.ImGuiMod_Shift), imgui.ImGuiSortDirection.None)?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 2)?

    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "NoSortAscending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Descending
    )?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "NoSortAscending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Descending
    )?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "NoSortDescending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Ascending
    )?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "NoSortDescending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Ascending
    )?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 4)?

    // Disable multi-sort and ensure there is only one sorted column left.
    vars.table_flags = imgui.ImGuiTableFlags_Sortable
    yield(ctx)
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 1)?

    // Disable sorting completely. Sort spec should not be returned.
    vars.table_flags = imgui.ImGuiTableFlags_None
    yield(ctx)
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs == null)?

    // Test SortTristate mode
    vars.table_flags = imgui.ImGuiTableFlags_Sortable | imgui.ImGuiTableFlags_SortTristate
    yield(ctx)
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    /*
     * IM_CHECK(sort_specs == NULL); // We don't test for this because settings are preserved in columns so restored on
     * the _None -> _Sortable transition
     */
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Ascending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Descending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.None)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Ascending)?

    vars.table_flags = imgui.ImGuiTableFlags_Sortable
        | imgui.ImGuiTableFlags_SortTristate
        | imgui.ImGuiTableFlags_SortMulti
    yield(ctx)

    im_check_eq(ctx, table_click_header(ctx, table_ref, "PreferSortAscending"), imgui.ImGuiSortDirection.Ascending)?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 1)?

    // Shift + triple-click to turn a second column back into non-sorting
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "Default", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Ascending
    )?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "Default", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Descending
    )?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 2)?
    specs = sort_specs or_return im_check(ctx, false)
    im_check(ctx, table_sort_spec(ctx, specs, 0).column_index == 1)?
    im_check(ctx, table_sort_spec(ctx, specs, 1).column_index == 0)?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "Default", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.None
    )?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 1)?
    specs = sort_specs or_return im_check(ctx, false)
    im_check(ctx, table_sort_spec(ctx, specs, 0).column_index == 1)?

    // Shift + triple-click to turn a first column back into non-sorting, while preserving second (making it first)
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "Default", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Ascending
    )?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "PreferSortAscending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.Descending
    )?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    specs = sort_specs or_return im_check(ctx, false)
    im_check_eq(ctx, specs.specs_count, 2)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).column_index, 1)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 1).column_index, 0)?
    im_check_eq(
        ctx,
        table_click_header(ctx, table_ref, "PreferSortAscending", imgui.ImGuiMod_Shift),
        imgui.ImGuiSortDirection.None
    )?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    specs = sort_specs or_return im_check(ctx, false)
    im_check_eq(ctx, specs.specs_count, 1)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).column_index, 0)?

    // Test Tristate with per-column ImGuiTableColumnFlags_NoSortAscending / ImGuiTableColumnFlags_NoSortDescending
    vars.column_flags[0] = imgui.ImGuiTableColumnFlags_NoSortAscending
    yield(ctx)
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    specs = sort_specs or_return im_check(ctx, false)
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).column_index, 0)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).sort_direction, imgui.ImGuiSortDirection.Descending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.None)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Descending)?
    vars.column_flags[0] = imgui.ImGuiTableColumnFlags_NoSortDescending
    yield(ctx)
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    specs = sort_specs or_return im_check(ctx, false)
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).column_index, 0)?
    im_check_eq(ctx, table_sort_spec(ctx, specs, 0).sort_direction, imgui.ImGuiSortDirection.Ascending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.None)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Ascending)?

    // Disable all sorting
    vars.column_flags[0] = imgui.ImGuiTableColumnFlags_None
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.Descending)?
    im_check_eq(ctx, table_click_header(ctx, table_ref, "Default"), imgui.ImGuiSortDirection.None)?
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 0)?

    // Disable SortTristate flag
    vars.table_flags &= ~imgui.ImGuiTableFlags_SortTristate
    yield(ctx)
    sort_specs = driver.table_get_sort_specs(ctx, table_ref)
    im_check(ctx, sort_specs_count(sort_specs) == 1)?

    // Test updating sorting direction on column flag change.
    col0 :: driver.table_column(ctx, table, 0)
    vars.table_flags = imgui.ImGuiTableFlags_Sortable
    im_check(ctx, (col0.flags & imgui.ImGuiTableColumnFlags_NoSort) == 0)?
    vars.column_flags[0] = imgui.ImGuiTableColumnFlags_NoSortAscending | imgui.ImGuiTableColumnFlags_NoSortDescending
    yield(ctx)
    im_check(ctx, (col0.flags & imgui.ImGuiTableColumnFlags_NoSort) != 0)?

    col0.sort_direction = cast[u8](imgui.ImGuiSortDirection.Ascending)
    vars.column_flags[0] = imgui.ImGuiTableColumnFlags_NoSortAscending
    yield(ctx)
    im_check_eq(ctx, column_sort_direction(col0), imgui.ImGuiSortDirection.Descending)?

    col0.sort_direction = cast[u8](imgui.ImGuiSortDirection.Descending)
    vars.column_flags[0] = imgui.ImGuiTableColumnFlags_NoSortDescending
    yield(ctx)
    im_check_eq(ctx, column_sort_direction(col0), imgui.ImGuiSortDirection.Ascending)?
    return .Ok
}

// [SECTION] table_freezing

/** Test freezing of table rows and columns. */
table_freezing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_freezing",
            gui_func = table_freezing_gui,
            test_func = table_freezing_test,
        }
    )
}

table_freezing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    ctx.generic_vars.bool_array = .{}
    column_count : i32 : 20

    column_00_approx_w :: imgui.calc_text_size(g, "2,22").x // For single digits columns
    column_10_approx_w :: imgui.calc_text_size(g, "22,22").x // Double-single digits columns
    table_width :: column_00_approx_w * (10 - 5) + column_10_approx_w * 10 // Table width smaller than contents

    flags :: imgui.ImGuiTableFlags_ScrollX
        | imgui.ImGuiTableFlags_ScrollY
        | imgui.ImGuiTableFlags_Borders
        | imgui.ImGuiTableFlags_RowBg
    if imgui.begin_table(
        g,
        "table1",
        column_count,
        flags,
        f32.[table_width, (imgui.get_text_line_height(g) + imgui.get_style(g).cell_padding.y * 2) * 7]
    ) {
        imgui.table_setup_scroll_freeze(g, ctx.generic_vars.int_1, ctx.generic_vars.int_2)
        for i in 0..<column_count {
            storage : u8[16]
            imgui.table_setup_column(g, format_into(storage, "Col%", i))
        }
        imgui.table_headers_row(g)

        for line in 0..<15 {
            imgui.table_next_row(g)
            for column in 0..<column_count {
                if !imgui.table_set_column_index(g, column) {
                    continue
                }
                storage : u8[16]
                imgui.text_unformatted(g, format_into(storage, "%,%", line, column))
                if line < 5 {
                    ctx.generic_vars.bool_array[line] |= imgui.is_item_visible(g)
                }
            }
        }

        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_freezing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    outer_window :: table.outer_window or_return im_check(ctx, false)
    inner_window :: table.inner_window or_return im_check(ctx, false)

    /*
     * Reset scroll, if any.
     * FIXME-TESTS: 2020/09/28 running nav_from_clipped_item followed by this breaks if we don't reset scroll of outer
     * window
     */
    set_ref_window(ctx, outer_window)
    scroll_to_x(ctx, "", 0.0)
    scroll_to_y(ctx, "", 0.0)
    set_ref_window(ctx, inner_window)
    scroll_to_x(ctx, "", 0.0)
    scroll_to_y(ctx, "", 0.0)
    yield(ctx)

    // No initial freezing.
    im_check(ctx, table.freeze_columns_request == 0)?
    im_check(ctx, table.freeze_columns_count == 0)?
    im_check(ctx, table.freeze_rows_request == 0)?
    im_check(ctx, table.freeze_rows_count == 0)?

    // First five columns and rows are visible at the start.
    column_0_width :: driver.table_column(ctx, table, 0).width_given
    for i in 0..<5 {
        im_check_eq(ctx, driver.table_column(ctx, table, cast[i32](i)).is_visible_x, true)?
        im_check_eq(ctx, ctx.generic_vars.bool_array[i], true)?
    }

    // Scroll to the bottom-right of the table.
    scroll_to_x(ctx, "", inner_window.scroll_max.x)
    scroll_to_y(ctx, "", inner_window.scroll_max.y)
    yield(ctx)

    // First five columns and rows are no longer visible
    for i in 0..<5 {
        im_check_eq(ctx, driver.table_column(ctx, table, cast[i32](i)).is_visible_x, false)?
        im_check_eq(ctx, ctx.generic_vars.bool_array[i], false)?
    }

    // Check that clipped column 0 didn't resize down
    im_check_eq(ctx, column_0_width, driver.table_column(ctx, table, 0).width_given)?

    // Test row freezing.
    for freeze_count in 1..=cast[i32](3) {
        ctx.generic_vars.int_1 = 0
        ctx.generic_vars.int_2 = freeze_count
        yield(ctx)
        im_check_eq(ctx, cast[i32](table.freeze_rows_request), freeze_count)?
        im_check_eq(ctx, cast[i32](table.freeze_rows_count), freeze_count)?

        // Test whether frozen rows are visible. First row is headers.
        if freeze_count >= 1 {
            im_check(ctx, table.is_using_headers == true)?
        }

        // Other rows are content.
        if freeze_count >= 2 {
            for row_n in 0..<3 {
                im_check_eq(ctx, ctx.generic_vars.bool_array[row_n], (cast[i32](row_n) < freeze_count - 1))?
            }
        }
    }

    // Test column freezing.
    for freeze_count in 1..=cast[i32](3) {
        ctx.generic_vars.int_1 = freeze_count
        ctx.generic_vars.int_2 = 0
        yield(ctx)
        im_check_eq(ctx, cast[i32](table.freeze_columns_request), freeze_count)?
        im_check_eq(ctx, cast[i32](table.freeze_columns_count), freeze_count)?
        yield(ctx)
        im_check_eq(ctx, column_0_width, driver.table_column(ctx, table, 0).width_given)?

        // Test whether frozen columns are visible.
        for column_n in 0..<cast[i32](4) {
            im_check_eq(ctx, driver.table_column(ctx, table, column_n).is_visible_x, (column_n < freeze_count))?
        }
    }
    return .Ok
}

// [SECTION] table_freezing_scroll

/** Test nav scrolling with frozen rows/columns (#5143, #4868, #3692) */
table_freezing_scroll #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_freezing_scroll",
            gui_func = table_freezing_scroll_gui,
            test_func = table_freezing_scroll_test,
        }
    )
}

table_freezing_scroll_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    // #if IMGUI_BROKEN_TESTS: ImGuiTableFlags_Resizable; // FIXME-NAV: Nav break when overloading buttons
    table_extra_flags :: imgui.ImGuiTableFlags_None
    if imgui.begin_table(g, "table1", 2, imgui.ImGuiTableFlags_ScrollY | table_extra_flags, f32.[300, 300]) {
        imgui.table_setup_scroll_freeze(g, 0, 1)
        imgui.table_setup_column(g, "AAA")
        imgui.table_setup_column(g, "BBB")
        imgui.table_headers_row(g)
        for row in 0..<30 {
            imgui.table_next_row(g)
            _ = imgui.table_next_column(g)
            storage : u8[32]
            _ = imgui.selectable(g, format_into(storage, "%", row), false, imgui.ImGuiSelectableFlags_SpanAllColumns)
            _ = imgui.table_next_column(g)
            imgui.text(g, "Example text")
        }
        imgui.end_table(g)
    }
    if imgui.begin_table(g, "table2", 30, imgui.ImGuiTableFlags_ScrollX | table_extra_flags, f32.[300, 300]) {
        imgui.table_setup_scroll_freeze(g, 1, 0)
        for row in 0..<30 {
            imgui.table_next_row(g)
            for col in 0..<30 {
                _ = imgui.table_next_column(g)
                storage : u8[32]
                _ = imgui.button(g, format_into(storage, "%,%", row, col))
            }
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

/** table_freezing_scroll's check_is_fully_visible: the item isn't clipped. */
table_freezing_scroll_check_is_fully_visible :: fn(ctx : ptr[mut ImGuiTestContext], item_info : ImGuiTestItemInfo) {
    im_check_eq_no_ret(ctx, item_info.rect_clipped.min, item_info.rect_full.min)
    im_check_eq_no_ret(ctx, item_info.rect_clipped.max, item_info.rect_full.max)
}

table_freezing_scroll_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    {
        table :: imgui.table_find_by_id(g, driver.get_id(ctx, "//Test Window/table1")) or_return im_check(ctx, false)
        set_ref_id(ctx, table.id)
        inner_window :: table.inner_window or_return im_check(ctx, false)
        scroll_to_top_id(ctx, inner_window.id)

        header_a :: table_get_header_id(ctx, table, "AAA")
        item_click_id(ctx, header_a, .Left)
        im_check_eq(ctx, g.nav_id, table_get_header_id(ctx, table, "AAA"))?
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0"))?
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1"))?
        key_press(ctx, key(.DownArrow), 25)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "26"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "26"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info_id(ctx, header_a))
        key_press(ctx, key(.UpArrow), 20)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "6"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "6"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info_id(ctx, header_a))
        key_press(ctx, key(.UpArrow), 5)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "1"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info_id(ctx, header_a))
        key_press(ctx, key(.UpArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info_id(ctx, header_a))
    }
    {
        table :: imgui.table_find_by_id(g, driver.get_id(ctx, "//Test Window/table2")) or_return im_check(ctx, false)
        set_ref_id(ctx, table.id)
        inner_window :: table.inner_window or_return im_check(ctx, false)
        scroll_to_top_id(ctx, inner_window.id)

        item_click(ctx, "0,0")
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,0"))?
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,1"))?
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,2"))?
        key_press(ctx, key(.RightArrow), 25)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,27"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0,27"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0,0"))
        key_press(ctx, key(.LeftArrow), 20)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,7"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0,7"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0,0"))
        key_press(ctx, key(.LeftArrow), 5)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,2"))?
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0,2"))
        table_freezing_scroll_check_is_fully_visible(ctx, item_info(ctx, "0,0"))
    }
    return .Ok
}

// [SECTION] table_freezing_column_swap

/** Test whether freezing works with swapped columns. */
table_freezing_column_swap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.IMGUI_DRAG_AND_DROP_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_freezing_column_swap",
            gui_func = table_freezing_column_swap_gui,
            test_func = table_freezing_column_swap_test,
        }
    )
}

table_freezing_column_swap_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[250.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(g, "table1", 4, imgui.ImGuiTableFlags_Reorderable | imgui.ImGuiTableFlags_ScrollX) {
        imgui.table_setup_scroll_freeze(g, ctx.generic_vars.int_1, 0)
        imgui.table_setup_column(g, "1")
        imgui.table_setup_column(g, "2")
        imgui.table_setup_column(g, "3")
        imgui.table_setup_column(g, "4")
        imgui.table_headers_row(g)
        helper_table_submit_cells_text(g, 4, 5)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_freezing_column_swap_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)

    // Ensure default order is set initially.
    im_check(ctx, table.is_default_display_order)?
    for i in 0..<table.columns_count {
        im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, i), i)?
    }

    /*
     * FIXME-TESTS: Column reorder fails in fast mode. Technically it doesn't affect this test since they are next to
     * each others.
     */
    item_drag_and_drop_id(ctx, table_get_header_id(ctx, table, "1"), table_get_header_id(ctx, table, "2"))
    item_drag_and_drop_id(ctx, table_get_header_id(ctx, table, "3"), table_get_header_id(ctx, table, "4"))
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 0), 1)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 1), 0)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 2), 3)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 3), 2)?
    ctx.generic_vars.int_1 = 2
    yield(ctx)
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 0), 1)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 1), 0)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 2), 3)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 3), 2)?
    return .Ok
}

// [SECTION] table_auto_resize

/** Test window with _AlwaysAutoResize getting resized to size of a table it contains. */
table_auto_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_auto_resize",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = table_auto_resize_gui,
        }
    )
}

table_auto_resize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.begin_table(g, "table1", 2, imgui.ImGuiTableFlags_SizingFixedFit) {
        imgui.table_next_row(g)
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "test", f32.[50, 0])
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "test2", f32.[101, 0])
        table :: g.current_table or_return im_check(ctx, false)
        window :: g.current_window or_return im_check(ctx, false)
        if !is_first_gui_frame(ctx) {
            im_check_eq(ctx, driver.table_column(ctx, table, 0).width_auto, 50.0)?
            im_check_eq(ctx, driver.table_column(ctx, table, 0).width_request, 50.0)?
            im_check_le(ctx, driver.table_column(ctx, table, 0).width_given, 50.0)?
            im_check_eq(ctx, driver.table_column(ctx, table, 1).width_auto, 101.0)?
            im_check_eq(ctx, driver.table_column(ctx, table, 1).width_request, 101.0)?
            im_check_le(ctx, driver.table_column(ctx, table, 1).width_given, 101.0)?
        }
        if ctx.frame_count == 1 {
            im_check_eq(ctx, window.content_size.x, table.columns_auto_fit_width)?
            finish(ctx)
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_reported_size

/** Test window with _AlwaysAutoResize getting resized to size of a table it contains. */
table_reported_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_reported_size",
            gui_func = table_reported_size_gui,
            test_func = table_reported_size_test,
        }
    )
}

table_reported_size_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if is_first_gui_frame(ctx) {
        vars.count = 5
    }

    // ImGui::SetNextWindowSize(ImVec2(20, 20), ImGuiCond_Appearing);
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | vars.window_flags)
    _ = imgui.checkbox_flags(
        g,
        "ImGuiWindowFlags_AlwaysAutoResize",
        &vars.window_flags,
        imgui.ImGuiWindowFlags_AlwaysAutoResize
    )
    imgui.set_next_item_width(g, 200.0)
    _ = imgui.slider_int(g, "vars.Step", &vars.step, 0, 3)
    imgui.set_next_item_width(g, 200.0)
    _ = imgui.slider_int(g, "Columns", &vars.count, 1, 10)
    imgui.text(g, "Button width: %", if (vars.step & 1) != 0 { "100.0f" } else { "-FLT_MAX" })
    imgui.text(g, "Column width: %", if (vars.step & 2) != 0 { "Default" } else { "WidthFixed=100" })
    imgui.text(g, "table->OuterRect.GetWidth(): %{.2}", vars.width)
    imgui.text(g, "window->ContentSize.x: %{.2}", imgui.get_current_window(g).content_size.x)
    col_row_count :: vars.count
    if imgui.begin_table(g, "table1", col_row_count) {
        if vars.step == 0 || vars.step == 1 {
            for i in 0..<col_row_count {
                storage : u8[16]
                imgui.table_setup_column(
                    g,
                    format_into(storage, "Col%", i),
                    imgui.ImGuiTableColumnFlags_WidthFixed,
                    100.0
                )
            }
            imgui.table_headers_row(g)
            // HelperTableSubmitCellsButtonFill(col_row_count, col_row_count);
        }
        if vars.step == 2 || vars.step == 3 {
            // No column width + window auto-fit + auto-fill button creates a feedback loop
            for i in 0..<col_row_count {
                storage : u8[16]
                imgui.table_setup_column(g, format_into(storage, "Col%", i))
            }
            imgui.table_headers_row(g)
            // HelperTableSubmitCellsButtonFill(col_row_count, col_row_count);
        }
        for row in 0..<col_row_count {
            imgui.table_next_row(g)
            for column in 0..<col_row_count {
                _ = imgui.table_set_column_index(g, column)
                w :: imgui.get_content_region_avail(g).x
                storage : u8[32]
                if vars.step == 0 || vars.step == 2 {
                    _ = imgui.button(g, format_into(storage, "%{.0} %,%", w, row, column), f32.[-imgui.FLT_MIN, 0.0])
                }
                else {
                    _ = imgui.button(g, format_into(storage, "%{.0} %,%", w, row, column), f32.[100.0, 0.0])
                }
            }
        }

        table :: g.current_table or_return im_check(ctx, false)
        vars.width = imgui.rect_get_width(&table.outer_rect)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_reported_size_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)

    for step in 0..<cast[i32](4) {
        driver.log_info(ctx, "STEP %", step)
        vars.count = 5
        vars.step = step
        vars.window_flags = imgui.ImGuiWindowFlags_None
        yield(ctx)
        yield(ctx)

        // FIXME-TESTS: If width is too small we get clipped and things fail
        window_resize(ctx, "", f32.[20.0 * cast[f32](vars.count), 50])

        for column_step in 0..<3 {
            driver.log_info(ctx, "STEP % with % columns", step, vars.count)
            vars.window_flags = imgui.ImGuiWindowFlags_AlwaysAutoResize
            yield(ctx)

            // Ensure window size is big enough to contain entire table.
            window_rect := imgui.window_rect(window)
            im_check(ctx, imgui.rect_contains_rect(&window_rect, window.content_region_rect))?
            im_check_eq(ctx, window.content_region_rect.min.x, table.outer_rect.min.x)?
            im_check_eq(ctx, window.content_region_rect.max.x, table.outer_rect.max.x)?
            im_check_eq(ctx, window.content_region_rect.max.y, table.outer_rect.max.y)?

            expected_table_width :: cast[f32](vars.count) * 100.0
                + cast[f32](vars.count - 1) * (g.style.cell_padding.x * 2.0)
            expected_table_height :: cast[f32](vars.count) * (imgui.get_frame_height(g) + g.style.cell_padding.y * 2.0)
                + (imgui.get_text_line_height(g) + g.style.cell_padding.y * 2.0)
            im_check_eq(ctx, imgui.rect_get_height(&table.outer_rect), expected_table_height)?

            if step == 2 {
                // No columns width specs + auto-filling button = table will keep its width
                im_check_lt(ctx, imgui.rect_get_width(&table.outer_rect), expected_table_width)?
                im_check_lt(ctx, window.content_size_ideal.x, expected_table_width)?
            }
            else {
                im_check_eq(ctx, imgui.rect_get_width(&table.outer_rect), expected_table_width)?
                im_check_eq(ctx, window.content_size_ideal.x, expected_table_width)?
            }

            vars.count += 1
            yield(ctx) // Changing column count = recreate table. The whole thing will look glitchy at Step==3
            yield(ctx)
        }
    }
    return .Ok
}

// [SECTION] table_reported_size_2

/** Test that resizable column report their current size */
table_reported_size_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_reported_size_2",
            gui_func = table_reported_size_2_gui,
            test_func = table_reported_size_2_test,
        }
    )
}

table_reported_size_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    imgui.push_style_var(g, .CellPadding, f32.[0.0, 0.0])
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }
    if imgui.begin_table(g, "table1", 3, imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_SizingFixedFit) {
        imgui.table_setup_column(g, "", 0, 50.0)
        imgui.table_setup_column(g, "", 0, 100.0)
        imgui.table_setup_column(g, "", 0, 50.0)
        _ = imgui.table_next_column(g)
        imgui.text(g, "Hello")
        imgui.table_set_bg_color(g, .CellBg, imgui.im_col32(255, 0, 0, 50), 0)
        imgui.table_set_bg_color(g, .CellBg, imgui.im_col32(0, 255, 0, 50), 1)
        imgui.table_set_bg_color(g, .CellBg, imgui.im_col32(0, 0, 255, 50), 2)
        imgui.end_table(g)
    }
    imgui.pop_style_var(g)
    imgui.end(g)
    return .Ok
}

table_reported_size_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    outer_window :: table.outer_window or_return im_check(ctx, false)

    // FIXME: Expose nicer helpers?
    w_extra :: (table.outer_padding_x * 2.0)
        + (table.cell_spacing_x1 + table.cell_spacing_x2) * cast[f32](table.columns_enabled_count - 1)
        + (table.cell_padding_x * 2.0) * cast[f32](table.columns_enabled_count)
    table_resize_column(ctx, "table1", 1, 100.0)
    im_check_eq(ctx, outer_window.content_size.x, 50.0 + 100.0 + 50.0 + w_extra)?

    table_resize_column(ctx, "table1", 1, 80.0)
    im_check_eq(ctx, outer_window.content_size.x, 50.0 + 80.0 + 50.0 + w_extra)?
    return .Ok
}

// [SECTION] table_reported_size_outer

/** Test reported size */
table_reported_size_outer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_DRAG_PORTED && imgui.WIDGETS_COLOR_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_reported_size_outer",
            gui_func = table_reported_size_outer_gui,
            test_func = table_reported_size_outer_test,
        },
        TableTestingVars.{}
    )
}

table_reported_size_outer_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    style :: imgui.get_style(g)
    imgui.push_style_var(g, .ItemSpacing, f32.[0.0, 0.0])
    imgui.push_style_var(g, .CellPadding, f32.[0.0, 0.0])

    if is_first_gui_frame(ctx) {
        vars.window_size = f32.[300.0, 300.0]
        vars.item_size = f32.[100.0, 200.0]
        vars.table_flags |= imgui.ImGuiTableFlags_SizingFixedFit
    }

    if vars.window_size.x != 0.0 && vars.window_size.y != 0.0 {
        imgui.set_next_window_size(g, vars.window_size, if is_gui_func_only(ctx) { .Appearing } else { .Always })
    }

    COL_CURSOR_MAX_POS :: imgui.im_col32(255, 0, 255, 200)
    COL_IDEAL_MAX_POS :: imgui.im_col32(0, 255, 0, 200)
    COL_ITEM_RECT :: imgui.im_col32(255, 255, 0, 255)
    COL_ROW_BG :: imgui.im_col32(0, 255, 0, 20)

    imgui.push_style_var(g, .WindowPadding, f32.[0.0, 0.0])
    _ = imgui.begin(
        g,
        "Test Window",
        null,
        vars.window_flags
            | imgui.ImGuiWindowFlags_HorizontalScrollbar
            | imgui.ImGuiWindowFlags_NoSavedSettings
            | imgui.ImGuiWindowFlags_NoTitleBar
    )
    imgui.pop_style_var(g)
    vars.out_table_layout_size = f32.[0.0, 0.0]
    vars.out_table_is_item_hovered = false
    if imgui.begin_table(g, "table1", 1, vars.table_flags, vars.outer_size) {
        // ImGui::TableSetupColumn("", ImGuiTableColumnFlags_WidthFixed);

        _ = imgui.table_next_column(g)
        imgui.table_set_bg_color(g, .RowBg0, COL_ROW_BG, -1)
        storage : u8[32]
        _ = imgui.button(
            g,
            format_into(storage, "-- %x% --", cast[i32](vars.item_size.x), cast[i32](vars.item_size.y)),
            vars.item_size
        )
        imgui.end_table(g)

        helper_draw_and_fill_bounds(g, vars)
    }
    imgui.end(g)
    imgui.pop_style_var(g, 2)

    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "//Test Window/table1")) or_return im_check(ctx, false)
    outer_window :: table.outer_window or_return im_check(ctx, false)
    _ = imgui.begin(g, "Options")

    // if (ctx->FrameCount < 3) { ImGui::LogToTTY(); ImGui::LogText("[%05d]\n", ctx->FrameCount); }

    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Borders", &vars.table_flags, imgui.ImGuiTableFlags_Borders)
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &vars.table_flags, imgui.ImGuiTableFlags_Resizable)
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_NoHostExtendY", &vars.table_flags, imgui.ImGuiTableFlags_NoHostExtendY)
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollX", &vars.table_flags, imgui.ImGuiTableFlags_ScrollX)
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_ScrollY", &vars.table_flags, imgui.ImGuiTableFlags_ScrollY)
    _ = imgui.checkbox_flags(
        g,
        "ImGuiTableFlags_SizingFixedFit",
        &vars.table_flags,
        imgui.ImGuiTableFlags_SizingFixedFit
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiTableFlags_NoKeepColumnsVisible",
        &vars.table_flags,
        imgui.ImGuiTableFlags_NoKeepColumnsVisible
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiWindowFlags_HorizontalScrollbar",
        &vars.window_flags,
        imgui.ImGuiWindowFlags_HorizontalScrollbar
    )
    _ = imgui.checkbox_flags(
        g,
        "ImGuiWindowFlags_AlwaysAutoResize",
        &vars.window_flags,
        imgui.ImGuiWindowFlags_AlwaysAutoResize
    )
    _ = imgui.drag_float2(g, "WindowSize", &vars.window_size, 1.0, 0.0, imgui.FLT_MAX)
    _ = imgui.drag_float2(g, "ItemSize", &vars.item_size, 1.0, 0.0, imgui.FLT_MAX)
    _ = imgui.drag_float2(g, "TableOuterSize", &vars.outer_size, 1.0, -imgui.FLT_MAX, imgui.FLT_MAX)
    imgui.text(g, "Out: TableLayoutSize: (%{.1}, %{.1})", vars.out_table_layout_size.x, vars.out_table_layout_size.y)
    match table.inner_window {
        case Some(inner_window) => {
            if inner_window != outer_window {
                imgui.text(g, "InnerWindow->ContentSize.x = %{.1}", inner_window.content_size.x)
                imgui.text(g, "InnerWindow->ContentSize.y = %{.1}", inner_window.content_size.y)
                imgui.text(g, "InnerWindow->ContentSizeIdeal.x = %{.1}", inner_window.content_size_ideal.x)
                imgui.text(g, "InnerWindow->ContentSizeIdeal.y = %{.1}", inner_window.content_size_ideal.y)
                imgui.text(g, "InnerWindow->Size.x = %{.1}", inner_window.size.x)
                imgui.text(g, "InnerWindow->Size.y = %{.1}", inner_window.size.y)
            }
        }
        case None => {}
    }
    imgui.text(g, "OuterWindow->ContentSize.x = %{.1}", outer_window.content_size.x)
    imgui.text(g, "OuterWindow->ContentSize.y = %{.1}", outer_window.content_size.y)
    imgui.text(g, "OuterWindow->ContentSizeIdeal.x = %{.1}", outer_window.content_size_ideal.x)
    imgui.text(g, "OuterWindow->ContentSizeIdeal.y = %{.1}", outer_window.content_size_ideal.y)
    imgui.text(g, "OuterWindow->Size.x = %{.1}", outer_window.size.x)
    imgui.text(g, "OuterWindow->Size.y = %{.1}", outer_window.size.y)
    imgui.text(g, "IsItemHovered() = %{d}", vars.out_table_is_item_hovered)

    // if (ctx->FrameCount < 3) { ImGui::LogFinish(); }

    imgui.separator(g)
    imgui.text(g, "Legend, after EndTable():")
    _ = imgui.checkbox(g, "Show bounds", &vars.debug_show_bounds)
    _ = imgui.color_button(
        g,
        "ItemRect",
        imgui.color_convert_u32_to_float4(COL_ITEM_RECT),
        imgui.ImGuiColorEditFlags_NoTooltip
    )
    imgui.same_line(g, 0.0, style.item_inner_spacing.x)
    imgui.text(g, "ItemRect")
    _ = imgui.color_button(
        g,
        "CursorMaxPos",
        imgui.color_convert_u32_to_float4(COL_CURSOR_MAX_POS),
        imgui.ImGuiColorEditFlags_NoTooltip
    )
    imgui.same_line(g, 0.0, style.item_inner_spacing.x)
    imgui.text(g, "CursorMaxPos")
    _ = imgui.color_button(
        g,
        "IdealMaxPos",
        imgui.color_convert_u32_to_float4(COL_IDEAL_MAX_POS),
        imgui.ImGuiColorEditFlags_NoTooltip
    )
    imgui.same_line(g, 0.0, style.item_inner_spacing.x)
    imgui.text(g, "IdealMaxPos")

    imgui.end(g)
    return .Ok
}

/** ctx->ScrollToTop(table->InnerWindow->ID) at step 4, ctx->ScrollToBottom(table->InnerWindow->ID) at step 5. */
table_reported_size_outer_scroll :: fn(
    ctx : ptr[mut ImGuiTestContext],
    inner_window : ptr[imgui.ImGuiWindow],
    step : i32
) {
    if step == 4 {
        scroll_to_top_id(ctx, inner_window.id)
    }
    else if step == 5 {
        scroll_to_bottom_id(ctx, inner_window.id)
    }
}

table_reported_size_outer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)

    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(g, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    outer_window :: table.outer_window or_return im_check(ctx, false)
    imgui.get_style(g).window_min_size = f32.[10.0, 10.0] // Smaller than width=50 that we attempt to set below.

    // [1] Widths, Non-Scrolling
    {
        driver.log_info(ctx, "[1] Widths, Non-Scrolling")
        vars.item_size = f32.[200.0, 100.0]

        // Use horizontal borders only to not interfere with widths

        // Special case: ImGuiTableFlags_NoHostExtendX (was outer_size.x == 0.0f) + no scroll + no stretch = MinFitX
        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings
            | imgui.ImGuiTableFlags_BordersOuterH
            | imgui.ImGuiTableFlags_SizingFixedFit
            | imgui.ImGuiTableFlags_NoHostExtendX
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size = f32.[0.0, 0.0]
        yield(ctx, 3)
        im_check_eq(ctx, outer_window.content_size.x, 200.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 200.0)?
        vars.window_size = f32.[50.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, outer_window.content_size.x, 200.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 200.0)?

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings
            | imgui.ImGuiTableFlags_BordersOuterH
            | imgui.ImGuiTableFlags_SizingFixedFit
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size = f32.[-imgui.FLT_MIN, 0.0]
        yield(ctx, 2)
        // We want 200.0f not 300.0f (outer_size.x <= 0.0f -> report best-fit width)
        im_check_eq(ctx, outer_window.content_size.x, 200.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 200.0)?
        vars.window_size = f32.[50.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, outer_window.content_size.x, 50.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 200.0)?

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings
            | imgui.ImGuiTableFlags_BordersOuterH
            | imgui.ImGuiTableFlags_SizingFixedFit
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size = f32.[-30.0, 0.0]
        yield(ctx, 2)
        // We want 200.0f not 300.0f (outer_size.x <= 0.0f -> report best-fit width)
        im_check_eq(ctx, outer_window.content_size.x, 200.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 200.0 + 30.0)?
        vars.window_size = f32.[50.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, outer_window.content_size.x, 50.0 - 30.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 200.0 + 30.0)?

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings
            | imgui.ImGuiTableFlags_BordersOuterH
            | imgui.ImGuiTableFlags_SizingFixedFit
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size = f32.[100.0, 0.0]
        yield(ctx, 2)
        im_check_eq(ctx, outer_window.content_size.x, 100.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 100.0)?

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings
            | imgui.ImGuiTableFlags_BordersOuterH
            | imgui.ImGuiTableFlags_SizingFixedFit
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size = f32.[300.0, 0.0]
        yield(ctx, 2)
        im_check_eq(ctx, outer_window.content_size.x, 300.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 300.0)?
        vars.window_size = f32.[100.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, outer_window.content_size.x, 300.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.x, 300.0)?
    }

    /*
     * [2] Height, Non-Scrolling
     * FIXME-TESTS: those tests were written earlier, differently than the Width tests.... consider making them the same
     * (perhaps with a loop on Axis..)
     */
    {
        driver.log_info(ctx, "[2] Heights, Non-scrolling")

        // outer_size -FLT_MIN, button 200, window 300 -> layout 300, ideal 200
        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_Borders
        vars.item_size = f32.[100.0, 200.0]
        vars.outer_size = f32.[0.0, -imgui.FLT_MIN]
        vars.window_size = f32.[300.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 300.0)?
        im_check_eq(ctx, outer_window.content_size.y, 200.0)?
        // IM_SUSPEND_TESTFUNC();

        // outer_size -FLT_MIN, button 200, window 100 -> layout 200, ideal 200
        vars.table_flags &= ~imgui.ImGuiTableFlags_NoHostExtendY
        vars.outer_size = f32.[0.0, -imgui.FLT_MIN]
        vars.window_size = f32.[300.0, 100.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 200.0)?
        im_check_eq(ctx, outer_window.content_size.y, 200.0)?

        // w/ ImGuiTableFlags_NoHostExtendY -> layout 1, ideal 200
        vars.table_flags |= imgui.ImGuiTableFlags_NoHostExtendY
        vars.outer_size = f32.[0.0, -imgui.FLT_MIN]
        vars.window_size = f32.[300.0, 100.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 100.0)?
        im_check_eq(ctx, outer_window.content_size.y, 100.0)?
        im_check_eq(ctx, outer_window.content_size_ideal.y, 200.0)?

        // outer_size 0, button 200, window 300 -> layout 200, ideal 200
        vars.table_flags &= ~imgui.ImGuiTableFlags_NoHostExtendY
        vars.outer_size = f32.[0.0, 0.0]
        vars.window_size = f32.[300.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 200.0)?
        im_check_eq(ctx, outer_window.content_size.y, 200.0)?
        im_check_eq(ctx, outer_window.scrollbar_y, false)?

        // outer_size 0, button 200, window 100 -> layout 200, ideal 200 (scroll)
        vars.outer_size = f32.[0.0, 0.0]
        vars.window_size = f32.[300.0, 100.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 200.0)?
        im_check_eq(ctx, outer_window.content_size.y, 200.0)?
        im_check_eq(ctx, outer_window.scrollbar_y, true)?

        // outer_size 100, button 200, window 300 -> layout 200, ideal 200
        vars.outer_size = f32.[0.0, 100.0]
        vars.window_size = f32.[300.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 200.0)?
        im_check_eq(ctx, outer_window.content_size.y, 200.0)?
        im_check_eq(ctx, outer_window.scrollbar_y, false)?

        // outer_size 100, button 200, window 300, NoHostExtend -> layout 100, ideal 200
        vars.table_flags |= imgui.ImGuiTableFlags_NoHostExtendY
        vars.outer_size = f32.[0.0, 100.0]
        vars.window_size = f32.[300.0, 300.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 100.0)?
        im_check_eq(ctx, outer_window.content_size.y, 100.0)?
        im_check_eq(ctx, outer_window.scrollbar_y, false)?

        // outer_size 300, button 200, window 100 -> layout 300, ideal 300 (scroll)
        vars.table_flags |= imgui.ImGuiTableFlags_NoHostExtendY
        vars.outer_size = f32.[0.0, 300.0]
        vars.window_size = f32.[300.0, 100.0]
        yield(ctx, 2)
        im_check_eq(ctx, vars.out_table_layout_size.y, 300.0)?
        im_check_eq(ctx, outer_window.content_size.y, 300.0)?
        im_check_eq(ctx, outer_window.scrollbar_y, true)?
    }

    // Widths, Height + Scrolling
    for step in 3..=cast[i32](5) {
        axis : imgui.ImGuiAxis = if step == 3 { .X } else { .Y }
        if axis == .X {
            driver.log_info(ctx, "[3] Width + Scrolling")
        }
        else {
            driver.log_info(ctx, "[%] Height + Scrolling", step)
        }
        a :: axis_index(axis)
        b :: axis_index(other_axis(axis))

        vars.item_size[a] = 200.0
        vars.item_size[b] = 100.0

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollX
        vars.window_flags = if step == 5 {
            imgui.ImGuiWindowFlags_None
        }
        else {
            imgui.ImGuiWindowFlags_AlwaysAutoResize
        }
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size[a] = 0.0 // right/bottom align
        vars.outer_size[b] = 220.0
        yield(ctx, 3)
        im_check_eq(ctx, imgui.rect_get_size(&table.outer_rect)[a], 300.0)?
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, table_inner_window(table).content_size_ideal[a], 200.0)?
        // We want 200.0f not 300.0f (outer_size.x <= 0.0f -> report best-fit width)
        im_check_eq(ctx, outer_window.content_size[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size_ideal[a], 200.0)?
        vars.window_size[a] = 100.0
        yield(ctx, 2)
        table_reported_size_outer_scroll(ctx, table_inner_window(table), step)
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, table_inner_window(table).content_size_ideal[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size[a], 100.0)?
        im_check_eq(ctx, if axis == .X { outer_window.scrollbar_x } else { outer_window.scrollbar_y }, false)?
        im_check_eq(ctx, outer_window.content_size_ideal[a], 200.0)?
        // IM_SUSPEND_TESTFUNC();

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollX
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size[a] = -imgui.FLT_MIN // right/bottom align
        vars.outer_size[b] = 0.0
        yield(ctx, 2)
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, table_inner_window(table).content_size_ideal[a], 200.0)?
        // We want 200.0f not 300.0f (outer_size.x <= 0.0f -> report best-fit width)
        im_check_eq(ctx, outer_window.content_size[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size_ideal[a], 200.0)?
        vars.window_size[a] = 100.0
        yield(ctx, 2)
        table_reported_size_outer_scroll(ctx, table_inner_window(table), step)
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, table_inner_window(table).content_size_ideal[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size[a], 100.0)?
        im_check_eq(ctx, if axis == .X { outer_window.scrollbar_x } else { outer_window.scrollbar_y }, false)?
        im_check_eq(ctx, outer_window.content_size_ideal[a], 200.0)?
        // IM_SUSPEND_TESTFUNC();

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollX
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size[a] = 100.0
        vars.outer_size[b] = 0.0
        yield(ctx) // small item-size previously submitted, columns[0] is min-width, reported to inner window
        yield(ctx) // inner-window update to small contents width, columns[0] resize to fit, reported to inner window
        yield(ctx) // inner-window update to correct contents width
        table_reported_size_outer_scroll(ctx, table_inner_window(table), step)
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, table_inner_window(table).content_size_ideal[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size[a], 100.0)?
        im_check_eq(ctx, outer_window.content_size_ideal[a], 100.0)?
        // IM_SUSPEND_TESTFUNC();

        vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollX
        vars.window_size = f32.[300.0, 300.0]
        vars.outer_size[a] = 300.0
        vars.outer_size[b] = 0.0
        yield(ctx, 2)
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size[a], 300.0)?
        vars.window_size[a] = 100.0
        vars.window_size[b] = 300.0
        yield(ctx, 2)
        table_reported_size_outer_scroll(ctx, table_inner_window(table), step)
        im_check_eq(ctx, table_inner_window(table).content_size[a], 200.0)?
        im_check_eq(ctx, outer_window.content_size[a], 300.0)?

        if axis == .Y {
            vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollX
            vars.window_flags = imgui.ImGuiWindowFlags_None
            vars.window_size.y = 200.0
            vars.outer_size = f32.[0.0, 0.0]
            vars.item_size = f32.[0.0, 1000.0]
            yield(ctx, 2)
            im_check_eq(ctx, outer_window.content_size_ideal[a], 1000.0)?
            table_reported_size_outer_scroll(ctx, table_inner_window(table), step)
            im_check_eq(ctx, outer_window.content_size_ideal[a], 1000.0)?
        }
    }

    /*
     * #7651 "Table with ImGuiTableFlags_ScrollY does not reserve horizontal space for vertical scrollbar"
     * Puzzling that this wasn't exercised properly in other tests.
     */
    vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollY
    vars.window_flags = imgui.ImGuiWindowFlags_AlwaysAutoResize
    vars.window_size = f32.[0.0, 0.0]
    // vars.ColumnsCount = 1; // Unused, hardcoded
    vars.outer_size = f32.[0.0, 100.0]
    vars.item_size = f32.[200.0, 500.0]
    yield(ctx, 2)
    yield(ctx, 2)
    im_check_eq(ctx, outer_window.size.x, 200.0 + table_inner_window(table).scrollbar_sizes.x)?
    im_check_eq(ctx, outer_window.content_size.x, 200.0 + table_inner_window(table).scrollbar_sizes.x)?
    yield(ctx)

    // #9352
    vars.table_flags = imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_ScrollX
    vars.window_flags = imgui.ImGuiWindowFlags_None
    vars.window_size = f32.[0.0, 0.0]
    vars.outer_size = f32.[0.0, 0.0]
    vars.item_size = f32.[500.0, 500.0]
    yield(ctx, 2)

    window_resize(ctx, "", f32.[50, 50])
    window_resize(ctx, "", f32.[-1.0, 0.0]) // Auto X resize
    im_check_eq(ctx, table_inner_window(table).size.x, 500.0 + imgui.get_style(g).scrollbar_size)?
    im_check_eq(ctx, table_inner_window(table).size.y, 50.0)?

    window_resize(ctx, "", f32.[0.0, -1.0]) // Auto Y resize
    im_check_eq(ctx, table_inner_window(table).size.y, 500.0)?

    window_resize(ctx, "", f32.[-1.0, -1.0]) // Simultaneous both axis resize
    im_check_eq(ctx, table_inner_window(table).size.x, 500.0)?
    im_check_eq(ctx, table_inner_window(table).size.y, 500.0)?
    im_check_eq(ctx, outer_window.size.x, 500.0)?
    im_check_eq(ctx, outer_window.size.y, 500.0)?

    window_resize(ctx, "", f32.[50, 50])
    // Simultaneous both axis resize from a small size where scrollbar appeared
    window_resize(ctx, "", f32.[-1.0, -1.0])
    // #if IMGUI_BROKEN_TESTS: Scrollbar eval in EndTable() is wrong. (#9352)
    return .Ok
}

// [SECTION] table_reported_size_outer_clipped

/**
 * Test that scrolling table doesn't clip itself when outer window is trying measure size (#6510)
 * Test success only fully valid on first run (would need to clear table + child data)
 */
table_reported_size_outer_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_SETTINGS_TESTS_PORTED && imgui.WIDGETS_TAB_BAR_PORTED && imgui.WIDGETS_TAB_ITEM_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_reported_size_outer_clipped",
            flags = ImGuiTestFlags_NoGuiWarmUp,
            gui_func = table_reported_size_outer_clipped_gui,
            test_func = table_reported_size_outer_clipped_test,
        }
    )
}

table_reported_size_outer_clipped_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[-1.0, -1.0], .Appearing)
    if imgui.begin(g, "Test Window", null, NO_SAVED) {
        // Not strictly required but add a TabBar in the mix as it is typically a widget that might incur a delay.
        if imgui.begin_tab_bar(g, "Tabs") {
            if imgui.begin_tab_item(g, "Tab1") {
                if imgui.begin_table(
                    g,
                    "Table1",
                    4,
                    imgui.ImGuiTableFlags_ScrollY
                        | imgui.ImGuiTableFlags_NoSavedSettings
                        | imgui.ImGuiTableFlags_Resizable
                ) {
                    for n in 0..<cast[i32](4) {
                        storage : u8[16]
                        imgui.table_setup_column(g, format_into(storage, "Column%", n))
                    }
                    imgui.table_headers_row(g)
                    for n in 0..<4 * 5 {
                        if imgui.table_next_column(g) {
                            imgui.text(g, "Test Item %", n)
                        }
                    }
                    imgui.end_table(g)
                }
                window :: imgui.get_current_window(g)
                driver.log_debug(ctx, "ContentSize.x = %", window.content_size.x)
                driver.log_debug(ctx, "IdealMaxOff.x = %", window.dc.ideal_max_pos.x - window.pos.x)
                imgui.end_tab_item(g)
            }
            imgui.end_tab_bar(g)
        }
    }
    imgui.end(g)
    return .Ok
}

table_reported_size_outer_clipped_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, driver.get_id(ctx, "//Test Window/Tabs/Tab1/Table1"))
        imgui.clear_window_settings(g, "Test Window")
    }

    yield(ctx, 3)
    set_ref(ctx, "Test Window")

    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    size :: window.size
    im_check_gt(ctx, size.x, imgui.calc_text_size(g, "Column0Column1Column2Column3").x)?

    window_resize(ctx, "", f32.[-1.0, -1.0]) // Auto-resize
    im_check_eq(ctx, size, window.size)? // Check that size hasn't changed.
    return .Ok
}

// [SECTION] table_nav_layer

/** Test NavLayer in frozen cells */
table_nav_layer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_nav_layer",
            gui_func = table_nav_layer_gui,
            test_func = table_nav_layer_test,
        }
    )
}

/** table_nav_layer's cell: the nav layer frozen cells are on. */
table_nav_layer_cell :: fn(
    g : ptr[mut imgui.ImGuiContext],
    ctx_or_null : ptr[mut ImGuiTestContext]?,
    column : i32,
    line : i32
) {
    ctx :: ctx_or_null or_return void
    window :: imgui.get_current_window(g)
    layer :: cast[i32](window.dc.nav_layer_current)
    if line < 2 && window.scroll.y > 0.0 {
        im_check_no_ret(ctx, layer == 1)
    }
    else {
        im_check_no_ret(ctx, layer == 0)
    }
    imgui.text(g, "% ............", layer)
}

table_nav_layer_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.begin_table(
        g,
        "table1",
        6,
        imgui.ImGuiTableFlags_ScrollX | imgui.ImGuiTableFlags_ScrollY,
        f32.[400, imgui.get_text_line_height_with_spacing(g) * 5]
    ) {
        imgui.table_setup_scroll_freeze(g, 2, 2)
        helper_table_submit_cells_custom(g, ctx, 6, 20, table_nav_layer_cell)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_nav_layer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    inner_window :: table.inner_window or_return im_check(ctx, false)

    set_ref_window(ctx, inner_window)
    scroll_to_x(ctx, "", 0.0)
    scroll_to_y(ctx, "", 0.0)
    yield(ctx, 2)
    scroll_to_x(ctx, "", inner_window.scroll_max.x)
    scroll_to_y(ctx, "", inner_window.scroll_max.y)
    yield(ctx, 2)
    return .Ok
}

// [SECTION] table_hidden_output

/** Test rendering into hidden/clipped cells. */
table_hidden_output #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_hidden_output",
            gui_func = table_hidden_output_gui,
            test_func = table_hidden_output_test,
        }
    )
}

table_hidden_output_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[200.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        // Ensure there is no horizontal scroll cached from manual run.
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(g, "table1", 30, imgui.ImGuiTableFlags_ScrollY | imgui.ImGuiTableFlags_ScrollX) {
        window :: imgui.get_current_window(g)
        for line in 0..<40 {
            imgui.table_next_row(g)
            for column in 0..<cast[i32](30) {
                column_visible :: imgui.table_set_column_index(g, column)

                if line == 0 && column == 29 && ctx.frame_count == 2 {
                    im_check(ctx, !column_visible)? // Last column scrolled out of view.
                    /*
                     * IM_CHECK_EQ_NO_RET(window->SkipItems, true); // FIXME-TABLE: This should be set to true, still
                     * working things out.
                     */
                    im_check_no_ret(ctx, imgui.rect_get_width(&window.clip_rect) == 0)
                }

                if !column_visible {
                    // FIXME-TABLE: Actually test for this.
                    imgui.draw_list_add_circle(
                        window.draw_list,
                        imgui.get_cursor_screen_pos(g),
                        100.0,
                        imgui.IM_COL32_WHITE
                    )
                    continue
                }

                imgui.text_unformatted(g, "eek")
            }
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_hidden_output_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    yield(ctx, 2)
    return .Ok
}

// [SECTION] table_varying_columns_count

/** Test changing column count of existing table. */
table_varying_columns_count #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_varying_columns_count",
            gui_func = table_varying_columns_count_gui,
            test_func = table_varying_columns_count_test,
        },
        TableTestingVars.{}
    )
}

table_varying_columns_count_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | vars.window_flags)
    vars.columns_count = max(vars.columns_count, 1)
    _ = imgui.slider_int(g, "Count", &vars.columns_count, 1, 30)
    _ = imgui.checkbox_flags(
        g,
        "ImGuiWindowFlags_AlwaysAutoResize",
        &vars.window_flags,
        imgui.ImGuiWindowFlags_AlwaysAutoResize
    )
    _ = imgui.checkbox_flags(g, "ImGuiTableFlags_Resizable", &vars.table_flags, imgui.ImGuiTableFlags_Resizable)
    if imgui.begin_table(g, "table1", vars.columns_count, vars.table_flags) {
        helper_table_submit_cells_button_fix(g, vars.columns_count, 7)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_varying_columns_count_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TableTestingVars](ctx)
    vars.window_flags = imgui.ImGuiWindowFlags_AlwaysAutoResize
    yield(ctx)
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    column_count :: i32.[10, 15, 13, 18, 12, 20, 19]
    for count in column_count {
        vars.columns_count = count
        old_count :: table.columns_count
        w0 :: if old_count >= 2 { driver.table_column(ctx, table, 0).width_given } else { -1.0 }
        w1 :: if old_count >= 2 { driver.table_column(ctx, table, 1).width_given } else { -1.0 }
        yield(ctx)
        im_check_eq(ctx, table.columns_count, count)?
        if old_count >= 2 {
            im_check_eq(ctx, w0, driver.table_column(ctx, table, 0).width_given)?
            im_check_eq(ctx, w1, driver.table_column(ctx, table, 1).width_given)?
        }
        yield(ctx)
        if old_count >= 2 {
            im_check_eq(ctx, w0, driver.table_column(ctx, table, 0).width_given)?
            im_check_eq(ctx, w1, driver.table_column(ctx, table, 1).width_given)?
        }
    }
    return .Ok
}

// [SECTION] table_cov_misc

/** Miscellaneous */
table_cov_misc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_cov_misc",
            gui_func = table_cov_misc_gui,
            test_func = table_cov_misc_test,
        },
        TableTestingVars.{}
    )
}

table_cov_misc_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TableTestingVars](ctx)

    imgui.set_next_window_size(g, f32.[250.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(
        g,
        "table1",
        4,
        imgui.ImGuiTableFlags_ScrollX | imgui.ImGuiTableFlags_Hideable | imgui.ImGuiTableFlags_Resizable,
        f32.[0, 0],
        300.0
    ) {
        if is_first_gui_frame(ctx) {
            vars.column_flags[0] = imgui.ImGuiTableColumnFlags_WidthFixed
        }

        imgui.table_setup_column(
            g,
            "One",
            vars.column_flags[0],
            if (vars.column_flags[0] & imgui.ImGuiTableColumnFlags_WidthFixed) != 0 { 100.0 } else { 0 },
            0
        )
        imgui.table_setup_column(g, "Two", vars.column_flags[1])
        imgui.table_setup_column(g, "Three", vars.column_flags[2])
        imgui.table_setup_column(g, "", vars.column_flags[3]) // Upstream's label is NULL
        imgui.table_headers_row(g)
        helper_table_submit_cells_text(g, 4, 5)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_cov_misc_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[TableTestingVars](ctx)

    set_ref(ctx, "Test window 1")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    col0 :: driver.table_column(ctx, table, 0)
    im_check_eq(ctx, col0.width_request, 100.0)?
    im_check_eq(ctx, col0.width_given, 100.0)?

    // Test column naming.
    im_check_str_eq(ctx, imgui.table_get_column_name_table(table, 2), "Three")?
    im_check_str_eq(ctx, imgui.table_get_column_name_table(table, 3), "")?

    // Test inner_width parameter of BeginTable().
    inner_window :: table.inner_window or_return im_check(ctx, false)
    im_check(ctx, table.inner_width == 300.0)?
    // Only true when inner window is used because of ImGuiTableFlags_ScrollX
    im_check(ctx, table.inner_width == inner_window.content_size.x)?

    // Test clearing of resizable flag when no columns are resizable.
    im_check(ctx, (table.flags & imgui.ImGuiTableFlags_Resizable) != 0)?
    for i in 0..<table.columns.count {
        if i < vars.column_flags.count {
            vars.column_flags[i] |= imgui.ImGuiTableColumnFlags_NoResize
        }
    }
    yield(ctx)
    im_check(ctx, (table.flags & imgui.ImGuiTableFlags_Resizable) == 0)?

    // Test column hiding.
    driver.table_set_column_enabled(ctx, "table1", "One", false)
    /*
     * ctx->ItemClick(TableGetHeaderID(table, "One"), ImGuiMouseButton_Right);
     * ctx->SetRef("//$FOCUSED");
     * ctx->ItemUncheck("One");
     */
    im_check(ctx, col0.is_enabled == false)?
    driver.table_set_column_enabled(ctx, "table1", "One", true)
    // ctx->ItemCheck("One");
    im_check(ctx, col0.is_enabled == true)?
    return .Ok
}

// [SECTION] table_reorder

/**
 * Test column reordering and resetting to default order.
 * Test ImGuiTableFlags_ContextMenuInBody
 */
table_reorder #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.IMGUI_DRAG_AND_DROP_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_reorder",
            gui_func = table_reorder_gui,
            test_func = table_reorder_test,
        },
        TableTestingVars.{}
    )
}

table_reorder_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[250.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(g, "table1", 4, imgui.ImGuiTableFlags_Reorderable | imgui.ImGuiTableFlags_ContextMenuInBody) {
        imgui.table_setup_column(g, "One")
        imgui.table_setup_column(g, "Two")
        imgui.table_setup_column(g, "Three")
        imgui.table_setup_column(g, "Four")
        imgui.table_headers_row(g)
        helper_table_submit_cells_text(g, 4, 4)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_reorder_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test window 1")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)

    // Ensure default order is set initially.
    im_check(ctx, table.is_default_display_order)?
    for i in 0..<table.columns_count {
        im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, i), i)?
    }

    // Swap two columns.
    item_drag_and_drop_id(ctx, table_get_header_id(ctx, table, "Two"), table_get_header_id(ctx, table, "Three"))

    // Verify new order.
    im_check(ctx, !table.is_default_display_order)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 0), 0)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 1), 2)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 2), 1)?
    im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, 3), 3)?

    // Reset order using the ImGuiTableFlags_ContextMenuInBody location
    mouse_move_to_pos(ctx, imgui.rect_get_center(&table.inner_clip_rect))
    mouse_click(ctx, .Right)
    set_ref(ctx, "//$FOCUSED")
    menu_click(ctx, "###Reset/###ResetOrder")

    // Verify default order.
    im_check(ctx, table.is_default_display_order)?
    for i in 0..<table.columns_count {
        im_check_eq(ctx, driver.table_display_order_to_index(ctx, table, i), i)?
    }
    return .Ok
}

// [SECTION] table_custom_header

/** Test whether widgets in a custom table header can be clicked. */
table_custom_header #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_custom_header",
            gui_func = table_custom_header_gui,
            test_func = table_custom_header_test,
        },
        TableTestingVars.{}
    )
}

table_custom_header_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[250.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    columns_count : i32 : 1
    if imgui.begin_table(g, "table1", columns_count) {
        imgui.table_setup_column(g, "One")
        imgui.table_next_row(g, imgui.ImGuiTableRowFlags_Headers)
        _ = imgui.table_set_column_index(g, 0)
        imgui.table_header(g, imgui.table_get_column_name(g, 0))
        ret :: imgui.checkbox(g, "##checkall", &vars.bool_1)
        test_generic_item_status_query_inc(g, &vars.status, ret)
        imgui.table_next_row(g)
        helper_table_submit_cells_button_fix(g, columns_count, 1)
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_custom_header_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test window 1")
    im_check(ctx, vars.status.ret_value == 0)?
    im_check(ctx, vars.status.hovered == 0)?
    im_check(ctx, vars.status.clicked == 0)?
    item_click_id(ctx, get_id_seed(ctx, "##checkall", driver.get_id(ctx, "table1")))
    im_check(ctx, vars.status.ret_value > 0)?
    im_check(ctx, vars.status.hovered > 0)?
    im_check(ctx, vars.status.clicked > 0)?
    return .Ok
}

// [SECTION] table_scroll_on_resize

/** Test keeping columns visible after column resize. */
table_scroll_on_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_scroll_on_resize",
            gui_func = table_scroll_on_resize_gui,
            test_func = table_scroll_on_resize_test,
        },
        TableTestingVars.{}
    )
}

table_scroll_on_resize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[250.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(g, "table1", 3, imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_ScrollX) {
        imgui.table_setup_column(g, "One")
        imgui.table_setup_column(g, "Two")
        imgui.table_setup_column(g, "Three")
        imgui.table_headers_row(g)
        imgui.table_next_row(g)
        for column_n in 0..<imgui.table_get_column_count(g) {
            _ = imgui.table_set_column_index(g, column_n)
            storage : u8[16]
            _ = imgui.button(g, format_into(storage, "%", column_n))
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_scroll_on_resize_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test window 1")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    resize_id :: imgui.table_get_column_resize_id(table, 0, 0)

    // Left to right, verify that column is still fully visible at the end of resize
    item_drag_with_delta_id(ctx, resize_id, f32.[imgui.rect_get_width(&window.inner_rect) * 2.0, 0.0])
    info := item_info(ctx, "table1/0")
    im_check(ctx, info.id != 0)?
    im_check(
        ctx,
        window.clip_rect.min.x <= driver.table_column(ctx, table, 0).clip_rect.min.x
            && window.clip_rect.max.x >= driver.table_column(ctx, table, 0).clip_rect.max.x
    )?

    // Right to left, verify that column is still fully visible at the end of resize
    item_drag_with_delta_id(ctx, resize_id, f32.[-imgui.rect_get_width(&window.inner_rect) * 2.0, 0.0])
    info = item_info(ctx, "table1/0")
    im_check(ctx, info.id != 0)?
    im_check(
        ctx,
        window.clip_rect.min.x <= driver.table_column(ctx, table, 0).clip_rect.min.x
            && window.clip_rect.max.x >= driver.table_column(ctx, table, 0).clip_rect.max.x
    )?
    return .Ok
}

// [SECTION] table_nested

/** Test nested/recursing tables. Also effectively stress nested child windows. */
table_nested #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test(t, ImGuiTest.{category = "table", name = "table_nested", gui_func = table_nested_gui})
}

table_nested_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    vars :: &ctx.generic_vars
    if vars.int_1 == 0 {
        vars.int_1 = 16
    }
    _ = imgui.slider_int(g, "Levels", &vars.int_1, 1, 30)
    table_beginned_into := 0
    for n in 0..<vars.int_1 {
        column_count :: 3
        flags := imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_SizingStretchSame
        if (n & 1) != 0 {
            flags |= imgui.ImGuiTableFlags_ScrollX
        }
        else if (n & 2) != 0 {
            flags |= imgui.ImGuiTableFlags_ScrollY
        }
        outer_size :: f32.[800.0 - cast[f32](n) * 16.0, 800.0 - cast[f32](n) * 16.0]
        storage : u8[32]
        if imgui.begin_table(g, format_into(storage, "table %", n), column_count, flags, outer_size) {
            table_beginned_into += 1
            imgui.table_setup_column(g, format_into(storage, "head %", n))
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, 20.0) // Upstream's label is NULL
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, 20.0)
            imgui.table_headers_row(g)
            if n + 1 < vars.int_1 {
                imgui.table_next_row(g)
                _ = imgui.table_next_column(g)
            }
        }
        else {
            break
        }
    }
    for n in 0..<table_beginned_into {
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_hidden_columns

/** Test LastItemId and LastItemStatusFlags being unset in hidden columns. */
table_hidden_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_hidden_columns",
            gui_func = table_hidden_columns_gui,
            test_func = table_hidden_columns_test,
        }
    )
}

table_hidden_columns_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[250.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)

    if is_first_gui_frame(ctx) {
        table_discard_instance_and_settings(g, imgui.get_id(g, "table1"))
    }

    if imgui.begin_table(g, "table1", 2, imgui.ImGuiTableFlags_Hideable) {
        imgui.table_setup_column(g, "One")
        imgui.table_setup_column(g, "Two", imgui.ImGuiTableColumnFlags_DefaultHide)
        imgui.table_headers_row(g)
        for column_n in 0..<2 {
            _ = imgui.table_next_column(g)
            im_check_eq(ctx, g.last_item_data.id, 0)?
            im_check_eq(ctx, g.last_item_data.status_flags, 0)?

            storage : u8[16]
            _ = imgui.button(g, format_into(storage, "%", column_n))
            if column_n == 0 {
                // Visible column
                im_check_eq(ctx, g.last_item_data.id, imgui.get_id(g, "0"))?
                if imgui.is_item_hovered(g) {
                    im_check(ctx, (g.last_item_data.status_flags & imgui.ImGuiItemStatusFlags_HoveredRect) != 0)?
                }
            }

            if column_n == 1 {
                // Hidden column
                im_check_eq(ctx, g.last_item_data.id, 0)?
                im_check_eq(ctx, g.last_item_data.status_flags, 0)?
            }
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_hidden_columns_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test window 1")
    mouse_move(ctx, "table1/0") // Ensure LastItemStatusFlags has _HoveredRect flag.
    yield(ctx, 2) // Do one more frame so tests in GuiFunc can run.
    return .Ok
}

// [SECTION] table_sameline_between_columns

/** Test SameLine() between columns */
table_sameline_between_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_sameline_between_columns",
            gui_func = table_sameline_between_columns_gui,
        }
    )
}

table_sameline_between_columns_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    imgui.text(g, "Hello")

    if imgui.begin_table(g, "columns1", 3, imgui.ImGuiTableFlags_Borders) {
        _ = imgui.table_next_column(g)

        // Test that SameLine(0, 0) doesn't alter position (even in first column)
        p1 := imgui.get_cursor_screen_pos(g)
        imgui.same_line(g, 0.0, 0.0)
        im_check_eq(ctx, p1.x, imgui.get_cursor_screen_pos(g).x)?
        im_check_eq(ctx, p1.y, imgui.get_cursor_screen_pos(g).y)?
        imgui.dummy(g, f32.[32, 32])

        _ = imgui.table_next_column(g)
        im_check_eq(ctx, imgui.get_cursor_screen_pos(g).y, p1.y)? // Verify we start same height as before
        imgui.text(g, "Test")
        // Line height not automatically shared
        im_check_eq(ctx, imgui.get_cursor_screen_pos(g).y, p1.y + imgui.get_text_line_height_with_spacing(g))?

        // Test that SameLine() pulls line pos and height from before.
        imgui.table_next_row(g)
        _ = imgui.table_next_column(g)
        p0 :: imgui.get_cursor_screen_pos(g)
        imgui.dummy(g, f32.[4.0, 4.0])
        p1 = imgui.get_cursor_screen_pos(g)
        imgui.dummy(g, f32.[32, 32])

        _ = imgui.table_next_column(g)
        im_check_eq(ctx, imgui.get_cursor_screen_pos(g).y, p0.y)?
        imgui.same_line(g, 0.0, 0.0)
        im_check_eq(ctx, imgui.get_cursor_screen_pos(g).y, p1.y)?
        imgui.text(g, "Test")
        // Line height shared
        im_check_eq(ctx, imgui.get_cursor_screen_pos(g).y, p1.y + 32 + imgui.get_style(g).item_spacing.y)?

        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] table_sameline_before_nextrow

/** Test SameLine() before a row change */
table_sameline_before_nextrow #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED && imgui.WIDGETS_TREE_NODE_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_sameline_before_nextrow",
            gui_func = table_sameline_before_nextrow_gui,
        }
    )
}

table_sameline_before_nextrow_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.push_style_var(g, .FramePadding, f32.[0, 0])
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    imgui.text(g, "Hello")

    if imgui.begin_table(g, "columns1", 3) {
        {
            _ = imgui.table_next_column(g)
            _ = imgui.collapsing_header(g, "AAAA")
            imgui.same_line(g)
            imgui.text(g, "*1")
            _ = imgui.table_next_column(g)
            imgui.text(g, "BBBB")
            _ = imgui.table_next_column(g)
            imgui.text(g, "CCCC\nTwoLines\nThreeLines")
        }

        {
            _ = imgui.table_next_column(g)
            _ = imgui.collapsing_header(g, "AAAA2")
            p1 :: imgui.get_item_rect_min(g)
            imgui.same_line(g)
            imgui.text(g, "*2")
            p2 :: imgui.get_item_rect_min(g)
            im_check_eq(ctx, p1.y, p2.y)?
            _ = imgui.table_next_column(g)
            imgui.text(g, "BBBB2")
            _ = imgui.table_next_column(g)
            imgui.text(g, "CCCC2\nTwoLines\nThreeLines")
            imgui.same_line(g) // <---- Note the extraneous SameLine here
        }

        {
            _ = imgui.table_next_column(g)
            _ = imgui.collapsing_header(g, "AAAA3")
            p1 :: imgui.get_item_rect_min(g)
            imgui.same_line(g)
            imgui.text(g, "*3")
            p2 :: imgui.get_item_rect_min(g)
            im_check_eq(ctx, p1.y, p2.y)? // On 2022/07/18 we fixed previous row SameLine() leaking into this
            _ = imgui.table_next_column(g)
            imgui.text(g, "BBBB3")
            _ = imgui.table_next_column(g)
            imgui.text(g, "CCCC3\nTwoLines\nThreeLines")
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    imgui.pop_style_var(g)
    return .Ok
}

// [SECTION] table_hovered_column

/** Test status of ImGuiTableColumnFlags_IsHovered */
table_hovered_column #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_hovered_column",
            gui_func = table_hovered_column_gui,
            test_func = table_hovered_column_test,
        }
    )
}

table_hovered_column_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    imgui.text(g, "Hello")

    /*
     * #if !IMGUI_BROKEN_TESTS
     * Enlarge window so all columns are visible: TestEngine doesn't know how to resize column yet
     */
    imgui.dummy(g, f32.[500, 0.0])

    if imgui.begin_table(
        g,
        "table",
        3,
        imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_SizingStretchSame
    ) {
        for row in 0..<cast[i32](5) {
            imgui.table_next_row(g)
            imgui.push_id_int(g, row)

            _ = imgui.table_set_column_index(g, 0)
            _ = imgui.selectable(
                g,
                "##selectable",
                false,
                imgui.ImGuiSelectableFlags_SpanAllColumns | imgui.ImGuiSelectableFlags_AllowOverlap
            )
            imgui.same_line(g, 0.0, 0.0)
            _ = imgui.button(g, "Col0")
            if (imgui.table_get_column_flags(g, -1) & imgui.ImGuiTableColumnFlags_IsHovered) != 0 {
                imgui.same_line(g)
                imgui.text(g, "Hovered")
            }

            _ = imgui.table_set_column_index(g, 1)
            _ = imgui.button(g, "Col1")
            imgui.same_line(g)
            imgui.text(g, "%", vars.int_array[row])
            if (imgui.table_get_column_flags(g, -1) & imgui.ImGuiTableColumnFlags_IsHovered) != 0 {
                imgui.same_line(g)
                if imgui.arrow_button(g, "<", .Left) {
                    vars.int_array[row] -= 1
                }
                imgui.same_line(g)
                if imgui.arrow_button(g, ">", .Right) {
                    vars.int_array[row] += 1
                }
            }

            _ = imgui.table_set_column_index(g, 2)
            if (imgui.table_get_column_flags(g, -1) & imgui.ImGuiTableColumnFlags_IsHovered) != 0 {
                imgui.text(g, "Hovered")
            }

            imgui.pop_id(g)
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

table_hovered_column_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table")) or_return im_check(ctx, false)

    // FIXME-TESTS: tests could be on actual on public ImGui::TableGetHoveredColumn()
    mouse_move(ctx, "table/$$1/Col0")
    im_check(ctx, table.hovered_column_body == 0)?

    mouse_move(ctx, "table/$$1/Col1")
    im_check(ctx, table.hovered_column_body == 1)?
    mouse_move(ctx, "table/$$1/<")
    im_check(ctx, table.hovered_column_body == 1)?
    im_check(ctx, vars.int_array[1] == 0)?
    item_click(ctx, "table/$$1/<")
    im_check(ctx, table.hovered_column_body == 1)?
    im_check(ctx, vars.int_array[1] == -1)?
    item_click(ctx, "table/$$1/>")
    item_click(ctx, "table/$$1/>")
    im_check(ctx, table.hovered_column_body == 1)?
    im_check(ctx, vars.int_array[1] == 1)?
    return .Ok
}

// [SECTION] table_hovered_row

/** Basic test for TableGetHoveredRow() (#7350) */
table_hovered_row #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TABLE_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "table",
            name = "table_hovered_row",
            gui_func = table_hovered_row_gui,
            test_func = table_hovered_row_test,
        }
    )
}

table_hovered_row_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    // Make window smaller than line count to ensure scrolling
    imgui.set_next_window_size(g, f32.[0.0, imgui.get_frame_height_with_spacing(g) * 10])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.begin_table(
        g,
        "table1",
        3,
        imgui.ImGuiTableFlags_ScrollY | imgui.ImGuiTableFlags_RowBg | imgui.ImGuiTableFlags_BordersV,
        f32.[0.0, -imgui.get_text_line_height_with_spacing(g)]
    ) {
        imgui.table_setup_scroll_freeze(g, 0, 1)
        for n in 0..<cast[i32](3) {
            storage : u8[32]
            imgui.table_setup_column(g, format_into(storage, "Column%", n))
        }
        imgui.table_headers_row(g)
        helper_table_submit_cells_button_fix(g, 3, 30)
        vars.int_1 = imgui.table_get_hovered_row(g)
        vars.int_2 = imgui.table_get_hovered_column(g)
        imgui.end_table(g)
    }
    imgui.text(g, "Hovered row %, column %", vars.int_1, vars.int_2)
    imgui.end(g)
    return .Ok
}

table_hovered_row_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    table :: imgui.table_find_by_id(ctx.ui_context, driver.get_id(ctx, "table1")) or_return im_check(ctx, false)
    // table1/$$0/Column0 as TableHeadersRow() does a PushID(int)
    mouse_move_id(ctx, table_get_header_id(ctx, table, "Column0"))
    im_check_eq(ctx, vars.int_1, 0)?
    mouse_move_id(ctx, table_get_header_id(ctx, table, "Column2")) // table1/$$1/Column2 as "
    im_check_eq(ctx, vars.int_1, 0)?
    mouse_move(ctx, "table1/0,0")
    im_check_eq(ctx, vars.int_1, 1)?
    mouse_move(ctx, "table1/1,0")
    im_check_eq(ctx, vars.int_1, 2)?
    inner_window :: table.inner_window or_return im_check(ctx, false)
    scroll_to_bottom_id(ctx, inner_window.id)
    mouse_move_id(ctx, table_get_header_id(ctx, table, "Column0"))
    im_check_eq(ctx, vars.int_1, 0)? // At this point your frozen row is overlapping some other row
    return .Ok
}

// [SECTION] columns_draw_calls

/** Test number of draw calls used by columns */
columns_draw_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, COLUMNS_TESTS_PORTED)?
    return run_test(t, ImGuiTest.{category = "columns", name = "columns_draw_calls", gui_func = columns_draw_calls_gui})
}

columns_draw_calls_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size_constraints(g, f32.[50, 0], f32.[imgui.FLT_MAX, imgui.FLT_MAX])
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    imgui.text(g, "Hello")
    draw_list :: imgui.get_window_draw_list(g)

    // Test: Single column don't consume draw call.
    cmd_count := draw_list.cmd_buffer.count
    imgui.begin_columns(g, "columns1", 1, 0)
    imgui.text(g, "AAAA")
    imgui.next_column(g)
    imgui.text(g, "BBBB")
    imgui.next_column(g)
    imgui.end_columns(g)
    imgui.text(g, "Hello")
    im_check_eq(ctx, draw_list.cmd_buffer.count, cmd_count + 0)?

    // Test: Multi-column consume 1 draw call per column + 1 due to conservative overlap expectation (FIXME)
    imgui.begin_columns(g, "columns3", 3, 0)
    imgui.text(g, "AAAA")
    imgui.next_column(g)
    imgui.text(g, "BBBB")
    imgui.next_column(g)
    imgui.text(g, "CCCC")
    imgui.next_column(g)
    imgui.end_columns(g)
    imgui.text(g, "Hello")
    im_check(ctx, draw_list.cmd_buffer.count == cmd_count || draw_list.cmd_buffer.count == cmd_count + 3 + 1)?

    // Test: Unused column don't consume a draw call
    cmd_count = draw_list.cmd_buffer.count
    imgui.begin_columns(g, "columns3", 3, 0)
    imgui.text(g, "AAAA")
    imgui.next_column(g)
    imgui.text(g, "BBBB")
    imgui.next_column(g) // Leave one column empty
    imgui.end_columns(g)
    imgui.text(g, "Hello")
    im_check(ctx, draw_list.cmd_buffer.count == cmd_count || draw_list.cmd_buffer.count == cmd_count + 2 + 1)?

    // Test: Separators in columns don't consume a draw call
    cmd_count = draw_list.cmd_buffer.count
    imgui.begin_columns(g, "columns3", 3, 0)
    imgui.text(g, "AAAA")
    imgui.next_column(g)
    imgui.text(g, "BBBB")
    imgui.next_column(g)
    imgui.text(g, "CCCC")
    imgui.next_column(g)
    imgui.separator(g)
    imgui.text(g, "1111")
    imgui.next_column(g)
    imgui.text(g, "2222")
    imgui.next_column(g)
    imgui.text(g, "3333")
    imgui.next_column(g)
    imgui.end_columns(g)
    imgui.text(g, "Hello")
    im_check(ctx, draw_list.cmd_buffer.count == cmd_count || draw_list.cmd_buffer.count == cmd_count + 3 + 1)?

    // Test: Selectables in columns don't consume a draw call
    cmd_count = draw_list.cmd_buffer.count
    imgui.begin_columns(g, "columns3", 3, 0)
    _ = imgui.selectable(g, "AAAA", true, imgui.ImGuiSelectableFlags_SpanAllColumns)
    imgui.next_column(g)
    imgui.text(g, "BBBB")
    imgui.next_column(g)
    imgui.text(g, "CCCC")
    imgui.next_column(g)
    _ = imgui.selectable(g, "1111", true, imgui.ImGuiSelectableFlags_SpanAllColumns)
    imgui.next_column(g)
    imgui.text(g, "2222")
    imgui.next_column(g)
    imgui.text(g, "3333")
    imgui.next_column(g)
    imgui.end_columns(g)
    imgui.text(g, "Hello")
    im_check(ctx, draw_list.cmd_buffer.count == cmd_count || draw_list.cmd_buffer.count == cmd_count + 3 + 1)?

    imgui.end(g)
    return .Ok
}

// [SECTION] columns_functions_without_columns

/** Test behavior of some Column functions without Columns/BeginColumns. */
columns_functions_without_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, COLUMNS_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "columns",
            name = "columns_functions_without_columns",
            test_func = columns_functions_without_columns_test,
        }
    )
}

columns_functions_without_columns_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    im_check_eq(ctx, imgui.get_columns_count(g), 1)?
    im_check_eq(ctx, imgui.get_column_offset(g), 0.0)?
    im_check_eq(ctx, imgui.get_column_width(g), imgui.get_content_region_avail(g).x)?
    im_check_eq(ctx, imgui.get_column_index(g), 0)?
    imgui.end(g)
    return .Ok
}

// [SECTION] columns_cov_legacy_columns

/** columns_cov_legacy_columns's variables. */
ColumnsTestingVars :: struct {
    flags : imgui.ImGuiOldColumnFlags = 0,
    count : i32 = 0,
    columns_id : imgui.ImGuiID,
}

/** Test column reordering and resetting to default order. */
columns_cov_legacy_columns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, COLUMNS_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "columns",
            name = "columns_cov_legacy_columns",
            gui_func = columns_cov_legacy_columns_gui,
            test_func = columns_cov_legacy_columns_test,
        },
        ColumnsTestingVars.{}
    )
}

columns_cov_legacy_columns_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ColumnsTestingVars](ctx)

    imgui.set_next_window_size(g, f32.[300.0, 100.0], .Appearing)
    _ = imgui.begin(g, "Test window", null, NO_SAVED)
    vars.columns_id = imgui.get_columns_id(g, "Legacy Columns", 5)
    imgui.begin_columns(g, "Legacy Columns", 5, vars.flags)

    // Flex column offset/width functions.
    vars.count += 1
    if vars.count == 1 {
        for i in 0..<cast[i32](5) {
            imgui.set_column_width(g, i, 50.0)
        }
    }
    else if vars.count == 3 {
        for i in 0..<5 {
            im_check_eq(ctx, imgui.get_column_width(g, 0), 50.0)?
        }
    }

    for i in 0..<5 {
        storage : u8[16]
        _ = imgui.button(g, format_into(storage, "Button %", i))
        imgui.next_column(g)
    }

    imgui.end_columns(g)
    imgui.end(g)
    return .Ok
}

/** columns->Columns[n].ClipRect.GetWidth(); a failure recorded (and 0 given) out of range. */
old_column_clip_width :: fn(ctx : ptr[mut ImGuiTestContext], columns : ptr[imgui.ImGuiOldColumns], n : usize) -> f32 {
    if n < columns.columns.count {
        return imgui.rect_get_width(&columns.columns[n].clip_rect)
    }
    driver.report(ctx, "columns->Columns[]: no column of that index", ImGuiTestOpFlags_None)
    return 0.0
}

columns_cov_legacy_columns_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ColumnsTestingVars](ctx)

    set_ref(ctx, "Test window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    columns :: imgui.find_or_create_columns(window, vars.columns_id)

    vars.flags = imgui.ImGuiOldColumnFlags_None
    vars.count = -1
    yield(ctx, 5) // Run tests in GuiFunc.
    w0 := old_column_clip_width(ctx, columns, 0)
    w1 := old_column_clip_width(ctx, columns, 1)
    item_drag_with_delta_id(ctx, columns.id + 1, f32.[10.0, 0.0]) // Resizing
    im_check_eq(ctx, old_column_clip_width(ctx, columns, 0), w0 + 10.0)?
    im_check_eq(ctx, old_column_clip_width(ctx, columns, 1), w1)?

    vars.flags = imgui.ImGuiOldColumnFlags_NoPreserveWidths
    vars.count = -1
    yield(ctx, 5) // Run tests in GuiFunc.
    w0 = old_column_clip_width(ctx, columns, 0)
    w1 = old_column_clip_width(ctx, columns, 1)
    item_drag_with_delta_id(ctx, columns.id + 1, f32.[10.0, 0.0]) // Resizing
    im_check_eq(ctx, old_column_clip_width(ctx, columns, 0), w0 + 10.0)?
    im_check_eq(ctx, old_column_clip_width(ctx, columns, 1), w1 - 10.0)?
    return .Ok
}

// [SECTION] columns_sameline_before_nextrow

/** Test SameLine() before a row change */
columns_sameline_before_nextrow #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, COLUMNS_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "columns",
            name = "columns_sameline_before_nextrow",
            gui_func = columns_sameline_before_nextrow_gui,
        }
    )
}

columns_sameline_before_nextrow_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.push_style_var(g, .FramePadding, f32.[0, 0])
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    imgui.text(g, "Hello")

    imgui.begin_columns(g, "columns1", 3, 0)

    {
        _ = imgui.collapsing_header(g, "AAAA")
        imgui.same_line(g)
        imgui.text(g, "*1")
        imgui.next_column(g)
        imgui.text(g, "BBBB")
        imgui.next_column(g)
        imgui.text(g, "CCCC\nTwoLines\nThreeLines")
    }
    imgui.next_column(g)

    {
        _ = imgui.collapsing_header(g, "AAAA2")
        p1 :: imgui.get_item_rect_min(g)
        imgui.same_line(g)
        imgui.text(g, "*2")
        p2 :: imgui.get_item_rect_min(g)
        im_check_eq(ctx, p1.y, p2.y)?
        imgui.next_column(g)
        imgui.text(g, "BBBB2")
        imgui.next_column(g)
        imgui.text(g, "CCCC2\nTwoLines\nThreeLines")
        imgui.same_line(g) // <---- Note the extraneous SameLine here
    }
    imgui.next_column(g)

    /*
     * Note: Y Position will look wrong here: this was always the case with Columns:
     * - they never used CursorMaxPos.y, only the current CursorPos.y value during cell change, so this is not a new
     *   bug.
     */

    {
        _ = imgui.collapsing_header(g, "AAAA3")
        p1 :: imgui.get_item_rect_min(g)
        imgui.same_line(g)
        imgui.text(g, "*3")
        p2 :: imgui.get_item_rect_min(g)
        im_check_eq(ctx, p1.y, p2.y)? // On 2022/07/18 we fixed previous row SameLine() leaking into this
        imgui.next_column(g)
        imgui.text(g, "BBBB3")
        imgui.next_column(g)
        imgui.text(g, "CCCC3\nTwoLines\nThreeLines")
    }
    imgui.next_column(g)

    imgui.end_columns(g)
    imgui.end(g)
    imgui.pop_style_var(g)
    return .Ok
}

// [END]
