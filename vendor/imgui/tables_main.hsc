package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Main code. Upstream's "TABLE SIZING" and "COLUMNS SIZING POLICIES" commentary,
 * which the comments below point at, is at the top of imgui_tables.cpp.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_MAIN_PORTED :: true

// [SECTION] Tables: Main code

/*
 * - TableFixFlags() [Internal]
 * - TableFindByID() [Internal]
 * - BeginTable()
 * - BeginTableEx() [Internal]
 * - TableBeginInitMemory() [Internal]
 * - TableApplyQueuedRequests() [Internal]
 * - TableSetupColumnFlags() [Internal]
 * - TableUpdateLayout() [Internal]
 * - TableUpdateBorders() [Internal]
 * - EndTable()
 * - TableSetupColumn()
 * - TableSetupScrollFreeze()
 */

// Configuration
TABLE_DRAW_CHANNEL_BG0 : i32 : 0

TABLE_DRAW_CHANNEL_BG2_FROZEN : i32 : 1

/** When using ImGuiTableFlags_NoClip (this becomes the last visible channel) */
TABLE_DRAW_CHANNEL_NOCLIP : i32 : 2

/** FIXME-TABLE: Currently hard-coded because of clipping assumptions with outer borders rendering. */
TABLE_BORDER_SIZE : f32 : 1.0

/** Extend outside inner borders. */
TABLE_RESIZE_SEPARATOR_HALF_THICKNESS : f32 : 4.0

/**
 * Delay/timer before making the hover feedback (color+cursor) visible because tables/columns tends to be more cramped.
 */
TABLE_RESIZE_SEPARATOR_FEEDBACK_TIMER : f32 : 0.06

// Helper
table_fix_flags :: fn(flags_arg : ImGuiTableFlags, outer_window : ptr[mut ImGuiWindow]) -> ImGuiTableFlags {
    flags := flags_arg

    // Adjust flags: set default sizing policy
    if (flags & ImGuiTableFlags_SizingMask_) == 0 {
        flags |= if (flags & ImGuiTableFlags_ScrollX) != 0
            || (outer_window.flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 {
            ImGuiTableFlags_SizingFixedFit
        }
        else {
            ImGuiTableFlags_SizingStretchSame
        }
    }

    // Adjust flags: enable NoKeepColumnsVisible when using ImGuiTableFlags_SizingFixedSame
    if (flags & ImGuiTableFlags_SizingMask_) == ImGuiTableFlags_SizingFixedSame {
        flags |= ImGuiTableFlags_NoKeepColumnsVisible
    }

    // Adjust flags: enforce borders when resizable
    if (flags & ImGuiTableFlags_Resizable) != 0 {
        flags |= ImGuiTableFlags_BordersInnerV
    }

    // Adjust flags: disable NoHostExtendX/NoHostExtendY if we have any scrolling going on
    if (flags & (ImGuiTableFlags_ScrollX | ImGuiTableFlags_ScrollY)) != 0 {
        flags &= ~(ImGuiTableFlags_NoHostExtendX | ImGuiTableFlags_NoHostExtendY)
    }

    // Adjust flags: NoBordersInBodyUntilResize takes priority over NoBordersInBody
    if (flags & ImGuiTableFlags_NoBordersInBodyUntilResize) != 0 {
        flags &= ~ImGuiTableFlags_NoBordersInBody
    }

    // Adjust flags: disable saved settings if there's nothing to save
    if (flags
        & (ImGuiTableFlags_Resizable
            | ImGuiTableFlags_Hideable
            | ImGuiTableFlags_Reorderable
            | ImGuiTableFlags_Sortable))
        == 0 {
        flags |= ImGuiTableFlags_NoSavedSettings
    }

    // Inherit _NoSavedSettings from top-level window (child windows always have _NoSavedSettings set)
    if (window_must(outer_window.root_window).flags & ImGuiWindowFlags_NoSavedSettings) != 0 {
        flags |= ImGuiTableFlags_NoSavedSettings
    }

    return flags
}

/** TableFindByID: the table of an ID (as begin_table_ex is given it), null when there's none. */
table_find_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiTable]? {
    return pool_get_by_key(&g.tables, id)
}

/**
 * BeginTable: a table of columns_count columns at the cursor, its ID str_id's in the current window. Read about "TABLE
 * SIZING" at the top of upstream's imgui_tables.cpp.
 *
 * @param str_id Its ID within the window, and the name of its child window when it scrolls.
 * @param columns_count How many columns: from 1 to IMGUI_TABLE_MAX_COLUMNS - 1. A second begin_table of the same ID
 *     in a frame is another instance of the table, and has to have the same count.
 * @param flags ImGuiTableFlags_; a sizing policy is picked when none is given.
 * @param outer_size Its size in pixels: 0 on an axis for the available width or the contents' height, a negative
 *     value for the available size less it (calc_item_size). With ScrollX or ScrollY, the size of its child window.
 * @param inner_width With ScrollX, the width of its contents: 0 to fit the outer width, more to scroll; at least 0.
 * @return Whether it's visible: then submit its rows and call end_table; never call end_table when it's false.
 */
begin_table :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    columns_count : i32,
    flags : ImGuiTableFlags = 0,
    outer_size : ImVec2 = f32.[0.0, 0.0],
    inner_width : f32 = 0.0
) -> bool {
    id :: get_id(g, str_id)
    return begin_table_ex(g, str_id, id, columns_count, flags, outer_size, inner_width)
}

/**
 * BeginTableEx: begin_table with its ID given.
 *
 * @param name The name of its child window, when it scrolls.
 * @param id Its ID, not 0. The rest is begin_table's.
 */
begin_table_ex :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    id : ImGuiID,
    columns_count : i32,
    flags_arg : ImGuiTableFlags = 0,
    outer_size : ImVec2 = f32.[0.0, 0.0],
    inner_width : f32 = 0.0
) -> bool {
    outer_window :: get_current_window(g)
    // Consistent with other tables + beneficial side effect that assert on miscalling EndTable() will be more visible.
    if outer_window.skip_items {
        return false
    }

    // Sanity checks
    assert(
        columns_count > 0 && columns_count < IMGUI_TABLE_MAX_COLUMNS,
        "ImGui: BeginTable(): columns_count has to be from 1 to IMGUI_TABLE_MAX_COLUMNS - 1"
    )
    flags := flags_arg
    if (flags & ImGuiTableFlags_ScrollX) != 0 {
        assert(inner_width >= 0.0, "ImGui: BeginTable(): a negative inner_width with ScrollX")
    }

    /*
     * If an outer size is specified ahead we will be able to early out when not visible. Exact clipping criteria may
     * evolve.
     * FIXME: coarse clipping because access to table data causes two issues:
     * - instance numbers varying/unstable. may not be a direct problem for users, but could make outside access broken
     *   or confusing, e.g. TestEngine.
     * - can't implement support for ImGuiChildFlags_ResizeY as we need to somehow pull the height data from somewhere.
     *   this also needs stable instance numbers.
     * The side-effects of accessing table data on coarse clip would be:
     * - always reserving the pooled ImGuiTable data ahead for a fully clipped table (minor IMHO). Also the
     *   'outer_window_is_measuring_size' criteria may already be defeating this in some situations.
     * - always performing the GetOrAddByKey() O(log N) query in g.tables.map[].
     */
    use_child_window :: (flags & (ImGuiTableFlags_ScrollX | ImGuiTableFlags_ScrollY)) != 0
    avail_size :: get_content_region_avail(g)
    actual_outer_size :: im_trunc_vec2(
        calc_item_size(
            g,
            outer_size,
            max(avail_size.x, IMGUI_WINDOW_HARD_MIN_SIZE),
            if use_child_window { max(avail_size.y, IMGUI_WINDOW_HARD_MIN_SIZE) } else { 0.0 }
        )
    )
    outer_rect :: ImRect.{outer_window.dc.cursor_pos, outer_window.dc.cursor_pos + actual_outer_size}
    // Doesn't apply to AlwaysAutoResize windows!
    outer_window_is_measuring_size :: outer_window.auto_fit_frames_x > 0 || outer_window.auto_fit_frames_y > 0
    if use_child_window && is_clipped_ex(g, outer_rect, 0) && !outer_window_is_measuring_size {
        item_size_rect(g, outer_rect)
        _ = item_add(g, outer_rect, id)
        next_window_data_clear_flags(&g.next_window_data)
        return false
    }

    // [DEBUG] Debug break requested by user
    if g.debug_break_in_table == id {
        intrinsics.trap()
    }

    // Acquire storage for the table
    table :: pool_get_or_add_by_key(&g.tables, id)

    // Acquire temporary buffers
    table_idx :: pool_get_index(&g.tables, table)
    g.tables_temp_data_stacked += 1
    if g.tables_temp_data_stacked > cast[i32](g.tables_temp_data.count) {
        old_count :: g.tables_temp_data.count
        array_resize(&g.tables_temp_data, cast[usize](g.tables_temp_data_stacked))
        // Upstream's resize copies in ImGuiTableTempData(), whose LastTimeActive is -1
        for i in old_count..<g.tables_temp_data.count {
            g.tables_temp_data[i] = ImGuiTableTempData.{}
        }
    }
    temp_data :: tables_temp_data_at(g, g.tables_temp_data_stacked - 1)
    table.temp_data = temp_data
    temp_data.table_index = table_idx
    array_resize(&temp_data.reconcile_columns_requests, 0) // FIXME: Use shrink(0) everywhere?
    table.draw_splitter = &temp_data.draw_splitter
    draw_list_splitter_clear(&temp_data.draw_splitter)

    // Fix flags
    table.is_default_sizing_policy = (flags & ImGuiTableFlags_SizingMask_) == 0
    flags = table_fix_flags(flags, outer_window)

    // Initialize
    previous_frame_active :: table.last_frame_active
    instance_no :: if previous_frame_active != g.frame_count { 0 } else { cast[i32](table.instance_current) + 1 }
    previous_flags :: table.flags
    table.id = id
    table.flags = flags
    table.last_frame_active = g.frame_count
    table.outer_window = outer_window
    table.inner_window = outer_window
    table.columns_count = columns_count
    table.is_layout_locked = false
    table.inner_width = inner_width
    table.nav_layer = cast[i8](outer_window.dc.nav_layer_current)
    table.is_new_table = previous_frame_active == -1
    temp_data.user_outer_size = outer_size

    // Instance data (for instance 0, TableID == TableInstanceID)
    instance_id : ImGuiID = 0
    table.instance_current = cast[i16](instance_no)
    if instance_no > 0 {
        assert(
            table.columns_count == columns_count,
            "BeginTable(): Cannot change columns count mid-frame while preserving same ID"
        )
        if cast[i32](table.instance_data_extra.count) < instance_no {
            array_add(&table.instance_data_extra, ImGuiTableInstanceData.{})
        }
        // Push "##Instances" followed by (int)instance_no in ID stack.
        instance_id = get_id_with_seed_int(g, instance_no, get_id_with_seed(g, "##Instances", id))
    }
    else {
        instance_id = id
    }
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    table_instance.table_instance_id = instance_id

    // When not using a child window, WorkRect.Max will grow as we append contents.
    if use_child_window {
        /*
         * Ensure no vertical scrollbar appears if we only want horizontal one, to make flag consistent
         * (we have no other way to disable vertical scrollbar of a window while keeping the horizontal one showing)
         */
        override_content_size := f32.[FLT_MAX, FLT_MAX]
        if (flags & ImGuiTableFlags_ScrollX) != 0 && (flags & ImGuiTableFlags_ScrollY) == 0 {
            override_content_size.y = FLT_MIN
        }

        /*
         * Ensure specified width (when not specified, Stretched columns will act as if the width == OuterWidth and
         * never lead to any scrolling). We don't handle inner_width < 0.0f, we could potentially use it to right-align
         * based on the right side of the child window work rect, which would require knowing ahead if we are going to
         * have decorations taking horizontal space (typically a vertical scrollbar).
         */
        if (flags & ImGuiTableFlags_ScrollX) != 0 && inner_width > 0.0 {
            override_content_size.x = inner_width
        }

        if override_content_size.x != FLT_MAX || override_content_size.y != FLT_MAX {
            set_next_window_content_size(
                g,
                f32.[
                    if override_content_size.x != FLT_MAX { override_content_size.x } else { 0.0 },
                    if override_content_size.y != FLT_MAX { override_content_size.y } else { 0.0 }
                ]
            )
        }

        // Reset scroll if we are reactivating it
        if (previous_flags & (ImGuiTableFlags_ScrollX | ImGuiTableFlags_ScrollY)) == 0 {
            if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasScroll) == 0 {
                set_next_window_scroll(g, f32.[0.0, 0.0])
            }
        }

        // Create scrolling region (without border and zero window padding)
        child_window_flags :: if (flags & ImGuiTableFlags_ScrollX) != 0 {
            ImGuiWindowFlags_HorizontalScrollbar
        }
        else {
            ImGuiWindowFlags_None
        }
        _ = begin_child_ex(g, name, instance_id, rect_get_size(&outer_rect), ImGuiChildFlags_None, child_window_flags)
        table.inner_window = g.current_window
        child_window :: window_must(table.inner_window)
        table.work_rect = child_window.work_rect
        table.outer_rect = window_rect(child_window)
        table.inner_rect = child_window.inner_rect
        assert(
            child_window.window_padding.x == 0.0
                && child_window.window_padding.y == 0.0
                && child_window.window_border_size == 0.0,
            "ImGui: a scrolling table's child window has padding or a border"
        )

        // Allow submitting when host is measuring
        if child_window.skip_items && outer_window_is_measuring_size {
            child_window.skip_items = false
        }

        /*
         * When using multiple instances, ensure they have the same amount of horizontal decorations (aka vertical
         * scrollbar) so stretched columns can be aligned
         */
        if instance_no == 0 {
            table.has_scrollbar_y_prev = table.has_scrollbar_y_curr
            table.has_scrollbar_y_curr = false
        }
        table.has_scrollbar_y_curr = table.has_scrollbar_y_curr || child_window.scrollbar_y
    }
    else {
        /*
         * For non-scrolling tables, WorkRect == OuterRect == InnerRect.
         * But at this point we do NOT have a correct value for .Max.y (unless a height has been explicitly passed in).
         * It will only be updated in EndTable().
         */
        table.work_rect = outer_rect
        table.outer_rect = outer_rect
        table.inner_rect = outer_rect
        table.has_scrollbar_y_prev = false
        table.has_scrollbar_y_curr = false
        // This is designed to always linking ImGuiTreeNodeFlags_DrawLines linking across a table
        window_must(table.inner_window).dc.tree_depth += 1
    }

    // Push a standardized ID for both child-using and not-child-using tables
    push_override_id(g, id)
    if instance_no > 0 {
        // FIXME: Somehow this is not resolved by stack-tool, even tho GetIDWithSeed() submitted the symbol.
        push_override_id(g, instance_id)
    }

    // Backup a copy of host window members we will modify
    inner_window :: window_must(table.inner_window)
    table.host_indent_x = inner_window.dc.indent.x
    table.host_clip_rect = inner_window.clip_rect
    table.host_skip_items = inner_window.skip_items
    temp_data.window_id = inner_window.id
    temp_data.host_backup_work_rect = inner_window.work_rect
    temp_data.host_backup_parent_work_rect = inner_window.parent_work_rect
    temp_data.host_backup_columns_offset = outer_window.dc.columns_offset
    temp_data.host_backup_prev_line_size = inner_window.dc.prev_line_size
    temp_data.host_backup_curr_line_size = inner_window.dc.curr_line_size
    temp_data.host_backup_cursor_max_pos = inner_window.dc.cursor_max_pos
    temp_data.host_backup_item_width = outer_window.dc.item_width
    temp_data.host_backup_item_width_stack_size = cast[i32](outer_window.dc.item_width_stack.count)
    temp_data.host_backup_layout_type = inner_window.dc.layout_type
    inner_window.dc.prev_line_size = f32.[0.0, 0.0]
    inner_window.dc.curr_line_size = f32.[0.0, 0.0]
    inner_window.dc.layout_type = ImGuiLayoutType.Vertical

    /*
     * Border size
     * FIXME-WIP: Changing this is not currently simple due to ClipRect requirements. Easier to manage with new 1.93
     * primitives though.
     */
    border_size :: TABLE_BORDER_SIZE
    table.border_size = border_size

    /*
     * Make borders not overlap our contents by offsetting HostClipRect (#6765, #7428, #3752)
     * - We normally shouldn't alter HostClipRect as we rely on TableMergeDrawChannels() expanding non-clipped column
     *   toward the limits of that rectangle, in order for ImDrawListSplitter::Merge() to merge the draw commands.
     *   However since the overlap problem only affects scrolling tables in this case we can get away with doing it
     *   without extra cost.
     * - (FIXME: Because inner_window's Scrollbar doesn't know about border size, since it's not encoded in
     *   window->WindowBorderSize, it already overlaps it and doesn't need an extra offset. Ideally we should be able to
     *   pass custom border size with different x/y values to BeginChild().)
     * - For non-scrolling windows, this is applied to table->InnerClipRect below.
     */
    temp_data.border_outer_sizes.min.x = if (flags & ImGuiTableFlags_BordersOuterV) != 0 { border_size } else { 0.0 }
    temp_data.border_outer_sizes.min.y = if (flags & ImGuiTableFlags_BordersOuterH) != 0 { border_size } else { 0.0 }
    temp_data.border_outer_sizes.max.x = if (flags & ImGuiTableFlags_BordersOuterV) != 0
        && (inner_window == outer_window || inner_window.deco_outer_size_x2 == 0.0) {
        border_size
    }
    else {
        0.0
    }
    temp_data.border_outer_sizes.max.y = if (flags & ImGuiTableFlags_BordersOuterH) != 0
        && (inner_window == outer_window || inner_window.deco_outer_size_y2 == 0.0) {
        border_size
    }
    else {
        0.0
    }
    if inner_window != outer_window {
        rect_shrink_clamp(&table.host_clip_rect, temp_data.border_outer_sizes.min, temp_data.border_outer_sizes.max)
    }

    /*
     * Padding and Spacing
     * - None               ........Content..... Pad .....Content........
     * - PadOuter           | Pad ..Content..... Pad .....Content.. Pad |
     * - PadInner           ........Content.. Pad | Pad ..Content........
     * - PadOuter+PadInner  | Pad ..Content.. Pad | Pad ..Content.. Pad |
     */
    pad_outer_x :: if (flags & ImGuiTableFlags_NoPadOuterX) != 0 {
        false
    }
    else if (flags & ImGuiTableFlags_PadOuterX) != 0 {
        true
    }
    else {
        (flags & ImGuiTableFlags_BordersOuterV) != 0
    }
    pad_inner_x :: if (flags & ImGuiTableFlags_NoPadInnerX) != 0 { false } else { true }
    inner_spacing_for_border :: if (flags & ImGuiTableFlags_BordersInnerV) != 0 { border_size } else { 0.0 }
    inner_spacing_explicit :: if pad_inner_x && (flags & ImGuiTableFlags_BordersInnerV) == 0 {
        g.style.cell_padding.x
    }
    else {
        0.0
    }
    inner_padding_explicit :: if pad_inner_x && (flags & ImGuiTableFlags_BordersInnerV) != 0 {
        g.style.cell_padding.x
    }
    else {
        0.0
    }
    table.cell_spacing_x1 = inner_spacing_explicit + inner_spacing_for_border
    table.cell_spacing_x2 = inner_spacing_explicit
    table.cell_padding_x = inner_padding_explicit

    outer_padding_for_border :: if (flags & ImGuiTableFlags_BordersOuterV) != 0 { border_size } else { 0.0 }
    outer_padding_explicit :: if pad_outer_x { g.style.cell_padding.x } else { 0.0 }
    table.outer_padding_x = (outer_padding_for_border + outer_padding_explicit) - table.cell_padding_x

    // This is needed somehow
    table.row_pos_y1 = table.work_rect.min.y
    table.row_pos_y2 = table.work_rect.min.y
    table.row_text_baseline = 0.0 // This will be cleared again by TableBeginRow()
    table.row_cell_padding_y = 0.0
    table.row_bg_color_counter = 0
    table.last_row_flags = ImGuiTableRowFlags_None
    // This will be setup by TableSetupScrollFreeze(), if any
    table.freeze_rows_request = 0
    table.freeze_rows_count = 0
    table.freeze_columns_request = 0
    table.freeze_columns_count = 0
    table.is_unfrozen_rows = true
    table.decl_columns_count = 0
    table.angled_headers_count = 0
    if previous_frame_active + 1 < g.frame_count {
        table.is_active_id_in_table = false
    }
    table.angled_headers_height = 0.0
    temp_data.angled_headers_extra_width = 0.0

    table.current_column = -1
    table.current_row = -1
    table.inner_clip_rect = if inner_window == outer_window { table.work_rect } else { inner_window.clip_rect }
    if inner_window == outer_window {
        rect_shrink_clamp(&table.inner_clip_rect, temp_data.border_outer_sizes.min, temp_data.border_outer_sizes.max)
    }
    table.inner_clip_rect = rect_clip_with(table.inner_clip_rect, table.work_rect) // We need this to honor inner_width
    rect_clip_with_full(&table.inner_clip_rect, table.host_clip_rect)
    if (flags & ImGuiTableFlags_NoHostExtendY) == 0 {
        table.inner_clip_rect.max.y = table.host_clip_rect.max.y
    }
    // Using opaque colors facilitate overlapping lines of the grid, otherwise we'd need to improve TableDrawBorders()
    table.border_color_strong = get_color_u32(g, ImGuiCol.TableBorderStrong)
    table.border_color_light = get_color_u32(g, ImGuiCol.TableBorderLight)

    // Make table current
    g.current_table = table
    inner_window.dc.nav_is_scroll_pushable_x = false // Shortcut for NavUpdateCurrentWindowIsScrollPushableX();
    outer_window.dc.current_table_idx = table_idx
    // So EndChild() within the inner window can restore the table properly.
    if inner_window != outer_window {
        inner_window.dc.current_table_idx = table_idx
    }

    if (previous_flags & ImGuiTableFlags_Reorderable) != 0 && (flags & ImGuiTableFlags_Reorderable) == 0 {
        table.is_reset_display_order_request = true
    }

    // Mark as used to avoid GC
    if table_idx >= cast[i32](g.tables_last_time_active.count) {
        old_count :: g.tables_last_time_active.count
        array_resize(&g.tables_last_time_active, cast[usize](table_idx + 1))
        // Upstream's resize fills the new entries with -1.0f
        for i in old_count..<g.tables_last_time_active.count {
            g.tables_last_time_active[i] = -1.0
        }
    }
    last_time_active_at :: cast[usize](table_idx)
    // Bounds: the resize above, which the checks don't carry from a cast of table_idx + 1
    if last_time_active_at >= g.tables_last_time_active.count {
        intrinsics.trap()
    }
    g.tables_last_time_active[last_time_active_at] = cast[f32](g.time)
    temp_data.last_time_active = cast[f32](g.time)
    table.memory_compacted = false

    // Setup memory buffer (clear data if columns count changed)
    old_columns_count :: cast[i32](table.columns.count)
    if old_columns_count != 0 && old_columns_count != columns_count {
        // Attempt to preserve width and other settings on column count/specs change (#4046, #9108)
        imgui_debug_log_table(
            g,
            "[table] Table 0x%{08X} column count % -> %, recreating storage.\n",
            table.id,
            old_columns_count,
            columns_count
        )
        assert(temp_data.old_columns_raw_data.count == 0, "ImGui: a table's old columns weren't freed")
        temp_data.old_columns_raw_data = table.raw_data // Freed during layout
        temp_data.old_columns_data = table.columns
        for &src_column in temp_data.old_columns_data {
            src_column.is_need_reconcile_src = true
        }
        table.raw_data = table.raw_data[0..<0]
    }
    if table.raw_data.count == 0 {
        table_begin_init_memory(g, table, columns_count)
        table.is_initializing = true
    }
    if table.is_reset_all_request {
        table_reset_settings(table)
    }
    if table.is_initializing {
        // Initialize
        if table.is_new_table {
            table.settings_offset = -1
            table.is_settings_request_load = true
        }
        table.is_sort_specs_dirty = true
        table.is_settings_dirty = true // Records itself into .ini file even when in default state (#7934)
        table.is_reconcile_mode = false
        table.instance_interacted = -1
        table.context_popup_column = -1
        table.reorder_column = -1
        table.reorder_column_dst_order = -1
        table.resized_column = -1
        table.last_resized_column = -1
        table.auto_fit_single_column = -1
        table.hovered_column_body = -1
        table.hovered_column_border = -1
        for n in 0..<columns_count {
            column :: table_column(table, n)
            old_columns_data :: temp_data.old_columns_data
            old_at :: cast[usize](n)
            if old_columns_data.count != 0 && old_at < old_columns_data.count {
                column^ = old_columns_data[old_at]
            }
            else {
                width_auto :: column.width_auto
                column^ = ImGuiTableColumn.{}
                column.width_auto = width_auto
                /*
                 * Preserve WidthAuto when reinitializing a live table: not technically necessary but remove a visible
                 * flicker
                 */
                column.is_preserve_width_auto = true
                column.is_enabled = true
                column.is_user_enabled = true
                column.is_user_enabled_next_frame = true
                column.display_order = cast[ImGuiTableColumnIdx](n)
            }
            table_set_display_order_to_index(table, n, cast[i32](column.display_order))
        }
    }

    // Load settings
    if table.is_settings_request_load {
        // Until Tables: Settings (.ini data) is ported
        if TABLES_SETTINGS_PORTED {
            table_load_settings(g, table)
        }
    }

    /*
     * Disable output until user calls TableNextRow() or TableNextColumn() leading to the TableUpdateLayout() call..
     * This is not strictly necessary but will reduce cases were "out of table" output will be misleading to the user.
     * Because we cannot safely assert in EndTable() when no rows have been created, this seems like our best option.
     */
    inner_window.skip_items = true

    /*
     * Clear names
     * At this point the ->NameOffset field of each column will be invalid until TableUpdateLayout() or the first call
     * to TableSetupColumn()
     */
    if table.columns_names.buf.count > 0 {
        array_resize(&table.columns_names.buf, 0)
    }

    return true
}

/**
 * g.TablesTempData[at], which has to be one of them: the stacked tables' temporary data. The port's own.
 */
tables_temp_data_at :: fn(g : ptr[mut ImGuiContext], at_arg : i32) -> ptr[mut ImGuiTableTempData] {
    at :: cast[usize](at_arg)
    assert(at_arg >= 0 && at < g.tables_temp_data.count, "ImGui: no such table temporary data")
    // Bounds: the assert's at < count, which the checks don't carry from a cast
    if at >= g.tables_temp_data.count {
        intrinsics.trap()
    }
    return &g.tables_temp_data[at]
}

/*
 * For reference, the average total _allocation count_ for a table is:
 * + 0 (for ImGuiTable instance, we are pooling allocations in g.Tables[])
 * + 1 (for table->RawData allocated below)
 * + 1 (for table->ColumnsNames, if names are used)
 * Shared allocations for the maximum number of simultaneously nested tables (generally a very small number)
 * + 1 (for table->Splitter._Channels)
 * + 2 * active_channels_count (for ImDrawCmd and ImDrawIdx buffers inside channels)
 * Where active_channels_count is variable but often == columns_count or == columns_count + 1, see
 * TableSetupDrawChannels() for details. Unused channels don't perform their +2 allocations.
 */
table_begin_init_memory :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable], columns_count : i32) {
    // Allocate single buffer for our arrays
    columns_bit_array_size :: cast[i32](im_bit_array_get_storage_size_in_bytes(columns_count))
    count :: cast[usize](columns_count)
    span_allocator : ImSpanAllocator[6]
    span_allocator_reserve(&span_allocator, 0, count * size_of(ImGuiTableColumn))
    span_allocator_reserve(&span_allocator, 1, count * size_of(ImGuiTableColumnIdx))
    span_allocator_reserve(&span_allocator, 2, count * size_of(ImGuiTableCellData), 4)
    for n in 3..<6 {
        span_allocator_reserve(&span_allocator, cast[i32](n), cast[usize](columns_bit_array_size))
    }
    // Upstream's IM_ALLOC and memset of it: table_alloc_raw_data gives it zeroed
    table.raw_data = table_alloc_raw_data(span_allocator_get_arena_size_in_bytes(&span_allocator))
    span_allocator_set_arena_base_ptr(&span_allocator, cast[mut rawptr](table.raw_data.data))
    span_allocator_get_span[6, ImGuiTableColumn](&span_allocator, 0, &table.columns)
    span_allocator_get_span[6, ImGuiTableColumnIdx](&span_allocator, 1, &table.display_order_to_index)
    span_allocator_get_span[6, ImGuiTableCellData](&span_allocator, 2, &table.row_cell_data)
    // Upstream takes each span's start as an ImU32*; a view of its words knows its count
    span_allocator_get_span[6, u32](&span_allocator, 3, &table.enabled_mask_by_display_order)
    span_allocator_get_span[6, u32](&span_allocator, 4, &table.enabled_mask_by_index)
    span_allocator_get_span[6, u32](&span_allocator, 5, &table.visible_mask_by_index)
}

// Apply queued resizing/reordering/hiding requests
table_apply_queued_requests :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    /*
     * Handle resizing request
     * (We process this in the TableBegin() of the first instance of each table)
     * FIXME-TABLE: Contains columns if our work area doesn't allow for scrolling?
     */
    if table.instance_current == 0 {
        if table.resized_column != -1 && table.resized_column_next_width != FLT_MAX {
            table_set_column_width(g, cast[i32](table.resized_column), table.resized_column_next_width)
        }
        table.last_resized_column = table.resized_column
        table.resized_column_next_width = FLT_MAX
        table.resized_column = -1

        /*
         * Process auto-fit for single column, which is a special case for stretch columns and fixed columns with
         * FixedSame policy.
         * FIXME-TABLE: Would be nice to redistribute available stretch space accordingly to other weights, instead of
         * giving it all to siblings.
         */
        if table.auto_fit_single_column != -1 {
            table_set_column_width(
                g,
                cast[i32](table.auto_fit_single_column),
                table_column(table, cast[i32](table.auto_fit_single_column)).width_auto
            )
            table.auto_fit_single_column = -1
        }
    }

    /*
     * Handle reordering request
     * // Note: we don't clear ReorderColumn after handling the request (FIXME: clarify why or add a test).
     */
    if table.instance_current == 0 {
        table.last_held_header_column = table.held_header_column
        table.held_header_column = -1
        if table.reorder_column != -1 && table.reorder_column_dst_order != -1 {
            table_set_column_display_order(
                table,
                cast[i32](table.reorder_column),
                cast[i32](table.reorder_column_dst_order)
            )
            table.reorder_column_dst_order = -1
        }

        // Release
        if g.active_id == 0 {
            // FIXME: Need to revisit. See 38f5e5a.
            table.reorder_column = -1
        }
        /*
         * if (table->HeldHeaderColumn == -1 && table->ReorderColumn != -1)
         *    table->ReorderColumn = -1;
         */
    }

    // Handle reset requests (display order / visibility / sizes)
    if table.is_reset_display_order_request {
        // Variant of using TableInitColumnDefaults()(
        for n in 0..<table.columns_count {
            table_column(table, n).display_order = cast[ImGuiTableColumnIdx](n)
            table_set_display_order_to_index(table, n, n)
        }
        table.is_reset_display_order_request = false
        table.is_settings_dirty = true
    }
    if table.is_reset_visibility_request {
        for &column in table.columns {
            table_init_column_defaults(table, column, ImGuiTableFlags_Hideable)
        }
        table.is_reset_visibility_request = false
        table.is_settings_dirty = true
    }
    if table.is_reset_sizes_request {
        for &column in table.columns {
            table_init_column_defaults(table, column, ImGuiTableFlags_Resizable)
        }
        table.is_reset_sizes_request = false
        table.is_settings_dirty = true
    }
}

// Apply immediately. See TableQueueSetColumnDisplayOrder() for additional checks/constraints.
table_set_column_display_order :: fn(table : ptr[mut ImGuiTable], column_n : i32, dst_order : i32) {
    assert(column_n >= 0 && column_n < table.columns_count, "ImGui: no such table column")
    assert(dst_order >= 0 && dst_order < table.columns_count, "ImGui: no such table display order")

    src_column :: table_column(table, column_n)
    src_order :: cast[i32](src_column.display_order)
    if src_order == dst_order {
        return void
    }
    reorder_dir : i32 = if dst_order < src_order { -1 } else { 1 }

    src_column.display_order = cast[ImGuiTableColumnIdx](dst_order)
    order_n := src_order + reorder_dir
    loop {
        moved :: table_column(table, table_display_order_to_index(table, order_n))
        moved.display_order -= cast[ImGuiTableColumnIdx](reorder_dir)
        order_n += reorder_dir
    }
    while order_n != dst_order + reorder_dir
    // IM_ASSERT(dst_column->DisplayOrder == dst_order - reorder_dir);

    /*
     * Display order is stored in both columns->IndexDisplayOrder and table->DisplayOrder[]. Rebuild later from the
     * former.
     * FIXME-OPT: If this is called multiple times we'd effectively have a O(N^2) thing going on.
     */
    for n in 0..<table.columns_count {
        table_set_display_order_to_index(table, cast[i32](table_column(table, n).display_order), n)
    }
    table.is_settings_dirty = true
}

table_get_max_display_order_allowed :: fn(table : ptr[mut ImGuiTable], src_order : i32, dst_order_arg : i32) -> i32 {
    dst_order := clamp(dst_order_arg, 0, table.columns_count - 1)
    if src_order == dst_order {
        return dst_order
    }

    /*
     * Cannot cross over the frozen column limit when interactively reordering.
     * TableSetupScrollFreeze() enforce a display order range for frozen columns. Reordering across the frozen column
     * barrier is illegal and will be undone.
     */
    if table.freeze_columns_request > 0 {
        dst_order = if src_order < cast[i32](table.freeze_columns_request) {
            min(dst_order, cast[i32](table.freeze_columns_request) - 1)
        }
        else {
            max(dst_order, cast[i32](table.freeze_columns_request))
        }
    }

    // Cannot cross over a column with the ImGuiTableColumnFlags_NoReorder flag.
    reorder_dir : i32 = if src_order < dst_order { 1 } else { -1 }
    order_n := src_order
    loop {
        if (table_column(table, table_display_order_to_index(table, order_n)).flags & ImGuiTableColumnFlags_NoReorder)
            != 0 {
            dst_order = if order_n == src_order { src_order } else { order_n - reorder_dir }
            break
        }
        order_n += reorder_dir
    }
    while (src_order < dst_order && order_n <= dst_order) || (dst_order < src_order && order_n >= dst_order)
    return dst_order
}

// Reorder requested by user interaction.
table_queue_set_column_display_order :: fn(table : ptr[mut ImGuiTable], column_n : i32, dst_order_arg : i32) {
    src_order :: cast[i32](table_column(table, column_n).display_order)
    table.reorder_column = cast[ImGuiTableColumnIdx](column_n)
    table.reorder_column_dst_order = -1
    dst_order :: table_get_max_display_order_allowed(table, src_order, dst_order_arg)
    // We allow calling the function before layout w/ reconcile so don't early out.
    if table.is_layout_locked && dst_order == src_order {
        return void
    }
    table.reorder_column_dst_order = cast[ImGuiTableColumnIdx](dst_order)
}

// Adjust flags: default width mode + stretch columns are not allowed when auto extending
table_setup_column_flags :: fn(
    table : ptr[mut ImGuiTable],
    column : ptr[mut ImGuiTableColumn],
    flags_in : ImGuiTableColumnFlags
) {
    flags := flags_in

    // Sizing Policy
    if (flags & ImGuiTableColumnFlags_WidthMask_) == 0 {
        table_sizing_policy :: table.flags & ImGuiTableFlags_SizingMask_
        if table_sizing_policy == ImGuiTableFlags_SizingFixedFit
            || table_sizing_policy == ImGuiTableFlags_SizingFixedSame {
            flags |= ImGuiTableColumnFlags_WidthFixed
        }
        else {
            flags |= ImGuiTableColumnFlags_WidthStretch
        }
    }
    else {
        // Check that only 1 of each set is used.
        assert(
            im_is_power_of_two(cast[u32](flags & ImGuiTableColumnFlags_WidthMask_)),
            "ImGui: TableSetupColumn(): only one of WidthStretch and WidthFixed"
        )
    }

    // Resize
    if (table.flags & ImGuiTableFlags_Resizable) == 0 {
        flags |= ImGuiTableColumnFlags_NoResize
    }

    // Sorting
    if (flags & ImGuiTableColumnFlags_NoSortAscending) != 0 && (flags & ImGuiTableColumnFlags_NoSortDescending) != 0 {
        flags |= ImGuiTableColumnFlags_NoSort
    }

    // Indentation
    if (flags & ImGuiTableColumnFlags_IndentMask_) == 0 {
        flags |= if table_column_index(table, column) == 0 {
            ImGuiTableColumnFlags_IndentEnable
        }
        else {
            ImGuiTableColumnFlags_IndentDisable
        }
    }

    /*
     * Alignment
     * if ((flags & ImGuiTableColumnFlags_AlignMask_) == 0)
     *    flags |= ImGuiTableColumnFlags_AlignCenter;
     * IM_ASSERT(ImIsPowerOfTwo(flags & ImGuiTableColumnFlags_AlignMask_)); // Check that only 1 of each set is used.
     */

    // Preserve status flags
    column.flags = flags | (column.flags & ImGuiTableColumnFlags_StatusMask_)

    // Build an ordered list of available sort directions
    column.sort_directions_avail_count = 0
    column.sort_directions_avail_mask = 0
    column.sort_directions_avail_list = 0
    if (table.flags & ImGuiTableFlags_Sortable) != 0 {
        count : i32 = 0
        mask : i32 = 0
        list : i32 = 0
        ascending :: cast[i32](ImGuiSortDirection.Ascending)
        descending :: cast[i32](ImGuiSortDirection.Descending)
        if (flags & ImGuiTableColumnFlags_PreferSortAscending) != 0
            && (flags & ImGuiTableColumnFlags_NoSortAscending) == 0 {
            mask |= 1 << cast[u32](ascending)
            list |= ascending << cast[u32](count << 1)
            count += 1
        }
        if (flags & ImGuiTableColumnFlags_PreferSortDescending) != 0
            && (flags & ImGuiTableColumnFlags_NoSortDescending) == 0 {
            mask |= 1 << cast[u32](descending)
            list |= descending << cast[u32](count << 1)
            count += 1
        }
        if (flags & ImGuiTableColumnFlags_PreferSortAscending) == 0
            && (flags & ImGuiTableColumnFlags_NoSortAscending) == 0 {
            mask |= 1 << cast[u32](ascending)
            list |= ascending << cast[u32](count << 1)
            count += 1
        }
        if (flags & ImGuiTableColumnFlags_PreferSortDescending) == 0
            && (flags & ImGuiTableColumnFlags_NoSortDescending) == 0 {
            mask |= 1 << cast[u32](descending)
            list |= descending << cast[u32](count << 1)
            count += 1
        }
        if (table.flags & ImGuiTableFlags_SortTristate) != 0 || count == 0 {
            mask |= 1 << cast[u32](ImGuiSortDirection.None)
            count += 1
        }
        column.sort_directions_avail_list = cast[u8](list)
        column.sort_directions_avail_mask = cast[u8](mask)
        column.sort_directions_avail_count = cast[u8](count)
        // Until Tables: Sorting is ported
        if TABLES_SORTING_PORTED {
            table_fix_column_sort_direction(table, column)
        }
    }
}

/*
 * Layout columns for the frame. This is in essence the followup to BeginTable() and this is our largest function.
 * Runs on the first call to TableNextRow(), to give a chance for TableSetupColumn() and other TableSetupXXXXX()
 * functions to be called first.
 * FIXME-TABLE: Our width (and therefore our WorkRect) will be minimal in the first frame for _WidthAuto columns.
 * Increase feedback side-effect with widgets relying on WorkRect.Max.x... Maybe provide a default distribution for
 * _WidthAuto columns?
 */
table_update_layout :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    temp_data :: table_temp_data_must(table)
    assert(table.is_layout_locked == false, "ImGui: a table's layout is already locked")
    columns_count :: table.columns_count

    // Reconcile moved columns
    if temp_data.reconcile_columns_requests.count > 0 {
        table_reconcile_columns(g, table)
    }
    if temp_data.old_columns_raw_data.count != 0 {
        table_free_raw_data(temp_data.old_columns_raw_data)
        temp_data.old_columns_raw_data = temp_data.old_columns_raw_data[0..<0]
        temp_data.old_columns_data = temp_data.old_columns_data[0..<0]
    }

    // Apply columns settings
    if table.is_settings_request_load {
        // Until Tables: Settings (.ini data) is ported
        if TABLES_SETTINGS_PORTED {
            table_load_settings_for_columns(g, table)
        }
    }
    if table.is_initializing || table.is_settings_request_load {
        for &column in table.columns {
            init_flags : ImGuiTableFlags = 0
            if table.is_settings_request_load {
                init_flags = if column.is_loaded_settings { ~table.settings_loaded_flags } else { ~init_flags }
            }
            else {
                init_flags = if column.is_just_created { ~init_flags } else { 0 }
            }
            table_init_column_defaults(table, column, init_flags)
        }
        // Until Tables: Settings (.ini data) is ported
        if TABLES_SETTINGS_PORTED {
            table_fix_display_order(g, table) // Call even for non _Reorderable table as we loaded .ini data.
        }
        table.is_settings_request_load = false
    }

    // Apply queued resizing/reordering/hiding requests
    table_apply_queued_requests(g, table)

    /*
     * Handle DPI/font resize
     * This is designed to facilitate DPI changes with the assumption that e.g. style.CellPadding has been scaled as
     * well. It will also react to changing fonts with mixed results. It doesn't need to be perfect but merely provide
     * a decent transition.
     * FIXME-DPI: Provide consistent standards for reference size. Perhaps using g.CurrentDpiScale would be more self
     * explanatory. This will lead us to non-rounded WidthRequest in columns, which should work but is a poorly tested
     * path.
     */
    new_ref_scale_unit :: g.font_size // g.Font->GetCharAdvance('A') ?
    if table.ref_scale != 0.0 && table.ref_scale != new_ref_scale_unit {
        scale_factor :: new_ref_scale_unit / table.ref_scale
        imgui_debug_log_table(
            g,
            "[table] 0x%{08X} RefScale %{.3} -> %{.3}, scaling width by %{.3}\n",
            table.id,
            table.ref_scale,
            new_ref_scale_unit,
            scale_factor
        )
        for &column in table.columns {
            column.width_request = column.width_request * scale_factor
        }
    }
    table.ref_scale = new_ref_scale_unit

    table_sizing_policy :: table.flags & ImGuiTableFlags_SizingMask_
    table.is_default_display_order = true
    table.is_default_visibility = true
    table.columns_enabled_count = 0
    im_bit_array_clear_all_bits(table.enabled_mask_by_index, columns_count)
    im_bit_array_clear_all_bits(table.enabled_mask_by_display_order, columns_count)
    table.left_most_enabled_column = -1
    table.min_column_width = max(1.0, g.style.frame_padding.x * 1.0) // g.Style.ColumnsMinSpacing; // FIXME-TABLE

    /*
     * [Part 1] Apply/lock Enabled and Order states. Calculate auto/ideal width for columns. Count fixed/stretch
     * columns. Process columns in their visible orders as we are building the Prev/Next indices.
     */
    count_fixed : i32 = 0 // Number of columns that have fixed sizing policies
    count_stretch : i32 = 0 // Number of columns that have stretch sizing policies
    prev_visible_column_idx : i32 = -1
    has_auto_fit_request := false
    has_resizable := false
    stretch_sum_width_auto : f32 = 0.0
    fixed_max_width_auto : f32 = 0.0
    table.has_unmeasured_stretch_width = false
    table.has_stretch_weight_auto = false
    for order_n in 0..<columns_count {
        column_n :: table_display_order_to_index(table, order_n)
        column :: table_column(table, column_n)

        /*
         * Clear column setup if not submitted by user. Currently we make it mandatory to call TableSetupColumn() every
         * frame. It would easily work without but we're not ready to guarantee it since e.g. names need resubmission
         * anyway. We take a slight shortcut but in theory we could be calling TableSetupColumn() here with dummy
         * values, it should yield the same effect.
         */
        if cast[i32](table.decl_columns_count) <= column_n {
            table_setup_column_flags(table, column, ImGuiTableColumnFlags_None)
            column.name_offset = -1
            column.id = 0
            column.user_data = 0
            column.init_stretch_weight_or_width = -1.0
        }

        // Update Enabled state, mark settings and sort specs dirty
        if (table.flags & ImGuiTableFlags_Hideable) == 0 || (column.flags & ImGuiTableColumnFlags_NoHide) != 0 {
            column.is_user_enabled_next_frame = true
        }
        if column.is_user_enabled != column.is_user_enabled_next_frame {
            column.is_user_enabled = column.is_user_enabled_next_frame
            table.is_settings_dirty = true
        }
        column.is_enabled = column.is_user_enabled && (column.flags & ImGuiTableColumnFlags_Disabled) == 0
        column.is_just_created = false

        if column.is_enabled != ((column.flags & ImGuiTableColumnFlags_DefaultHide) == 0) {
            table.is_default_visibility = false
        }
        if column_n != order_n {
            table.is_default_display_order = false
        }

        if column.sort_order != -1 && !column.is_enabled {
            table.is_sort_specs_dirty = true
        }
        if column.sort_order > 0 && (table.flags & ImGuiTableFlags_SortMulti) == 0 {
            table.is_sort_specs_dirty = true
        }

        // Auto-fit unsized columns
        start_auto_fit :: if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0 {
            column.width_request < 0.0
        }
        else {
            column.stretch_weight < 0.0
        }
        if start_auto_fit {
            // Fit for three frames
            column.auto_fit_queue = (1 << 3) - 1
            column.cannot_skip_items_queue = (1 << 3) - 1
        }

        if !column.is_enabled {
            column.index_within_enabled_set = -1
            continue
        }

        // Mark as enabled and link to previous/next enabled column
        column.prev_enabled_column = cast[ImGuiTableColumnIdx](prev_visible_column_idx)
        column.next_enabled_column = -1
        if prev_visible_column_idx != -1 {
            table_column(table, prev_visible_column_idx).next_enabled_column = cast[ImGuiTableColumnIdx](column_n)
        }
        else {
            table.left_most_enabled_column = cast[ImGuiTableColumnIdx](column_n)
        }
        column.index_within_enabled_set = table.columns_enabled_count
        table.columns_enabled_count += 1
        im_bit_array_set_bit(table.enabled_mask_by_index, column_n)
        im_bit_array_set_bit(table.enabled_mask_by_display_order, cast[i32](column.display_order))
        prev_visible_column_idx = column_n
        assert(
            column.index_within_enabled_set <= column.display_order,
            "ImGui: a table column enabled ahead of its display order"
        )

        /*
         * Calculate ideal/auto column width (that's the width required for all contents to be visible without
         * clipping). Combine width from regular rows + width from headers unless requested not to.
         */
        if !column.is_preserve_width_auto && table.instance_current == 0 {
            // Until Tables: Columns width management is ported
            if TABLES_COLUMN_WIDTHS_PORTED {
                column.width_auto = table_get_column_width_auto(table, column)
            }
        }

        // Non-resizable columns keep their requested width (apply user value regardless of IsPreserveWidthAuto)
        column_is_resizable :: (column.flags & ImGuiTableColumnFlags_NoResize) == 0
        if column_is_resizable {
            has_resizable = true
        }
        if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0
            && column.init_stretch_weight_or_width > 0.0
            && !column_is_resizable {
            column.width_auto = column.init_stretch_weight_or_width
        }

        if column.auto_fit_queue != 0x00 {
            has_auto_fit_request = true
        }
        if (column.flags & ImGuiTableColumnFlags_WidthStretch) != 0 {
            stretch_sum_width_auto += column.width_auto
            table.has_unmeasured_stretch_width = table.has_unmeasured_stretch_width || column.width_auto <= 0.0
            count_stretch += 1
        }
        else {
            fixed_max_width_auto = max(fixed_max_width_auto, column.width_auto)
            count_fixed += 1
        }
    }
    if (table.flags & ImGuiTableFlags_Sortable) != 0
        && table.sort_specs_count == 0
        && (table.flags & ImGuiTableFlags_SortTristate) == 0 {
        table.is_sort_specs_dirty = true
    }
    table.right_most_enabled_column = cast[ImGuiTableColumnIdx](prev_visible_column_idx)
    assert(
        table.left_most_enabled_column >= 0 && table.right_most_enabled_column >= 0,
        "ImGui: a table with no enabled column"
    )

    /*
     * [Part 2] Disable child window clipping while fitting columns. This is not strictly necessary but makes it
     * possible to avoid the column fitting having to wait until the first visible frame of the child container (may or
     * not be a good thing). Also see #6510.
     * FIXME-TABLE: for always auto-resizing columns may not want to do that all the time.
     */
    if has_auto_fit_request && table.outer_window != table.inner_window {
        window_must(table.inner_window).skip_items = false
    }
    if has_auto_fit_request {
        table.is_settings_dirty = true
    }

    /*
     * [Part 3] Fix column flags and record a few extra information.
     * Sum of all width for fixed and auto-resize columns, excluding width contributed by Stretch columns but including
     * spacing/padding.
     */
    sum_width_requests : f32 = 0.0
    stretch_sum_weights : f32 = 0.0 // Sum of all weights for stretch columns.
    table.left_most_stretched_column = -1
    table.right_most_stretched_column = -1
    for column_n in 0..<columns_count {
        if !im_bit_array_test_bit(table.enabled_mask_by_index, column_n) {
            continue
        }
        column :: table_column(table, column_n)

        column_is_resizable :: (column.flags & ImGuiTableColumnFlags_NoResize) == 0
        if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0 {
            // Apply same widths policy
            width_auto := column.width_auto
            if table_sizing_policy == ImGuiTableFlags_SizingFixedSame
                && (column.auto_fit_queue != 0x00 || !column_is_resizable) {
                width_auto = fixed_max_width_auto
            }

            /*
             * Apply automatic width
             * Latch initial size for fixed columns and update it constantly for auto-resizing column (unless clipped!)
             */
            if column.auto_fit_queue != 0x00 {
                column.width_request = width_auto
            }
            else if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0
                && !column_is_resizable
                && column.is_request_output {
                column.width_request = width_auto
            }

            /*
             * FIXME-TABLE: Increase minimum size during init frame to avoid biasing auto-fitting widgets
             * (e.g. TextWrapped) too much. Otherwise what tends to happen is that TextWrapped would output a very
             * large height (= first frame scrollbar display very off + clipper would skip lots of items).
             * This is merely making the side-effect less extreme, but doesn't properly fix it.
             * FIXME: Move this to ->WidthGiven to avoid temporary lossiness?
             * FIXME: This breaks IsPreserveWidthAuto from not flickering if the stored WidthAuto was smaller.
             */
            if column.auto_fit_queue > 0x01 && table.is_initializing && !column.is_preserve_width_auto {
                // FIXME-TABLE: Another constant/scale?
                column.width_request = max(column.width_request, table.min_column_width * 4.0)
            }
            sum_width_requests += column.width_request
        }
        else {
            // Initialize stretch weight
            if column.auto_fit_queue != 0x00 || column.stretch_weight < 0.0 || !column_is_resizable {
                column.stretch_weight = if column.init_stretch_weight_or_width > 0.0 {
                    column.init_stretch_weight_or_width
                }
                else {
                    1.0
                }
                if table_sizing_policy == ImGuiTableFlags_SizingStretchProp
                    && !(column.init_stretch_weight_or_width > 0.0) {
                    table.has_stretch_weight_auto = true
                    // #9647
                    if stretch_sum_width_auto > 0.0 && column.width_auto > 0.0 {
                        column.stretch_weight = (column.width_auto / stretch_sum_width_auto) * cast[f32](count_stretch)
                    }
                }
            }

            stretch_sum_weights += column.stretch_weight
            if table.left_most_stretched_column == -1
                || table_column(table, cast[i32](table.left_most_stretched_column)).display_order
                    > column.display_order {
                table.left_most_stretched_column = cast[ImGuiTableColumnIdx](column_n)
            }
            if table.right_most_stretched_column == -1
                || table_column(table, cast[i32](table.right_most_stretched_column)).display_order
                    < column.display_order {
                table.right_most_stretched_column = cast[ImGuiTableColumnIdx](column_n)
            }
        }
        column.is_preserve_width_auto = false
        sum_width_requests += table.cell_padding_x * 2.0
    }
    table.columns_enabled_fixed_count = cast[ImGuiTableColumnIdx](count_fixed)
    table.columns_stretch_sum_weights = stretch_sum_weights

    // [Part 4] Apply final widths based on requested widths
    work_rect :: table.work_rect
    width_spacings :: (table.outer_padding_x * 2.0)
        + (table.cell_spacing_x1 + table.cell_spacing_x2) * cast[f32](table.columns_enabled_count - 1)
    // To synchronize decoration width of synced tables with mismatching scrollbar state (#5920)
    width_removed :: if table.has_scrollbar_y_prev && !window_must(table.inner_window).scrollbar_y {
        g.style.scrollbar_size
    }
    else {
        0.0
    }
    width_avail :: max(
        1.0,
        (if (table.flags & ImGuiTableFlags_ScrollX) != 0 && table.inner_width == 0.0 {
            rect_get_width(&table.inner_clip_rect)
        }
        else {
            rect_get_width(&work_rect)
        })
            - width_removed
    )
    width_avail_for_stretched_columns :: width_avail - width_spacings - sum_width_requests
    width_remaining_for_stretched_columns := width_avail_for_stretched_columns
    table.columns_given_width = width_spacings + (table.cell_padding_x * 2.0) * cast[f32](table.columns_enabled_count)
    for column_n in 0..<columns_count {
        if !im_bit_array_test_bit(table.enabled_mask_by_index, column_n) {
            continue
        }
        column :: table_column(table, column_n)

        // Allocate width for stretched/weighted columns (StretchWeight gets converted into WidthRequest)
        if (column.flags & ImGuiTableColumnFlags_WidthStretch) != 0 {
            weight_ratio :: column.stretch_weight / stretch_sum_weights
            column.width_request = im_trunc(
                max(width_avail_for_stretched_columns * weight_ratio, table.min_column_width) + 0.01
            )
            width_remaining_for_stretched_columns -= column.width_request
        }

        /*
         * [Resize Rule 1] The right-most Visible column is not resizable if there is at least one Stretch column
         * See additional comments in TableSetColumnWidth().
         */
        if column.next_enabled_column == -1 && table.left_most_stretched_column != -1 {
            column.flags |= ImGuiTableColumnFlags_NoDirectResize_
        }

        // Assign final width, record width in case we will need to shrink
        column.width_given = im_trunc(max(column.width_request, table.min_column_width))
        table.columns_given_width += column.width_given
    }

    /*
     * [Part 5] Redistribute stretch remainder width due to rounding (remainder width is < 1.0f * number of Stretch
     * column). Using right-to-left distribution (more likely to match resizing cursor).
     */
    if width_remaining_for_stretched_columns >= 1.0 && (table.flags & ImGuiTableFlags_PreciseWidths) == 0 {
        order_n := columns_count - 1
        loop {
            if !im_bit_array_test_bit(table.enabled_mask_by_display_order, order_n) {
                order_n -= 1
                continue
            }
            column :: table_column(table, table_display_order_to_index(table, order_n))
            if (column.flags & ImGuiTableColumnFlags_WidthStretch) == 0 {
                order_n -= 1
                continue
            }
            column.width_request += 1.0
            column.width_given += 1.0
            width_remaining_for_stretched_columns -= 1.0
            order_n -= 1
        }
        while stretch_sum_weights > 0.0 && width_remaining_for_stretched_columns >= 1.0 && order_n >= 0
    }

    /*
     * Determine if table is hovered which will be used to flag columns as hovered.
     * - In principle we'd like to use the equivalent of IsItemHovered(ImGuiHoveredFlags_AllowWhenBlockedByActiveItem),
     *   but because our item is partially submitted at this point we use ItemHoverable() and a workaround (temporarily
     *   clear ActiveId, which is equivalent to the change provided by _AllowWhenBLockedByActiveItem).
     * - This allows columns to be marked as hovered when e.g. clicking a button inside the column, or using drag and
     *   drop.
     */
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    table_instance.hovered_row_last = table_instance.hovered_row_next
    table_instance.hovered_row_next = -1
    table.hovered_column_body = -1
    table.hovered_column_border = -1
    mouse_hit_rect :: ImRect.{
        f32.[table.outer_rect.min.x, table.outer_rect.min.y],
        f32.[
            table.outer_rect.max.x,
            max(table.outer_rect.max.y, table.outer_rect.min.y + table_instance.last_outer_height)
        ]
    }
    backup_active_id :: g.active_id
    g.active_id = 0
    is_hovering_table :: item_hoverable(g, mouse_hit_rect, 0, ImGuiItemFlags_None)
    g.active_id = backup_active_id

    // Determine skewed MousePos.x to support angled headers.
    mouse_skewed_x := g.io.mouse_pos.x
    if table.angled_headers_height > 0.0 {
        if g.io.mouse_pos.y >= table.outer_rect.min.y
            && g.io.mouse_pos.y <= table.outer_rect.min.y + table.angled_headers_height {
            mouse_skewed_x += im_trunc(
                (table.outer_rect.min.y + table.angled_headers_height - g.io.mouse_pos.y) * table.angled_headers_slope
            )
        }
    }

    /*
     * [Part 6] Setup final position, offset, skip/clip states and clipping rectangles, detect hovered column
     * Process columns in their visible orders as we are comparing the visible order and adjusting host_clip_rect while
     * looping.
     */
    has_at_least_one_column_requesting_output := false
    offset_x_frozen := table.freeze_columns_count > 0
    offset_x := (if table.freeze_columns_count > 0 { table.outer_rect.min.x } else { work_rect.min.x })
        + table.outer_padding_x
        - table.cell_spacing_x1
    host_clip_rect := table.inner_clip_rect
    // host_clip_rect.Max.x += table->CellPaddingX + table->CellSpacingX2;
    im_bit_array_clear_all_bits(table.visible_mask_by_index, columns_count)
    for order_n in 0..<columns_count {
        column_n :: table_display_order_to_index(table, order_n)
        column :: table_column(table, column_n)

        // Initial nav layer: using FreezeRowsCount, NOT FreezeRowsRequest, so Header line changes layer when frozen
        column.nav_layer_current = if table.freeze_rows_count > 0 {
            cast[i8](ImGuiNavLayer.Menu)
        }
        else {
            table.nav_layer
        }

        if offset_x_frozen && cast[i32](table.freeze_columns_count) == order_n {
            offset_x += work_rect.min.x - table.outer_rect.min.x
            offset_x_frozen = false
        }

        // Clear status flags
        column.flags &= ~ImGuiTableColumnFlags_StatusMask_

        if !im_bit_array_test_bit(table.enabled_mask_by_display_order, order_n) {
            /*
             * Hidden column: clear a few fields and we are done with it for the remainder of the function.
             * We set a zero-width clip rect but set Min.y/Max.y properly to not interfere with the clipper.
             */
            column.min_x = offset_x
            column.max_x = offset_x
            column.work_min_x = offset_x
            column.clip_rect.min.x = offset_x
            column.clip_rect.max.x = offset_x
            column.width_given = 0.0
            column.clip_rect.min.y = work_rect.min.y
            column.clip_rect.max.y = FLT_MAX
            rect_clip_with_full(&column.clip_rect, host_clip_rect)
            column.is_visible_x = false
            column.is_visible_y = false
            column.is_request_output = false
            column.is_skip_items = true
            column.item_width = 1.0
            continue
        }

        // Lock start position
        column.min_x = offset_x

        /*
         * Lock width based on start position and minimum/maximum width for this position
         * Until Tables: Columns width management is ported
         */
        if TABLES_COLUMN_WIDTHS_PORTED {
            column.width_max = table_calc_max_column_width(table, column_n)
        }
        else {
            column.width_max = FLT_MAX
        }
        column.width_given = min(column.width_given, column.width_max)
        column.width_given = max(column.width_given, min(column.width_request, table.min_column_width))
        column.max_x = offset_x
            + column.width_given
            + table.cell_spacing_x1
            + table.cell_spacing_x2
            + table.cell_padding_x * 2.0

        /*
         * Lock other positions
         * - ClipRect.Min.x: Because merging draw commands doesn't compare min boundaries, we make ClipRect.Min.x match
         *   left bounds to be consistent regardless of merging.
         * - ClipRect.Max.x: using WorkMaxX instead of MaxX (aka including padding) makes things more consistent when
         *   resizing down, tho slightly detrimental to visibility in very-small column.
         * - ClipRect.Max.x: using MaxX makes it easier for header to receive hover highlight with no discontinuity and
         *   display sorting arrow.
         * - FIXME-TABLE: We want equal width columns to have equal (ClipRect.Max.x - WorkMinX) width, which means
         *   ClipRect.max.x cannot stray off host_clip_rect.Max.x else right-most column may appear shorter.
         */
        previous_instance_work_min_x :: column.work_min_x
        column.work_min_x = column.min_x + table.cell_padding_x + table.cell_spacing_x1
        column.work_max_x = column.max_x - table.cell_padding_x - table.cell_spacing_x2 // Expected max
        column.item_width = im_trunc(column.width_given * 0.65)
        column.clip_rect.min.x = column.min_x
        column.clip_rect.min.y = work_rect.min.y
        column.clip_rect.max.x = column.max_x // column->WorkMaxX;
        column.clip_rect.max.y = FLT_MAX
        rect_clip_with_full(&column.clip_rect, host_clip_rect)

        /*
         * Mark column as Clipped (not in sight)
         * Note that scrolling tables (where inner_window != outer_window) handle Y clipped earlier in BeginTable() so
         * IsVisibleY really only applies to non-scrolling tables.
         * FIXME-TABLE: Because InnerClipRect.Max.y is conservatively ==outer_window->ClipRect.Max.y, we never can mark
         * columns _Above_ the scroll line as not IsVisibleY. Taking advantage of LastOuterHeight would yield good
         * results there...
         * FIXME-TABLE: Y clipping is disabled because it effectively means not submitting will reduce contents width
         * which is fed to outer_window->DC.CursorMaxPos.x, and this may be used (e.g. typically by outer_window using
         * AlwaysAutoResize or outer_window's horizontal scrollbar, but could be something else). Possible solution to
         * preserve last known content width for clipped column. Test 'table_reported_size' fails when enabling Y
         * clipping and window is resized small.
         */
        column.is_visible_x = column.clip_rect.max.x > column.clip_rect.min.x
        column.is_visible_y = true // (column->ClipRect.Max.y > column->ClipRect.Min.y);
        is_visible :: column.is_visible_x // && column->IsVisibleY;
        if is_visible {
            im_bit_array_set_bit(table.visible_mask_by_index, column_n)
        }

        /*
         * Mark column as requesting output from user. Note that fixed + non-resizable sets are auto-fitting at all
         * times and therefore always request output.
         */
        column.is_request_output = is_visible || column.auto_fit_queue != 0 || column.cannot_skip_items_queue != 0

        /*
         * Mark column as SkipItems (ignoring all items/layout)
         * (table->HostSkipItems is a copy of inner_window->SkipItems before we cleared it above in Part 2)
         */
        column.is_skip_items = !column.is_enabled || table.host_skip_items
        if column.is_skip_items {
            assert(!is_visible, "ImGui: a table column skips its items but is visible")
        }
        if column.is_request_output && !column.is_skip_items {
            has_at_least_one_column_requesting_output = true
        }

        // Update status flags
        column.flags |= ImGuiTableColumnFlags_IsEnabled
        if is_visible {
            column.flags |= ImGuiTableColumnFlags_IsVisible
        }
        if column.sort_order != -1 {
            column.flags |= ImGuiTableColumnFlags_IsSorted
        }

        // Detect hovered column
        if is_hovering_table && mouse_skewed_x >= column.clip_rect.min.x && mouse_skewed_x < column.clip_rect.max.x {
            column.flags |= ImGuiTableColumnFlags_IsHovered
            table.hovered_column_body = cast[ImGuiTableColumnIdx](column_n)
        }

        /*
         * Alignment
         * FIXME-TABLE: This aligns based on the whole column width, not per-cell, and therefore isn't useful in
         * many cases (to be able to honor this we might be able to store a log of cell widths, per row, for
         * visible rows, but nav/programmatic scroll would have visible artifacts.)
         * if (column->Flags & ImGuiTableColumnFlags_AlignRight)
         *    column->WorkMinX = ImMax(column->WorkMinX, column->MaxX - column->ContentWidthRowsUnfrozen);
         * else if (column->Flags & ImGuiTableColumnFlags_AlignCenter)
         *    column->WorkMinX = ImLerp(column->WorkMinX, ImMax(column->StartX, column->MaxX -
         *        column->ContentWidthRowsUnfrozen), 0.5f);
         */

        // Reset content width variables
        if table.instance_current == 0 {
            column.content_max_x_frozen = column.work_min_x
            column.content_max_x_unfrozen = column.work_min_x
            column.content_max_x_headers_used = column.work_min_x
            column.content_max_x_headers_ideal = column.work_min_x
        }
        else {
            /*
             * As we store an absolute value to make per-cell updates faster, we need to offset values used for width
             * computation.
             */
            offset_from_previous_instance :: column.work_min_x - previous_instance_work_min_x
            column.content_max_x_frozen += offset_from_previous_instance
            column.content_max_x_unfrozen += offset_from_previous_instance
            column.content_max_x_headers_used += offset_from_previous_instance
            column.content_max_x_headers_ideal += offset_from_previous_instance
        }

        // Don't decrement auto-fit counters until container window got a chance to submit its items
        if table.host_skip_items == false && table.instance_current == 0 {
            column.auto_fit_queue >>= 1
            column.cannot_skip_items_queue >>= 1
        }

        if order_n < cast[i32](table.freeze_columns_count) {
            host_clip_rect.min.x = clamp(column.max_x + table.border_size, host_clip_rect.min.x, host_clip_rect.max.x)
        }

        offset_x += column.width_given + table.cell_spacing_x1 + table.cell_spacing_x2 + table.cell_padding_x * 2.0
    }

    /*
     * In case the table is visible (e.g. decorations) but all columns clipped, we keep a column visible.
     * Else if give no chance to a clipper-savvy user to submit rows and therefore total contents height used by
     * scrollbar.
     */
    if has_at_least_one_column_requesting_output == false {
        left_most :: table_column(table, cast[i32](table.left_most_enabled_column))
        left_most.is_request_output = true
        left_most.is_skip_items = false
    }

    /*
     * [Part 7] Detect/store when we are hovering the unused space after the right-most column (so e.g. context menus
     * can react on it). Clear Resizable flag if none of our column are actually resizable (either via an explicit
     * _NoResize flag, either because of using _WidthAuto/_WidthStretch). This will hide the resizing option from the
     * context menu.
     */
    unused_x1 :: max(
        table.work_rect.min.x,
        table_column(table, cast[i32](table.right_most_enabled_column)).clip_rect.max.x
    )
    if is_hovering_table && table.hovered_column_body == -1 {
        if mouse_skewed_x >= unused_x1 {
            table.hovered_column_body = cast[ImGuiTableColumnIdx](columns_count)
        }
    }
    if has_resizable == false && (table.flags & ImGuiTableFlags_Resizable) != 0 {
        table.flags &= ~ImGuiTableFlags_Resizable
    }

    table.is_active_id_alive_before_table = g.active_id_is_alive != 0

    /*
     * [Part 8] Lock actual OuterRect/WorkRect right-most position.
     * This is done late to handle the case of fixed-columns tables not claiming more widths that they need.
     * Because of this we are careful with uses of WorkRect and InnerClipRect before this point.
     */
    if table.right_most_stretched_column != -1 {
        table.flags &= ~ImGuiTableFlags_NoHostExtendX
    }
    if (table.flags & ImGuiTableFlags_NoHostExtendX) != 0 {
        border_size_outer_w :: if (table.flags & ImGuiTableFlags_BordersOuterV) != 0 { table.border_size } else { 0.0 }
        table.outer_rect.max.x = min(table.outer_rect.max.x, unused_x1 + border_size_outer_w)
        table.work_rect.max.x = table.outer_rect.max.x
        table.inner_clip_rect.max.x = clamp(
            table.outer_rect.max.x - border_size_outer_w,
            table.inner_clip_rect.min.x,
            table.inner_clip_rect.max.x
        )
    }
    inner_window :: window_must(table.inner_window)
    inner_window.parent_work_rect = table.work_rect // Used by Selectable/TreeNode highlight
    rect_shrink_clamp(
        &inner_window.parent_work_rect,
        temp_data.border_outer_sizes.min,
        temp_data.border_outer_sizes.max
    )
    table.border_x1 = table.inner_clip_rect.min.x
    table.border_x2 = table.inner_clip_rect.max.x

    /*
     * Setup window's WorkRect.Max.y for GetContentRegionAvail(). Other values will be updated in each TableBeginCell()
     * call.
     */
    window_content_max_y : f32 = 0.0
    if (table.flags & ImGuiTableFlags_NoHostExtendY) != 0 {
        window_content_max_y = table.outer_rect.max.y
    }
    else {
        window_content_max_y = max(
            inner_window.content_region_rect.max.y,
            if (table.flags & ImGuiTableFlags_ScrollY) != 0 { 0.0 } else { table.outer_rect.max.y }
        )
    }
    inner_window.work_rect.max.y = clamp(
        window_content_max_y - g.style.cell_padding.y,
        inner_window.work_rect.min.y,
        inner_window.work_rect.max.y
    )

    /*
     * [Part 9] Allocate draw channels and setup background cliprect
     * Until Tables: Drawing is ported
     */
    if TABLES_DRAWING_PORTED {
        table_setup_draw_channels(table)
    }

    // [Part 10] Hit testing on borders
    if (table.flags & ImGuiTableFlags_Resizable) != 0 {
        table_update_borders(g, table)
    }
    table_instance.last_top_headers_row_height = 0.0
    table.is_layout_locked = true
    table.is_using_headers = false

    // Highlight header
    table.highlight_column_header = -1
    if table.is_context_popup_open
        && table.context_popup_column != -1
        && table.instance_interacted == table.instance_current {
        table.highlight_column_header = table.context_popup_column
    }
    else if (table.flags & ImGuiTableFlags_HighlightHoveredColumn) != 0
        && table.hovered_column_body != -1
        && cast[i32](table.hovered_column_body) != columns_count
        && table.hovered_column_border == -1 {
        if g.active_id == 0 || (table.is_active_id_in_table || g.drag_drop_active) {
            table.highlight_column_header = table.hovered_column_body
        }
    }

    /*
     * [Part 11] Default context menu
     * - To append to this menu: you can call TableBeginContextMenuPopup()/.../EndPopup().
     * - To modify or replace this: set table->DisableDefaultContextMenu = true, then call
     *   TableBeginContextMenuPopup()/.../EndPopup().
     * - You may call TableDrawDefaultContextMenu() with selected flags to display specific sections of the default
     *   menu, e.g. TableDrawDefaultContextMenu(table, table->Flags & ~ImGuiTableFlags_Hideable) will display
     *   everything EXCEPT columns visibility options.
     */
    // Until Tables: Context Menu is ported
    if TABLES_CONTEXT_MENU_PORTED {
        if table.disable_default_context_menu == false && table_begin_context_menu_popup(g, table) {
            table_draw_default_context_menu(g, table, table.flags)
            end_popup(g)
        }
    }

    /*
     * [Part 12] Sanitize and build sort specs before we have a chance to use them for display.
     * This path will only be exercised when sort specs are modified before header rows (e.g. init or visibility
     * change)
     */
    if table.is_sort_specs_dirty && (table.flags & ImGuiTableFlags_Sortable) != 0 {
        // Until Tables: Sorting is ported
        if TABLES_SORTING_PORTED {
            table_sort_specs_build(table)
        }
    }

    /*
     * [Part 13] Setup inner window decoration size (for scrolling / nav tracking to properly take account of frozen
     * rows/columns)
     */
    if table.freeze_columns_request > 0 {
        // FIXME-FROZEN
        inner_window.deco_inner_size_x1 = table_column(
            table,
            table_display_order_to_index(table, cast[i32](table.freeze_columns_request) - 1)
        ).max_x
            - table.outer_rect.min.x
    }
    if table.freeze_rows_request > 0 {
        inner_window.deco_inner_size_y1 = table_instance.last_frozen_height
    }
    table_instance.last_frozen_height = 0.0

    bs :: &g.box_select_state
    if bs.window == inner_window && bs.unclip_mode {
        table_apply_external_unclip_rect(table, &bs.unclip_rect)
    }

    // Initial state
    if (table.flags & ImGuiTableFlags_NoClip) != 0 {
        // Until Tables: Drawing is ported
        if TABLES_DRAWING_PORTED {
            draw_list_splitter_set_current_channel(
                table_draw_splitter_must(table),
                inner_window.draw_list,
                TABLE_DRAW_CHANNEL_NOCLIP
            )
        }
    }
    else {
        // FIXME: use table->InnerClipRect?
        draw_list_push_clip_rect(
            inner_window.draw_list,
            inner_window.inner_clip_rect.min,
            inner_window.inner_clip_rect.max,
            false
        )
    }
}

// When starting a BeginMultiSelect() after table has been layout we update IsRequestOutput fields.
table_apply_external_unclip_rect :: fn(table : ptr[mut ImGuiTable], rect : ptr[mut ImRect]) {
    if rect_is_inverted(rect) {
        return void
    }
    for &column in table.columns {
        if !column.is_request_output {
            if rect_overlaps(rect^, ImRect.{f32.[column.min_x, table.work_rect.min.y], f32.[column.max_x, FLT_MAX]}) {
                column.is_request_output = true
            }
        }
    }
}

/*
 * Process hit-testing on resizing borders. Actual size change will be applied in EndTable()
 * - Set table->HoveredColumnBorder with a short delay/timer to reduce visual feedback noise.
 */
table_update_borders :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    assert((table.flags & ImGuiTableFlags_Resizable) != 0, "ImGui: TableUpdateBorders() of a table not resizable")

    /*
     * At this point OuterRect height may be zero or under actual final height, so we rely on temporal coherency and
     * use the final height from last frame. Because this is only affecting _interaction_ with columns, it is not
     * really problematic (whereas the actual visual will be displayed in EndTable() and using the current frame
     * height). Actual columns highlight/render will be performed in EndTable() and not be affected.
     */
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    hit_half_width :: im_trunc(TABLE_RESIZE_SEPARATOR_HALF_THICKNESS * g.current_dpi_scale)
    hit_y1 :: (if table.freeze_rows_count >= 1 { table.outer_rect.min.y } else { table.work_rect.min.y })
        + table.angled_headers_height
    hit_y2_body :: max(table.outer_rect.max.y, hit_y1 + table_instance.last_outer_height - table.angled_headers_height)
    hit_y2_head :: hit_y1 + table_instance.last_top_headers_row_height

    for order_n in 0..<table.columns_count {
        if !im_bit_array_test_bit(table.enabled_mask_by_display_order, order_n) {
            continue
        }

        column_n :: table_display_order_to_index(table, order_n)
        column :: table_column(table, column_n)
        if (column.flags & (ImGuiTableColumnFlags_NoResize | ImGuiTableColumnFlags_NoDirectResize_)) != 0 {
            continue
        }

        // ImGuiTableFlags_NoBordersInBodyUntilResize will be honored in TableDrawBorders()
        border_y2_hit :: if (table.flags & ImGuiTableFlags_NoBordersInBody) != 0 { hit_y2_head } else { hit_y2_body }
        if (table.flags & ImGuiTableFlags_NoBordersInBody) != 0 && table.is_using_headers == false {
            continue
        }

        if !column.is_visible_x && cast[i32](table.last_resized_column) != column_n {
            continue
        }

        column_id :: table_get_column_resize_id(table, column_n, cast[i32](table.instance_current))
        hit_rect :: ImRect.{
            f32.[column.max_x - hit_half_width, hit_y1],
            f32.[column.max_x + hit_half_width, border_y2_hit]
        }
        _ = item_add(g, hit_rect, column_id, null, ImGuiItemFlags_NoNav)
        // GetForegroundDrawList()->AddRect(hit_rect.Min, hit_rect.Max, IM_COL32(255, 0, 0, 100));

        hovered := false
        held := false
        pressed :: button_behavior(
            g,
            hit_rect,
            column_id,
            &hovered,
            &held,
            ImGuiButtonFlags_FlattenChildren
                | ImGuiButtonFlags_PressedOnClick
                | ImGuiButtonFlags_PressedOnDoubleClick
                | ImGuiButtonFlags_NoNavFocus
        )
        if pressed && is_mouse_double_clicked(g, ImGuiMouseButton.Left) {
            table_set_column_width_auto_single(table, column_n)
            clear_active_id(g)
            held = false
        }
        if held {
            if table.last_resized_column == -1 {
                table.resize_lock_min_contents_x2 = if table.right_most_enabled_column != -1 {
                    table_column(table, cast[i32](table.right_most_enabled_column)).max_x
                }
                else {
                    -FLT_MAX
                }
            }
            table.resized_column = cast[ImGuiTableColumnIdx](column_n)
            table.instance_interacted = table.instance_current
        }
        if (hovered && g.hovered_id_timer > TABLE_RESIZE_SEPARATOR_FEEDBACK_TIMER) || held {
            table.hovered_column_border = cast[ImGuiTableColumnIdx](column_n)
            set_mouse_cursor(g, ImGuiMouseCursor.ResizeEW)
        }
    }
}

/**
 * EndTable: ends the table begin_table began, which has to be the current table, and lays it out in its window.
 * Call it only when begin_table returned true.
 */
end_table :: fn(g : ptr[mut ImGuiContext]) {
    table :: match g.current_table {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "EndTable() call should only be done while in BeginTable() scope!")
            return void
        }
    }

    /*
     * This assert would be very useful to catch a common error... unfortunately it would probably trigger in some
     * cases, and for consistency user may sometimes output empty tables (and still benefit from e.g. outer border)
     * IM_ASSERT(table->IsLayoutLocked && "Table unused: never called TableNextRow(), is that the intent?");
     */

    /*
     * If the user never got to call TableNextRow() or TableNextColumn(), we call layout ourselves to ensure all our
     * code paths are consistent (instead of just hoping that TableBegin/TableEnd will work), get borders drawn, etc.
     */
    if !table.is_layout_locked {
        table_update_layout(g, table)
    }

    flags :: table.flags
    inner_window :: window_must(table.inner_window)
    outer_window :: window_must(table.outer_window)
    temp_data :: table_temp_data_must(table)
    assert(
        g.current_window == inner_window && inner_window.id == temp_data.window_id,
        "ImGui: EndTable() in another window than its BeginTable()"
    )
    assert(
        outer_window == inner_window || inner_window.parent_window == outer_window,
        "ImGui: a table's inner window isn't its outer window's child"
    )

    if table.is_inside_row {
        table_end_row(g, table)
    }

    // Context menu in columns body
    if (flags & ImGuiTableFlags_ContextMenuInBody) != 0 {
        if table.hovered_column_body != -1 && !is_any_item_hovered(g) && is_mouse_released(g, ImGuiMouseButton.Right) {
            table_open_context_menu(g, cast[i32](table.hovered_column_body))
        }
    }

    // Finalize table height
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    inner_window.dc.prev_line_size = temp_data.host_backup_prev_line_size
    inner_window.dc.layout_type = temp_data.host_backup_layout_type
    inner_window.dc.curr_line_size = temp_data.host_backup_curr_line_size
    inner_window.dc.cursor_max_pos = temp_data.host_backup_cursor_max_pos
    /*
     * Rounding final position is important as we currently don't round row height ('Demo->Tables->Outer Size' demo
     * uses non-integer heights)
     */
    inner_content_max_y :: im_ceil(table.row_pos_y2)
    assert(table.row_pos_y2 == inner_window.dc.cursor_pos.y, "ImGui: a table's last row isn't where the cursor is")
    if inner_window != outer_window {
        inner_window.dc.cursor_max_pos.y = inner_content_max_y
    }
    else if (flags & ImGuiTableFlags_NoHostExtendY) == 0 {
        // Patch OuterRect/InnerRect height
        table.outer_rect.max.y = max(table.outer_rect.max.y, inner_content_max_y)
        table.inner_rect.max.y = table.outer_rect.max.y
    }
    table.work_rect.max.y = max(table.work_rect.max.y, table.outer_rect.max.y)
    table_instance.last_outer_height = rect_get_height(&table.outer_rect)

    /*
     * Setup inner scrolling range
     * FIXME: This ideally should be done earlier, in BeginTable() SetNextWindowContentSize call, just like writing to
     * inner_window->DC.CursorMaxPos.y, but since the later is likely to be impossible to do we'd rather update both
     * axes together.
     */
    if (flags & ImGuiTableFlags_ScrollX) != 0 {
        border_size_outer_w :: if (flags & ImGuiTableFlags_BordersOuterV) != 0 { table.border_size } else { 0.0 }
        max_pos_x := inner_window.dc.cursor_max_pos.x
        if table.right_most_enabled_column != -1 {
            max_pos_x = max(
                max_pos_x,
                table_column(table, cast[i32](table.right_most_enabled_column)).work_max_x
                    + table.cell_padding_x
                    + table.outer_padding_x
                    - border_size_outer_w
            )
        }
        if table.resized_column != -1 {
            max_pos_x = max(max_pos_x, table.resize_lock_min_contents_x2)
        }
        inner_window.dc.cursor_max_pos.x = max_pos_x + temp_data.angled_headers_extra_width
    }

    // Pop clipping rect
    if (flags & ImGuiTableFlags_NoClip) == 0 {
        draw_list_pop_clip_rect(inner_window.draw_list)
    }
    inner_window.clip_rect = current_clip_rect(inner_window.draw_list)

    // Draw borders
    if (flags & ImGuiTableFlags_Borders) != 0 {
        // Until Tables: Drawing is ported
        if TABLES_DRAWING_PORTED {
            table_draw_borders(g, table)
        }
    }

    /*
     * #if 0
     * // Strip out dummy channel draw calls
     * // We have no way to prevent user submitting direct ImDrawList calls into a hidden column (but ImGui:: calls
     * // will be clipped out)
     * // Pros: remove draw calls which will have no effect. since they'll have zero-size cliprect they may be early
     * // out anyway.
     * // Cons: making it harder for users watching metrics/debugger to spot the wasted vertices.
     * if (table->DummyDrawChannel != (ImGuiTableColumnIdx)-1)
     * {
     *     ImDrawChannel* dummy_channel = &table->DrawSplitter._Channels[table->DummyDrawChannel];
     *     dummy_channel->_CmdBuffer.resize(0);
     *     dummy_channel->_IdxBuffer.resize(0);
     * }
     * #endif
     */

    // Flatten channels and merge draw calls
    splitter :: table_draw_splitter_must(table)
    draw_list_splitter_set_current_channel(splitter, inner_window.draw_list, 0)
    if (table.flags & ImGuiTableFlags_NoClip) == 0 {
        // Until Tables: Drawing is ported
        if TABLES_DRAWING_PORTED {
            table_merge_draw_channels(g, table)
        }
    }
    draw_list_splitter_merge(splitter, inner_window.draw_list)

    /*
     * Keep measuring all contents, but defer ratio-based expansion while automatic weights are provisional.
     * This also defers explicit weight constraints in mixed explicit/automatic tables for this layout.
     */
    skip_stretch_weight_constraints :: (flags & ImGuiTableFlags_SizingMask_) == ImGuiTableFlags_SizingStretchProp
        && table.has_unmeasured_stretch_width
        && table.has_stretch_weight_auto

    /*
     * Update ColumnsAutoFitWidth to get us ahead for host using our size to auto-resize without waiting for next
     * BeginTable()
     */
    auto_fit_width_for_fixed : f32 = 0.0
    auto_fit_width_for_stretched : f32 = 0.0 // Sum of all stretched columns
    /*
     * Minimum required: when not resizable, inferred from the required total width required for all contents to fit
     * in their respective stretch column (e.g. #9647)
     */
    auto_fit_width_for_stretched_min : f32 = 0.0
    for column_n in 0..<table.columns_count {
        if im_bit_array_test_bit(table.enabled_mask_by_index, column_n) {
            column :: table_column(table, column_n)
            column_width_request : f32 = 0.0
            if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0
                && (column.flags & ImGuiTableColumnFlags_NoResize) == 0 {
                column_width_request = column.width_request
            }
            else {
                // Until Tables: Columns width management is ported
                if TABLES_COLUMN_WIDTHS_PORTED {
                    column_width_request = table_get_column_width_auto(table, column)
                }
            }
            if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0 {
                auto_fit_width_for_fixed += column_width_request
            }
            else {
                auto_fit_width_for_stretched += column_width_request
            }
            if (column.flags & ImGuiTableColumnFlags_WidthStretch) != 0
                && (column.flags & ImGuiTableColumnFlags_NoResize) != 0
                && !skip_stretch_weight_constraints {
                auto_fit_width_for_this_column_to_be_fully_visible :: column_width_request
                    / (column.stretch_weight / table.columns_stretch_sum_weights)
                auto_fit_width_for_stretched_min = max(
                    auto_fit_width_for_stretched_min,
                    auto_fit_width_for_this_column_to_be_fully_visible
                )
            }
        }
    }
    width_spacings :: (table.outer_padding_x * 2.0)
        + (table.cell_spacing_x1 + table.cell_spacing_x2) * cast[f32](table.columns_enabled_count - 1)
    table.columns_auto_fit_width = width_spacings
        + (table.cell_padding_x * 2.0) * cast[f32](table.columns_enabled_count)
        + auto_fit_width_for_fixed
        + max(auto_fit_width_for_stretched, auto_fit_width_for_stretched_min)

    // Update scroll
    if (flags & ImGuiTableFlags_ScrollX) == 0 && inner_window != outer_window {
        inner_window.scroll.x = 0.0
    }
    else if table.last_resized_column != -1
        && table.resized_column == -1
        && inner_window.scrollbar_x
        && table.instance_interacted == table.instance_current {
        // When releasing a column being resized, scroll to keep the resulting column in sight
        neighbor_width_to_keep_visible :: table.min_column_width + table.cell_padding_x * 2.0
        column :: table_column(table, cast[i32](table.last_resized_column))
        if column.max_x < table.inner_clip_rect.min.x {
            set_scroll_from_pos_x_window(
                inner_window,
                column.max_x - inner_window.pos.x - neighbor_width_to_keep_visible,
                1.0
            )
        }
        else if column.max_x > table.inner_clip_rect.max.x {
            set_scroll_from_pos_x_window(
                inner_window,
                column.max_x - inner_window.pos.x + neighbor_width_to_keep_visible,
                1.0
            )
        }
    }

    // Apply resizing/dragging at the end of the frame
    if table.resized_column != -1 && table.instance_current == table.instance_interacted {
        column :: table_column(table, cast[i32](table.resized_column))
        new_x2 :: g.io.mouse_pos.x
            - g.active_id_click_offset.x
            + im_trunc(TABLE_RESIZE_SEPARATOR_HALF_THICKNESS * g.current_dpi_scale)
        new_width :: im_trunc(new_x2 - column.min_x - table.cell_spacing_x1 - table.cell_padding_x * 2.0)
        table.resized_column_next_width = new_width
    }

    table.is_active_id_in_table = g.active_id_is_alive != 0 && table.is_active_id_alive_before_table == false

    // Pop from id stack
    _ = im_assert_user_error(
        g,
        inner_window.id_stack.count > 0 && runtime.peek(inner_window.id_stack) == table_instance.table_instance_id,
        "Mismatching PushID/PopID!"
    )
    _ = im_assert_user_error(
        g,
        cast[i32](outer_window.dc.item_width_stack.count) >= temp_data.host_backup_item_width_stack_size,
        "Too many PopItemWidth!"
    )
    if table.instance_current > 0 {
        pop_id(g)
    }
    pop_id(g)

    // Restore window data that we modified
    backup_outer_max_pos :: outer_window.dc.cursor_max_pos
    inner_window.work_rect = temp_data.host_backup_work_rect
    inner_window.parent_work_rect = temp_data.host_backup_parent_work_rect
    inner_window.skip_items = table.host_skip_items
    outer_window.dc.cursor_pos = table.outer_rect.min
    outer_window.dc.item_width = temp_data.host_backup_item_width
    // Upstream sets ImVector's Size: only ever down, Too many PopItemWidth! above says so
    array_resize(&outer_window.dc.item_width_stack, cast[usize](max(temp_data.host_backup_item_width_stack_size, 0)))
    outer_window.dc.columns_offset = temp_data.host_backup_columns_offset

    /*
     * Layout in outer window
     * (FIXME: To allow auto-fit and allow desirable effect of SameLine() we dissociate 'used' vs 'ideal' size by
     * overriding CursorPosPrevLine and CursorMaxPos manually. That should be a more general layout feature, see same
     * problem e.g. #3414)
     */
    if inner_window != outer_window {
        backup_nav_layers_active_mask :: inner_window.dc.nav_layers_active_mask
        // So empty table don't appear to navigate differently.
        inner_window.dc.nav_layers_active_mask |= cast[i16](1 << cast[u32](table.nav_layer))
        g.current_table = null // To avoid error recovery recursing
        end_child(g)
        g.current_table = table
        inner_window.dc.nav_layers_active_mask = backup_nav_layers_active_mask
    }
    else {
        inner_window.dc.tree_depth -= 1
        item_size(g, rect_get_size(&table.outer_rect))
        _ = item_add(g, table.outer_rect, 0)
    }

    // Override declared contents width/height to enable auto-resize while not needlessly adding a scrollbar
    if (flags & ImGuiTableFlags_NoHostExtendX) != 0 {
        /*
         * FIXME-TABLE: Could we remove this section?
         * ColumnsAutoFitWidth may be one frame ahead here since for Fixed+NoResize is calculated from latest contents
         */
        assert((flags & ImGuiTableFlags_ScrollX) == 0, "ImGui: a table with NoHostExtendX and ScrollX")
        outer_window.dc.cursor_max_pos.x = max(
            backup_outer_max_pos.x,
            table.outer_rect.min.x + table.columns_auto_fit_width
        )
    }
    else if temp_data.user_outer_size.x <= 0.0 {
        /*
         * Some references for this: #7651 + tests "table_reported_size", "table_reported_size_outer" equivalent Y
         * block, #9352
         * - FIXME-TABLE: Would make sense to pre-compute expected scrollbar visibility/sizes to generally save a frame
         *   of feedback? See broken test in 'table_reported_size_outer'
         */
        outer_content_max_x :: table.outer_rect.min.x + table.columns_auto_fit_width
        decoration_size :: temp_data.angled_headers_extra_width
            + (if inner_window != outer_window { inner_window.scrollbar_sizes.x } else { 0.0 })
        outer_window.dc.ideal_max_pos.x = max(
            outer_window.dc.ideal_max_pos.x,
            outer_content_max_x + decoration_size - temp_data.user_outer_size.x
        )
        outer_window.dc.cursor_max_pos.x = max(
            backup_outer_max_pos.x,
            min(table.outer_rect.max.x, outer_content_max_x + decoration_size)
        )
    }
    else {
        outer_window.dc.cursor_max_pos.x = max(backup_outer_max_pos.x, table.outer_rect.max.x)
    }
    if temp_data.user_outer_size.y <= 0.0 {
        // (same comment as above)
        outer_content_size_y :: if inner_window == outer_window {
            inner_content_max_y - table.inner_rect.min.y
        }
        else {
            inner_content_max_y - inner_window.dc.cursor_start_pos.y
        }
        outer_content_max_y :: table.outer_rect.min.y + outer_content_size_y
        decoration_size :: if inner_window != outer_window { inner_window.scrollbar_sizes.y } else { 0.0 }
        outer_window.dc.ideal_max_pos.y = max(
            outer_window.dc.ideal_max_pos.y,
            outer_content_max_y + decoration_size - temp_data.user_outer_size.y
        )
        outer_window.dc.cursor_max_pos.y = max(
            backup_outer_max_pos.y,
            min(table.outer_rect.max.y, outer_content_max_y + decoration_size)
        )
    }
    else {
        /*
         * OuterRect.Max.y may already have been pushed downward from the initial value (unless
         * ImGuiTableFlags_NoHostExtendY is set)
         */
        outer_window.dc.cursor_max_pos.y = max(backup_outer_max_pos.y, table.outer_rect.max.y)
    }

    // Save settings
    if table.is_settings_dirty {
        // Until Tables: Settings (.ini data) is ported
        if TABLES_SETTINGS_PORTED {
            table_save_settings(g, table)
        }
    }
    table.is_initializing = false

    // Clear or restore current table, if any
    assert(
        g.current_window == outer_window && g.current_table == table,
        "ImGui: EndTable() left another window or table current"
    )
    assert(g.tables_temp_data_stacked > 0, "ImGui: EndTable() with no table's temporary data stacked")
    g.tables_temp_data_stacked -= 1
    g.current_table = null
    if g.tables_temp_data_stacked > 0 {
        restored_temp_data :: tables_temp_data_at(g, g.tables_temp_data_stacked - 1)
        if restored_temp_data.window_id == outer_window.id {
            restored_table :: pool_get_by_index(&g.tables, restored_temp_data.table_index)
            g.current_table = restored_table
            restored_table.temp_data = restored_temp_data
            restored_table.draw_splitter = &restored_temp_data.draw_splitter
        }
    }
    match g.current_table {
        case Some(it) => outer_window.dc.current_table_idx = pool_get_index(&g.tables, it)
        case None => outer_window.dc.current_table_idx = -1
    }
    nav_update_current_window_is_scroll_pushable_x(g)
}

/*
 * Called in TableUpdateLayout() when initializing/after loading settings.
 * 'init_mask' specify which fields to initialize.
 */
table_init_column_defaults :: fn(
    table : ptr[mut ImGuiTable],
    column : ptr[mut ImGuiTableColumn],
    // Upstream declares it an ImGuiTableColumnFlags, but tests ImGuiTableFlags in it, and its callers pass those
    init_mask : ImGuiTableFlags
) {
    flags :: column.flags
    if (init_mask & ImGuiTableFlags_Resizable) != 0 {
        init_width_or_weight :: column.init_stretch_weight_or_width
        column.width_request = if init_width_or_weight > 0.0 && (flags & ImGuiTableColumnFlags_WidthFixed) != 0 {
            init_width_or_weight
        }
        else {
            -1.0
        }
        column.stretch_weight = if init_width_or_weight > 0.0 && (flags & ImGuiTableColumnFlags_WidthStretch) != 0 {
            init_width_or_weight
        }
        else {
            -1.0
        }
        // Disable auto-fit if an explicit width/weight has been specified
        if init_width_or_weight > 0.0 {
            column.auto_fit_queue = 0x00
        }
    }
    if (init_mask & ImGuiTableFlags_Reorderable) != 0 {
        column.display_order = if (table.flags & ImGuiTableFlags_Reorderable) != 0 {
            -1
        }
        else {
            cast[ImGuiTableColumnIdx](table_column_index(table, column))
        }
    }
    if (init_mask & ImGuiTableFlags_Hideable) != 0 {
        column.is_user_enabled = (flags & ImGuiTableColumnFlags_DefaultHide) == 0
        column.is_user_enabled_next_frame = column.is_user_enabled
    }
    if (init_mask & ImGuiTableFlags_Sortable) != 0 {
        // Multiple columns using _DefaultSort will be reassigned unique SortOrder values when building the sort specs.
        column.sort_order = if (flags & ImGuiTableColumnFlags_DefaultSort) != 0 { 0 } else { -1 }
        column.sort_direction = if (flags & ImGuiTableColumnFlags_DefaultSort) != 0 {
            if (flags & ImGuiTableColumnFlags_PreferSortDescending) != 0 {
                cast[u8](ImGuiSortDirection.Descending)
            }
            else {
                cast[u8](ImGuiSortDirection.Ascending)
            }
        }
        else {
            cast[u8](ImGuiSortDirection.None)
        }
    }
}

/*
 * See "COLUMNS SIZING POLICIES" comments at the top of this file
 * If (init_width_or_weight <= 0.0f) it is ignored
 */
table_setup_column_apply :: fn(
    g : ptr[mut ImGuiContext],
    table : ptr[mut ImGuiTable],
    idx : i32,
    id : ImGuiID,
    name_offset : i16,
    flags_arg : ImGuiTableColumnFlags,
    init_width_or_weight : f32,
    user_data : ImGuiID
) {
    column :: table_column(table, idx)
    flags := flags_arg

    /*
     * Assert when passing a width or weight if policy is entirely left to default, to avoid storing width into weight
     * and vice-versa. Give a grace to users of ImGuiTableFlags_ScrollX.
     * Upstream tests ImGuiTableFlags_ScrollX in the column's flags, where it's bit 24, ImGuiTableColumnFlags_IsEnabled
     */
    if table.is_default_sizing_policy
        && (flags & ImGuiTableColumnFlags_WidthMask_) == 0
        && (cast[u32](flags) & cast[u32](ImGuiTableFlags_ScrollX)) == 0 {
        if !im_assert_user_error(
            g,
            init_width_or_weight <= 0.0,
            "TableSetupColumn(): can only specify width/weight if sizing policy is set explicitly in either Table or Column."
        ) {
            return void
        }
    }

    /*
     * When passing a width automatically enforce WidthFixed policy
     * (whereas TableSetupColumnFlags would default to WidthAuto if table is not resizable)
     */
    if (flags & ImGuiTableColumnFlags_WidthMask_) == 0 && init_width_or_weight > 0.0 {
        if (table.flags & ImGuiTableFlags_SizingMask_) == ImGuiTableFlags_SizingFixedFit
            || (table.flags & ImGuiTableFlags_SizingMask_) == ImGuiTableFlags_SizingFixedSame {
            flags |= ImGuiTableColumnFlags_WidthFixed
        }
    }
    if (flags & ImGuiTableColumnFlags_AngledHeader) != 0 {
        flags |= ImGuiTableColumnFlags_NoHeaderLabel
        table.angled_headers_count += 1
    }

    table_setup_column_flags(table, column, flags)
    column.id = id
    column.user_data = user_data
    column.name_offset = name_offset
    column.init_stretch_weight_or_width = init_width_or_weight
}

/**
 * TableSetupColumn: declares the next column of the current table, before its first row (table_next_row or
 * table_next_column); call it once for each column, every frame, or the columns go without names and flags.
 *
 * @param label Its name, shown by table_headers_row and kept with its settings; "" for none.
 * @param flags ImGuiTableColumnFlags_, without the status flags (IsEnabled and the rest).
 * @param init_width_or_weight Its width in pixels with WidthFixed, its weight with WidthStretch; 0 or less for the
 *     default. Only with a sizing policy set for the table or the column.
 * @param user_data Kept in the column, given back in its sort specs.
 */
table_setup_column :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    flags : ImGuiTableColumnFlags = 0,
    init_width_or_weight : f32 = 0.0,
    user_data : ImGuiID = 0
) {
    table :: match g.current_table {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Call should only be done while in BeginTable() scope!")
            return void
        }
    }
    if !im_assert_user_error(
        g,
        cast[i32](table.decl_columns_count) < table.columns_count,
        "TableSetupColumn(): called too many times!"
    ) {
        return void
    }
    // Table layout is locked when submitting a row or when calling BeginMultiSelect() with box-select.
    if !im_assert_user_error(g, table.is_layout_locked == false, "TableSetupColumn(): need to call before first row!") {
        return void
    }
    assert((flags & ImGuiTableColumnFlags_StatusMask_) == 0, "Illegal to pass StatusMask values to TableSetupColumn()")

    /*
     * Store name (append with zero-terminator in contiguous buffer)
     * FIXME: If we recorded the number of \n in names we could compute header row height
     */
    name_offset : i16 = -1
    if label.count != 0 {
        name_offset = cast[i16](text_buffer_size(&table.columns_names))
        text_buffer_append(&table.columns_names, label)
        text_buffer_append(&table.columns_names, "\0")
    }
    column_id :: if label.count != 0 { im_hash_str(label, 0) } else { 0 }

    // When ID changed or a column moved: defer the request until layout where we will process full reconcile.
    column_idx :: cast[i32](table.decl_columns_count)
    table.decl_columns_count += 1
    column :: table_column(table, column_idx)
    temp_data :: table_temp_data_must(table)

    // If topology change goes into reconcile mode
    if table.is_reconcile_mode == false && column.id != column_id && !table.is_new_table {
        table.is_reconcile_mode = true
        array_reserve(&temp_data.reconcile_columns_requests, cast[usize](table.columns_count - column_idx))
    }

    // Fast/common path
    if table.is_reconcile_mode == false {
        table_setup_column_apply(g, table, column_idx, column_id, name_offset, flags, init_width_or_weight, user_data)
        column.is_need_reconcile_src = false
        column.is_need_reconcile_dst = false
        old_at :: cast[usize](column_idx)
        if old_at < temp_data.old_columns_data.count {
            temp_data.old_columns_data[old_at].is_need_reconcile_src = false
        }
        return void
    }

    /*
     * Reconcile path: defer applying data to TableUpdateLayout() -> TableReconcileMovedColumns() ->
     * TableSetupColumnApply(). On column count change: search the previous columns:
     * - the live Columns[] array is truncated on shrink, so a moved column may only exist in old data.
     * - the live Columns[] array may already be partially reset.
     */
    reconcile_data := ImGuiTableReconcileColumnData.{}
    reconcile_data.id = column_id
    reconcile_data.name_offset = name_offset
    reconcile_data.flags = flags
    reconcile_data.init_width_or_weight = init_width_or_weight
    reconcile_data.user_data = user_data
    reconcile_data.column_new_idx = cast[ImGuiTableColumnIdx](column_idx)
    reconcile_data.column_old_idx = -1
    // Upstream's ImGuiTableReconcileColumnData() constructs its ColumnOldData as a new column
    reconcile_data.column_old_data = ImGuiTableColumn.{}
    array_add(&temp_data.reconcile_columns_requests, reconcile_data)
    column.name_offset = name_offset // Allow TableGetColumnName() to work before layout
    column.is_need_reconcile_src = true
    column.is_need_reconcile_dst = true
}

// NB: This was written to be similar to the logic in TableLoadSettingsForColumns().
table_reconcile_columns :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    temp_data :: table_temp_data_must(table)
    imgui_debug_log_table(g, "[table] Reconcile columns for table 0x%{08X}\n", table.id)

    dst_columns :: table.columns
    src_columns :: if temp_data.old_columns_data.count == 0 { table.columns } else { temp_data.old_columns_data }

    // Find matches for named columns.
    matches : usize = 0
    reconcile_requests :: &temp_data.reconcile_columns_requests
    for &reconcile_data in reconcile_requests^ {
        if reconcile_data.id != 0 {
            for &src_column, src_idx in src_columns {
                if src_column.id == reconcile_data.id && src_column.is_need_reconcile_src {
                    dst_column :: table_reconcile_dst_column(dst_columns, reconcile_data.column_new_idx)
                    assert(
                        src_column.is_need_reconcile_src && dst_column.is_need_reconcile_dst,
                        "ImGui: a reconciled column matched twice"
                    )
                    src_column.is_need_reconcile_src = false
                    dst_column.is_need_reconcile_dst = false
                    reconcile_data.column_old_idx = cast[ImGuiTableColumnIdx](src_idx)
                    reconcile_data.column_old_data = src_column^
                    matches += 1
                    break
                }
            }
        }
    }

    // Remaining entries are matched sequentially.
    dst_idx : usize = 0 // index in reconcile array
    if matches != reconcile_requests.count {
        for &src_column, src_idx in src_columns {
            if !src_column.is_need_reconcile_src {
                continue
            }
            loop {
                dst_idx += 1
            }
            while dst_idx < reconcile_requests.count && reconcile_requests^[dst_idx].column_old_idx != -1
            if dst_idx >= reconcile_requests.count {
                break
            }
            reconcile_data :: &reconcile_requests^[dst_idx]
            dst_column :: table_reconcile_dst_column(dst_columns, reconcile_data.column_new_idx)
            assert(
                src_column.is_need_reconcile_src && dst_column.is_need_reconcile_dst,
                "ImGui: a reconciled column matched twice"
            )
            src_column.is_need_reconcile_src = false
            dst_column.is_need_reconcile_dst = false
            reconcile_data.column_old_idx = cast[ImGuiTableColumnIdx](src_idx)
            reconcile_data.column_old_data = src_column^
        }
    }

    /*
     * Apply in the final pass. Because it is possible that src_columns == table->Columns we went through a temporary
     * copy.
     */
    for &reconcile_data in reconcile_requests^ {
        // When old column was not found clear anyway with default-constructed data (which will set IsJustCreated=true)
        table_column(table, cast[i32](reconcile_data.column_new_idx))^ = reconcile_data.column_old_data
        table_setup_column_apply(
            g,
            table,
            cast[i32](reconcile_data.column_new_idx),
            reconcile_data.id,
            reconcile_data.name_offset,
            reconcile_data.flags,
            reconcile_data.init_width_or_weight,
            reconcile_data.user_data
        )
        // Log at the end so NameOffset was copied.
        imgui_debug_log_table(
            g,
            "[table] - old % -> new % \"%\"\n",
            reconcile_data.column_old_idx,
            reconcile_data.column_new_idx,
            table_get_column_name_table(table, cast[i32](reconcile_data.column_new_idx))
        )
    }
    // Until Tables: Settings (.ini data) is ported
    if TABLES_SETTINGS_PORTED {
        table_fix_display_order(g, table)
    }
    table.is_settings_dirty = true // FIXME-RECONCILE: Necessary?
    table.is_reconcile_mode = false
    array_resize(reconcile_requests, 0) // GC-ed once in NewFrame()
}

/** dst_columns[idx] in TableReconcileColumns, which has to be one of them. The port's own. */
table_reconcile_dst_column :: fn(
    dst_columns : mut ImGuiTableColumn[],
    idx : ImGuiTableColumnIdx
) -> ptr[mut ImGuiTableColumn] {
    at :: cast[usize](idx)
    assert(idx >= 0 && at < dst_columns.count, "ImGui: a reconciled column past the table's columns")
    // Bounds: the assert's at < count, which the checks don't carry from a cast
    if at >= dst_columns.count {
        intrinsics.trap()
    }
    return &dst_columns[at]
}

/**
 * TableSetupScrollFreeze: [Public] keeps the first columns and rows of the current table in view as it scrolls,
 * before its first row; columns only with ScrollX, rows only with ScrollY.
 *
 * @param columns How many columns, from the left: from 0 to IMGUI_TABLE_MAX_COLUMNS - 1, at most the table's count.
 * @param rows How many rows, from the top: from 0 to 127.
 */
table_setup_scroll_freeze :: fn(g : ptr[mut ImGuiContext], columns : i32, rows : i32) {
    table :: match g.current_table {
        case Some(it) => it
        case None => {
            _ = im_assert_user_error(g, false, "Call should only be done while in BeginTable() scope!")
            return void
        }
    }
    assert(table.is_layout_locked == false, "TableSetupColumn(): need to call before first row!")
    assert(columns >= 0 && columns < IMGUI_TABLE_MAX_COLUMNS, "ImGui: TableSetupScrollFreeze(): too many columns")
    assert(rows >= 0 && rows < 128, "ImGui: TableSetupScrollFreeze(): too many rows") // Arbitrary limit

    inner_window :: window_must(table.inner_window)
    table.freeze_columns_request = if (table.flags & ImGuiTableFlags_ScrollX) != 0 {
        cast[ImGuiTableColumnIdx](min(columns, table.columns_count))
    }
    else {
        0
    }
    table.freeze_columns_count = if inner_window.scroll.x != 0.0 { table.freeze_columns_request } else { 0 }
    table.freeze_rows_request = if (table.flags & ImGuiTableFlags_ScrollY) != 0 {
        cast[ImGuiTableColumnIdx](rows)
    }
    else {
        0
    }
    table.freeze_rows_count = if inner_window.scroll.y != 0.0 { table.freeze_rows_request } else { 0 }
    // Make sure this is set before TableUpdateLayout() so ImGuiListClipper can benefit from it.b
    table.is_unfrozen_rows = table.freeze_rows_count == 0
}
