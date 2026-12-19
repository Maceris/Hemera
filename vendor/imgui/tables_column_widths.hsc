package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Columns width management.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_COLUMN_WIDTHS_PORTED :: true

// [SECTION] Tables: Columns width management

/*
 * - TableCalcMaxColumnWidth() [Internal]
 * - TableGetColumnWidthAuto() [Internal]
 * - TableSetColumnWidth()
 * - TableSetColumnWidthAutoSingle() [Internal]
 * - TableSetColumnWidthAutoAll() [Internal]
 * - TableUpdateColumnsWeightFromWidth() [Internal]
 *
 * Note that actual columns widths are computed in TableUpdateLayout().
 */

/**
 * Maximum column content width given current layout. Use column->MinX so this value differs on a per-column basis.
 *
 * @param column_n From 0 to below the table's columns count.
 * @return The width in pixels, FLT_MAX when nothing limits it.
 */
table_calc_max_column_width :: fn(table : ptr[ImGuiTable], column_n : i32) -> f32 {
    column :: table_column(table, column_n)
    max_width := FLT_MAX
    min_column_distance :: table.min_column_width
        + table.cell_padding_x * 2.0
        + table.cell_spacing_x1
        + table.cell_spacing_x2
    if (table.flags & ImGuiTableFlags_ScrollX) != 0 {
        /*
         * Frozen columns can't reach beyond visible width else scrolling will naturally break.
         * (we use DisplayOrder as within a set of multiple frozen column reordering is possible)
         */
        if column.display_order < table.freeze_columns_request {
            max_width = (table.inner_clip_rect.max.x
                - cast[f32](table.freeze_columns_request - column.display_order) * min_column_distance)
                - column.min_x
            max_width = max_width - table.outer_padding_x - table.cell_padding_x - table.cell_spacing_x2
        }
    }
    else if (table.flags & ImGuiTableFlags_NoKeepColumnsVisible) == 0 {
        /*
         * If horizontal scrolling is disabled, we apply a final lossless shrinking of columns in order to make
         * sure they are all visible. Because of this we also know that all of the columns will always fit in
         * table->WorkRect and therefore in table->InnerRect (because ScrollX is off)
         * FIXME-TABLE: This is solved incorrectly but also quite a difficult problem to fix as we also want ClipRect
         * width to match.
         * See "table_width_distrib" and "table_width_keep_visible" tests
         */
        max_width = table.work_rect.max.x
            - cast[f32](table.columns_enabled_count - column.index_within_enabled_set - 1) * min_column_distance
            - column.min_x
        // max_width -= table->CellSpacingX1;
        max_width -= table.cell_spacing_x2
        max_width -= table.cell_padding_x * 2.0
        max_width -= table.outer_padding_x
    }
    return max_width
}

/**
 * Note this is meant to be stored in column->WidthAuto, please generally use the WidthAuto field
 *
 * @return The column's automatic width, in pixels: at least the table's min_column_width.
 */
table_get_column_width_auto :: fn(table : ptr[mut ImGuiTable], column : ptr[mut ImGuiTableColumn]) -> f32 {
    content_width_body :: max(column.content_max_x_frozen, column.content_max_x_unfrozen) - column.work_min_x
    content_width_headers :: column.content_max_x_headers_ideal - column.work_min_x
    width_auto := content_width_body
    if (column.flags & ImGuiTableColumnFlags_NoHeaderWidth) == 0 {
        width_auto = max(width_auto, content_width_headers)
    }

    // Non-resizable fixed columns preserve their requested width
    if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0 && column.init_stretch_weight_or_width > 0.0 {
        if (table.flags & ImGuiTableFlags_Resizable) == 0 || (column.flags & ImGuiTableColumnFlags_NoResize) != 0 {
            width_auto = column.init_stretch_weight_or_width
        }
    }

    return max(width_auto, table.min_column_width)
}

/**
 * 'width' = inner column width, without padding
 *
 * @param column_n From 0 to below the current table's columns count; the table isn't laid out yet (before its first
 *     row).
 * @param width In pixels, clamped to the column's minimum and maximum.
 */
table_set_column_width :: fn(g : ptr[mut ImGuiContext], column_n : i32, width : f32) {
    table :: g.current_table or_else compute[ptr[mut ImGuiTable]] {
            assert(false, "TableSetColumnWidth: outside a table")
            intrinsics.trap()
        }
    assert(table.is_layout_locked == false, "TableSetColumnWidth: the table is laid out already")
    assert(column_n >= 0 && column_n < table.columns_count, "TableSetColumnWidth: no such column")
    column_0 :: table_column(table, column_n)
    column_0_width := width

    /*
     * Apply constraints early
     * Compare both requested and actual given width to avoid overwriting requested width when column is stuck (minimum
     * size, bounded)
     */
    assert(table.min_column_width > 0.0, "TableSetColumnWidth: the table has no minimum column width")
    min_width :: table.min_column_width
    // Don't use TableCalcMaxColumnWidth() here as it would rely on MinX from last instance (#7933)
    max_width :: max(min_width, column_0.width_max)
    column_0_width = clamp(column_0_width, min_width, max_width)
    if column_0.width_given == column_0_width || column_0.width_request == column_0_width {
        return void
    }

    // IMGUI_DEBUG_PRINT("TableSetColumnWidth(%d, %.1f->%.1f)\n", column_0_idx, column_0->WidthGiven, column_0_width);
    column_1 : ptr[mut ImGuiTableColumn]? = if column_0.next_enabled_column != -1 {
        table_column(table, cast[i32](column_0.next_enabled_column))
    }
    else {
        null
    }

    /*
     * This is surprisingly not simple because of how we support mixing Fixed and multiple Stretch columns.
     * - All fixed: easy.
     * - All stretch: easy.
     * - One or more fixed + one stretch: easy.
     * - One or more fixed + more than one stretch: tricky.
     * Qt when manual resize is enabled only supports a single _trailing_ stretch column, we support more cases here.
     */

    /*
     * When forwarding resize from Wn| to Fn+1| we need to be considerate of the _NoResize flag on Fn+1.
     * FIXME-TABLE: Find a way to rewrite all of this so interactions feel more consistent for the user.
     * Scenarios:
     * - F1 F2 F3  resize from F1| or F2|   --> ok: alter ->WidthRequested of Fixed column. Subsequent columns will be
     * offset.
     * - F1 F2 F3  resize from F3|          --> ok: alter ->WidthRequested of Fixed column. If active, ScrollX extent
     *   can
     * be altered.
     * - F1 F2 W3  resize from F1| or F2|   --> ok: alter ->WidthRequested of Fixed column. If active, ScrollX extent
     *   can
     * be altered, but it doesn't make much sense as the Stretch column will always be minimal size.
     * - F1 F2 W3  resize from W3|          --> ok: no-op (disabled by Resize Rule 1)
     * - W1 W2 W3  resize from W1| or W2|   --> ok
     * - W1 W2 W3  resize from W3|          --> ok: no-op (disabled by Resize Rule 1)
     * - W1 F2 F3  resize from F3|          --> ok: no-op (disabled by Resize Rule 1)
     * - W1 F2     resize from F2|          --> ok: no-op (disabled by Resize Rule 1)
     * - W1 W2 F3  resize from W1| or W2|   --> ok
     * - W1 F2 W3  resize from W1| or F2|   --> ok
     * - F1 W2 F3  resize from W2|          --> ok
     * - F1 W3 F2  resize from W3|          --> ok
     * - W1 F2 F3  resize from W1|          --> ok: equivalent to resizing |F2. F3 will not move.
     * - W1 F2 F3  resize from F2|          --> ok
     * All resizes from a Wx column are locking other columns.
     */

    /*
     * Possible improvements:
     * - W1 W2 W3  resize W1|               --> to not be stuck, both W2 and W3 would stretch down. Seems possible to
     * fix. Would be most beneficial to simplify resize of all-weighted columns.
     * - W3 F1 F2  resize W3|               --> to not be stuck past F1|, both F1 and F2 would need to stretch down,
     * which would be lossy or ambiguous. Seems hard to fix.
     */

    /*
     * [Resize Rule 1] Can't resize from right of right-most visible column if there is any Stretch column. Implemented
     * in TableUpdateLayout().
     */

    /*
     * If we have all Fixed columns OR resizing a Fixed column that doesn't come after a Stretch one, we can do an
     * offsetting resize.
     * This is the preferred resize path
     */
    if (column_0.flags & ImGuiTableColumnFlags_WidthFixed) != 0 {
        if column_1 == null
            || table.left_most_stretched_column == -1
            || table_column(table, cast[i32](table.left_most_stretched_column)).display_order
                >= column_0.display_order {
            column_0.width_request = column_0_width
            table.is_settings_dirty = true
            return void
        }
    }

    /*
     * We can also use previous column if there's no next one (this is used when doing an auto-fit on the right-most
     * stretch column)
     */
    if column_1 == null && column_0.prev_enabled_column != -1 {
        column_1 = table_column(table, cast[i32](column_0.prev_enabled_column))
    }
    column_1_or_prev :: column_1 or_return void

    /*
     * Resizing from right-side of a Stretch column before a Fixed column forward sizing to left-side of fixed column.
     * (old_a + old_b == new_a + new_b) --> (new_a == old_a + old_b - new_b)
     */
    column_1_width :: max(column_1_or_prev.width_request - (column_0_width - column_0.width_request), min_width)
    column_0_width = column_0.width_request + column_1_or_prev.width_request - column_1_width
    assert(column_0_width > 0.0 && column_1_width > 0.0, "TableSetColumnWidth: a column of no width")
    column_0.width_request = column_0_width
    column_1_or_prev.width_request = column_1_width
    if ((column_0.flags | column_1_or_prev.flags) & ImGuiTableColumnFlags_WidthStretch) != 0 {
        table_update_columns_weight_from_width(table)
    }
    table.is_settings_dirty = true
}

/*
 * Disable clipping then auto-fit, will take 2 frames
 * (we don't take a shortcut for unclipped columns to reduce inconsistencies when e.g. resizing multiple columns)
 */
/** @param column_n From 0 to below the table's columns count; nothing happens for a hidden column. */
table_set_column_width_auto_single :: fn(table : ptr[mut ImGuiTable], column_n : i32) {
    // Single auto width uses auto-fit
    column :: table_column(table, column_n)
    if !column.is_enabled {
        return void
    }
    column.cannot_skip_items_queue = 1 << 0
    table.auto_fit_single_column = cast[ImGuiTableColumnIdx](column_n)
}

/*
 * FIXME: AutoFitQueue for Stretch columns can do a "reset" if InitStretchWeightOrWidth is valid, therefore might be
 * misnamed.
 */
table_set_column_width_auto_all :: fn(table : ptr[mut ImGuiTable]) {
    for column_n in 0..<table.columns_count {
        column :: table_column(table, column_n)
        // Cannot reset weight of hidden stretch column
        if !column.is_enabled && (column.flags & ImGuiTableColumnFlags_WidthStretch) == 0 {
            continue
        }
        column.cannot_skip_items_queue = 1 << 0
        column.auto_fit_queue = 1 << 1
    }
}

/** Sets the enabled stretch columns' weights from their requested widths, keeping their weights' sum. */
table_update_columns_weight_from_width :: fn(table : ptr[mut ImGuiTable]) {
    assert(
        table.left_most_stretched_column != -1 && table.right_most_stretched_column != -1,
        "TableUpdateColumnsWeightFromWidth: no stretch column"
    )

    // Measure existing quantities
    visible_weight : f32 = 0.0
    visible_width : f32 = 0.0
    for column_n in 0..<table.columns_count {
        column :: table_column(table, column_n)
        if !column.is_enabled || (column.flags & ImGuiTableColumnFlags_WidthStretch) == 0 {
            continue
        }
        assert(column.stretch_weight > 0.0, "TableUpdateColumnsWeightFromWidth: a stretch column of no weight")
        visible_weight += column.stretch_weight
        visible_width += column.width_request
    }
    assert(visible_weight > 0.0 && visible_width > 0.0, "TableUpdateColumnsWeightFromWidth: nothing to weigh")

    // Apply new weights
    for column_n in 0..<table.columns_count {
        column :: table_column(table, column_n)
        if !column.is_enabled || (column.flags & ImGuiTableColumnFlags_WidthStretch) == 0 {
            continue
        }
        column.stretch_weight = (column.width_request / visible_width) * visible_weight
        assert(column.stretch_weight > 0.0, "TableUpdateColumnsWeightFromWidth: a stretch column of no weight")
    }
}
