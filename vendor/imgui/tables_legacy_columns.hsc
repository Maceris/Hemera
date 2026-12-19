package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Columns, BeginColumns, EndColumns, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_LEGACY_COLUMNS_PORTED :: true

/*
 * [SECTION] Columns, BeginColumns, EndColumns, etc.
 * (This is a legacy API, prefer using BeginTable/EndTable!)
 */

// FIXME: sizing is lossy when columns width is very small (default width may turn negative etc.)

/*
 * - SetWindowClipRectBeforeSetChannel() [Internal]
 * - GetColumnIndex()
 * - GetColumnsCount()
 * - GetColumnOffset()
 * - GetColumnWidth()
 * - SetColumnOffset()
 * - SetColumnWidth()
 * - PushColumnClipRect() [Internal]
 * - PushColumnsBackground() [Internal]
 * - PopColumnsBackground() [Internal]
 * - FindOrCreateColumns() [Internal]
 * - GetColumnsID() [Internal]
 * - BeginColumns()
 * - NextColumn()
 * - EndColumns()
 * - Columns()
 */

/*
 * [Internal] Small optimization to avoid calls to PopClipRect/SetCurrentChannel/PushClipRect in sequences,
 * they would meddle many times with the underlying ImDrawCmd.
 * Instead, we do a preemptive overwrite of clipping rectangle _without_ altering the command-buffer and let
 * the subsequent single call to SetCurrentChannel() do its thing once.
 */
set_window_clip_rect_before_set_channel :: fn(window : ptr[mut ImGuiWindow], clip_rect : ImRect) {
    clip_rect_vec4 :: rect_to_vec4(&clip_rect)
    window.clip_rect = clip_rect
    window.draw_list.cmd_header.clip_rect = clip_rect_vec4
    stack :: &window.draw_list.clip_rect_stack
    // Bounds: the draw list always has its clip rectangle pushed while a window draws in it
    if stack.count == 0 {
        assert(false, "SetWindowClipRectBeforeSetChannel: no clip rectangle pushed")
        return void
    }
    stack[stack.count - 1] = clip_rect_vec4
}

/** columns->Columns[column_index], where upstream trusts the index. The port's own. */
old_column :: fn(columns : ptr[mut ImGuiOldColumns], column_index : i32) -> ptr[mut ImGuiOldColumnData] {
    at :: cast[usize](column_index)
    // Bounds: an index from 0 to the columns count, which has count + 1 entries
    if column_index < 0 || at >= columns.columns.count {
        assert(false, "ImGui: no such column")
        intrinsics.trap()
    }
    return &columns.columns[at]
}

/** @return The current column of the current window's columns; 0 outside them. */
get_column_index :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_return 0
    return columns.current
}

/** @return The current window's columns count; 1 outside them. */
get_columns_count :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_return 1
    return columns.count
}

/** @return The offset of a normalized offset in the columns' width, in pixels. */
get_column_offset_from_norm :: fn(columns : ptr[ImGuiOldColumns], offset_norm : f32) -> f32 {
    return offset_norm * (columns.off_max_x - columns.off_min_x)
}

/** @return The normalized offset, 0 to 1 across the columns, of an offset in pixels. */
get_column_norm_from_offset :: fn(columns : ptr[ImGuiOldColumns], offset : f32) -> f32 {
    return offset / (columns.off_max_x - columns.off_min_x)
}

COLUMNS_HIT_RECT_HALF_THICKNESS : f32 : 4.0

/**
 * @param columns The current window's columns.
 * @param column_index The column whose border is dragged, from 1 to below the count.
 * @return Where the mouse puts that border, from the window's left in pixels.
 */
get_dragged_column_offset :: fn(
    g : ptr[mut ImGuiContext],
    columns : ptr[mut ImGuiOldColumns],
    column_index : i32
) -> f32 {
    /*
     * Active (dragged) column always follow mouse. The reason we need this is that dragging a column to the right
     * edge of an auto-resizing window creates a feedback loop because we store normalized positions. So while
     * dragging we enforce absolute positioning.
     */
    window :: current_window_must(g)
    // We are not supposed to drag column 0.
    assert(column_index > 0, "GetDraggedColumnOffset: column 0 has no border to drag")
    assert(g.active_id == columns.id + cast[ImGuiID](column_index), "GetDraggedColumnOffset: the border isn't active")

    x := g.io.mouse_pos.x
        - g.active_id_click_offset.x
        + im_trunc(COLUMNS_HIT_RECT_HALF_THICKNESS * g.current_dpi_scale)
        - window.pos.x
    x = max(x, get_column_offset(g, column_index - 1) + g.style.columns_min_spacing)
    if (columns.flags & ImGuiOldColumnFlags_NoPreserveWidths) != 0 {
        x = min(x, get_column_offset(g, column_index + 1) - g.style.columns_min_spacing)
    }

    return x
}

/**
 * @param column_index_arg From 0 to the columns count (its right edge); -1 is the current column.
 * @return Its left edge from the window's left, in pixels; 0 outside columns.
 */
get_column_offset :: fn(g : ptr[mut ImGuiContext], column_index_arg : i32) -> f32 {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_return 0.0

    column_index := column_index_arg
    if column_index < 0 {
        column_index = columns.current
    }
    assert(cast[usize](column_index) < columns.columns.count, "GetColumnOffset: no such column")

    t :: old_column(columns, column_index).offset_norm
    x_offset :: math.lerp(columns.off_min_x, columns.off_max_x, t)
    return x_offset
}

/**
 * @param column_index_arg From 0 to below the columns count; -1 is the current column.
 * @param before_resize Whether it's the width from before the border drag that's under way.
 * @return Its width in pixels.
 */
get_column_width_ex :: fn(
    columns : ptr[mut ImGuiOldColumns],
    column_index_arg : i32,
    before_resize : bool = false
) -> f32 {
    column_index := column_index_arg
    if column_index < 0 {
        column_index = columns.current
    }

    offset_norm :: if before_resize {
        old_column(columns, column_index + 1).offset_norm_before_resize
            - old_column(columns, column_index).offset_norm_before_resize
    }
    else {
        old_column(columns, column_index + 1).offset_norm - old_column(columns, column_index).offset_norm
    }
    return get_column_offset_from_norm(columns, offset_norm)
}

/**
 * @param column_index_arg From 0 to below the columns count; -1 is the current column.
 * @return Its width in pixels; outside columns, the content region's available width.
 */
get_column_width :: fn(g : ptr[mut ImGuiContext], column_index_arg : i32 = -1) -> f32 {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_return get_content_region_avail(g).x

    column_index := column_index_arg
    if column_index < 0 {
        column_index = columns.current
    }
    return get_column_offset_from_norm(
        columns,
        old_column(columns, column_index + 1).offset_norm - old_column(columns, column_index).offset_norm
    )
}

/**
 * @param column_index_arg From 0 to the columns count; -1 is the current column. Inside columns only.
 * @param offset_arg Its left edge from the window's left, in pixels.
 */
set_column_offset :: fn(g : ptr[mut ImGuiContext], column_index_arg : i32, offset_arg : f32) {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_else compute[ptr[mut ImGuiOldColumns]] {
            assert(false, "SetColumnOffset: outside columns")
            intrinsics.trap()
        }

    column_index := column_index_arg
    if column_index < 0 {
        column_index = columns.current
    }
    assert(cast[usize](column_index) < columns.columns.count, "SetColumnOffset: no such column")

    preserve_width :: (columns.flags & ImGuiOldColumnFlags_NoPreserveWidths) == 0 && column_index < columns.count - 1
    width :: if preserve_width { get_column_width_ex(columns, column_index, columns.is_being_resized) } else { 0.0 }

    offset := offset_arg
    if (columns.flags & ImGuiOldColumnFlags_NoForceWithinWindow) == 0 {
        offset = min(offset, columns.off_max_x - g.style.columns_min_spacing * cast[f32](columns.count - column_index))
    }
    old_column(columns, column_index).offset_norm = get_column_norm_from_offset(columns, offset - columns.off_min_x)

    if preserve_width {
        set_column_offset(g, column_index + 1, offset + max(g.style.columns_min_spacing, width))
    }
}

/**
 * @param column_index_arg From 0 to below the columns count; -1 is the current column. Inside columns only.
 * @param width In pixels.
 */
set_column_width :: fn(g : ptr[mut ImGuiContext], column_index_arg : i32, width : f32) {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_else compute[ptr[mut ImGuiOldColumns]] {
            assert(false, "SetColumnWidth: outside columns")
            intrinsics.trap()
        }

    column_index := column_index_arg
    if column_index < 0 {
        column_index = columns.current
    }
    set_column_offset(g, column_index + 1, get_column_offset(g, column_index) + width)
}

/** @param column_index_arg From 0 to below the columns count; -1 is the current column. Inside columns only. */
push_column_clip_rect :: fn(g : ptr[mut ImGuiContext], column_index_arg : i32) {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_else intrinsics.trap()
    column_index := column_index_arg
    if column_index < 0 {
        column_index = columns.current
    }

    column :: old_column(columns, column_index)
    push_clip_rect(g, column.clip_rect.min, column.clip_rect.max, false)
}

/*
 * Get into the columns background draw command (which is generally the same draw command as before we called
 * BeginColumns)
 */
push_columns_background :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_else intrinsics.trap()
    if columns.count == 1 {
        return void
    }

    // Optimization: avoid SetCurrentChannel() + PushClipRect()
    columns.host_backup_clip_rect = window.clip_rect
    set_window_clip_rect_before_set_channel(window, columns.host_initial_clip_rect)
    draw_list_splitter_set_current_channel(&columns.splitter, window.draw_list, 0)
}

pop_columns_background :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    columns :: window.dc.current_columns or_else intrinsics.trap()
    if columns.count == 1 {
        return void
    }

    // Optimization: avoid PopClipRect() + SetCurrentChannel()
    set_window_clip_rect_before_set_channel(window, columns.host_backup_clip_rect)
    draw_list_splitter_set_current_channel(&columns.splitter, window.draw_list, columns.current + 1)
}

/**
 * @return The window's columns of that ID, added if it has none: good until the window's columns storage next grows.
 *     Never null: optional as the section's stub declared it, which callers were written against.
 */
find_or_create_columns :: fn(window : ptr[mut ImGuiWindow], id : ImGuiID) -> ptr[mut ImGuiOldColumns]? {
    // We have few columns per window so for now we don't need bother much with turning this into a faster lookup.
    for &columns in window.columns_storage {
        if columns.id == id {
            return columns
        }
    }

    array_add(&window.columns_storage, ImGuiOldColumns.{})
    columns :: &window.columns_storage[window.columns_storage.count - 1]
    columns.id = id
    return columns
}

/**
 * @param str_id The columns' ID within the window; null for none, which hashes the count in.
 * @param columns_count Their count.
 */
get_columns_id :: fn(g : ptr[mut ImGuiContext], str_id : string?, columns_count : i32) -> ImGuiID {
    window :: get_current_window(g)

    /*
     * Differentiate column ID with an arbitrary prefix for cases where users name their columns set the same as
     * another widget.
     * In addition, when an identifier isn't explicitly provided we include the number of columns in the hash to make
     * it uniquer.
     */
    push_id_int(g, 0x11223347 + (if str_id == null { columns_count } else { 0 }))
    id :: window_get_id(g, window, str_id or_else "columns")
    pop_id(g)

    return id
}

/**
 * @param str_id The columns' ID within the window; null for none.
 * @param columns_count At least 1.
 */
begin_columns :: fn(g : ptr[mut ImGuiContext], str_id : string?, columns_count : i32, flags : ImGuiOldColumnFlags) {
    window :: get_current_window(g)

    assert(columns_count >= 1, "BeginColumns: no columns")
    // Nested columns are currently not supported
    assert(window.dc.current_columns == null, "BeginColumns: nested columns")

    // Acquire storage for the columns set
    id :: get_columns_id(g, str_id, columns_count)
    columns :: find_or_create_columns(window, id) or_else intrinsics.trap()
    assert(columns.id == id, "BeginColumns: columns of another ID")
    columns.current = 0
    columns.count = columns_count
    columns.flags = flags
    window.dc.current_columns = columns
    // Shortcut for NavUpdateCurrentWindowIsScrollPushableX();
    window.dc.nav_is_scroll_pushable_x = false

    columns.host_cursor_pos_y = window.dc.cursor_pos.y
    columns.host_cursor_max_pos_x = window.dc.cursor_max_pos.x
    columns.host_initial_clip_rect = window.clip_rect
    columns.host_backup_parent_work_rect = window.parent_work_rect
    window.parent_work_rect = window.work_rect

    /*
     * Set state for first column
     * We aim so that the right-most column will have the same clipping width as other after being clipped by parent
     * ClipRect
     */
    column_padding :: g.style.item_spacing.x
    half_clip_extend_x :: im_trunc(max(window.window_padding.x * 0.5, window.window_border_size))
    max_1 :: window.work_rect.max.x + column_padding - max(column_padding - window.window_padding.x, 0.0)
    max_2 :: window.work_rect.max.x + half_clip_extend_x
    columns.off_min_x = window.dc.indent.x - column_padding + max(column_padding - window.window_padding.x, 0.0)
    columns.off_max_x = max(min(max_1, max_2) - window.pos.x, columns.off_min_x + 1.0)
    columns.line_min_y = window.dc.cursor_pos.y
    columns.line_max_y = window.dc.cursor_pos.y

    // Clear data if columns count changed
    if columns.columns.count != 0 && columns.columns.count != cast[usize](columns_count + 1) {
        runtime.array_resize(&columns.columns, 0)
    }

    // Initialize default widths
    columns.is_first_frame = columns.columns.count == 0
    if columns.columns.count == 0 {
        runtime.array_reserve(&columns.columns, cast[usize](columns_count + 1))
        for n in 0..<columns_count + 1 {
            column := ImGuiOldColumnData.{}
            column.offset_norm = cast[f32](n) / cast[f32](columns_count)
            array_add(&columns.columns, column)
        }
    }

    for n in 0..<columns_count {
        // Compute clipping rectangle
        clip_x1 :: im_round(window.pos.x + get_column_offset(g, n))
        clip_x2 :: im_round(window.pos.x + get_column_offset(g, n + 1) - 1.0)
        column :: old_column(columns, n)
        column.clip_rect = ImRect.{f32.[clip_x1, -FLT_MAX], f32.[clip_x2, +FLT_MAX]}
        rect_clip_with_full(&column.clip_rect, window.clip_rect)
    }

    if columns.count > 1 {
        draw_list_splitter_split(&columns.splitter, window.draw_list, 1 + columns.count)
        draw_list_splitter_set_current_channel(&columns.splitter, window.draw_list, 1)
        push_column_clip_rect(g, 0)
    }

    // We don't generally store Indent.x inside ColumnsOffset because it may be manipulated by the user.
    offset_0 :: get_column_offset(g, columns.current)
    offset_1 :: get_column_offset(g, columns.current + 1)
    width :: offset_1 - offset_0
    push_item_width(g, width * 0.65)
    window.dc.columns_offset.x = max(column_padding - window.window_padding.x, 0.0)
    window.dc.cursor_pos.x = im_trunc(window.pos.x + window.dc.indent.x + window.dc.columns_offset.x)
    window.work_rect.max.x = window.pos.x + offset_1 - column_padding
    window.work_rect.max.y = window.content_region_rect.max.y
}

next_column :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    columns :: window.dc.current_columns or_return void

    if columns.count == 1 {
        window.dc.cursor_pos.x = im_trunc(window.pos.x + window.dc.indent.x + window.dc.columns_offset.x)
        assert(columns.current == 0, "NextColumn: one column, but not the first current")
        return void
    }

    // Next column
    columns.current += 1
    if columns.current == columns.count {
        columns.current = 0
    }

    pop_item_width(g)

    /*
     * Optimization: avoid PopClipRect() + SetCurrentChannel() + PushClipRect()
     * (which would needlessly attempt to update commands in the wrong channel, then pop or overwrite them),
     */
    column :: old_column(columns, columns.current)
    set_window_clip_rect_before_set_channel(window, column.clip_rect)
    draw_list_splitter_set_current_channel(&columns.splitter, window.draw_list, columns.current + 1)

    column_padding :: g.style.item_spacing.x
    columns.line_max_y = max(columns.line_max_y, window.dc.cursor_pos.y)
    if columns.current > 0 {
        /*
         * Columns 1+ ignore IndentX (by canceling it out)
         * FIXME-COLUMNS: Unnecessary, could be locked?
         */
        window.dc.columns_offset.x = get_column_offset(g, columns.current) - window.dc.indent.x + column_padding
    }
    else {
        // New row/line: column 0 honor IndentX.
        window.dc.columns_offset.x = max(column_padding - window.window_padding.x, 0.0)
        window.dc.is_same_line = false
        columns.line_min_y = columns.line_max_y
    }
    window.dc.cursor_pos.x = im_trunc(window.pos.x + window.dc.indent.x + window.dc.columns_offset.x)
    window.dc.cursor_pos.y = columns.line_min_y
    window.dc.curr_line_size = f32.[0.0, 0.0]
    window.dc.curr_line_text_base_offset = 0.0

    // FIXME-COLUMNS: Share code with BeginColumns() - move code on columns setup.
    offset_0 :: get_column_offset(g, columns.current)
    offset_1 :: get_column_offset(g, columns.current + 1)
    width :: offset_1 - offset_0
    push_item_width(g, width * 0.65)
    window.work_rect.max.x = window.pos.x + offset_1 - column_padding
}

end_columns :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    columns :: window.dc.current_columns or_else compute[ptr[mut ImGuiOldColumns]] {
            assert(false, "EndColumns: no BeginColumns")
            intrinsics.trap()
        }

    pop_item_width(g)
    if columns.count > 1 {
        pop_clip_rect(g)
        draw_list_splitter_merge(&columns.splitter, window.draw_list)
    }

    flags :: columns.flags
    columns.line_max_y = max(columns.line_max_y, window.dc.cursor_pos.y)
    window.dc.cursor_pos.y = columns.line_max_y
    if (flags & ImGuiOldColumnFlags_GrowParentContentsSize) == 0 {
        // Restore cursor max pos, as columns don't grow parent
        window.dc.cursor_max_pos.x = columns.host_cursor_max_pos_x
    }

    /*
     * Draw columns borders and handle resize
     * The IsBeingResized flag ensure we preserve pre-resize columns width so back-and-forth are not lossy
     */
    is_being_resized := false
    if (flags & ImGuiOldColumnFlags_NoBorder) == 0 && !window.skip_items {
        // We clip Y boundaries CPU side because very long triangles are mishandled by some GPU drivers.
        y1 :: max(columns.host_cursor_pos_y, window.clip_rect.min.y)
        y2 :: min(window.dc.cursor_pos.y, window.clip_rect.max.y)
        dragging_column : i32 = -1
        for n in 1..<columns.count {
            x :: window.pos.x + get_column_offset(g, n)
            column_id :: columns.id + cast[ImGuiID](n)
            column_hit_hw :: im_trunc(COLUMNS_HIT_RECT_HALF_THICKNESS * g.current_dpi_scale)
            column_hit_rect :: ImRect.{f32.[x - column_hit_hw, y1], f32.[x + column_hit_hw, y2]}
            if !item_add(g, column_hit_rect, column_id, null, ImGuiItemFlags_NoNav) {
                continue
            }

            hovered := false
            held := false
            if (flags & ImGuiOldColumnFlags_NoResize) == 0 {
                _ = button_behavior(g, column_hit_rect, column_id, &hovered, &held)
                if hovered || held {
                    set_mouse_cursor(g, ImGuiMouseCursor.ResizeEW)
                }
                if held && (old_column(columns, n).flags & ImGuiOldColumnFlags_NoResize) == 0 {
                    dragging_column = n
                }
            }

            // Draw column
            col :: get_color_u32(
                g,
                if held {
                    ImGuiCol.SeparatorActive
                }
                else if hovered {
                    ImGuiCol.SeparatorHovered
                }
                else {
                    ImGuiCol.Separator
                }
            )
            xi :: im_trunc(x)
            draw_list_add_line_v(window.draw_list, xi, y1 + 1.0, y2, col)
        }

        /*
         * Apply dragging after drawing the column lines, so our rendered lines are in sync with how items were
         * displayed during the frame.
         */
        if dragging_column != -1 {
            if !columns.is_being_resized {
                for &column in columns.columns {
                    column.offset_norm_before_resize = column.offset_norm
                }
            }
            columns.is_being_resized = true
            is_being_resized = true
            x :: get_dragged_column_offset(g, columns, dragging_column)
            set_column_offset(g, dragging_column, x)
        }
    }
    columns.is_being_resized = is_being_resized

    window.work_rect = window.parent_work_rect
    window.parent_work_rect = columns.host_backup_parent_work_rect
    window.dc.current_columns = null
    window.dc.columns_offset.x = 0.0
    window.dc.cursor_pos.x = im_trunc(window.pos.x + window.dc.indent.x + window.dc.columns_offset.x)
    nav_update_current_window_is_scroll_pushable_x(g)
}

/**
 * @param columns_count At least 1; 1 ends the current columns.
 * @param id The columns' ID within the window; null for none.
 * @param borders Whether they show borders, which can be dragged to resize them.
 */
columns :: fn(g : ptr[mut ImGuiContext], columns_count : i32 = 1, id : string? = null, borders : bool = true) {
    window :: get_current_window(g)
    assert(columns_count >= 1, "Columns: no columns")

    flags : ImGuiOldColumnFlags = if borders { 0 } else { ImGuiOldColumnFlags_NoBorder }
    // flags |= ImGuiOldColumnFlags_NoPreserveWidths; // NB: Legacy behavior
    match window.dc.current_columns {
        case Some(current) => {
            if current.count == columns_count && current.flags == flags {
                return void
            }
            end_columns(g)
        }
        case None => {}
    }

    if columns_count != 1 {
        begin_columns(g, id, columns_count, flags)
    }
}
