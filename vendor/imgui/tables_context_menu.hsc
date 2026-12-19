package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Context Menu.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_CONTEXT_MENU_PORTED :: true

// [SECTION] Tables: Context Menu

/*
 * - TableOpenContextMenu() [Internal]
 * - TableBeginContextMenuPopup() [Internal]
 * - TableDrawDefaultContextMenu() [Internal]
 */

/**
 * Use -1 to open menu not specific to a given column.
 *
 * @param column_n_arg From -1 to the current table's columns count: -1 is the current column, or none outside a
 *     cell; the count (as table_get_hovered_column gives past the last column) is none.
 */
table_open_context_menu :: fn(g : ptr[mut ImGuiContext], column_n_arg : i32 = -1) {
    table :: g.current_table or_else intrinsics.trap()
    column_n := column_n_arg
    // When called within a column automatically use this one (for consistency)
    if column_n == -1 && table.current_column != -1 {
        column_n = table.current_column
    }
    // To facilitate using with TableGetHoveredColumn()
    if column_n == table.columns_count {
        column_n = -1
    }
    assert(column_n >= -1 && column_n < table.columns_count, "TableOpenContextMenu: no such column")
    if (table.flags & (ImGuiTableFlags_Resizable | ImGuiTableFlags_Reorderable | ImGuiTableFlags_Hideable)) != 0 {
        table.is_context_popup_open = true
        table.context_popup_column = cast[ImGuiTableColumnIdx](column_n)
        table.instance_interacted = table.instance_current
        context_menu_id :: im_hash_str("##ContextMenu", table.id)
        _ = open_popup_ex(g, context_menu_id, ImGuiPopupFlags_None)
    }
}

/**
 * @param table The current table.
 * @return Whether its context menu popup is open in this instance: then fill it, and call end_popup.
 */
table_begin_context_menu_popup :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) -> bool {
    if !table.is_context_popup_open || table.instance_current != table.instance_interacted {
        return false
    }
    context_menu_id :: im_hash_str("##ContextMenu", table.id)
    if begin_popup_ex(
        g,
        context_menu_id,
        ImGuiWindowFlags_AlwaysAutoResize | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoSavedSettings
    ) {
        return true
    }
    table.is_context_popup_open = false
    return false
}

/**
 * FIXME: Copied from MenuItem() for the purpose of being able to pass _SelectOnRelease (#9312)
 *
 * @param label Shown, up to any "##"; and its ID within the window.
 * @param selected Whether it shows a check mark.
 * @param enabled Whether it can be chosen.
 * @return Whether it was chosen this frame: released on, without having been dragged to reorder.
 */
menu_item_for_column_reorder :: fn(g : ptr[mut ImGuiContext], label : string, selected : bool, enabled : bool) -> bool {
    window :: current_window_must(g)

    label_size :: calc_text_size(g, label, true)
    offsets :: &window.dc.menu_columns
    checkmark_w :: im_trunc(g.font_size * 1.20)
    // Feedback for next frame
    min_w :: menu_columns_decl_columns(offsets, 0.0, label_size.x, 0.0, checkmark_w)
    stretch_w :: max(0.0, get_content_region_avail(g).x - min_w)
    text_pos :: f32.[window.dc.cursor_pos.x, window.dc.cursor_pos.y + window.dc.curr_line_text_base_offset]

    id :: get_id(g, label)
    selectable_flags := ImGuiSelectableFlags_SelectOnRelease | ImGuiSelectableFlags_SpanAvailWidth
    if g.active_id == id {
        // Stays highlighted while dragging.
        selectable_flags |= ImGuiSelectableFlags_Highlight
    }
    // But disable toggling once moved.
    has_been_moved :: g.active_id == id && g.active_id_has_been_edited_before

    // Don't use ImGuiSelectableFlags_Disabled so that Check mark is also affected.
    begin_disabled(g, !enabled)
    // Can't use IsMouseDragging(0) as button is released already.
    ret :: selectable(g, label, false, selectable_flags, f32.[min_w, label_size.y]) && !has_been_moved
    if (g.last_item_data.status_flags & ImGuiItemStatusFlags_Visible) != 0 && selected {
        render_check_mark(
            window.draw_list,
            text_pos + f32.[cast[f32](offsets.offset_mark) + stretch_w + g.font_size * 0.40, g.font_size * 0.134 * 0.5],
            get_color_u32(g, ImGuiCol.Text),
            g.font_size * 0.866
        )
    }
    end_disabled(g)

    imgui_test_engine_item_info(
        g,
        g.last_item_data.id,
        label,
        g.last_item_data.status_flags
            | ImGuiItemStatusFlags_Checkable
            | (if selected { ImGuiItemStatusFlags_Checked } else { 0 })
    )
    return ret
}

/*
 * Output context menu into current window (generally a popup)
 * FIXME-TABLE: Ideally this should be writable by the user. Full programmatic access to that data?
 * Sections to display are pulled from 'flags_for_section_to_display', which is typically == table->Flags.
 * - ImGuiTableFlags_Resizable   -> display Sizing menu items
 * - ImGuiTableFlags_Reorderable -> display "Reset Order"
 * //- ImGuiTableFlags_Sortable   -> display sorting options (disabled)
 * - ImGuiTableFlags_Hideable    -> display columns visibility menu items
 * It means if you have a custom context menu you can call this section and omit some sections, and add your own.
 */
table_draw_default_context_menu :: fn(
    g : ptr[mut ImGuiContext],
    table : ptr[mut ImGuiTable],
    flags_for_section_to_display : ImGuiTableFlags
) {
    window :: current_window_must(g)
    if window.skip_items {
        return void
    }

    want_separator := false
    context_column_n :: if table.context_popup_column >= 0
        && cast[i32](table.context_popup_column) < table.columns_count {
        cast[i32](table.context_popup_column)
    }
    else {
        -1
    }
    context_column : ptr[mut ImGuiTableColumn]? = if context_column_n != -1 {
        table_column(table, context_column_n)
    }
    else {
        null
    }

    // Sizing
    if (flags_for_section_to_display & ImGuiTableFlags_Resizable) != 0 {
        match context_column {
            case Some(column) => {
                can_resize :: (column.flags & ImGuiTableColumnFlags_NoResize) == 0 && column.is_enabled
                // "###SizeOne"
                if menu_item(g, localize_get_msg(g, ImGuiLocKey.TableSizeOne), "", false, can_resize) {
                    table_set_column_width_auto_single(table, context_column_n)
                }
            }
            case None => {}
        }

        size_all_desc :: if table.columns_enabled_fixed_count == table.columns_enabled_count
            && (table.flags & ImGuiTableFlags_SizingMask_) != ImGuiTableFlags_SizingFixedSame {
            // "###SizeAll" All fixed
            localize_get_msg(g, ImGuiLocKey.TableSizeAllFit)
        }
        else {
            // "###SizeAll" All stretch or mixed
            localize_get_msg(g, ImGuiLocKey.TableSizeAllDefault)
        }
        if menu_item(g, size_all_desc, "") {
            table_set_column_width_auto_all(table)
        }
        want_separator = true
    }

    // Reset Order/Visibility etc.
    if (flags_for_section_to_display
        & (ImGuiTableFlags_Reorderable | ImGuiTableFlags_Hideable | ImGuiTableFlags_Resizable))
        != 0 {
        if begin_menu(g, localize_get_msg(g, ImGuiLocKey.TableReset)) {
            /*
             * if (MenuItem(LocalizeGetMsg(ImGuiLocKey_TableResetAll))) // FIXME: Hiding because altering Sort Order +
             * requesting auto-fit simultaneously has a tendency to exhibit a sizing glitch.
             *    table->IsResetAllRequest = true;
             */
            if (flags_for_section_to_display & ImGuiTableFlags_Reorderable) != 0 {
                // PS: cannot be hidden because it would mess with drag reordering.
                if menu_item(
                    g,
                    localize_get_msg(g, ImGuiLocKey.TableResetOrder),
                    "",
                    false,
                    !table.is_default_display_order
                ) {
                    table.is_reset_display_order_request = true
                }
            }
            if (flags_for_section_to_display & ImGuiTableFlags_Hideable) != 0 {
                if menu_item(
                    g,
                    localize_get_msg(g, ImGuiLocKey.TableResetVisibility),
                    "",
                    false,
                    !table.is_default_visibility
                ) {
                    table.is_reset_visibility_request = true
                }
            }
            if (flags_for_section_to_display & ImGuiTableFlags_Resizable) != 0 {
                // Can't easily implement IsDefaultSize
                if menu_item(g, localize_get_msg(g, ImGuiLocKey.TableResetSizing), "", false) {
                    table.is_reset_sizes_request = true
                }
            }
            end_menu(g)
        }
    }

    /*
     * Sorting
     * (modify TableOpenContextMenu() to add _Sortable flag if enabling this)
     * #if 0
     * if ((flags_for_section_to_display & ImGuiTableFlags_Sortable) && column != NULL && (column->Flags &
     * ImGuiTableColumnFlags_NoSort) == 0)
     * {
     *     if (want_separator)
     *         Separator();
     *     want_separator = true;
     *
     *     bool append_to_sort_specs = g.IO.KeyShift;
     *     if (MenuItem("Sort in Ascending Order", NULL, column->SortOrder != -1 && column->SortDirection ==
     *     ImGuiSortDirection_Ascending, (column->Flags & ImGuiTableColumnFlags_NoSortAscending) == 0))
     *         TableSetColumnSortDirection(table, column_n, ImGuiSortDirection_Ascending, append_to_sort_specs);
     *     if (MenuItem("Sort in Descending Order", NULL, column->SortOrder != -1 && column->SortDirection ==
     *     ImGuiSortDirection_Descending, (column->Flags & ImGuiTableColumnFlags_NoSortDescending) == 0))
     *         TableSetColumnSortDirection(table, column_n, ImGuiSortDirection_Descending, append_to_sort_specs);
     * }
     * #endif
     */

    // Hiding / Visibility
    if (flags_for_section_to_display & ImGuiTableFlags_Hideable) != 0 {
        if want_separator {
            separator(g)
        }
        want_separator = true

        /*
         * While reordering: we calculate min/max allowed range once here so we can avoid a O(N log N) in the loop
         * (because the query itself does a sweep scan).
         * This assume that reordering constraints output a single range, otherwise would need to either call
         * TableGetMaxDisplayOrderAllowed() for each item below, or cache this once per frame into columns.
         */
        // FIXME: This is a bit of a hack.
        is_reordering :: g.active_id != 0
            && g.active_id_window == g.current_window
            && table.reorder_column != -1
            && g.active_id_has_been_edited_before
        reorder_src_order :: if is_reordering {
            cast[i32](table_column(table, cast[i32](table.reorder_column)).display_order)
        }
        else {
            -1
        }
        reorder_min_order :: if is_reordering {
            table_get_max_display_order_allowed(table, reorder_src_order, 0)
        }
        else {
            0
        }
        reorder_max_order :: if is_reordering {
            table_get_max_display_order_allowed(table, reorder_src_order, table.columns_count - 1)
        }
        else {
            table.columns_count - 1
        }
        push_item_flag(g, ImGuiItemFlags_AutoClosePopups, false)
        for order_n in 0..<table.columns_count {
            column_n :: table_display_order_to_index(table, order_n)
            column :: table_column(table, column_n)
            if (column.flags & ImGuiTableColumnFlags_Disabled) != 0 {
                continue
            }

            name := table_get_column_name_table(table, column_n)
            if name == "" {
                name = "<Unknown>"
            }

            // Make sure we can't hide the last active column
            menu_item_enabled := if (column.flags & ImGuiTableColumnFlags_NoHide) != 0 { false } else { true }
            if column.is_user_enabled && table.columns_enabled_count <= 1 {
                menu_item_enabled = false
            }
            if is_reordering
                && (cast[i32](column.display_order) < reorder_min_order
                    || cast[i32](column.display_order) > reorder_max_order) {
                menu_item_enabled = false
            }
            if menu_item_for_column_reorder(g, name, column.is_user_enabled, menu_item_enabled) {
                column.is_user_enabled_next_frame = !column.is_user_enabled
            }

            /*
             * Drag to reorder
             * FIXME: It is currently not possible to reorder columns marked with ImGuiTableColumnFlags_NoHide.
             */
            if is_item_active(g)
                && is_mouse_dragging(g, ImGuiMouseButton.Left)
                && g.active_id_source == ImGuiInputSource.Mouse
                && (table.flags & ImGuiTableFlags_Reorderable) != 0 {
                /*
                 * Disable toggle in MenuItemForColumnReorder() + start dimming to display allowed reorder
                 * targets.
                 */
                g.active_id_has_been_edited_before = true
                table.reorder_column = cast[ImGuiTableColumnIdx](column_n)
                if !is_item_hovered(g) {
                    item_rect :: g.last_item_data.rect
                    reorder_dir : i32 = if g.io.mouse_pos.y < (item_rect.min.y + item_rect.max.y) * 0.5 {
                        -1
                    }
                    else {
                        +1
                    }
                    reorder_amount :: (if reorder_dir < 0 {
                        item_rect.min.y - g.io.mouse_pos.y
                    }
                    else {
                        g.io.mouse_pos.y - item_rect.max.y
                    })
                        / rect_get_height(&item_rect)
                    // Estimated target order, will be validated and clamped.
                    dst_order :: cast[i32](column.display_order) + cast[i32](im_ceil(reorder_amount)) * reorder_dir
                    table_queue_set_column_display_order(table, column_n, dst_order)
                }
            }
        }
        pop_item_flag(g)
    }
}
