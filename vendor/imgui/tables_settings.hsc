package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Settings (.ini data).
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_SETTINGS_PORTED :: true

// [SECTION] Tables: Settings (.ini data)

/*
 * FIXME: The binding/finding/creating flow is too confusing.
 *
 * - TableSettingsInit() [Internal]
 * - TableSettingsCalcChunkSize() [Internal]
 * - TableSettingsCreate() [Internal]
 * - TableSettingsFindByID() [Internal]
 * - TableGetBoundSettings() [Internal]
 * - TableResetSettings()
 * - TableSaveSettings() [Internal]
 * - TableLoadSettings() [Internal]
 * - TableLoadSettingsForColumns() [Internal]
 * - TableSettingsHandler_ClearAll() [Internal]
 * - TableSettingsHandler_ApplyAll() [Internal]
 * - TableSettingsHandler_ReadOpen() [Internal]
 * - TableSettingsHandler_ReadLine() [Internal]
 * - TableSettingsHandler_WriteAll() [Internal]
 * - TableSettingsInstallHandler() [Internal]
 *
 * [Init] 1: TableSettingsHandler_ReadXXXX()   Load and parse .ini file into TableSettings.
 * [Main] 2: TableLoadSettings()               When table is created, bind Table to TableSettings, serialize
 *                                             TableSettings data into Table.
 * [Main] 3: TableSaveSettings()               When table properties are modified, serialize Table data into bound or
 *                                             new TableSettings, mark .ini as dirty.
 * [Main] 4: TableSettingsHandler_WriteAll()   When .ini file is dirty (which can come from other sources), save
 *                                             TableSettings into .ini file.
 */

/**
 * Clear and initialize empty settings instance
 *
 * @param settings A chunk of g.settings_tables with room for columns_count_max column settings after it.
 * @param columns_count The columns it holds, at most columns_count_max.
 */
table_settings_init :: fn(
    settings : ptr[mut ImGuiTableSettings],
    id : ImGuiID,
    columns_count : i32,
    columns_count_max : i32
) {
    settings^ = ImGuiTableSettings.{}
    // The view reads columns_count_max, which is set first
    settings.columns_count_max = cast[ImGuiTableColumnIdx](columns_count_max)
    for &settings_column in table_settings_get_column_settings(settings) {
        settings_column^ = ImGuiTableColumnSettings.{}
    }
    settings.id = id
    settings.columns_count = cast[ImGuiTableColumnIdx](columns_count)
    settings.columns_count_max = cast[ImGuiTableColumnIdx](columns_count_max)
    settings.want_apply = true
}

/**
 * @return The bytes a table's settings of columns_count columns take in g.settings_tables, without the chunk's size.
 */
table_settings_calc_chunk_size :: fn(columns_count : i32) -> usize {
    return size_of(ImGuiTableSettings) + cast[usize](columns_count) * size_of(ImGuiTableColumnSettings)
}

/**
 * @param id The table's ID.
 * @param columns_count From 1 to below IMGUI_TABLE_MAX_COLUMNS.
 * @return The new settings, in g.settings_tables (an old one of the ID recycled when it has room): good until it next
 *     grows or is compacted.
 */
table_settings_create :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    columns_count : i32
) -> ptr[mut ImGuiTableSettings] {
    match table_settings_find_by_id(g, id) {
        case Some(settings) => {
            if cast[i32](settings.columns_count_max) >= columns_count {
                // Recycle
                table_settings_init(settings, id, columns_count, cast[i32](settings.columns_count_max))
                return settings
            }
            // Invalidate storage, we won't fit because of a count change
            settings.id = 0
        }
        case None => {}
    }
    settings :: chunk_stream_alloc_chunk(&g.settings_tables, table_settings_calc_chunk_size(columns_count))
    table_settings_init(settings, id, columns_count, columns_count)
    return settings
}

/**
 * Find existing settings
 *
 * @return The settings of that ID, in g.settings_tables: good until it next grows or is compacted; null if none.
 */
table_settings_find_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiTableSettings]? {
    // FIXME-OPT: Might want to store a lookup map for this?
    settings := chunk_stream_begin(&g.settings_tables)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        if it.id == id {
            return it
        }
        settings = chunk_stream_next_chunk(&g.settings_tables, it)
    }
    return null
}

/**
 * Get settings for a given table, NULL if none
 *
 * @return Its settings, in g.settings_tables: good until it next grows or is compacted.
 */
table_get_bound_settings :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) -> ptr[mut ImGuiTableSettings]? {
    if table.settings_offset == -1 {
        return null
    }
    settings :: chunk_stream_ptr_from_offset(&g.settings_tables, table.settings_offset)
    assert(settings.id == table.id, "TableGetBoundSettings: the bound settings are another table's")
    return settings
}

/** Restore initial state of table (with or without saved settings) */
table_reset_settings :: fn(table : ptr[mut ImGuiTable]) {
    table.is_initializing = true
    table.is_settings_dirty = true
    table.is_reset_all_request = false
    // Don't reload from ini
    table.is_settings_request_load = false
    // Mark as nothing loaded so our initialized data becomes authoritative
    table.settings_loaded_flags = ImGuiTableFlags_None
}

/** Writes a table's columns into its settings, binding or creating them, and marks the .ini data dirty. */
table_save_settings :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    table.is_settings_dirty = false
    if (table.flags & ImGuiTableFlags_NoSavedSettings) != 0 {
        return void
    }

    // Bind or create settings data
    settings_or_null := table_get_bound_settings(g, table)
    match settings_or_null {
        case Some(bound) => {
            if table.columns_count > cast[i32](bound.columns_count_max) {
                // Invalidate storage, we won't fit because of a count change
                bound.id = 0
                settings_or_null = null
            }
        }
        case None => {}
    }
    settings :: settings_or_null or_else compute[ptr[mut ImGuiTableSettings]] {
            created :: table_settings_create(g, table.id, table.columns_count)
            table.settings_offset = chunk_stream_offset_from_ptr(&g.settings_tables, created)
            give created
        }
    settings.columns_count = cast[ImGuiTableColumnIdx](table.columns_count)
    settings.last_used_date = g.session_date

    // Serialize ImGuiTable/ImGuiTableColumn into ImGuiTableSettings/ImGuiTableColumnSettings
    assert(settings.id == table.id, "TableSaveSettings: the settings are another table's")
    assert(
        cast[i32](settings.columns_count) == table.columns_count
            && settings.columns_count_max >= settings.columns_count,
        "TableSaveSettings: settings of another columns count"
    )
    column_settings_all :: table_settings_get_column_settings(settings)

    save_ref_scale := false
    settings.save_flags = ImGuiTableFlags_None
    for n in 0..<table.columns_count {
        column :: table_column(table, n)
        // Bounds: the settings hold columns_count_max columns, at least the table's, as asserted above
        if cast[usize](n) >= column_settings_all.count {
            break
        }
        column_settings :: &column_settings_all[cast[usize](n)]
        width_or_weight :: if (column.flags & ImGuiTableColumnFlags_WidthStretch) != 0 {
            column.stretch_weight
        }
        else {
            column.width_request
        }
        column_settings.id = column.id
        column_settings.width_or_weight = width_or_weight
        column_settings.index = cast[ImGuiTableColumnIdx](n)
        column_settings.display_order = column.display_order
        column_settings.sort_order = column.sort_order
        column_settings.sort_direction = column.sort_direction
        column_settings.is_enabled = if column.is_user_enabled { 1 } else { 0 }
        column_settings.is_stretch = if (column.flags & ImGuiTableColumnFlags_WidthStretch) != 0 { 1 } else { 0 }
        if (column.flags & ImGuiTableColumnFlags_WidthStretch) == 0 {
            save_ref_scale = true
        }

        /*
         * We skip saving some data in the .ini file when they are unnecessary to restore our state.
         * Note that fixed width where initial width was derived from auto-fit will always be saved as
         * InitStretchWeightOrWidth will be 0.0f.
         * FIXME-TABLE: We don't have logic to easily compare SortOrder to DefaultSortOrder yet so it's always saved
         * when present.
         */
        if width_or_weight != column.init_stretch_weight_or_width {
            settings.save_flags |= ImGuiTableFlags_Resizable
        }
        if cast[i32](column.display_order) != n {
            settings.save_flags |= ImGuiTableFlags_Reorderable
        }
        if column.sort_order != -1 {
            // Because SortOrder saving itself is gated, make sure every column is saved (#9519)
            settings.save_flags |= ImGuiTableFlags_Sortable | ImGuiTableFlags_Reorderable
        }
        if column.is_user_enabled != ((column.flags & ImGuiTableColumnFlags_DefaultHide) == 0) {
            settings.save_flags |= ImGuiTableFlags_Hideable
        }
    }
    settings.save_flags &= table.flags
    settings.ref_scale = if save_ref_scale { table.ref_scale } else { 0.0 }

    mark_ini_settings_dirty_none(g)
}

/** Binds a table to its settings, if it has any, and reads their flags and scale; its columns load in its layout. */
table_load_settings :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    if (table.flags & ImGuiTableFlags_NoSavedSettings) != 0 {
        // Done
        table.is_settings_request_load = false
        return void
    }

    // Bind settings
    settings : ptr[mut ImGuiTableSettings] = ---
    if table.settings_offset == -1 {
        settings = table_settings_find_by_id(g, table.id) or_return void
        // Allow settings if columns count changed. We could otherwise decide to return...
        if cast[i32](settings.columns_count) != table.columns_count {
            table.is_settings_dirty = true
        }
        table.settings_offset = chunk_stream_offset_from_ptr(&g.settings_tables, settings)
    }
    else {
        settings = table_get_bound_settings(g, table) or_else intrinsics.trap()
    }

    table.settings_loaded_flags = settings.save_flags
    table.ref_scale = settings.ref_scale
    settings.last_used_date = g.session_date
    // TableUpdateLayout() will then call TableLoadSettingsForColumns() to apply the data.
}

/** NB: This was written to be similar to the logic in TableReconcileColumns(). */
table_load_settings_for_columns :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    for &column in table.columns {
        column.is_loaded_settings = false
    }
    settings :: table_get_bound_settings(g, table) or_return void

    // We handle above in code above.
    table.settings_loaded_flags |= ImGuiTableFlags_Reorderable

    // Serialize ImGuiTableSettings/ImGuiTableColumnSettings into ImGuiTable/ImGuiTableColumn
    column_settings :: table_settings_get_column_settings(settings)
    settings_columns_count :: min(cast[usize](max(settings.columns_count, 0)), column_settings.count)

    // Fast path
    matches : usize = 0
    for n in 0..<table.columns_count {
        at :: cast[usize](n)
        if at >= settings_columns_count || column_settings[at].id != table_column(table, n).id {
            break
        }
        table_load_settings_for_column(table_column(table, n), &column_settings[at], settings.save_flags)
        matches += 1
    }
    if matches == settings_columns_count {
        return void
    }
    // Small optimization
    settings_start_n :: matches
    for n in settings_start_n..<settings_columns_count {
        column_settings[n].is_loaded = false
    }

    // Find matches for named columns
    for &column in table.columns {
        if column.id != 0 && !column.is_loaded_settings {
            for n in settings_start_n..<settings_columns_count {
                if column_settings[n].id == column.id && !column_settings[n].is_loaded {
                    table_load_settings_for_column(column, &column_settings[n], settings.save_flags)
                    matches += 1
                    break
                }
            }
        }
    }

    // Remaining entries are matched sequentially
    dst_idx : i32 = 0
    for n in settings_start_n..<settings_columns_count {
        if !column_settings[n].is_loaded {
            loop {
                dst_idx += 1
            }
            while dst_idx < table.columns_count && table_column(table, dst_idx).is_loaded_settings
            if dst_idx >= table.columns_count {
                break
            }
            table_load_settings_for_column(table_column(table, dst_idx), &column_settings[n], settings.save_flags)
            dst_idx += 1
        }
    }
}

/**
 * Applies a column's settings to a column, marking both loaded.
 *
 * @param load_flags Which of the settings to apply, the settings' save_flags: Resizable, Reorderable, Hideable.
 */
table_load_settings_for_column :: fn(
    column : ptr[mut ImGuiTableColumn],
    column_settings : ptr[mut ImGuiTableColumnSettings],
    load_flags : ImGuiTableFlags
) {
    column.is_loaded_settings = true
    column_settings.is_loaded = true
    if (load_flags & ImGuiTableFlags_Resizable) != 0 {
        if column_settings.is_stretch != 0 {
            column.stretch_weight = column_settings.width_or_weight
        }
        else {
            column.width_request = column_settings.width_or_weight
        }
        column.auto_fit_queue = 0x00
    }
    if (load_flags & ImGuiTableFlags_Reorderable) != 0 {
        column.display_order = column_settings.display_order
    }
    else {
        /*
         * Because default depends on previous Index, we need to set that up and cannot rely on
         * TableInitColumnDefaults()
         */
        column.display_order = column_settings.index
    }
    if (load_flags & ImGuiTableFlags_Hideable) != 0 && column_settings.is_enabled != -1 {
        column.is_user_enabled = column_settings.is_enabled == 1
        column.is_user_enabled_next_frame = column.is_user_enabled
    }
    column.sort_order = column_settings.sort_order
    column.sort_direction = column_settings.sort_direction
}

/** A column for TableFixDisplayOrder's sort. */
ImGuiTableFixDisplayOrderColumnData :: struct {
    idx : ImGuiTableColumnIdx,
    /** This is unfortunate but we don't have userdata in qsort api. */
    table : ptr[mut ImGuiTable]?,
}

/**
 * Sort by DisplayOrder and then Index
 *
 * @param lhs An ImGuiTableFixDisplayOrderColumnData, as im_qsort gives it.
 * @param rhs Another, of the same table.
 */
table_fix_display_order_comparer :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    lhs_data :: cast[ptr[ImGuiTableFixDisplayOrderColumnData]](lhs)
    rhs_data :: cast[ptr[ImGuiTableFixDisplayOrderColumnData]](rhs)
    table :: lhs_data.table or_else intrinsics.trap()
    lhs_idx :: lhs_data.idx
    rhs_idx :: rhs_data.idx
    // Assume ImGuiTableColumnIdx == signed short, to turn -1 into a large value so that it always sort after.
    order_delta :: cast[i32](cast[u16](table_column(table, cast[i32](lhs_idx)).display_order))
        - cast[i32](cast[u16](table_column(table, cast[i32](rhs_idx)).display_order))
    return if order_delta > 0 { +1 } else if order_delta < 0 { -1 } else if lhs_idx > rhs_idx { +1 } else { -1 }
}

/*
 * Fix invalid display order data: compact values (0,1,3 -> 0,1,2); preserve relative order (0,3,1 -> 0,2,1);
 * deduplicate (0,4,1,1 -> 0,3,1,2)
 */
table_fix_display_order :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    if (table.flags & ImGuiTableFlags_Reorderable) == 0 {
        for n in 0..<table.columns_count {
            table_column(table, n).display_order = cast[ImGuiTableColumnIdx](n)
            table_set_display_order_to_index(table, n, n)
        }
        return void
    }
    // FIXME: Maybe wrap those two lines as a helper.
    count :: cast[usize](max(table.columns_count, 0))
    bytes :: size_of(ImGuiTableFixDisplayOrderColumnData) * count
    // Upstream reserves the buffer's capacity; its count is what the port reads it to
    if g.temp_buffer.count < bytes {
        runtime.array_resize(&g.temp_buffer, bytes)
    }
    fdo_columns :: view_of(
        cast[ptr[mut ImGuiTableFixDisplayOrderColumnData]](cast[mut rawptr](runtime.resizable(&g.temp_buffer).data)),
        count
    )
    // The table as g.tables holds it, through io.ctx, which is from new: what's stored in g's buffer can't be g's own
    heap_table :: pool_get_by_key(&g.io.ctx.tables, table.id) or_else intrinsics.trap()
    for &fdo_column, n in fdo_columns {
        fdo_column.idx = cast[ImGuiTableColumnIdx](n)
        fdo_column.table = heap_table
    }
    if count != 0 {
        im_qsort(
            cast[mut rawptr](&fdo_columns[0]),
            count,
            size_of(ImGuiTableFixDisplayOrderColumnData),
            table_fix_display_order_comparer
        )
    }
    for fdo_column, n in fdo_columns {
        table_column(table, cast[i32](fdo_column.idx)).display_order = cast[ImGuiTableColumnIdx](n)
    }
    for n in 0..<table.columns_count {
        table_set_display_order_to_index(table, cast[i32](table_column(table, n).display_order), n)
    }
}

/** Unbinds every table from its settings, and clears them all. */
table_settings_handler_clear_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    for i in 0..<pool_get_map_size(&g.tables) {
        match pool_try_get_map_data(&g.tables, i) {
            case Some(table) => table.settings_offset = -1
            case None => {}
        }
    }
    chunk_stream_clear(g, &g.settings_tables)
}

/** Unbinds every table, and drops or dates settings as args say. */
table_settings_handler_cleanup :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    args : ptr[mut ImGuiSettingsCleanupArgs]
) {
    for i in 0..<pool_get_map_size(&g.tables) {
        match pool_try_get_map_data(&g.tables, i) {
            case Some(table) => table.settings_offset = -1
            case None => {}
        }
    }
    settings := chunk_stream_begin(&g.settings_tables)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        is_valid :: packed_date_is_valid(&it.last_used_date)
        if args.discard_older_than_date != 0 && packed_date_unpack(&it.last_used_date) < args.discard_older_than_date {
            it.id = 0
        }
        else if args.discard_when_missing_date && !is_valid {
            it.id = 0
        }
        else if args.set_current_session_date_to_all || (args.set_current_session_date_when_missing_date && !is_valid) {
            it.last_used_date = g.session_date
        }
        settings = chunk_stream_next_chunk(&g.settings_tables, it)
    }
}

/** Apply to existing windows (if any) */
table_settings_handler_apply_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    for i in 0..<pool_get_map_size(&g.tables) {
        match pool_try_get_map_data(&g.tables, i) {
            case Some(table) => {
                table.is_settings_request_load = true
                table.settings_offset = -1
            }
            case None => {}
        }
    }
}

/**
 * @param name The entry's name, "0x<id>,<columns count>".
 * @return The settings it reads into, as a rawptr; null for a name that doesn't read so, or a columns count from 1 to
 *     below IMGUI_TABLE_MAX_COLUMNS.
 */
table_settings_handler_read_open :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    name : string
) -> rawptr {
    /*
     * FIXME: As topology changes are allowed, strictly speaking a >= IMGUI_TABLE_MAX_COLUMNS tables stored in .ini
     * file that was emitted with a higher max count could still be meaningful in some unlikely cases.
     * We might want to use another MAX defined as (1<<(sizeof(ImGuiTableColumnIdx)*8-1))-1.
     */
    id : i64 = 0
    columns_count : i64 = 0
    /*
     * Upstream reads "0x%08X,%d", at most 8 hexadecimal digits; this reads them all, which no .ini written here has
     * more of
     */
    if settings_scan(name, "0x", 16, &id, ",", 10, &columns_count) < 2
        || columns_count <= 0
        || columns_count >= IMGUI_TABLE_MAX_COLUMNS {
        return null
    }
    return cast[rawptr](table_settings_create(g, cast[ImGuiID](id), cast[i32](columns_count)))
}

/** Reads a line of a table's entry: "RefScale=", "LastUsed=", or "Column <n> Width=... Visible=... ...". */
table_settings_handler_read_line :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    entry : rawptr,
    line_arg : string
) {
    // "Column 0  UserID=0x42AD2D21 Width=100 Visible=1 Order=0 Sort=0v"
    settings :: cast[ptr[mut ImGuiTableSettings]](cast[mut rawptr](entry))
    f : f32 = 0.0
    n : i64 = 0
    line := line_arg

    if line.count >= 9 && line[0..<9] == "RefScale=" && table_settings_scan_float(line[9..], &f) != 0 {
        settings.ref_scale = f
        return void
    }
    if settings_scan(line, "LastUsed=", 10, &n) == 1 {
        settings.last_used_date = make_packed_date(cast[i32](n))
        return void
    }

    if line.count >= 7 && line[0..<7] == "Column " {
        column_n_value : i64 = 0
        r :: settings_scan_integer(line[7..], 10, &column_n_value)
        if r == 0 {
            return void
        }
        if column_n_value < 0 || column_n_value >= cast[i64](settings.columns_count) {
            return void
        }
        column_n :: cast[usize](column_n_value)
        line = im_str_skip_blank(line[min(7 + r, line.count)..])
        columns :: table_settings_get_column_settings(settings)
        // Bounds: columns_count is at most columns_count_max, the settings' columns
        if column_n >= columns.count {
            return void
        }
        column :: &columns[column_n]
        column.index = cast[ImGuiTableColumnIdx](column_n)
        /*
         * FIXME-LEGACY: Removed 2025/11/12, was never properly set.
         * Upstream reads "%08X", at most 8 digits; this reads every digit (as for ID=0x below), the same for any .ini
         * written here
         */
        r1 :: table_settings_scan_prefixed_integer(line, "UserID=0x", 16, &n)
        if r1 != 0 {
            line = im_str_skip_blank(line[r1..])
        }
        r2 :: table_settings_scan_prefixed_integer(line, "Width=", 10, &n)
        if r2 != 0 {
            line = im_str_skip_blank(line[r2..])
            column.width_or_weight = cast[f32](cast[i32](n))
            column.is_stretch = 0
            settings.save_flags |= ImGuiTableFlags_Resizable
        }
        if line.count >= 7 && line[0..<7] == "Weight=" {
            r3 :: table_settings_scan_float(line[7..], &f)
            if r3 != 0 {
                line = im_str_skip_blank(line[min(7 + r3, line.count)..])
                column.width_or_weight = f
                column.is_stretch = 1
                settings.save_flags |= ImGuiTableFlags_Resizable
            }
        }
        r4 :: table_settings_scan_prefixed_integer(line, "Visible=", 10, &n)
        if r4 != 0 {
            line = im_str_skip_blank(line[r4..])
            // Upstream's (ImU8)n, stored into an ImS8
            column.is_enabled = cast[i8](cast[u8](n))
            settings.save_flags |= ImGuiTableFlags_Hideable
        }
        r5 :: table_settings_scan_prefixed_integer(line, "Order=", 10, &n)
        if r5 != 0 {
            line = im_str_skip_blank(line[r5..])
            column.display_order = cast[ImGuiTableColumnIdx](n)
            settings.save_flags |= ImGuiTableFlags_Reorderable
        }
        r6 :: table_settings_scan_prefixed_integer(line, "Sort=", 10, &n)
        // Upstream's "%d%c": the integer and any one character after it
        if r6 != 0 && r6 < line.count {
            c :: line[r6]
            line = im_str_skip_blank(line[r6 + 1..])
            column.sort_order = cast[ImGuiTableColumnIdx](n)
            column.sort_direction = cast[u8](if c == '^' {
                ImGuiSortDirection.Descending
            }
            else {
                ImGuiSortDirection.Ascending
            })
            settings.save_flags |= ImGuiTableFlags_Sortable
        }
        r7 :: table_settings_scan_prefixed_integer(line, "ID=0x", 16, &n)
        if r7 != 0 {
            line = im_str_skip_blank(line[r7..])
            column.id = cast[ImGuiID](n)
        }
    }
}

/**
 * sscanf(line, "<prefix>%d%n") and the like, as the table settings' lines read them: a text, then an integer. The
 * port's own.
 *
 * @param base As settings_scan_integer takes it.
 * @param out Set to the integer when it's read.
 * @return How many bytes of line were read, to the integer's end; 0 when the line doesn't start with prefix and an
 *     integer.
 */
table_settings_scan_prefixed_integer :: fn(line : string, prefix : string, base : u64, out : ptr[mut i64]) -> usize {
    if line.count < prefix.count || line[0..<prefix.count] != prefix {
        return 0
    }
    read :: settings_scan_integer(line[prefix.count..], base, out)
    if read == 0 {
        return 0
    }
    return min(prefix.count + read, line.count)
}

/**
 * sscanf's "%f%n" as the table settings' lines read it: a float at the start of a text, up to the next blank. The
 * port's own.
 *
 * @param out Set to the float when one is read.
 * @return How many bytes of s were read; 0 when it doesn't start with a float. Upstream's scanf stops where the
 *     float does; this reads it to the blank after it, which written settings have there.
 */
table_settings_scan_float :: fn(s : string, out : ptr[mut f32]) -> usize {
    end : usize = 0
    loop {
        end += 1
    }
    while end < s.count && s[end] != ' ' && s[end] != '\t'
    value : f32 = 0.0
    if end == 0 || !data_type_scan(s[0..<end], "%", ImGuiDataType.Float, cast[mut rawptr](&value)) {
        return 0
    }
    out^ = value
    return end
}

/** Writes every table's settings, but those ditched, as "[Table][0x<id>,<count>]" entries. */
table_settings_handler_write_all :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    settings := chunk_stream_begin(&g.settings_tables)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        settings = chunk_stream_next_chunk(&g.settings_tables, it)
        // Skip ditched settings
        if it.id == 0 {
            continue
        }

        /*
         * TableSaveSettings() may clear some of those flags when we establish that the data can be stripped
         * (e.g. Order was unchanged)
         */
        save_size :: (it.save_flags & ImGuiTableFlags_Resizable) != 0
        save_visible :: (it.save_flags & ImGuiTableFlags_Hideable) != 0
        save_order :: (it.save_flags & ImGuiTableFlags_Reorderable) != 0
        save_sort :: (it.save_flags & ImGuiTableFlags_Sortable) != 0
        /*
         * We need to save the [Table] entry even if all the bools are false, since this records a table with "default
         * settings".
         */

        // ballpark reserve
        text_buffer_reserve(g, buf, text_buffer_size(buf) + 30 + cast[i32](it.columns_count) * 50)
        text_buffer_appendf(buf, "[%][0x%{08X},%]\n", handler.type_name, it.id, it.columns_count)
        if it.ref_scale != 0.0 {
            text_buffer_appendf(buf, "RefScale=%{g}\n", it.ref_scale)
        }
        columns :: table_settings_get_column_settings(it)
        for column_n in 0..<min(cast[usize](max(it.columns_count, 0)), columns.count) {
            column :: &columns[column_n]
            // "Column 0  UserID=0x42AD2D21 Width=100 Visible=1 Order=0 Sort=0v"
            save_column :: save_size || save_visible || save_order || (save_sort && column.sort_order != -1)
            if !save_column {
                continue
            }
            text_buffer_appendf(buf, "Column %{<2}", column_n)
            if save_size && column.is_stretch != 0 {
                text_buffer_appendf(buf, " Weight=%{.4}", column.width_or_weight)
            }
            if save_size && column.is_stretch == 0 {
                text_buffer_appendf(buf, " Width=%", cast[i32](column.width_or_weight))
            }
            if save_visible {
                text_buffer_appendf(buf, " Visible=%", column.is_enabled)
            }
            if save_order {
                text_buffer_appendf(buf, " Order=%", column.display_order)
            }
            if save_sort && column.sort_order != -1 {
                text_buffer_appendf(
                    buf,
                    " Sort=%1%2",
                    column.sort_order,
                    if column.sort_direction == cast[u8](ImGuiSortDirection.Ascending) { "v" } else { "^" }
                )
            }
            if column.id != 0 {
                text_buffer_appendf(buf, " ID=0x%{08X}", column.id)
            }
            text_buffer_append(buf, "\n")
        }
        if g.io.config_ini_settings_save_last_used_date {
            last_used_date :: packed_date_unpack(&it.last_used_date)
            if last_used_date != 0 {
                text_buffer_appendf(buf, "LastUsed=%{08}\n", last_used_date)
            }
        }
        text_buffer_append(buf, "\n")
    }
}

/** Adds the "Table" settings handler, as initialization does. */
table_settings_add_settings_handler :: fn(g : ptr[mut ImGuiContext]) {
    ini_handler := ImGuiSettingsHandler.{}
    ini_handler.type_name = "Table"
    ini_handler.type_hash = im_hash_str("Table", 0)
    ini_handler.clear_all_fn = table_settings_handler_clear_all
    ini_handler.cleanup_fn = table_settings_handler_cleanup
    ini_handler.read_open_fn = table_settings_handler_read_open
    ini_handler.read_line_fn = table_settings_handler_read_line
    ini_handler.apply_all_fn = table_settings_handler_apply_all
    ini_handler.write_all_fn = table_settings_handler_write_all
    add_settings_handler(g, &ini_handler)
}
