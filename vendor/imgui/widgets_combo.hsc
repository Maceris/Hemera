package imgui

import intrinsics from "base:intrinsics"
import linear_algebra as linalg from "std:linear_algebra"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: ComboBox.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_COMBO_PORTED :: true

// [SECTION] Widgets: ComboBox

/*
 * - CalcMaxPopupHeightFromItemCount() [Internal]
 * - BeginCombo()
 * - BeginComboPopup() [Internal]
 * - EndCombo()
 * - BeginComboPreview() [Internal]
 * - EndComboPreview() [Internal]
 * - Combo()
 */

/**
 * CalcMaxPopupHeightFromItemCount: how tall a popup is that shows so many lines of text.
 *
 * @param items_count The lines; 0 or less for no limit.
 * @return Its height in pixels, window padding included; FLT_MAX for no limit.
 */
calc_max_popup_height_from_item_count :: fn(g : ptr[mut ImGuiContext], items_count : i32) -> f32 {
    if items_count <= 0 {
        return FLT_MAX
    }
    return (g.font_size + g.style.item_spacing.y) * cast[f32](items_count)
        - g.style.item_spacing.y
        + (g.style.window_padding.y * 2)
}

/**
 * The name of the combo popup's window at a depth of nested combos, "##Combo_00" and on, as upstream's
 * ImFormatString into a char[16] writes it.
 */
combo_window_name :: fn(buffer : mut u8[], depth : i32) -> string {
    name := text_buffer.make(buffer)
    text_buffer.append_format(&name, "##Combo_%{02}", depth)
    return string_of_bytes(buffer[0..<min(name.count, buffer.count)])
}

/**
 * BeginCombo: a combo box, its preview of the current value in a frame and an arrow button beside it, which opens its
 * popup when clicked; while it's open, submit the choices (selectable) and then call end_combo.
 *
 * Takes what set_next_window_size_constraints and the like set for the next window, for the popup.
 *
 * @param label Shown to its right, up to any "##"; and its ID within the window.
 * @param preview_value Shown in the frame, up to any "##"; null for nothing (logged as nothing too, where "" logs an
 *     empty "{}").
 * @param flags ImGuiComboFlags_: not both ImGuiComboFlags_NoArrowButton and ImGuiComboFlags_NoPreview, and
 *     ImGuiComboFlags_WidthFitPreview without ImGuiComboFlags_NoPreview.
 * @return Whether the popup is open: then call end_combo after its contents.
 */
begin_combo :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    preview_value : string?,
    flags : ImGuiComboFlags = ImGuiComboFlags_None
) -> bool {
    window :: get_current_window(g)

    backup_next_window_data_flags :: g.next_window_data.has_flags
    next_window_data_clear_flags(&g.next_window_data) // We behave like Begin() and need to consume those values
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)
    // Can't use both flags together
    assert(
        (flags & (ImGuiComboFlags_NoArrowButton | ImGuiComboFlags_NoPreview))
            != (ImGuiComboFlags_NoArrowButton | ImGuiComboFlags_NoPreview),
        "ImGui: begin_combo with both ImGuiComboFlags_NoArrowButton and ImGuiComboFlags_NoPreview"
    )
    if (flags & ImGuiComboFlags_WidthFitPreview) != 0 {
        assert(
            (flags & ImGuiComboFlags_NoPreview) == 0,
            "ImGui: begin_combo with both ImGuiComboFlags_WidthFitPreview and ImGuiComboFlags_NoPreview"
        )
    }

    arrow_size :: if (flags & ImGuiComboFlags_NoArrowButton) != 0 { cast[f32](0) } else { get_frame_height(g) }
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)
    preview_width :: match preview_value {
        case Some(it) => if (flags & ImGuiComboFlags_WidthFitPreview) != 0 {
            calc_text_size(g, it, false).x
        }
        else {
            0
        }
        case None => cast[f32](0)
    }
    w :: if (flags & ImGuiComboFlags_NoPreview) != 0 {
        arrow_size
    }
    else if (flags & ImGuiComboFlags_WidthFitPreview) != 0 {
        arrow_size + preview_width + style.frame_padding.x * 2
    }
    else {
        calc_item_width(g)
    }
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + f32.[w, label_size.y + style.frame_padding.y * 2]}
    total_bb :: ImRect.{
        bb.min,
        bb.max + f32.[if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0 }, 0]
    }
    item_size_rect(g, total_bb, style.frame_padding.y)
    if !item_add(g, total_bb, id, &bb) {
        return false
    }

    // Open on click
    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held)
    popup_id :: im_hash_str("##ComboPopup", id)
    popup_open := is_popup_open_id(g, popup_id, ImGuiPopupFlags_None)
    if pressed && !popup_open {
        open_popup_ex(g, popup_id, ImGuiPopupFlags_None)
        popup_open = true
    }

    // Render shape
    frame_col :: get_color_u32(g, if hovered { ImGuiCol.FrameBgHovered } else { ImGuiCol.FrameBg })
    value_x2 :: max(bb.min.x, bb.max.x - arrow_size)
    render_nav_cursor(g, bb, id)
    if (flags & ImGuiComboFlags_NoPreview) == 0 {
        draw_list_add_rect_filled(
            window.draw_list,
            bb.min,
            f32.[value_x2, bb.max.y],
            frame_col,
            style.frame_rounding,
            if (flags & ImGuiComboFlags_NoArrowButton) != 0 { ImDrawFlags_RoundAll } else { ImDrawFlags_RoundLeft }
        )
    }
    if (flags & ImGuiComboFlags_NoArrowButton) == 0 {
        bg_col :: get_color_u32(g, if popup_open || hovered { ImGuiCol.ButtonHovered } else { ImGuiCol.Button })
        text_col :: get_color_u32(g, .Text)
        draw_list_add_rect_filled(
            window.draw_list,
            f32.[value_x2, bb.min.y],
            bb.max,
            bg_col,
            style.frame_rounding,
            if w <= arrow_size { ImDrawFlags_RoundAll } else { ImDrawFlags_RoundRight }
        )
        if value_x2 + arrow_size - style.frame_padding.x <= bb.max.x {
            render_arrow(
                g,
                window.draw_list,
                f32.[value_x2 + style.frame_padding.y, bb.min.y + style.frame_padding.y],
                text_col,
                .Down,
                1.0
            )
        }
    }
    render_frame_border(g, bb.min, bb.max, style.frame_rounding)

    // Store geometry for BeginComboPreview() - only necessary when visible.
    g.combo_preview_data.preview_rect = if (flags & ImGuiComboFlags_NoPreview) != 0 {
        ImRect.{}
    }
    else {
        ImRect.{bb.min, f32.[value_x2, bb.max.y]}
    }

    // Render preview and label
    match preview_value {
        case Some(preview) => {
            if (flags & ImGuiComboFlags_NoPreview) == 0 {
                if g.log_enabled {
                    log_set_next_text_decoration(g, "{", "}")
                }
                render_text_clipped(g, bb.min + style.frame_padding, f32.[value_x2, bb.max.y], preview)
            }
        }
        case None => {}
    }
    if label_size.x > 0 {
        render_text(
            g,
            f32.[bb.max.x + style.item_inner_spacing.x, bb.min.y + style.frame_padding.y],
            label_shown,
            false
        )
    }

    if !popup_open {
        return false
    }

    g.next_window_data.has_flags = backup_next_window_data_flags
    return begin_combo_popup(g, popup_id, bb, flags)
}

/**
 * BeginComboPopup: a combo's popup window, below the combo's frame (or above, where there's no room), as wide at
 * least, and as tall as ImGuiComboFlags_Height* says unless the next window's size or constraints were set.
 *
 * @param popup_id The popup's ID, as open_popup_ex was given it.
 * @param bb The combo's frame, in screen pixels.
 * @param flags_arg ImGuiComboFlags_: the height (at most one of ImGuiComboFlags_HeightMask_, Regular when none) and
 *     ImGuiComboFlags_PopupAlignLeft.
 * @return Whether the popup is open, then begun: call end_combo after its contents.
 */
begin_combo_popup :: fn(
    g : ptr[mut ImGuiContext],
    popup_id : ImGuiID,
    bb : ImRect,
    flags_arg : ImGuiComboFlags
) -> bool {
    flags := flags_arg
    if !is_popup_open_id(g, popup_id, ImGuiPopupFlags_None) {
        next_window_data_clear_flags(&g.next_window_data)
        return false
    }

    // Set popup size
    w :: rect_get_width(&bb)
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSizeConstraint) != 0 {
        g.next_window_data.size_constraint_rect.min.x = max(g.next_window_data.size_constraint_rect.min.x, w)
    }
    else {
        if (flags & ImGuiComboFlags_HeightMask_) == 0 {
            flags |= ImGuiComboFlags_HeightRegular
        }
        // Only one
        assert(im_is_power_of_two(flags & ImGuiComboFlags_HeightMask_), "ImGui: begin_combo with one height flag")
        popup_max_height_in_items : i32 = -1
        if (flags & ImGuiComboFlags_HeightRegular) != 0 {
            popup_max_height_in_items = 8
        }
        else if (flags & ImGuiComboFlags_HeightSmall) != 0 {
            popup_max_height_in_items = 4
        }
        else if (flags & ImGuiComboFlags_HeightLarge) != 0 {
            popup_max_height_in_items = 20
        }
        constraint_min := f32.[0, 0]
        constraint_max := f32.[FLT_MAX, FLT_MAX]
        // Don't apply constraints if user specified a size
        if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSize) == 0
            || g.next_window_data.size_val.x <= 0 {
            constraint_min.x = w
        }
        if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSize) == 0
            || g.next_window_data.size_val.y <= 0 {
            constraint_max.y = calc_max_popup_height_from_item_count(g, popup_max_height_in_items)
        }
        set_next_window_size_constraints(g, constraint_min, constraint_max)
    }

    // This is essentially a specialized version of BeginPopupEx()
    name_buffer : u8[16]
    name :: combo_window_name(name_buffer, g.begin_combo_depth) // Recycle windows based on depth

    /*
     * Set position given a custom constraint (peek at the expected window size so we can position it)
     * FIXME: This might be easier to express with a hypothetical SetNextWindowPosConstraints() function?
     * FIXME: This might be moved to Begin() or at least around the same spot where Tooltips and other Popups are
     * calling FindBestWindowPosForPopupEx()?
     */
    match find_window_by_name(g, name) {
        case Some(popup_window) => {
            if popup_window.was_active {
                // Always override 'AutoPosLastDirection' to not leave a chance for a past value to affect us.
                size_expected :: calc_window_next_auto_fit_size(g, popup_window)
                // Left = "Below, Toward Left", Down = "Below, Toward Right (default)"
                popup_window.auto_pos_last_direction = if (flags & ImGuiComboFlags_PopupAlignLeft) != 0 {
                    ImGuiDir.Left
                }
                else {
                    ImGuiDir.Down
                }
                r_outer :: get_popup_allowed_extent_rect(g, popup_window)
                pos :: find_best_window_pos_for_popup_ex(
                    rect_get_bl(&bb),
                    size_expected,
                    &popup_window.auto_pos_last_direction,
                    r_outer,
                    bb,
                    .ComboBox
                )
                set_next_window_pos(g, pos)
            }
        }
        case None => {}
    }

    /*
     * We don't use BeginPopupEx() solely because we have a custom name string, which we could make an argument to
     * BeginPopupEx()
     */
    window_flags :: ImGuiWindowFlags_AlwaysAutoResize
        | ImGuiWindowFlags_Popup
        | ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoResize
        | ImGuiWindowFlags_NoSavedSettings
        | ImGuiWindowFlags_NoMove
    push_style_var_x(g, .WindowPadding, g.style.frame_padding.x) // Horizontally align ourselves with the framed text
    ret :: begin(g, name, null, window_flags)
    pop_style_var(g)
    if !ret {
        end_popup(g)
        // Begin may only return false with those debug tools activated.
        if !g.io.config_debug_begin_return_value_once && !g.io.config_debug_begin_return_value_loop {
            // This should never happen as we tested for IsPopupOpen() above
            assert(false, "ImGui: begin_combo_popup's window wasn't begun, though its popup is open")
        }
        return false
    }
    g.begin_combo_depth += 1
    // Bounds: Begin pushed the popup's window, which the checks can't see
    if g.current_window_stack.count == 0 {
        intrinsics.trap()
    }
    g.current_window_stack[g.current_window_stack.count
        - 1].parent_last_combo_preview_rect = g.combo_preview_data.preview_rect
    return true
}

/** EndCombo: ends the popup begin_combo opened, when it returned true. */
end_combo :: fn(g : ptr[mut ImGuiContext]) {
    g.begin_combo_depth -= 1
    // Bounds: the combo's popup window is the current one, which the checks can't see
    if g.current_window_stack.count == 0 {
        intrinsics.trap()
    }
    g.combo_preview_data.preview_rect = g.current_window_stack[g.current_window_stack.count
        - 1].parent_last_combo_preview_rect
    name_buffer : u8[16]
    name :: combo_window_name(name_buffer, g.begin_combo_depth) // FIXME: Move those to helpers?
    if window_name(current_window_must(g)) != name {
        if !im_assert_user_error(g, false, "Calling EndCombo() in wrong window!") {
            return void
        }
    }
    end_popup(g)
}

/*
 * Submit preview contents for BeginCombo()/EndCombo(), to display contents that's more than just a text label.
 * - [BETA] See GitHub issues: #1658, #4168.
 * - Make sure you call this after EndCombo().
 * - The preview is designed to only host non-interactive elements.
 * - Not compatible with ImGuiComboFlags_WidthFitPreview.
 * - 2026-09-08 (1.93.0): removed ImGuiComboFlags_CustomPreview. You can use BeginComboPreview()/EndComboPreview()
 *   without an extra flag.
 */
/**
 * BeginComboPreview: starts drawing the last combo's preview yourself, in its frame, laid out horizontally and clipped
 * to it; end with end_combo_preview.
 *
 * @return Whether the preview is visible: then submit its contents and call end_combo_preview.
 */
begin_combo_preview :: fn(g : ptr[mut ImGuiContext]) -> bool {
    window :: current_window_must(g)

    if window.skip_items || (g.last_item_data.status_flags & ImGuiItemStatusFlags_Visible) == 0 {
        return false
    }
    preview_data :: &g.combo_preview_data
    // Narrower test (optional) + handle _NoPreview
    if !rect_overlaps(window.clip_rect, preview_data.preview_rect) || rect_get_width(&preview_data.preview_rect) <= 0 {
        return false
    }
    // Calling after EndCombo() works only if you don't nest combos.
    if !im_assert_user_error(
        g,
        g.last_item_data.rect.min.x == preview_data.preview_rect.min.x
            && g.last_item_data.rect.min.y == preview_data.preview_rect.min.y,
        "Call BeginComboPreview() after BeginCombo(), not after EndCombo()!"
    ) {
        return false
    }
    if !im_assert_user_error(
        g,
        preview_data.within_preview == 0,
        "Cannot recurse BeginComboPreview(): call EndComboPreview() before opening another combo."
    ) {
        return false
    }

    // FIXME: This could be contained in a PushWorkRect() api
    preview_data.backup_cursor_pos = window.dc.cursor_pos
    preview_data.backup_cursor_max_pos = window.dc.cursor_max_pos
    preview_data.backup_cursor_pos_prev_line = window.dc.cursor_pos_prev_line
    preview_data.backup_prev_line_text_base_offset = window.dc.prev_line_text_base_offset
    preview_data.backup_layout = window.dc.layout_type
    preview_data.within_preview = 1
    preview_data.backup_work_rect_max_x = window.work_rect.max.x
    preview_data.backup_content_rect_max_x = window.content_region_rect.max.x
    window.content_region_rect.max.x = preview_data.preview_rect.max.x - g.style.frame_padding.x
    window.work_rect.max.x = window.content_region_rect.max.x
    window.dc.cursor_pos = preview_data.preview_rect.min + g.style.frame_padding
    window.dc.cursor_max_pos = window.dc.cursor_pos
    window.dc.layout_type = .Horizontal
    window.dc.is_same_line = false
    push_clip_rect(g, preview_data.preview_rect.min, preview_data.preview_rect.max, true)

    return true
}

/** EndComboPreview: ends what begin_combo_preview began, the layout and clipping back as they were. */
end_combo_preview :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    preview_data :: &g.combo_preview_data

    // FIXME: Using CursorMaxPos approximation instead of correct AABB which we will store in ImDrawCmd in the future
    draw_list :: window.draw_list
    if window.dc.cursor_max_pos.x < preview_data.preview_rect.max.x
        && window.dc.cursor_max_pos.y < preview_data.preview_rect.max.y {
        // Unlikely case that the PushClipRect() didn't create a command
        count :: draw_list.cmd_buffer.count
        if count > 1 {
            draw_list.cmd_buffer[count - 1].clip_rect = draw_list.cmd_buffer[count - 2].clip_rect
            draw_list.cmd_header.clip_rect = draw_list.cmd_buffer[count - 1].clip_rect
            draw_list_try_merge_draw_cmds(draw_list)
        }
    }
    pop_clip_rect(g)
    window.dc.cursor_pos = preview_data.backup_cursor_pos
    // No need to do the same with IdealMaxPos
    window.dc.cursor_max_pos = linalg.maximum(window.dc.cursor_max_pos, preview_data.backup_cursor_max_pos)
    window.dc.cursor_pos_prev_line = preview_data.backup_cursor_pos_prev_line
    window.dc.prev_line_text_base_offset = preview_data.backup_prev_line_text_base_offset
    window.work_rect.max.x = preview_data.backup_work_rect_max_x
    window.content_region_rect.max.x = preview_data.backup_content_rect_max_x
    window.dc.layout_type = preview_data.backup_layout
    window.dc.is_same_line = false
    preview_data.within_preview = 0
}

/*
 * Upstream hands the getters the items themselves as the void*; here a pointer to one of these, #scoped so it may
 * hold a view of the caller's stack.
 */
/** The items combo_str_array gives items_array_getter. */
ComboItemsArray :: struct #scoped {
    items : string[],
}

/** The items combo gives items_single_string_getter. */
ComboItemsText :: struct #scoped {
    text : string,
}

/** Where a zero-terminated item that starts at `start` ends: its 0, or the end of the text. */
item_end_of :: fn(bytes : u8[], start : usize) -> usize {
    end := start
    loop {
        if end >= bytes.count || bytes[end] == 0 {
            break
        }
        end += 1
    }
    return end
}

/*
 * Getter for the old Combo() API: const char*[]
 */
/**
 * Items_ArrayGetter: an item of a view of strings, for combo_str_array.
 *
 * @param data A ptr[ComboItemsArray], the items.
 * @param idx Which.
 * @return The item; null when idx isn't one.
 */
items_array_getter :: fn(data : rawptr, idx : i32) -> string? {
    items :: cast[ptr[ComboItemsArray]](data).items
    // Bounds: upstream trusts idx; Combo only asks for items below the count
    if idx < 0 || cast[usize](idx) >= items.count {
        return null
    }
    return items[cast[usize](idx)]
}

/*
 * Getter for the old Combo() API: "item1\0item2\0item3\0"
 */
/**
 * Items_SingleStringGetter: an item of a string of zero-terminated items, for combo.
 *
 * @param data A ptr[ComboItemsText], the items, "item1\0item2\0"; they end at an empty item or at the string's
 *     end.
 * @param idx Which.
 * @return The item, without its 0; null when there are fewer.
 */
items_single_string_getter :: fn(data : rawptr, idx : i32) -> string? {
    items_separated_by_zeros :: string_bytes(cast[ptr[ComboItemsText]](data).text)
    items_count : i32 = 0
    p := cast[usize](0)
    loop {
        if p >= items_separated_by_zeros.count || items_separated_by_zeros[p] == 0 {
            break
        }
        if idx == items_count {
            break
        }
        p = item_end_of(items_separated_by_zeros, p) + 1
        items_count += 1
    }
    if p >= items_separated_by_zeros.count || items_separated_by_zeros[p] == 0 {
        return null
    }
    end :: item_end_of(items_separated_by_zeros, p)
    // Bounds: item_end_of stops at the count, which the checks can't see across the call
    if end > items_separated_by_zeros.count || p > end {
        return null
    }
    return string_of_bytes(items_separated_by_zeros[p..<end])
}

/*
 * Old API, prefer using BeginCombo() nowadays if you can.
 */
/**
 * Combo, with a getter: a combo box choosing one of items_count items, which getter names.
 *
 * Upstream's getter returns NULL for an item it doesn't have; null here, and it's shown as "*Unknown item*".
 *
 * @param label Shown to its right, up to any "##"; and its ID within the window.
 * @param current_item The chosen item's index, changed when another is chosen; one out of range shows no preview.
 * @param getter Given user_data and an index from 0 to items_count - 1, the item's text, or null.
 * @param user_data Given to getter, not kept.
 * @param items_count How many items.
 * @param popup_max_height_in_items How many items tall the popup is at most; -1 for begin_combo's default (8).
 * @return Whether current_item changed this frame.
 */
combo_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    getter : (fn(user_data : rawptr, idx : i32) -> string?),
    user_data : rawptr,
    items_count : i32,
    popup_max_height_in_items : i32 = -1
) -> bool {
    // Call the getter to obtain the preview string which is a parameter to BeginCombo()
    preview_value : string? = null
    if ((g.next_item_data.item_flags_set | g.current_item_flags) & ImGuiItemFlags_MixedValue) != 0 {
        preview_value = ""
    }
    else if current_item^ >= 0 && current_item^ < items_count {
        preview_value = getter(user_data, current_item^)
    }

    /*
     * The old Combo() API exposed "popup_max_height_in_items". The new more general BeginCombo() API doesn't
     * have/need it, but we emulate it here.
     */
    if popup_max_height_in_items != -1
        && (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSizeConstraint) == 0 {
        set_next_window_size_constraints(
            g,
            f32.[0, 0],
            f32.[FLT_MAX, calc_max_popup_height_from_item_count(g, popup_max_height_in_items)]
        )
    }

    if !begin_combo(g, label, preview_value, ImGuiComboFlags_None) {
        return false
    }

    // Display items
    value_changed := false
    clipper := ImGuiListClipper.{}
    list_clipper_begin(g, &clipper, items_count)
    list_clipper_include_item_by_index(&clipper, current_item^)
    loop {
        for i in clipper.display_start..<clipper.display_end {
            item_text :: getter(user_data, i) or_else "*Unknown item*"

            push_id_int(g, i)
            item_selected :: i == current_item^
            if selectable(g, item_text, item_selected, ImGuiSelectableFlags_None, f32.[0, 0]) && current_item^ != i {
                value_changed = true
                current_item^ = i
            }
            if item_selected {
                set_item_default_focus(g)
            }
            pop_id(g)
        }
    }
    while list_clipper_step(g, &clipper)

    end_combo(g)
    if value_changed {
        mark_item_edited(g, g.last_item_data.id)
    }

    return value_changed
}

/*
 * Combo box helper allowing to pass an array of strings.
 */
/**
 * Combo, with a view of strings: a combo box choosing one of the items.
 *
 * Upstream's items_count is the view's count.
 *
 * @param label Shown to its right, up to any "##"; and its ID within the window.
 * @param current_item The chosen item's index, changed when another is chosen; one out of range shows no preview.
 * @param items The items' texts.
 * @param height_in_items How many items tall the popup is at most; -1 for begin_combo's default (8).
 * @return Whether current_item changed this frame.
 */
combo_str_array :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    items : string[],
    height_in_items : i32 = -1
) -> bool {
    items_data := ComboItemsArray.{items}
    value_changed :: combo_fn(
        g,
        label,
        current_item,
        items_array_getter,
        cast[rawptr](&items_data),
        cast[i32](items.count),
        height_in_items
    )
    return value_changed
}

/*
 * Combo box helper allowing to pass all items in a single string literal holding multiple zero-terminated items
 * "item1\0item2\0"
 */
/**
 * Combo, with the items in one string: a combo box choosing one of them.
 *
 * @param label Shown to its right, up to any "##"; and its ID within the window.
 * @param current_item The chosen item's index, changed when another is chosen; one out of range shows no preview.
 * @param items_separated_by_zeros The items, each ended by a 0, "item1\0item2\0"; an empty item or the string's end
 *     ends them.
 * @param height_in_items How many items tall the popup is at most; -1 for begin_combo's default (8).
 * @return Whether current_item changed this frame.
 */
combo :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    items_separated_by_zeros : string,
    height_in_items : i32 = -1
) -> bool {
    items_count : i32 = 0
    bytes :: string_bytes(items_separated_by_zeros)
    p := cast[usize](0) // FIXME-OPT: Avoid computing this, or at least only when combo is open
    loop {
        if p >= bytes.count || bytes[p] == 0 {
            break
        }
        p = item_end_of(bytes, p) + 1
        items_count += 1
    }
    items_data := ComboItemsText.{items_separated_by_zeros}
    value_changed :: combo_fn(
        g,
        label,
        current_item,
        items_single_string_getter,
        cast[rawptr](&items_data),
        items_count,
        height_in_items
    )
    return value_changed
}
