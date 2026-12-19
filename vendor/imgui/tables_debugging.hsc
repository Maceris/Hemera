package imgui

import intrinsics from "base:intrinsics"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_tables.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_tables.cpp's section Tables: Debugging. The port has no IMGUI_DISABLE_DEBUG_TOOLS: these are always here, as
 * upstream's are by default.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
TABLES_DEBUGGING_PORTED :: true

// [SECTION] Tables: Debugging

/*
 * - DebugNodeTable() [Internal]
 * - DebugNodeTableSettings() [Internal]
 */

/** @return The name of a table's sizing policy, its ImGuiTableFlags_SizingMask_ bits; "N/A" for none. */
debug_node_table_get_sizing_policy_desc :: fn(sizing_policy_arg : ImGuiTableFlags) -> string {
    sizing_policy :: sizing_policy_arg & ImGuiTableFlags_SizingMask_
    if sizing_policy == ImGuiTableFlags_SizingFixedFit {
        return "FixedFit"
    }
    if sizing_policy == ImGuiTableFlags_SizingFixedSame {
        return "FixedSame"
    }
    if sizing_policy == ImGuiTableFlags_SizingStretchProp {
        return "StretchProp"
    }
    if sizing_policy == ImGuiTableFlags_SizingStretchSame {
        return "StretchSame"
    }
    return "N/A"
}

/** A tree node of the metrics window showing a table's state, its columns' and its settings'. */
debug_node_table :: fn(g : ptr[mut ImGuiContext], table : ptr[mut ImGuiTable]) {
    outer_window :: table.outer_window or_else intrinsics.trap()
    // Note that fully clipped early out scrolling tables will appear as inactive here.
    is_active :: table.last_frame_active >= g.frame_count - 2
    if !is_active {
        push_style_color(g, ImGuiCol.Text, get_style_color_vec4(g, ImGuiCol.TextDisabled))
    }
    open :: tree_node_ptr(
        g,
        cast[rawptr](table),
        "Table 0x%{08X} (% columns, in '%')%{<}",
        table.id,
        table.columns_count,
        window_name(outer_window),
        if is_active { "" } else { " *Inactive*" }
    )
    if !is_active {
        pop_style_color(g)
    }
    if is_item_hovered(g) {
        draw_list_add_rect(
            get_foreground_draw_list_window(g, outer_window),
            table.outer_rect.min,
            table.outer_rect.max,
            im_col32(255, 255, 0, 255)
        )
    }
    if is_item_visible(g) && table.hovered_column_body != -1 {
        draw_list_add_rect(
            get_foreground_draw_list_window(g, outer_window),
            get_item_rect_min(g),
            get_item_rect_max(g),
            im_col32(255, 255, 0, 255)
        )
    }
    if !open {
        return void
    }
    if table.instance_current > 0 {
        text(
            g,
            "** % instances of same table! Some data below will refer to last instance.",
            table.instance_current + 1
        )
    }
    if g.io.config_debug_is_debugger_present {
        if debug_break_button(g, "**DebugBreak**", "in BeginTable()") {
            g.debug_break_in_table = table.id
        }
        same_line(g)
    }

    clear_settings :: small_button(g, "Clear settings")
    bullet_text(
        g,
        "OuterRect: Pos: (%{.1},%{.1}) Size: (%{.1},%{.1}) Sizing: '%'",
        table.outer_rect.min.x,
        table.outer_rect.min.y,
        rect_get_width(&table.outer_rect),
        rect_get_height(&table.outer_rect),
        debug_node_table_get_sizing_policy_desc(table.flags)
    )
    bullet_text(
        g,
        "ColumnsGivenWidth: %{.1}, ColumnsAutoFitWidth: %{.1}, InnerWidth: %{.1}%{<}",
        table.columns_given_width,
        table.columns_auto_fit_width,
        table.inner_width,
        if table.inner_width == 0.0 { " (auto)" } else { "" }
    )
    bullet_text(
        g,
        "CellPaddingX: %{.1}, CellSpacingX: %{.1}/%{.1}, OuterPaddingX: %{.1}",
        table.cell_padding_x,
        table.cell_spacing_x1,
        table.cell_spacing_x2,
        table.outer_padding_x
    )
    bullet_text(
        g,
        "HoveredColumnBody: %, HoveredColumnBorder: %",
        table.hovered_column_body,
        table.hovered_column_border
    )
    bullet_text(
        g,
        "ResizedColumn: %, HeldHeaderColumn: %, ReorderColumn: %",
        table.last_resized_column,
        table.last_held_header_column,
        table.reorder_column
    )
    for n in 0..<cast[i32](table.instance_current) + 1 {
        table_instance :: table_get_instance_data(table, n)
        bullet_text(
            g,
            "Instance %: HoveredRow: %, LastOuterHeight: %{.2}",
            n,
            table_instance.hovered_row_last,
            table_instance.last_outer_height
        )
    }
    // BulletText("BgDrawChannels: %d/%d", 0, table->BgDrawChannelUnfrozen);
    sum_weights : f32 = 0.0
    for n in 0..<table.columns_count {
        if (table_column(table, n).flags & ImGuiTableColumnFlags_WidthStretch) != 0 {
            sum_weights += table_column(table, n).stretch_weight
        }
    }
    for n in 0..<table.columns_count {
        column :: table_column(table, n)
        name :: table_get_column_name_table(table, n)
        buf_bytes : u8[512]
        buf := text_buffer.make(buf_bytes[..])
        text_buffer.append_format(
            &buf,
            "Column % order % '%': offset %{+.2} to %{+.2}%{<}\n"
                + "Enabled: %{d}, VisibleX/Y: %{d}/%{d}, RequestOutput: %{d}, SkipItems: %{d}, DrawChannels: %,%\n"
                + "WidthGiven: %{.1}, Request/Auto: %{.1}/%{.1}, StretchWeight: %{.3} (%{.1}%%)\n"
                + "MinX: %{.1}, MaxX: %{.1} (%{+.1}), ClipRect: %{.1} to %{.1} (+%{.1})\n"
                + "ContentWidth: %{.1},%{.1}, HeadersUsed/Ideal %{.1}/%{.1}\n"
                + "Sort: %{d}%{<}, UserData: 0x%{08X}, Flags: 0x%{04X}: %{<}%{<}%{<}..",
            n,
            column.display_order,
            name,
            column.min_x - table.work_rect.min.x,
            column.max_x - table.work_rect.min.x,
            if n < cast[i32](table.freeze_columns_request) { " (Frozen)" } else { "" },
            column.is_enabled,
            column.is_visible_x,
            column.is_visible_y,
            column.is_request_output,
            column.is_skip_items,
            column.draw_channel_frozen,
            column.draw_channel_unfrozen,
            column.width_given,
            column.width_request,
            column.width_auto,
            column.stretch_weight,
            if column.stretch_weight > 0.0 { (column.stretch_weight / sum_weights) * 100.0 } else { 0.0 },
            column.min_x,
            column.max_x,
            column.max_x - column.min_x,
            column.clip_rect.min.x,
            column.clip_rect.max.x,
            column.clip_rect.max.x - column.clip_rect.min.x,
            column.content_max_x_frozen - column.work_min_x,
            column.content_max_x_unfrozen - column.work_min_x,
            column.content_max_x_headers_used - column.work_min_x,
            column.content_max_x_headers_ideal - column.work_min_x,
            column.sort_order,
            if column.sort_direction == cast[u8](ImGuiSortDirection.Ascending) {
                " (Asc)"
            }
            else if column.sort_direction == cast[u8](ImGuiSortDirection.Descending) {
                " (Des)"
            }
            else {
                ""
            },
            column.user_data,
            column.flags,
            if (column.flags & ImGuiTableColumnFlags_WidthStretch) != 0 { "WidthStretch " } else { "" },
            if (column.flags & ImGuiTableColumnFlags_WidthFixed) != 0 { "WidthFixed " } else { "" },
            if (column.flags & ImGuiTableColumnFlags_NoResize) != 0 { "NoResize " } else { "" }
        )
        bullet(g)
        _ = selectable(g, text_buffer.as_string(&buf))
        if is_item_hovered(g) {
            r :: ImRect.{f32.[column.min_x, table.outer_rect.min.y], f32.[column.max_x, table.outer_rect.max.y]}
            draw_list_add_rect(
                get_foreground_draw_list_window(g, outer_window),
                r.min,
                r.max,
                im_col32(255, 255, 0, 255)
            )
        }
    }
    match table_get_bound_settings(g, table) {
        case Some(settings) => debug_node_table_settings(g, settings, table)
        case None => {}
    }
    if clear_settings {
        // Queue a call to TableResetSettings()
        table.is_reset_all_request = true
    }
    tree_pop(g)
}

/**
 * A tree node of the metrics window showing a table's settings.
 *
 * @param table_arg The table they're for, to outline it when hovered; null to find it by the settings' ID.
 */
debug_node_table_settings :: fn(
    g : ptr[mut ImGuiContext],
    settings : ptr[mut ImGuiTableSettings],
    table_arg : ptr[mut ImGuiTable]?
) {
    if settings.id == 0 {
        push_id_ptr(g, cast[rawptr](settings))
    }
    open :: tree_node_ptr(
        g,
        cast[rawptr](cast[usize](settings.id)),
        "Settings 0x%{08X} (% columns)",
        settings.id,
        settings.columns_count
    )
    hovered :: is_item_hovered(g)
    table := table_arg
    if hovered && table == null && settings.id != 0 {
        table = table_find_by_id(g, settings.id)
    }
    if hovered {
        match table {
            case Some(
                it
            ) => draw_list_add_rect(
                get_foreground_draw_list_window(g, it.outer_window or_else intrinsics.trap()),
                it.outer_rect.min,
                it.outer_rect.max,
                im_col32(255, 255, 0, 255)
            )
            case None => {}
        }
    }
    if open {
        bullet_text(g, "SaveFlags: 0x%{08X}", settings.save_flags)
        bullet_text(g, "ColumnsCount: % (max %)", settings.columns_count, settings.columns_count_max)
        columns :: table_settings_get_column_settings(settings)
        for n in 0..<min(cast[usize](max(settings.columns_count, 0)), columns.count) {
            column_settings :: &columns[n]
            sort_dir :: if column_settings.sort_order != -1 {
                cast[ImGuiSortDirection](column_settings.sort_direction)
            }
            else {
                ImGuiSortDirection.None
            }
            bullet_text(
                g,
                "Column % Order % SortOrder %{2} % Vis % % %{7.3} ID 0x%{08X}",
                n,
                column_settings.display_order,
                column_settings.sort_order,
                if sort_dir == ImGuiSortDirection.Ascending {
                    "Asc"
                }
                else if sort_dir == ImGuiSortDirection.Descending {
                    "Des"
                }
                else {
                    "---"
                },
                column_settings.is_enabled,
                if column_settings.is_stretch != 0 { "Weight" } else { "Width " },
                column_settings.width_or_weight,
                column_settings.id
            )
        }
        tree_pop(g)
    }
    if settings.id == 0 {
        pop_id(g)
    }
}
