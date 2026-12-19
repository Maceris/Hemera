package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Garbage Collection.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_GARBAGE_COLLECTION_PORTED :: true

// [SECTION] Tables: Garbage Collection

/*
 * - TableRemove() [Internal]
 * - TableGcCompactTransientBuffers() [Internal]
 * - TableGcCompactSettings() [Internal]
 */

/**
 * Remove Table data (currently only used by TestEngine)
 *
 * @param table One of g.tables, as table_find_by_id gives it; freed, so not used after.
 */
table_remove :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    // IMGUI_DEBUG_PRINT("TableRemove() id=0x%08X\n", table->ID);
    table_idx :: pool_get_index(&g.tables, table)
    /*
     * memset(table->RawData.Data, 0, table->RawData.size_in_bytes());
     * memset(table, 0, sizeof(ImGuiTable));
     * Upstream's pool runs ~ImGuiTable here, which frees what the table holds
     */
    free_table(table)
    pool_remove(&g.tables, table.id, table)
    tables_last_time_active_set(g, table_idx, -1.0)
}

/**
 * g.TablesLastTimeActive[table_idx] = time, where upstream trusts begin_table made the table's entry. The port's own.
 */
tables_last_time_active_set :: fn(g : ptr[mut ImGuiContext], table_idx : i32, time : f32) {
    at :: cast[usize](table_idx)
    // Bounds: begin_table adds an entry for each table of the pool, which the checks can't follow
    if table_idx < 0 || at >= g.tables_last_time_active.count {
        assert(false, "ImGui: a table with no last time active")
        return void
    }
    g.tables_last_time_active[at] = time
}

/**
 * Free up/compact internal Table buffers for when it gets unused
 *
 * @param table One of g.tables, not compacted already.
 */
table_gc_compact_transient_buffers :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    // IMGUI_DEBUG_PRINT("TableGcCompactTransientBuffers() id=0x%08X\n", table->ID);
    assert(table.memory_compacted == false, "TableGcCompactTransientBuffers: compacted already")
    table.sort_specs.specs = null
    runtime.array_free(&table.sort_specs_multi)
    // FIXME: In theory shouldn't have to leak into user performing a sort on resume.
    table.is_sort_specs_dirty = true
    text_buffer_clear(g, &table.columns_names)
    table.memory_compacted = true
    for n in 0..<table.columns_count {
        table_column(table, n).name_offset = -1
    }
    tables_last_time_active_set(g, pool_get_index(&g.tables, table), -1.0)
}

/** Frees what a level of g.tables_temp_data holds while no table uses it. */
table_gc_compact_transient_buffers_table_temp_data :: fn(temp_data : ptr[mut ImGuiTableTempData]) {
    runtime.array_free(&temp_data.angled_headers_requests)
    draw_list_splitter_clear_free_memory(&temp_data.draw_splitter)
    temp_data.last_time_active = -1.0
}

/*
 * Compact and remove unused or resize settings data (only TestEngine mark unused, but resizing table down can lead to
 * compaction)
 */
table_gc_compact_settings :: fn(g : ptr[mut ImGuiContext]) {
    required_memory : i32 = 0
    settings := chunk_stream_begin(&g.settings_tables)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        if it.id != 0 {
            required_memory += cast[i32](table_settings_calc_chunk_size(cast[i32](it.columns_count)))
        }
        settings = chunk_stream_next_chunk(&g.settings_tables, it)
    }
    if required_memory == cast[i32](g.settings_tables.buf.count) {
        return void
    }
    new_chunk_stream := ImChunkStream[ImGuiTableSettings].{}
    runtime.array_reserve(&new_chunk_stream.buf, cast[usize](max(required_memory, 0)))
    settings = chunk_stream_begin(&g.settings_tables)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        if it.id != 0 {
            chunk_size :: table_settings_calc_chunk_size(cast[i32](it.columns_count))
            copied :: chunk_stream_alloc_chunk(&new_chunk_stream, chunk_size)
            intrinsics.mem_copy(cast[mut rawptr](copied), cast[rawptr](it), chunk_size)
            /*
             * Upstream keeps ColumnsCountMax though only ColumnsCount columns were copied, so recycling the settings
             * (TableSettingsInit) would write past the chunk; here the copy's room is what it says
             */
            copied.columns_count_max = copied.columns_count
        }
        settings = chunk_stream_next_chunk(&g.settings_tables, it)
    }
    chunk_stream_swap(&g.settings_tables, &new_chunk_stream)
    // Upstream's ImChunkStream frees the old buffer as new_chunk_stream goes out of scope
    chunk_stream_clear(g, &new_chunk_stream)
    for table_n in 0..<pool_get_map_size(&g.tables) {
        match pool_try_get_map_data(&g.tables, table_n) {
            case Some(table) => table.settings_offset = -1
            case None => {}
        }
    }
}
