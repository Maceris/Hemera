package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Drawing.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_DRAWING_PORTED :: true

// [SECTION] Tables: Drawing

/*
 * - TablePushBackgroundChannel() [Internal]
 * - TablePopBackgroundChannel() [Internal]
 * - TableSetupDrawChannels() [Internal]
 * - TableMergeDrawChannels() [Internal]
 * - TableGetColumnBorderCol() [Internal]
 * - TableDrawBorders() [Internal]
 */

/*
 * FIXME: This could be abstracted and merged with PushColumnsBackground(), by creating a generic struct
 * with storage for backup cliprect + backup channel + storage for splitter pointer, new clip rect.
 * This would slightly simplify caller code.
 */

/*
 * Bg2 is used by Selectable (and possibly other widgets) to render to the background.
 * Unlike our Bg0/1 channel which we use for RowBg/CellBg/Borders and where we guarantee all shapes to be CPU-clipped,
 * the Bg2 channel being widgets-facing will rely on regular ClipRect.
 */
/** Within a table's cell: draw into the table's background channel until table_pop_background_channel. */
table_push_background_channel :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    table :: g.current_table or_else intrinsics.trap()

    // Optimization: avoid SetCurrentChannel() + PushClipRect()
    table.host_backup_inner_clip_rect = window.clip_rect
    set_window_clip_rect_before_set_channel(window, table.bg2_clip_rect_for_draw_cmd)
    draw_list_splitter_set_current_channel(
        table_draw_splitter_must(table),
        window.draw_list,
        cast[i32](table.bg2_draw_channel_current)
    )
}

/** Back to the current column's channel, after table_push_background_channel. */
table_pop_background_channel :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    table :: g.current_table or_else intrinsics.trap()

    // Optimization: avoid PopClipRect() + SetCurrentChannel()
    set_window_clip_rect_before_set_channel(window, table.host_backup_inner_clip_rect)
    draw_list_splitter_set_current_channel(
        table_draw_splitter_must(table),
        window.draw_list,
        cast[i32](table_column(table, table.current_column).draw_channel_current)
    )
}

/**
 * Also see TableBeginCell()
 *
 * @param column_n From 0 to below the current table's columns count.
 */
table_push_column_channel :: fn(g : ptr[mut ImGuiContext], column_n : i32) {
    table :: g.current_table or_else intrinsics.trap()

    // Optimization: avoid SetCurrentChannel() + PushClipRect()
    if (table.flags & ImGuiTableFlags_NoClip) != 0 {
        return void
    }
    window :: current_window_must(g)
    column :: table_column(table, column_n)
    set_window_clip_rect_before_set_channel(window, column.clip_rect)
    draw_list_splitter_set_current_channel(
        table_draw_splitter_must(table),
        window.draw_list,
        cast[i32](column.draw_channel_current)
    )
}

/** Back to the current column's channel after table_push_column_channel; nothing outside a cell. */
table_pop_column_channel :: fn(g : ptr[mut ImGuiContext]) {
    table :: g.current_table or_else intrinsics.trap()

    /*
     * Optimization: avoid PopClipRect() + SetCurrentChannel()
     * Calling TreePop() after TableNextRow() is supported.
     */
    if (table.flags & ImGuiTableFlags_NoClip) != 0 || table.current_column == -1 {
        return void
    }
    window :: current_window_must(g)
    column :: table_column(table, table.current_column)
    set_window_clip_rect_before_set_channel(window, column.clip_rect)
    draw_list_splitter_set_current_channel(
        table_draw_splitter_must(table),
        window.draw_list,
        cast[i32](column.draw_channel_current)
    )
}

/*
 * Allocate draw channels. Called by TableUpdateLayout()
 * - We allocate them following storage order instead of display order so reordering columns won't needlessly
 *   increase overall dormant memory cost.
 * - We isolate headers draw commands in their own channels instead of just altering clip rects.
 *   This is in order to facilitate merging of draw commands.
 * - After crossing FreezeRowsCount, all columns see their current draw channel changed to a second set of channels.
 * - We only use the dummy draw channel so we can push a null clipping rectangle into it without affecting other
 *   channels, while simplifying per-row/per-cell overhead. It will be empty and discarded when merged.
 * - We allocate 1 or 2 background draw channels. This is because we know TablePushBackgroundChannel() is only used for
 *   horizontal spanning. If we allowed vertical spanning we'd need one background draw channel per merge group (1-4).
 * Draw channel allocation (before merging):
 * - NoClip                       --> 2+D+1 channels: bg0/1 + bg2 + foreground (same clip rect == always 1 draw call)
 * - Clip                         --> 2+D+N channels
 * - FreezeRows                   --> 2+D+N*2 (unless scrolling value is zero)
 * - FreezeRows || FreezeColumns  --> 3+D+N*2 (unless scrolling value is zero)
 * Where D is 1 if any column is clipped or hidden (dummy channel) otherwise 0.
 */
table_setup_draw_channels :: fn(table : ptr[mut ImGuiTable]) {
    freeze_row_multiplier : i32 = if table.freeze_rows_count > 0 { 2 } else { 1 }
    channels_for_row :: if (table.flags & ImGuiTableFlags_NoClip) != 0 {
        1
    }
    else {
        cast[i32](table.columns_enabled_count)
    }
    channels_for_bg :: 1 + 1 * freeze_row_multiplier
    channels_for_dummy : i32 = if cast[i32](table.columns_enabled_count) < table.columns_count
        || !table_masks_equal(table.visible_mask_by_index, table.enabled_mask_by_index, table.columns_count) {
        1
    }
    else {
        0
    }
    channels_total :: channels_for_bg + (channels_for_row * freeze_row_multiplier) + channels_for_dummy
    inner_window :: table.inner_window or_else intrinsics.trap()
    draw_list_splitter_split(table_draw_splitter_must(table), inner_window.draw_list, channels_total)
    table.dummy_draw_channel = if channels_for_dummy > 0 {
        cast[ImGuiTableDrawChannelIdx](channels_total - 1)
    }
    else {
        // Upstream's (ImGuiTableDrawChannelIdx)-1
        0xFFFF
    }
    table.bg2_draw_channel_current = cast[ImGuiTableDrawChannelIdx](TABLE_DRAW_CHANNEL_BG2_FROZEN)
    table.bg2_draw_channel_unfrozen = if table.freeze_rows_count > 0 {
        cast[ImGuiTableDrawChannelIdx](2 + channels_for_row)
    }
    else {
        cast[ImGuiTableDrawChannelIdx](TABLE_DRAW_CHANNEL_BG2_FROZEN)
    }

    draw_channel_current := 2
    for column_n in 0..<table.columns_count {
        column :: table_column(table, column_n)
        if column.is_visible_x && column.is_visible_y {
            column.draw_channel_frozen = cast[ImGuiTableDrawChannelIdx](draw_channel_current)
            column.draw_channel_unfrozen = cast[ImGuiTableDrawChannelIdx](draw_channel_current
                + (if table.freeze_rows_count > 0 { channels_for_row + 1 } else { 0 }))
            if (table.flags & ImGuiTableFlags_NoClip) == 0 {
                draw_channel_current += 1
            }
        }
        else {
            column.draw_channel_frozen = table.dummy_draw_channel
            column.draw_channel_unfrozen = table.dummy_draw_channel
        }
        column.draw_channel_current = column.draw_channel_frozen
    }

    /*
     * Initial draw cmd starts with a BgClipRect that matches the one of its host, to facilitate merge draw commands by
     * default.
     * All our cell highlight are manually clipped with BgClipRect. When unfreezing it will be made smaller to fit
     * scrolling rect.
     * (This technically isn't part of setting up draw channels, but is reasonably related to be done here)
     */
    table.bg_clip_rect = table.inner_clip_rect
    table.bg0_clip_rect_for_draw_cmd = (table.outer_window or_else intrinsics.trap()).clip_rect
    table.bg2_clip_rect_for_draw_cmd = table.host_clip_rect
    assert(table.bg_clip_rect.min.y <= table.bg_clip_rect.max.y, "TableSetupDrawChannels: an inverted clip rect")
    if (table.flags & ImGuiTableFlags_NoHostExtendX) != 0 {
        // Don't apply to Bg0: shapes in Bg0 are already CPU clipped and it makes merging fails.
        table.bg2_clip_rect_for_draw_cmd.max.x = min(table.bg2_clip_rect_for_draw_cmd.max.x, table.bg_clip_rect.max.x)
    }
    if (table.flags & ImGuiTableFlags_NoHostExtendY) != 0 {
        // "
        table.bg2_clip_rect_for_draw_cmd.max.y = min(table.bg2_clip_rect_for_draw_cmd.max.y, table.bg_clip_rect.max.y)
    }
}

/**
 * Upstream's memcmp of two of a table's bit arrays over ImBitArrayGetStorageSizeInBytes(columns_count) bytes: whether
 * their words holding columns_count bits are the same. The port's own.
 */
table_masks_equal :: fn(a : u32[], b : u32[], columns_count : i32) -> bool {
    words :: im_bit_array_get_storage_size_in_bytes(columns_count) >> 2
    for n in 0..<min(words, min(a.count, b.count)) {
        if a[n] != b[n] {
            return false
        }
    }
    return true
}

/** The most draw channels a table splits into, 4 + 2 for each column: what TableMergeDrawChannels' masks hold. */
TABLE_MAX_DRAW_CHANNELS :: 4 + IMGUI_TABLE_MAX_COLUMNS * 2

/** The words of a bit array of TABLE_MAX_DRAW_CHANNELS bits. */
TABLE_MERGE_MASK_WORDS :: (TABLE_MAX_DRAW_CHANNELS + 31) >> 5

/** One of TableMergeDrawChannels' groups of channels to merge: upstream's MergeGroup, local to it there. */
TableMergeGroup :: struct {
    clip_rect : ImRect,
    channels_count : i32,
    /** Upstream's ImBitArrayPtr into g.TempBuffer. */
    channels_mask : u32[TABLE_MERGE_MASK_WORDS],
}

/*
 * This function reorders draw channels based on matching clip rectangle, to facilitate merging them. Called by
 * EndTable(). For simplicity we call it TableMergeDrawChannels() but in fact it only reorders channels + overwrites
 * ClipRect, actual merging is done by table->DrawSplitter.Merge() which is called right after TableMergeDrawChannels().
 *
 * Columns where the contents didn't stray off their local clip rectangle can be merged. To achieve
 * this we merge their clip rect and make them contiguous in the channel list, so they can be merged
 * by the call to DrawSplitter.Merge() following the call to this function.
 * We reorder draw commands by arranging them into a maximum of 4 distinct groups:
 *
 *   1 group:               2 groups:              2 groups:              4 groups:
 *   [ 0. ] no freeze       [ 0. ] row freeze      [ 01 ] col freeze      [ 01 ] row+col freeze
 *   [ .. ]  or no scroll   [ 2. ]  and v-scroll   [ .. ]  and h-scroll   [ 23 ]  and v+h-scroll
 *
 * Each column itself can use 1 channel (row freeze disabled) or 2 channels (row freeze enabled).
 * When the contents of a column didn't stray off its limit, we move its channels into the corresponding group
 * based on its position (within frozen rows/columns groups or not).
 * At the end of the operation our 1-4 groups will each have a ImDrawCmd using the same ClipRect.
 * This function assumes that each column is pointing to a distinct draw channel,
 * otherwise merge_group->ChannelsCount will not match set bit count of merge_group->ChannelsMask.
 *
 * Column channels will not be merged into one of the 1-4 groups in the following cases:
 * - The contents stray off its clipping rectangle (we only compare the MaxX value, not the MinX value).
 *   Direct ImDrawList calls won't be taken into account by default, if you use them make sure the ImGui:: bounds
 *   match, by e.g. calling SetCursorScreenPos().
 * - The channel uses more than one draw command itself. We drop all our attempts at merging stuff here..
 *   we could do better but it's going to be rare and probably not worth the hassle.
 * Columns for which the draw channel(s) haven't been merged with others will use their own ImDrawCmd.
 *
 * This function is particularly tricky to understand.. take a breath.
 */
table_merge_draw_channels :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    splitter :: table_draw_splitter_must(table)
    has_freeze_v :: table.freeze_rows_count > 0
    has_freeze_h :: table.freeze_columns_count > 0
    assert(splitter.current == 0, "TableMergeDrawChannels: the splitter isn't on its first channel")

    // Track which groups we are going to attempt to merge, and which channels goes into each group.
    merge_group_mask := 0x00
    merge_groups : TableMergeGroup[4] = ---
    for &merge_group in merge_groups {
        merge_group^ = TableMergeGroup.{}
    }

    /*
     * Use a reusable temp buffer for the merge masks as they are dynamically sized.
     * Upstream sizes the masks in g.TempBuffer for this table's channels; here they're arrays of the most any table
     * has, so no buffer is needed.
     */
    max_draw_channels :: 4 + table.columns_count * 2
    size_for_masks_bitarrays_one :: cast[i32](im_bit_array_get_storage_size_in_bytes(max_draw_channels))
    remaining_mask : u32[TABLE_MERGE_MASK_WORDS] = ---
    for &word in remaining_mask {
        word^ = 0
    }

    // 1. Scan channels and take note of those which can be merged
    for column_n in 0..<table.columns_count {
        if !im_bit_array_test_bit(table.visible_mask_by_index, column_n) {
            continue
        }
        column :: table_column(table, column_n)

        merge_group_sub_count :: if has_freeze_v { 2 } else { 1 }
        for merge_group_sub_n in 0..<merge_group_sub_count {
            channel_no :: cast[i32](if merge_group_sub_n == 0 {
                column.draw_channel_frozen
            }
            else {
                column.draw_channel_unfrozen
            })

            // Don't attempt to merge if there are multiple draw calls within the column
            src_channel :: channel_of(splitter, channel_no)
            src_count :: src_channel.cmd_buffer.count
            if src_count > 0 {
                // Equivalent of PopUnusedDrawCmd()
                back :: &src_channel.cmd_buffer[src_count - 1]
                if back.elem_count == 0 && back.user_callback == null {
                    _ = runtime.pop(&src_channel.cmd_buffer)
                }
            }
            if src_channel.cmd_buffer.count != 1 {
                continue
            }

            /*
             * Find out the width of this merge group and check if it will fit in our column
             * (note that we assume that rendering didn't stray on the left direction. we should need a CursorMinPos to
             * detect it)
             */
            if (column.flags & ImGuiTableColumnFlags_NoClip) == 0 {
                content_max_x :: if !has_freeze_v {
                    // No row freeze
                    max(column.content_max_x_unfrozen, column.content_max_x_headers_used)
                }
                else if merge_group_sub_n == 0 {
                    // Row freeze: use width before freeze
                    max(column.content_max_x_frozen, column.content_max_x_headers_used)
                }
                else {
                    // Row freeze: use width after freeze
                    column.content_max_x_unfrozen
                }
                if content_max_x > column.clip_rect.max.x {
                    continue
                }
            }

            merge_group_n :: (if has_freeze_h && column_n < cast[i32](table.freeze_columns_count) { 0 } else { 1 })
                + (if has_freeze_v && merge_group_sub_n == 0 { 0 } else { 2 })
            assert(channel_no < max_draw_channels, "TableMergeDrawChannels: a channel past the table's")
            merge_group :: &merge_groups[merge_group_n]
            if merge_group.channels_count == 0 {
                merge_group.clip_rect = ImRect.{f32.[FLT_MAX, FLT_MAX], f32.[-FLT_MAX, -FLT_MAX]}
            }
            im_bit_array_set_bit(merge_group.channels_mask[..], channel_no)
            merge_group.channels_count += 1
            rect_add_rect(&merge_group.clip_rect, rect_of_vec4(src_channel.cmd_buffer[0].clip_rect))
            merge_group_mask |= 1 << cast[u32](merge_group_n)
        }

        /*
         * Invalidate current draw channel
         * (we don't clear DrawChannelFrozen/DrawChannelUnfrozen solely to facilitate debugging/later inspection of
         * data)
         */
        // Upstream's (ImGuiTableDrawChannelIdx)-1
        column.draw_channel_current = 0xFFFF
    }

    /*
     * [DEBUG] Display merge groups
     * #if 0
     * if (g.IO.KeyShift)
     *     for (int merge_group_n = 0; merge_group_n < IM_COUNTOF(merge_groups); merge_group_n++)
     *     {
     *         MergeGroup* merge_group = &merge_groups[merge_group_n];
     *         if (merge_group->ChannelsCount == 0)
     *             continue;
     *         char buf[32];
     *         ImFormatString(buf, 32, "MG%d:%d", merge_group_n, merge_group->ChannelsCount);
     *         ImVec2 text_pos = merge_group->ClipRect.Min + ImVec2(4, 4);
     *         ImVec2 text_size = CalcTextSize(buf, NULL);
     *         GetForegroundDrawList()->AddRectFilled(text_pos, text_pos + text_size, IM_COL32(0, 0, 0, 255));
     *         GetForegroundDrawList()->AddText(text_pos, IM_COL32(255, 255, 0, 255), buf, NULL);
     *         GetForegroundDrawList()->AddRect(merge_group->ClipRect.Min, merge_group->ClipRect.Max, IM_COL32(255, 255, 0, 255));
     *     }
     * #endif
     */

    // 2. Rewrite channel list in our preferred order
    if merge_group_mask != 0 {
        /*
         * We skip channel 0 (Bg0/Bg1) and 1 (Bg2 frozen) from the shuffling since they won't move - see channels
         * allocation in TableSetupDrawChannels().
         */
        LEADING_DRAW_CHANNELS :: 2
        // Use shared temporary storage so the allocation gets amortized
        runtime.array_resize(&g.draw_channels_temp_merge_buffer, cast[usize](splitter.count - LEADING_DRAW_CHANNELS))
        dst_tmp : usize = 0
        im_bit_array_set_bit_range(remaining_mask[..], LEADING_DRAW_CHANNELS, splitter.count)
        im_bit_array_clear_bit(remaining_mask[..], cast[i32](table.bg2_draw_channel_unfrozen))
        assert(
            has_freeze_v == false || cast[i32](table.bg2_draw_channel_unfrozen) != TABLE_DRAW_CHANNEL_BG2_FROZEN,
            "TableMergeDrawChannels: the unfrozen Bg2 channel is the frozen one"
        )
        remaining_count := splitter.count
            - (if has_freeze_v { LEADING_DRAW_CHANNELS + 1 } else { LEADING_DRAW_CHANNELS })
        // ImRect host_rect = (table->InnerWindow == table->OuterWindow) ? table->InnerClipRect : table->HostClipRect;
        host_rect :: table.host_clip_rect
        for merge_group_n in 0..<4 {
            merge_channels_count := merge_groups[merge_group_n].channels_count
            if merge_channels_count != 0 {
                merge_group :: &merge_groups[merge_group_n]
                merge_clip_rect := merge_group.clip_rect

                /*
                 * Extend outer-most clip limits to match those of host, so draw calls can be merged even if
                 * outer-most columns have some outer padding offsetting them from their parent ClipRect.
                 * The principal cases this is dealing with are:
                 * - On a same-window table (not scrolling = single group), all fitting columns ClipRect -> will extend
                 * and match host ClipRect -> will merge
                 * - Columns can use padding and have left-most ClipRect.Min.x and right-most ClipRect.Max.x != from
                 * host ClipRect -> will extend and match host ClipRect -> will merge
                 * FIXME-TABLE FIXME-WORKRECT: We are wasting a merge opportunity on tables without scrolling if column
                 * doesn't fit within host clip rect, solely because of the half-padding difference between
                 * window->WorkRect and window->InnerClipRect.
                 */
                if (merge_group_n & 1) == 0 || !has_freeze_h {
                    merge_clip_rect.min.x = min(merge_clip_rect.min.x, host_rect.min.x)
                }
                if (merge_group_n & 2) == 0 || !has_freeze_v {
                    merge_clip_rect.min.y = min(merge_clip_rect.min.y, host_rect.min.y)
                }
                if (merge_group_n & 1) != 0 && (table.flags & ImGuiTableFlags_NoHostExtendX) == 0 {
                    merge_clip_rect.max.x = max(merge_clip_rect.max.x, host_rect.max.x)
                }
                if (merge_group_n & 2) != 0 && (table.flags & ImGuiTableFlags_NoHostExtendY) == 0 {
                    merge_clip_rect.max.y = max(merge_clip_rect.max.y, host_rect.max.y)
                }
                /*
                 * GetForegroundDrawList()->AddRect(merge_group->ClipRect.Min, merge_group->ClipRect.Max,
                 * IM_COL32(255, 0, 0, 200), 0.0f, 0, 1.0f); // [DEBUG]
                 * GetForegroundDrawList()->AddLine(merge_group->ClipRect.Min, merge_clip_rect.Min,
                 * IM_COL32(255, 100, 0, 200));
                 * GetForegroundDrawList()->AddLine(merge_group->ClipRect.Max, merge_clip_rect.Max,
                 * IM_COL32(255, 100, 0, 200));
                 */
                remaining_count -= merge_group.channels_count
                for n in 0..<min(cast[usize](size_for_masks_bitarrays_one >> 2), TABLE_MERGE_MASK_WORDS) {
                    remaining_mask[n] &= ~merge_group.channels_mask[n]
                }
                n : i32 = 0
                loop {
                    // Copy + overwrite new clip rect
                    if im_bit_array_test_bit(merge_group.channels_mask[..], n) {
                        im_bit_array_clear_bit(merge_group.channels_mask[..], n)
                        merge_channels_count -= 1

                        channel :: channel_of(splitter, n)
                        assert(
                            channel.cmd_buffer.count == 1
                                && rect_contains_rect(&merge_clip_rect, rect_of_vec4(channel.cmd_buffer[0].clip_rect)),
                            "TableMergeDrawChannels: a channel outside its group"
                        )
                        // Bounds: a channel to merge has one command, as the scan above made sure
                        if channel.cmd_buffer.count >= 1 {
                            channel.cmd_buffer[0].clip_rect = rect_to_vec4(&merge_clip_rect)
                        }
                        draw_channels_temp_merge_buffer_put(g, &dst_tmp, channel)
                    }
                    n += 1
                }
                while n < splitter.count && merge_channels_count != 0
            }

            /*
             * Make sure Bg2DrawChannelUnfrozen appears in the middle of our groups (whereas Bg0/Bg1 and Bg2 frozen are
             * fixed to 0 and 1)
             */
            if merge_group_n == 1 && has_freeze_v {
                draw_channels_temp_merge_buffer_put(
                    g,
                    &dst_tmp,
                    channel_of(splitter, cast[i32](table.bg2_draw_channel_unfrozen))
                )
            }
        }

        // Append unmergeable channels that we didn't reorder at the end of the list
        n : i32 = 0
        loop {
            if im_bit_array_test_bit(remaining_mask[..], n) {
                channel :: channel_of(splitter, n)
                draw_channels_temp_merge_buffer_put(g, &dst_tmp, channel)
                remaining_count -= 1
            }
            n += 1
        }
        while n < splitter.count && remaining_count != 0
        assert(
            dst_tmp == g.draw_channels_temp_merge_buffer.count,
            "TableMergeDrawChannels: channels lost or added in the shuffle"
        )
        for i in 0..<g.draw_channels_temp_merge_buffer.count {
            channel_of(splitter, LEADING_DRAW_CHANNELS + cast[i32](i))^ = g.draw_channels_temp_merge_buffer[i]
        }
    }
}

/**
 * Upstream's memcpy(dst_tmp++, channel, sizeof(ImDrawChannel)) in TableMergeDrawChannels: a copy of a channel into
 * the next place of g.draw_channels_temp_merge_buffer. The port's own.
 */
draw_channels_temp_merge_buffer_put :: fn(
    g : ptr[mut ImGuiContext],
    dst_tmp : ptr[mut usize],
    channel : ptr[ImDrawChannel]
) {
    at :: dst_tmp^
    // Bounds: the buffer has a place for each channel but the leading two, and each is put once
    if at >= g.draw_channels_temp_merge_buffer.count {
        assert(false, "TableMergeDrawChannels: more channels than places")
        return void
    }
    g.draw_channels_temp_merge_buffer[at] = channel^
    dst_tmp^ = at + 1
}

/** ImRect(const ImVec4&): the rectangle of a clip rect, its min x, min y, max x and max y. The port's own. */
rect_of_vec4 :: fn(v : ImVec4) -> ImRect {
    return ImRect.{f32.[v.x, v.y], f32.[v.z, v.w]}
}

/**
 * The color of a column's right border: brighter while it's hovered or resized.
 *
 * @param order_n The column's display order.
 * @param column_n The column's index.
 */
table_get_column_border_col :: fn(
    g : ptr[mut ImGuiContext],
    table : ptr[mut ImGuiTable],
    order_n : i32,
    column_n : i32
) -> u32 {
    is_hovered :: cast[i32](table.hovered_column_border) == column_n
    is_resized :: cast[i32](table.resized_column) == column_n && table.instance_interacted == table.instance_current
    is_frozen_separator :: cast[i32](table.freeze_columns_count) == order_n + 1
    if is_resized || is_hovered {
        return get_color_u32(g, if is_resized { ImGuiCol.SeparatorActive } else { ImGuiCol.SeparatorHovered })
    }
    if is_frozen_separator
        || (table.flags & (ImGuiTableFlags_NoBordersInBody | ImGuiTableFlags_NoBordersInBodyUntilResize)) != 0 {
        return table.border_color_strong
    }
    return table.border_color_light
}

/** FIXME-TABLE: This is a mess, need to redesign how we render borders (as some are also done in TableEndRow) */
table_draw_borders :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    inner_window :: table.inner_window or_else intrinsics.trap()
    outer_window :: table.outer_window or_else intrinsics.trap()
    // Note how OuterWindow->ClipRect == table->Bg0ClipRectForDrawCmd
    if !rect_overlaps(outer_window.clip_rect, table.outer_rect) {
        return void
    }

    inner_drawlist :: inner_window.draw_list
    draw_list_splitter_set_current_channel(table_draw_splitter_must(table), inner_drawlist, TABLE_DRAW_CHANNEL_BG0)
    draw_list_push_clip_rect(inner_drawlist, outer_window.clip_rect.min, outer_window.clip_rect.max, false)

    /*
     * For e.g. non scrolling table we limit vertex coordinates in order to keep ImDrawCmd AABB roughly within visible
     * range.
     */
    border_size_outer_w :: if (table.flags & ImGuiTableFlags_BordersOuterV) != 0 { table.border_size } else { 0.0 }
    border_size_outer_h :: if (table.flags & ImGuiTableFlags_BordersOuterH) != 0 { table.border_size } else { 0.0 }
    border_size_inner :: table.border_size
    draw_y2_limit :: outer_window.clip_rect.max.y + (2.0 * max(border_size_outer_h, inner_drawlist.fringe_scale))

    // Draw outer border
    if (table.flags & ImGuiTableFlags_BordersOuter) != 0 {
        /*
         * Display outer border offset by 1 which is a simple way to display it without adding an extra draw call
         * (Without the offset, in outer_window it would be rendered behind cells, because child windows are above their
         * parent. In inner_window, it won't reach out over scrollbars. Another weird solution would be to display part
         * of it in inner window, and the part that's over scrollbars in the outer window..)
         * Either solution currently won't allow us to use a larger border size: the border would be clipped.
         */
        outer_border := table.outer_rect
        // Clamp but keep bottom border non-visible.
        outer_border.max.y = min(outer_border.max.y, draw_y2_limit)
        outer_col :: table.border_color_strong
        if (table.flags & ImGuiTableFlags_BordersOuter) == ImGuiTableFlags_BordersOuter {
            draw_list_add_rect(inner_drawlist, outer_border.min, outer_border.max, outer_col, 0.0, border_size_outer_w)
        }
        else if (table.flags & ImGuiTableFlags_BordersOuterV) != 0 {
            draw_list_add_line_v(
                inner_drawlist,
                outer_border.min.x,
                outer_border.min.y,
                outer_border.max.y,
                outer_col,
                border_size_outer_w
            )
            draw_list_add_line_v(
                inner_drawlist,
                outer_border.max.x - border_size_outer_w,
                outer_border.min.y,
                outer_border.max.y,
                outer_col,
                border_size_outer_w
            )
        }
        else if (table.flags & ImGuiTableFlags_BordersOuterH) != 0 {
            draw_list_add_line_h(
                inner_drawlist,
                outer_border.min.x,
                outer_border.max.x,
                outer_border.min.y,
                outer_col,
                border_size_outer_h
            )
            draw_list_add_line_h(
                inner_drawlist,
                outer_border.min.x,
                outer_border.max.x,
                outer_border.max.y - border_size_outer_h,
                outer_col,
                border_size_outer_h
            )
        }
    }

    // Draw inner border and resizing feedback
    table_instance :: table_get_instance_data(table, cast[i32](table.instance_current))
    body_top_y :: if table.freeze_rows_count >= 1 { table.inner_rect.min.y } else { table.work_rect.min.y }
    draw_y1 :: max(table.inner_rect.min.y, body_top_y + table.angled_headers_height)
        + (if (table.flags & ImGuiTableFlags_BordersOuterH) != 0 { border_size_outer_h } else { 0.0 })
    draw_y2_body :: min(table.inner_rect.max.y - border_size_outer_h, draw_y2_limit)
    draw_y2_head :: if table.is_using_headers {
        min(draw_y2_body, body_top_y + table_instance.last_top_headers_row_height)
    }
    else {
        draw_y1
    }

    if (table.flags & ImGuiTableFlags_BordersInnerV) != 0 {
        for order_n in 0..<table.columns_count {
            if !im_bit_array_test_bit(table.enabled_mask_by_display_order, order_n) {
                continue
            }

            column_n :: table_display_order_to_index(table, order_n)
            column :: table_column(table, column_n)
            is_hovered :: cast[i32](table.hovered_column_border) == column_n
            is_resized :: cast[i32](table.resized_column) == column_n
                && table.instance_interacted == table.instance_current
            is_resizable :: (column.flags & (ImGuiTableColumnFlags_NoResize | ImGuiTableColumnFlags_NoDirectResize_))
                == 0
            is_frozen_separator :: cast[i32](table.freeze_columns_count) == order_n + 1

            /*
             * FIXME-TABLE: 1-off display hack for right-most column when resizable (!Scroll && Resizable &&
             * (NoHostExtendX || RightMostIsFixed)).
             * Fixing actual width would involve altering width_avail in layout and TableCalcMaxColumnWidth(), which
             * would drop the property ColumnsGivenWidth == Outer Allocated Width. Worth reworking, but would only make
             * sense if we accept that BorderSize affects layout.
             */
            draw_x2 := column.max_x
            if draw_x2 >= table.inner_clip_rect.max.x && draw_x2 - 1.0 <= table.inner_clip_rect.max.x {
                draw_x2 = table.inner_clip_rect.max.x
            }
            if draw_x2 >= table.inner_clip_rect.max.x && !is_resized && !is_hovered {
                continue
            }

            // Decide whether right-most column is visible
            if column.next_enabled_column == -1 && !is_resizable {
                if (table.flags & ImGuiTableFlags_SizingMask_) != ImGuiTableFlags_SizingFixedSame
                    || (table.flags & ImGuiTableFlags_NoHostExtendX) != 0 {
                    continue
                }
            }
            /*
             * FIXME-TABLE FIXME-STYLE: Assume BorderSize==1, this is problematic if we want to increase the border
             * size..
             */
            if draw_x2 <= column.clip_rect.min.x {
                continue
            }

            // Draw in outer window so right-most column won't be clipped
            draw_y2 := draw_y2_head
            if is_frozen_separator {
                draw_y2 = draw_y2_body
            }
            else if (table.flags & ImGuiTableFlags_NoBordersInBodyUntilResize) != 0 && (is_hovered || is_resized) {
                draw_y2 = draw_y2_body
            }
            else if (table.flags & (ImGuiTableFlags_NoBordersInBodyUntilResize | ImGuiTableFlags_NoBordersInBody))
                == 0 {
                draw_y2 = draw_y2_body
            }
            if draw_y2 > draw_y1 {
                draw_list_add_line_v(
                    inner_drawlist,
                    draw_x2,
                    draw_y1,
                    draw_y2,
                    table_get_column_border_col(g, table, order_n, column_n),
                    border_size_inner
                )
            }
        }
    }

    if (table.flags & ImGuiTableFlags_BordersInnerH) != 0 && table.row_pos_y2 < table.outer_rect.max.y {
        // Draw bottom-most row border between it and above outer border.
        border_y :: table.row_pos_y2
        if border_y >= table.bg_clip_rect.min.y && border_y < table.bg_clip_rect.max.y {
            draw_list_add_line_h(
                inner_drawlist,
                table.border_x1,
                table.border_x2,
                border_y,
                table.border_color_light,
                border_size_inner
            )
        }
    }

    draw_list_pop_clip_rect(inner_drawlist)
}
