package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Selectable
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_SELECTABLE_PORTED :: true

// [SECTION] Widgets: Selectable

// - Selectable()

/*
 * Tip: pass a non-visible label (e.g. "##hello") then you can use the space to draw other text or an image.
 * But you need to make sure the ID is unique, e.g. enclose calls in PushID/PopID or use ##unique_id.
 * With this scheme, ImGuiSelectableFlags_SpanAllColumns and ImGuiSelectableFlags_AllowOverlap are also frequently used
 * flags.
 * FIXME: Selectable() with (size.x == 0.0f) and (SelectableTextAlign.x > 0.0f) followed by SameLine() is currently not
 * supported.
 */
/**
 * Selectable(label, selected): a line of text, highlighted when hovered or selected, that's pressed by a click. It
 * spans the rest of the line, and selectables one under another touch: the item spacing is split between them.
 *
 * @param label Shown up to any "##", and its ID within the window.
 * @param selected_arg Whether it's drawn selected; the caller keeps the selection.
 * @param flags ImGuiSelectableFlags_.
 * @param size_arg Its size: 0 across to span the rest of the line, 0 down for the label's height.
 * @return Whether it was pressed this frame (clicked, or with ImGuiSelectableFlags_SelectOnNav navigated to).
 */
selectable :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    selected_arg : bool = false,
    flags : ImGuiSelectableFlags = 0,
    size_arg : ImVec2 = f32.[0, 0]
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    selected := selected_arg

    // Submit label or explicit size to ItemSize(), whereas ItemAdd() will submit a larger/spanning rectangle.
    id :: window_get_id(g, window, label)
    label_size :: calc_text_size(g, label, true)
    size := f32.[
        if size_arg.x != 0 { size_arg.x } else { label_size.x },
        if size_arg.y != 0 { size_arg.y } else { label_size.y }
    ]
    pos := window.dc.cursor_pos
    pos.y += window.dc.curr_line_text_base_offset
    item_size(g, size, 0)

    /*
     * Fill horizontal space
     * We don't support (size < 0.0f) in Selectable() because the ItemSpacing extension would make explicitly
     * right-aligned sizes not visibly match other widgets.
     */
    span_all_columns :: (flags & ImGuiSelectableFlags_SpanAllColumns) != 0
    min_x :: if span_all_columns { window.parent_work_rect.min.x } else { pos.x }
    max_x :: if span_all_columns { window.parent_work_rect.max.x } else { window.work_rect.max.x }
    if size_arg.x == 0 || (flags & ImGuiSelectableFlags_SpanAvailWidth) != 0 {
        size.x = max(label_size.x, max_x - min_x)
    }

    /*
     * Selectables are meant to be tightly packed together with no click-gap, so we extend their box to cover spacing
     * between selectable.
     * FIXME: Not part of layout so not included in clipper calculation, but ItemSize currently doesn't allow offsetting
     * CursorPos.
     */
    bb := ImRect.{f32.[min_x, pos.y], f32.[min_x + size.x, pos.y + size.y]}
    if (flags & ImGuiSelectableFlags_NoPadWithHalfSpacing) == 0 {
        spacing_x :: if span_all_columns { 0 } else { style.item_spacing.x }
        spacing_y :: style.item_spacing.y
        spacing_l :: im_trunc(spacing_x * 0.50)
        spacing_u :: im_trunc(spacing_y * 0.50)
        bb.min.x -= spacing_l
        bb.min.y -= spacing_u
        bb.max.x += (spacing_x - spacing_l)
        bb.max.y += (spacing_y - spacing_u)
    }
    // if (g.IO.KeyCtrl) { GetForegroundDrawList()->AddRect(bb.Min, bb.Max, IM_COL32(0, 255, 0, 255)); }

    disabled_item :: (flags & ImGuiSelectableFlags_Disabled) != 0
    extra_item_flags :: if disabled_item { ImGuiItemFlags_Disabled } else { ImGuiItemFlags_None }
    is_visible := false
    if span_all_columns {
        /*
         * Modify ClipRect for the ItemAdd(), faster than doing a PushColumnsBackground/PushTableBackgroundChannel for
         * every Selectable..
         */
        backup_clip_rect_min_x :: window.clip_rect.min.x
        backup_clip_rect_max_x :: window.clip_rect.max.x
        window.clip_rect.min.x = window.parent_work_rect.min.x
        window.clip_rect.max.x = window.parent_work_rect.max.x
        is_visible = item_add(g, bb, id, null, extra_item_flags)
        window.clip_rect.min.x = backup_clip_rect_min_x
        window.clip_rect.max.x = backup_clip_rect_max_x
    }
    else {
        is_visible = item_add(g, bb, id, null, extra_item_flags)
    }

    is_multi_select :: (g.last_item_data.item_flags & ImGuiItemFlags_IsMultiSelect) != 0
    if !is_visible {
        // Extra layer of "no logic clip" for box-select support (would be more overhead to add to ItemAdd)
        if !is_multi_select || !g.box_select_state.unclip_mode || !rect_overlaps(g.box_select_state.unclip_rect, bb) {
            return false
        }
    }

    disabled_global :: (g.current_item_flags & ImGuiItemFlags_Disabled) != 0
    // Only testing this as an optimization
    if disabled_item && !disabled_global {
        begin_disabled(g)
    }

    /*
     * FIXME: We can standardize the behavior of those two, we could also keep the fast path of override ClipRect + full
     * push on render only,
     * which would be advantageous since most selectable are not selected.
     */
    if span_all_columns {
        if g.current_table != null {
            // Until Tables: Drawing is ported
            if TABLES_DRAWING_PORTED {
                table_push_background_channel(g)
            }
        }
        else if window.dc.current_columns != null {
            // Until Tables: Legacy Columns is ported
            if TABLES_LEGACY_COLUMNS_PORTED {
                push_columns_background(g)
            }
        }
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_HasClipRect
        g.last_item_data.clip_rect = window.clip_rect
    }

    // We use NoHoldingActiveID on menus so user can click and _hold_ on a menu then drag to browse child entries
    button_flags := ImGuiButtonFlags_None
    if (flags & ImGuiSelectableFlags_NoHoldingActiveID) != 0 {
        button_flags |= ImGuiButtonFlags_NoHoldingActiveId
    }
    if (flags & ImGuiSelectableFlags_NoSetKeyOwner) != 0 {
        button_flags |= ImGuiButtonFlags_NoSetKeyOwner
    }
    if (flags & ImGuiSelectableFlags_SelectOnClick) != 0 {
        button_flags |= ImGuiButtonFlags_PressedOnClick
    }
    if (flags & ImGuiSelectableFlags_SelectOnRelease) != 0 {
        button_flags |= ImGuiButtonFlags_PressedOnRelease
    }
    if (flags & ImGuiSelectableFlags_AllowDoubleClick) != 0 {
        button_flags |= ImGuiButtonFlags_PressedOnClickRelease | ImGuiButtonFlags_PressedOnDoubleClick
    }
    if (flags & ImGuiSelectableFlags_AllowOverlap) != 0
        || (g.last_item_data.item_flags & ImGuiItemFlags_AllowOverlap) != 0 {
        button_flags |= ImGuiButtonFlags_AllowOverlap
    }

    // Multi-selection support (header)
    was_selected :: selected
    if is_multi_select {
        // Until Widgets: Multi-Select support is ported
        if WIDGETS_MULTI_SELECT_PORTED {
            // Handle multi-select + alter button flags for it
            multi_select_item_header(g, id, &selected, &button_flags)
        }
    }

    hovered := false
    held := false
    pressed := button_behavior(g, bb, id, &hovered, &held, button_flags)
    auto_selected := false

    // Multi-selection support (footer)
    if is_multi_select {
        // Until Widgets: Multi-Select support is ported
        if WIDGETS_MULTI_SELECT_PORTED {
            multi_select_item_footer(g, id, &selected, &pressed, ImGuiMultiSelectFlags_None)
        }
    }
    else {
        /*
         * Auto-select when moved into
         * - This will be more fully fleshed in the range-select branch
         * - This is not exposed as it won't nicely work with some user side handling of shift/control
         * - We cannot do 'if (g.NavJustMovedToId != id) { selected = false; pressed = was_selected; }' for two reasons
         *   - (1) it would require focus scope to be set, need exposing PushFocusScope() or equivalent (e.g.
         *     BeginSelection() calling PushFocusScope())
         *   - (2) usage will fail with clipped items
         *   The multi-select API aims to fix those issues, e.g. may be replaced with a BeginSelection() API.
         */
        if (flags & ImGuiSelectableFlags_SelectOnNav) != 0
            && g.nav_just_moved_to_id != 0
            && g.nav_just_moved_to_focus_scope_id == g.current_focus_scope_id
            && !g.nav_just_moved_to_is_init {
            if g.nav_just_moved_to_id == id && (g.nav_just_moved_to_key_mods & ImGuiMod_Ctrl) == 0 {
                selected = true
                pressed = true
                auto_selected = true
            }
        }
    }

    /*
     * Update NavId when clicking or when Hovering (this doesn't happen on most widgets), so navigation can be resumed
     * with keyboard/gamepad
     */
    if pressed || (hovered && (flags & ImGuiSelectableFlags_SetNavIdOnHover) != 0) {
        if !g.nav_highlight_item_under_nav && g.nav_window == window && g.nav_layer == window.dc.nav_layer_current {
            // Until Keyboard/Gamepad Navigation is ported
            if IMGUI_NAVIGATION_PORTED {
                // (bb == NavRect)
                set_nav_id(
                    g,
                    id,
                    window.dc.nav_layer_current,
                    g.current_focus_scope_id,
                    window_rect_abs_to_rel(window, bb)
                )
            }
            if g.io.config_nav_cursor_visible_auto {
                g.nav_cursor_visible = false
            }
        }
    }
    if pressed {
        mark_item_edited(g, id)
    }

    if selected != was_selected {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_ToggledSelection
    }
    if g.active_id == id && g.active_id_is_just_activated {
        g.active_id_was_selected = was_selected
        /*
         * Upstream dereferences g.CurrentMultiSelect unchecked (it's set whenever ImGuiItemFlags_IsMultiSelect is);
         * none here counts as sole or unknown
         */
        sole_or_unknown := true
        if is_multi_select {
            match g.current_multi_select {
                case Some(ms) => {
                    sole_or_unknown = ms.is_sole_or_unknown_selection_size
                }
                case None => {}
            }
        }
        g.active_id_was_sole_selected = was_selected && sole_or_unknown
    }

    // Render
    if is_visible {
        highlighted :: hovered || (flags & ImGuiSelectableFlags_Highlight) != 0
        if highlighted || selected {
            /*
             * Between 1.91.0 and 1.91.4 we made selected Selectable use an arbitrary lerp between _Header and
             * _HeaderHovered. Removed that now. (#8106)
             */
            col :: get_color_u32(
                g,
                if held && highlighted {
                    ImGuiCol.HeaderActive
                }
                else if highlighted {
                    ImGuiCol.HeaderHovered
                }
                else {
                    ImGuiCol.Header
                }
            )
            render_frame(g, bb.min, bb.max, col, false, style.selectable_rounding)
        }
        if g.nav_id == id {
            nav_render_cursor_flags := ImGuiNavRenderCursorFlags_Compact
            if is_multi_select {
                // Always show the nav rectangle
                nav_render_cursor_flags |= ImGuiNavRenderCursorFlags_AlwaysDraw
            }
            render_nav_cursor(g, bb, id, nav_render_cursor_flags, style.selectable_rounding)
        }
    }

    if span_all_columns {
        if g.current_table != null {
            // Until Tables: Drawing is ported
            if TABLES_DRAWING_PORTED {
                table_pop_background_channel(g)
            }
        }
        else if window.dc.current_columns != null {
            // Until Tables: Legacy Columns is ported
            if TABLES_LEGACY_COLUMNS_PORTED {
                pop_columns_background(g)
            }
        }
    }

    // Text stays at the submission position. Alignment/clipping extents ignore SpanAllColumns.
    if is_visible {
        render_text_clipped(
            g,
            pos,
            f32.[min(pos.x + size.x, window.work_rect.max.x), pos.y + size.y],
            label,
            &label_size,
            style.selectable_text_align,
            &bb
        )
    }

    /*
     * #ifdef IMGUI_DEBUG_BOXSELECT
     *     if (g.BoxSelectState.UnclipMode) { GetForegroundDrawList()->AddText(pos, IM_COL32(255,255,0,200), label, label_end); }
     * #endif
     */

    // Automatically close popups
    if pressed
        && !auto_selected
        && (window.flags & ImGuiWindowFlags_Popup) != 0
        && (flags & ImGuiSelectableFlags_NoAutoClosePopups) == 0
        && (g.last_item_data.item_flags & ImGuiItemFlags_AutoClosePopups) != 0 {
        close_current_popup(g)
    }

    if disabled_item && !disabled_global {
        end_disabled(g)
    }

    /*
     * Selectable() always returns a pressed state!
     * Users of BeginMultiSelect()/EndMultiSelect() scope: you may call ImGui::IsItemToggledSelection() to retrieve
     * selection toggle, only useful if you need that state updated (e.g. for rendering purpose) before reaching
     * EndMultiSelect().
     */
    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    // -V1020
    return pressed
}

/**
 * Selectable(label, p_selected): a selectable whose selection is a bool it toggles when pressed.
 *
 * @param p_selected Whether it's selected: drawn so, and flipped by a press.
 * @return Whether it was pressed this frame.
 */
selectable_bool_ptr :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    p_selected : ptr[mut bool],
    flags : ImGuiSelectableFlags = 0,
    size_arg : ImVec2 = f32.[0, 0]
) -> bool {
    if selectable(g, label, p_selected^, flags, size_arg) {
        p_selected^ = !p_selected^
        return true
    }
    return false
}
