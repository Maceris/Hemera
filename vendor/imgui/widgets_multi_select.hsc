package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import linear_algebra as linalg from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Multi-Select support
 * - DebugLogMultiSelectRequests() [Internal]
 * - CalcScopeRect() [Internal]
 * - BeginMultiSelect()
 * - EndMultiSelect()
 * - SetNextItemSelectionUserData()
 * - MultiSelectItemHeader() [Internal]
 * - MultiSelectItemFooter() [Internal]
 * - DebugNodeMultiSelectState() [Internal]
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MULTI_SELECT_PORTED :: true

// [SECTION] Widgets: Multi-Select support

/** DebugLogMultiSelectRequests: each of io's requests to the debug log, as from function. */
debug_log_multi_select_requests :: fn(g : ptr[mut ImGuiContext], function : string, io : ptr[ImGuiMultiSelectIO]) {
    for req in io.requests {
        if req.type_ == .SetAll {
            imgui_debug_log_selection(
                g,
                "[selection] %: Request: SetAll % (= %)\n",
                function,
                if req.selected { 1 } else { 0 },
                if req.selected { "SelectAll" } else { "Clear" }
            )
        }
        if req.type_ == .SetRange {
            imgui_debug_log_selection(
                g,
                "[selection] %: Request: SetRange %..% (0x%{X}..0x%{X}) = % (dir %)\n",
                function,
                req.range_first_item,
                req.range_last_item,
                req.range_first_item,
                req.range_last_item,
                if req.selected { 1 } else { 0 },
                req.range_direction
            )
        }
    }
}

/**
 * CalcScopeRect: where the multi-select's items are: with ImGuiMultiSelectFlags_ScopeRect, from where it began to
 * the window's cursor_max_pos; otherwise the window's inner clip rectangle, less its inner decorations.
 */
calc_scope_rect :: fn(ms : ptr[mut ImGuiMultiSelectTempData], window : ptr[mut ImGuiWindow]) -> ImRect {
    if (ms.flags & ImGuiMultiSelectFlags_ScopeRect) != 0 {
        /*
         * Warning: this depends on CursorMaxPos so it means to be called by EndMultiSelect() only
         * This probably doesn't work inside a table as there are ample ambiguities related to exact time of calling
         * BeginMultiSelect()/EndMultiSelect().
         */
        return ImRect.{min = ms.scope_rect_min, max = linalg.maximum(window.dc.cursor_max_pos, ms.scope_rect_min)}
    }
    else {
        //// When a table, pull HostClipRect, which allows us to predict ClipRect before first row/layout is performed. (#7970)
        scope_rect := window.inner_clip_rect
        /*
         * if (g.CurrentTable != NULL)
         *    scope_rect = g.CurrentTable->HostClipRect;
         */

        // Add inner table decoration (#7821) // FIXME: Why not baking in InnerClipRect?
        scope_rect.min = linalg.minimum(
            scope_rect.min + f32.[window.deco_inner_size_x1, window.deco_inner_size_y1],
            scope_rect.max
        )
        return scope_rect
    }
}

/*
 * Return ImGuiMultiSelectIO structure.
 * Lifetime: don't hold onto ImGuiMultiSelectIO* pointers over multiple frames or past any subsequent call to
 * BeginMultiSelect() or EndMultiSelect().
 * Passing 'selection_size' and 'items_count' parameters is currently optional.
 * - 'selection_size' is useful to disable some shortcut routing: e.g. ImGuiMultiSelectFlags_ClearOnEscape won't claim
 *   Escape key when selection_size is 0,
 *    allowing a first press to clear selection THEN the second press to leave child window and return to parent.
 * - 'items_count' is stored in ImGuiMultiSelectIO which makes it a convenient way to pass the information to your
 *   ApplyRequest() handler (but you may pass it differently).
 * - If they are costly for you to compute (e.g. external intrusive selection without maintaining size), you may avoid
 *   them and pass -1.
 *   - If you can easily tell if your selection is empty or not, you may pass 0/1, or you may enable
 *     ImGuiMultiSelectFlags_ClearOnEscape flag dynamically.
 */
/**
 * BeginMultiSelect: starts a multi-select scope, the current window's ID stack top its ID and focus scope, inside
 * which each item is given set_next_item_selection_user_data.
 *
 * @param flags_in ImGuiMultiSelectFlags_; ScopeWindow is added when neither ScopeWindow nor ScopeRect is set.
 * @param selection_size How many items are selected, or -1 when not known.
 * @param items_count How many items there are, or -1 when not known; copied to the result's items_count.
 * @return The scope's requests (a SetAll to apply before submitting items), in g.multi_select_temp_data: good until
 *     the next begin_multi_select or end_multi_select.
 */
begin_multi_select :: fn(
    g : ptr[mut ImGuiContext],
    flags_in : ImGuiMultiSelectFlags,
    selection_size : i32 = -1,
    items_count : i32 = -1
) -> ptr[mut ImGuiMultiSelectIO]? {
    flags := flags_in
    window :: current_window_must(g)

    g.multi_select_temp_data_stacked += 1
    if cast[usize](g.multi_select_temp_data_stacked) > g.multi_select_temp_data.count {
        loop {
            runtime.array_add(&g.multi_select_temp_data, ImGuiMultiSelectTempData.{})
        }
        while g.multi_select_temp_data.count < cast[usize](g.multi_select_temp_data_stacked)
    }
    ms :: multi_select_temp_data_at(g, g.multi_select_temp_data_stacked - 1)
    // Clear() relies on that.
    #assert (offset_of(ImGuiMultiSelectTempData, io) == 0)
    g.current_multi_select = ms
    if (flags & (ImGuiMultiSelectFlags_ScopeWindow | ImGuiMultiSelectFlags_ScopeRect)) == 0 {
        flags |= ImGuiMultiSelectFlags_ScopeWindow
    }
    if (flags & ImGuiMultiSelectFlags_SingleSelect) != 0 {
        flags &= ~(ImGuiMultiSelectFlags_BoxSelect2d | ImGuiMultiSelectFlags_BoxSelect1d)
    }
    if (flags & ImGuiMultiSelectFlags_BoxSelect2d) != 0 {
        flags &= ~ImGuiMultiSelectFlags_BoxSelect1d
    }

    /*
     * FIXME: Workaround to the fact we override CursorMaxPos, meaning size measurement are lost. (#8250)
     * They should perhaps be stacked properly?
     */
    match g.current_table {
        case Some(table) => {
            // Until Tables: Main code and Columns changes are ported
            if TABLES_MAIN_PORTED && TABLES_COLUMN_CHANGES_PORTED {
                if !table.is_layout_locked {
                    table_update_layout(g, table)
                }
                else if table.current_column != -1 {
                    /*
                     * This is currently safe to call multiple time. If that properly is lost we can extract the "save
                     * measurement" part of it.
                     */
                    table_end_cell(g, table)
                }
            }
        }
        case None => {}
    }

    // FIXME: BeginFocusScope()
    id :: runtime.peek(window.id_stack[..])
    multi_select_temp_data_clear(g, ms)
    ms.focus_scope_id = id
    ms.flags = flags
    ms.backup_cursor_max_pos = window.dc.cursor_max_pos
    ms.scope_rect_min = window.dc.cursor_pos
    if (flags & ImGuiMultiSelectFlags_ScopeRect) != 0 {
        // CalcScopeRect() for ImGuiMultiSelectFlags_ScopeRect will measure in EndMultiSelect().
        window.dc.cursor_max_pos = ms.scope_rect_min
    }
    push_focus_scope(g, ms.focus_scope_id)
    ms.is_focused = is_in_nav_focus_route(g, g.current_focus_scope_id)
    /*
     * Mark parent child window as navigable into, with highlight. Assume user will always submit interactive items.
     */
    if (flags & ImGuiMultiSelectFlags_ScopeWindow) != 0 {
        window.dc.nav_layers_active_mask |= cast[i16](1 << cast[u32](ImGuiNavLayer.Main))
    }

    /*
     * Use copy of keyboard mods at the time of the request, otherwise we would requires mods to be held for an extra
     * frame.
     */
    ms.key_mods = if g.nav_just_moved_to_id != 0 {
        if g.nav_just_moved_to_is_tabbing {
            ImGuiMod_None
        }
        else {
            g.nav_just_moved_to_key_mods
        }
    }
    else {
        g.io.key_mods
    }
    if (flags & ImGuiMultiSelectFlags_NoRangeSelect) != 0 {
        ms.key_mods &= ~ImGuiMod_Shift
    }

    // Bind storage
    storage :: pool_get_or_add_by_key(&g.multi_select_storage, id)
    storage.id = id
    storage.last_frame_active = g.frame_count
    storage.last_selection_size = selection_size
    storage.window = window
    ms.storage = storage

    // Output to user
    runtime.array_reset(&ms.io.requests)
    ms.io.range_src_item = storage.range_src_item
    ms.io.nav_id_item = storage.nav_id_item
    ms.io.nav_id_selected = storage.nav_id_selected == 1
    ms.io.items_count = items_count

    /*
     * Clear when using Navigation to move within the scope
     * (we compare FocusScopeId so it possible to use multiple selections inside a same window)
     */
    request_clear := false
    request_select_all := false
    if g.nav_just_moved_to_id != 0
        && g.nav_just_moved_to_focus_scope_id == ms.focus_scope_id
        && g.nav_just_moved_to_has_selection_data {
        if (ms.key_mods & ImGuiMod_Shift) != 0 {
            ms.is_keyboard_set_range = true
        }
        if ms.is_keyboard_set_range {
            // Not ready -> could clear?
            assert(storage.range_src_item != ImGuiSelectionUserData_Invalid, "a range source item")
        }
        if (ms.key_mods & (ImGuiMod_Ctrl | ImGuiMod_Shift)) == 0
            && (flags & (ImGuiMultiSelectFlags_NoAutoClear | ImGuiMultiSelectFlags_NoAutoSelect)) == 0 {
            request_clear = true
        }
    }
    else if g.nav_just_moved_from_focus_scope_id == ms.focus_scope_id {
        // Also clear on leaving scope (may be optional?)
        if (ms.key_mods & (ImGuiMod_Ctrl | ImGuiMod_Shift)) == 0
            && (flags & (ImGuiMultiSelectFlags_NoAutoClear | ImGuiMultiSelectFlags_NoAutoSelect)) == 0 {
            request_clear = true
        }
    }

    // Box-select handling: update active state.
    bs :: &g.box_select_state
    if (flags & (ImGuiMultiSelectFlags_BoxSelect1d | ImGuiMultiSelectFlags_BoxSelect2d)) != 0 {
        ms.box_select_id = get_id(g, "##BoxSelect")
        if begin_box_select(g, calc_scope_rect(ms, window), window, ms.box_select_id, flags) {
            request_clear |= bs.request_clear
        }
    }

    if ms.is_focused {
        /*
         * Shortcut: Clear selection (Escape)
         * - Only claim shortcut if selection is not empty, allowing further presses on Escape to e.g. leave current
         *   child window.
         * - Box select also handle Escape and needs to pass an id to bypass ActiveIdUsingAllKeyboardKeys lock.
         */
        if (flags & ImGuiMultiSelectFlags_ClearOnEscape) != 0 {
            if selection_size != 0 || bs.is_active {
                if shortcut_id(
                    g,
                    cast[ImGuiKeyChord](ImGuiKey.Escape),
                    ImGuiInputFlags_None,
                    if bs.is_active { bs.id } else { 0 }
                ) {
                    request_clear = true
                    if bs.is_active {
                        box_select_deactivate_drag(g, bs)
                    }
                }
            }
        }

        // Shortcut: Select all (Ctrl+A)
        if (flags & ImGuiMultiSelectFlags_SingleSelect) == 0 && (flags & ImGuiMultiSelectFlags_NoSelectAll) == 0 {
            if shortcut(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.A)) {
                request_select_all = true
            }
        }
    }

    if request_clear || request_select_all {
        multi_select_add_set_all(ms, request_select_all)
        if !request_select_all {
            storage.last_selection_size = 0
        }
    }
    ms.loop_request_set_all = if request_select_all { 1 } else if request_clear { 0 } else { -1 }
    ms.is_sole_or_unknown_selection_size = storage.last_selection_size == 1 || storage.last_selection_size == -1
    // ms->PrevSubmittedItem = ImGuiSelectionUserData_Invalid;

    if (g.debug_log_flags & ImGuiDebugLogFlags_EventSelection) != 0 {
        debug_log_multi_select_requests(g, "BeginMultiSelect", &ms.io)
    }

    return &ms.io
}

/** The n-th of g.multi_select_temp_data, which must be there. The port's own. */
multi_select_temp_data_at :: fn(g : ptr[mut ImGuiContext], n : i32) -> ptr[mut ImGuiMultiSelectTempData] {
    at :: cast[usize](n)
    // Bounds: callers keep n below g.multi_select_temp_data_stacked, which the checks don't carry
    if n < 0 || at >= g.multi_select_temp_data.count {
        assert(false, "a multi-select temp data that's there")
        intrinsics.trap()
    }
    return &g.multi_select_temp_data[at]
}

/*
 * Return updated ImGuiMultiSelectIO structure.
 * Lifetime: don't hold onto ImGuiMultiSelectIO* pointers over multiple frames or past any subsequent call to
 * BeginMultiSelect() or EndMultiSelect().
 */
/**
 * EndMultiSelect: ends the scope begin_multi_select started.
 *
 * @return The requests the scope's items made (apply them), in g.multi_select_temp_data: good until the next
 *     begin_multi_select or end_multi_select.
 */
end_multi_select :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiMultiSelectIO]? {
    ms :: g.current_multi_select or_else intrinsics.trap()
    storage :: ms.storage or_else intrinsics.trap()
    window :: current_window_must(g)
    _ = im_assert_user_error(g, ms.focus_scope_id == g.current_focus_scope_id, "EndMultiSelect() FocusScope mismatch!")
    assert(is_window(storage.window, window), "the multi-select's window")
    assert(
        g.multi_select_temp_data_stacked > 0
            && multi_select_temp_data_at(g, g.multi_select_temp_data_stacked - 1) == ms,
        "the innermost multi-select"
    )

    scope_rect :: calc_scope_rect(ms, window)
    if ms.is_focused {
        /*
         * We currently don't allow user code to modify RangeSrcItem by writing to BeginIO's version, but that would be
         * an easy change here.
         */
        /*
         * Can't read storage->RangeSrcItem here -> we want the state at beginning of the scope (see tests for easy
         * failure)
         */
        if ms.io.range_src_reset
            || (ms.range_src_passed_by == false && ms.io.range_src_item != ImGuiSelectionUserData_Invalid) {
            // Will set be to NavId.
            imgui_debug_log_selection(g, "[selection] EndMultiSelect: Reset RangeSrcItem.\n")
            storage.range_src_item = ImGuiSelectionUserData_Invalid
        }
        if ms.nav_id_passed_by == false && storage.nav_id_item != ImGuiSelectionUserData_Invalid {
            imgui_debug_log_selection(g, "[selection] EndMultiSelect: Reset NavIdItem.\n")
            storage.nav_id_item = ImGuiSelectionUserData_Invalid
            storage.nav_id_selected = -1
        }

        if (ms.flags & (ImGuiMultiSelectFlags_BoxSelect1d | ImGuiMultiSelectFlags_BoxSelect2d)) != 0
            && get_box_select_state(g, ms.box_select_id) != null {
            end_box_select(g, scope_rect, ms.flags)
        }
    }

    if ms.is_end_io == false {
        runtime.array_reset(&ms.io.requests)
    }

    /*
     * Clear selection when clicking void?
     * We specifically test for IsMouseDragPastThreshold(0) == false to allow box-selection!
     * The InnerRect test is necessary for non-child/decorated windows.
     */
    scope_hovered := rect_contains(window.inner_rect, g.io.mouse_pos)
        && is_window_hovered(g, ImGuiHoveredFlags_ChildWindows)
    if scope_hovered && (ms.flags & ImGuiMultiSelectFlags_ScopeRect) != 0 {
        scope_hovered &= rect_contains(scope_rect, g.io.mouse_pos)
    }
    if scope_hovered && g.hovered_id == 0 && g.active_id == 0 {
        if (ms.flags & (ImGuiMultiSelectFlags_BoxSelect1d | ImGuiMultiSelectFlags_BoxSelect2d)) != 0 {
            if !g.box_select_state.is_active && !g.box_select_state.is_starting && g.io.mouse_clicked_count[0] == 1 {
                box_select_pre_start_drag(g, ms.box_select_id, ImGuiSelectionUserData_Invalid)
                focus_window(g, window, ImGuiFocusRequestFlags_UnlessBelowModal)
                set_hovered_id(g, ms.box_select_id)
                if (ms.flags & ImGuiMultiSelectFlags_ScopeRect) != 0 {
                    // Until Keyboard/Gamepad Navigation is ported
                    if IMGUI_NAVIGATION_PORTED {
                        // Automatically switch FocusScope for initial click from void to box-select.
                        set_nav_id(g, 0, .Main, ms.focus_scope_id, ImRect.{min = g.io.mouse_pos, max = g.io.mouse_pos})
                    }
                }
            }
        }

        if (ms.flags & ImGuiMultiSelectFlags_ClearOnClickVoid) != 0 {
            if is_mouse_released(g, .Left)
                && is_mouse_drag_past_threshold(g, .Left) == false
                && g.io.key_mods == ImGuiMod_None {
                multi_select_add_set_all(ms, false)
            }
        }
    }

    // Courtesy nav wrapping helper flag
    if (ms.flags & ImGuiMultiSelectFlags_NavWrapX) != 0 {
        // Only supported at window scope
        assert((ms.flags & ImGuiMultiSelectFlags_ScopeWindow) != 0, "ImGuiMultiSelectFlags_ScopeWindow")
        // Until Keyboard/Gamepad Navigation is ported
        if IMGUI_NAVIGATION_PORTED {
            nav_move_request_try_wrapping(g, get_current_window(g), ImGuiNavMoveFlags_WrapX)
        }
    }

    // Unwind
    match g.current_table {
        case Some(table) => {
            if table.is_inside_row {
                // Until Tables: Row changes is ported
                if TABLES_ROWS_PORTED {
                    table_end_row(g, table)
                }
            }
        }
        case None => {}
    }
    window.dc.cursor_max_pos = linalg.maximum(ms.backup_cursor_max_pos, window.dc.cursor_max_pos)
    pop_focus_scope(g)

    if (g.debug_log_flags & ImGuiDebugLogFlags_EventSelection) != 0 {
        debug_log_multi_select_requests(g, "EndMultiSelect", &ms.io)
    }

    ms.focus_scope_id = 0
    ms.flags = ImGuiMultiSelectFlags_None
    g.multi_select_temp_data_stacked -= 1
    g.current_multi_select = if g.multi_select_temp_data_stacked > 0 {
        multi_select_temp_data_at(g, g.multi_select_temp_data_stacked - 1)
    }
    else {
        null
    }

    return &ms.io
}

/**
 * SetNextItemSelectionUserData: the next item's selection user data (its index, most often), which a multi-select
 * scope reports in its requests; needed for each item inside begin_multi_select/end_multi_select.
 *
 * @param selection_user_data The value; ImGuiSelectionUserData_Invalid (-1) is reserved.
 */
set_next_item_selection_user_data :: fn(g : ptr[mut ImGuiContext], selection_user_data : ImGuiSelectionUserData) {
    /*
     * Note that flags will be cleared by ItemAdd(), so it's only useful for Navigation code!
     * This designed so widgets can also cheaply set this before calling ItemAdd(), so we are not tied to MultiSelect
     * api.
     */
    g.next_item_data.selection_user_data = selection_user_data
    g.next_item_data.focus_scope_id = g.current_focus_scope_id

    match g.current_multi_select {
        case Some(ms) => {
            // Auto updating RangeSrcPassedBy for cases were clipper is not used (done before ItemAdd() clipping)
            g.next_item_data.item_flags_set |= ImGuiItemFlags_HasSelectionUserData | ImGuiItemFlags_IsMultiSelect
            if ms.io.range_src_item == selection_user_data {
                ms.range_src_passed_by = true
            }
            /*
             * ms->PrevSubmittedItem = ms->CurrSubmittedItem; // Can't rely on previous g.NextItemData.SelectionUserData
             * because NextItemData is not restored on nested multi-select.
             * ms->CurrSubmittedItem = selection_user_data;
             */
        }
        case None => {
            g.next_item_data.item_flags_set |= ImGuiItemFlags_HasSelectionUserData
        }
    }
}

/*
 * In charge of:
 * - Applying SetAll for submitted items.
 * - Applying SetRange for submitted items and record end points.
 * - Altering button behavior flags to facilitate use with drag and drop.
 */
/**
 * MultiSelectItemHeader: what an item inside a multi-select does before its button behavior.
 *
 * @param p_selected The item's selection, changed by a pending SetAll or a keyboard range.
 * @param p_button_flags The item's button flags, changed to press on click or on release; none to leave them.
 */
multi_select_item_header :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    p_selected : ptr[mut bool],
    p_button_flags : ptr[mut ImGuiButtonFlags]? = null
) {
    ms :: g.current_multi_select or_else intrinsics.trap()

    selected := p_selected^
    if ms.is_focused {
        storage :: ms.storage or_else intrinsics.trap()
        item_data :: g.next_item_data.selection_user_data
        assert(
            g.next_item_data.focus_scope_id == g.current_focus_scope_id,
            "Forgot to call SetNextItemSelectionUserData() prior to item, required in BeginMultiSelect()/EndMultiSelect() scope"
        )

        /*
         * Apply SetAll (Clear/SelectAll) requests requested by BeginMultiSelect().
         * This is only useful if the user hasn't processed them already, and this only works if the user isn't using
         * the clipper.
         * If you are using a clipper you need to process the SetAll request after calling BeginMultiSelect()
         */
        if ms.loop_request_set_all != -1 {
            selected = ms.loop_request_set_all == 1
        }

        /*
         * When using Shift+Nav: because it can incur scrolling we cannot afford a frame of lag with the selection
         * highlight (otherwise scrolling would happen before selection)
         * For this to work, we need someone to set 'RangeSrcPassedBy = true' at some point (either clipper either
         * SetNextItemSelectionUserData() function)
         */
        if ms.is_keyboard_set_range {
            assert(id != 0 && (ms.key_mods & ImGuiMod_Shift) != 0, "an item ID, and Shift")
            // Assume that g.NavJustMovedToId is not clipped.
            is_range_dst :: ms.range_dst_passed_by == false && g.nav_just_moved_to_id == id
            if is_range_dst {
                ms.range_dst_passed_by = true
            }
            // If we don't have RangeSrc, assign RangeSrc = RangeDst
            if is_range_dst && storage.range_src_item == ImGuiSelectionUserData_Invalid {
                storage.range_src_item = item_data
                storage.range_selected = if selected { 1 } else { 0 }
            }
            is_range_src :: storage.range_src_item == item_data
            if is_range_src || is_range_dst || ms.range_src_passed_by != ms.range_dst_passed_by {
                // Apply range-select value to visible items
                assert(
                    storage.range_src_item != ImGuiSelectionUserData_Invalid && storage.range_selected != -1,
                    "a range source and its selection"
                )
                selected = storage.range_selected != 0
            }
            else if (ms.key_mods & ImGuiMod_Ctrl) == 0 && (ms.flags & ImGuiMultiSelectFlags_NoAutoClear) == 0 {
                // Clear other items
                selected = false
            }
        }
        p_selected^ = selected
    }

    /*
     * Alter button behavior flags
     * To handle drag and drop of multiple items we need to avoid clearing selection on click.
     * Enabling this test makes actions using Ctrl+Shift delay their effect on MouseUp which is annoying, but it allows
     * drag and drop of multiple items.
     */
    match p_button_flags {
        case Some(p) => {
            button_flags := p^
            button_flags |= ImGuiButtonFlags_NoHoveredOnFocus
            button_flags &= ~(ImGuiButtonFlags_PressedOnClick | ImGuiButtonFlags_PressedOnClickRelease)
            if (ms.flags & ImGuiMultiSelectFlags_SelectOnClickAlways) != 0 {
                button_flags |= ImGuiButtonFlags_PressedOnClick
            }
            else if (ms.flags & ImGuiMultiSelectFlags_SelectOnClickRelease) != 0 {
                button_flags |= ImGuiButtonFlags_PressedOnClickRelease
            }
            else {
                // ImGuiMultiSelectFlags_SelectOnAuto
                button_flags |= if !selected || (g.active_id == id && g.active_id_has_been_pressed_before) {
                    ImGuiButtonFlags_PressedOnClick
                }
                else {
                    ImGuiButtonFlags_PressedOnClickRelease
                }
            }
            p^ = button_flags
        }
        case None => {}
    }
}

/*
 * In charge of:
 * - Auto-select on navigation.
 * - Box-select toggle handling.
 * - Right-click handling.
 * - Altering selection based on Ctrl/Shift modifiers, both for keyboard and mouse.
 * - Record current selection state for RangeSrc
 * This is all rather complex, best to run and refer to "widgets_multiselect_xxx" tests in imgui_test_suite.
 */
/**
 * MultiSelectItemFooter: what an item inside a multi-select does after its button behavior: the requests its press,
 * a box-select over it, or navigation onto it make.
 *
 * @param p_selected The item's selection, changed as the press or box-select changes it.
 * @param p_pressed Whether the item was pressed, set when navigation or a right-click selects it.
 * @param extra_flags More ImGuiMultiSelectFlags_ for this item.
 */
multi_select_item_footer :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    p_selected : ptr[mut bool],
    p_pressed : ptr[mut bool],
    extra_flags : ImGuiMultiSelectFlags = ImGuiMultiSelectFlags_None
) {
    window :: current_window_must(g)

    selected := p_selected^
    pressed := p_pressed^
    ms :: g.current_multi_select or_else intrinsics.trap()
    storage :: ms.storage or_else intrinsics.trap()
    if pressed {
        ms.is_focused = true
    }

    hovered := false
    if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HoveredRect) != 0 {
        hovered = is_item_hovered(g, ImGuiHoveredFlags_AllowWhenBlockedByPopup)
    }
    if !ms.is_focused && !hovered {
        return void
    }

    item_data :: g.next_item_data.selection_user_data

    flags :: ms.flags | extra_flags
    is_singleselect :: (flags & ImGuiMultiSelectFlags_SingleSelect) != 0
    is_ctrl := (ms.key_mods & ImGuiMod_Ctrl) != 0
    is_shift := (ms.key_mods & ImGuiMod_Shift) != 0

    apply_to_range_src := false

    if g.nav_id == id && storage.range_src_item == ImGuiSelectionUserData_Invalid {
        apply_to_range_src = true
    }
    if ms.is_end_io == false {
        runtime.array_reset(&ms.io.requests)
        ms.is_end_io = true
    }

    // Auto-select as you navigate a list
    if g.nav_just_moved_to_id == id {
        if (flags & ImGuiMultiSelectFlags_NoAutoSelect) == 0 {
            if is_ctrl && is_shift {
                pressed = true
            }
            else if !is_ctrl {
                selected = true
                pressed = true
            }
        }
        else {
            // With NoAutoSelect, using Shift+keyboard performs a write/copy
            if is_shift {
                pressed = true
            }
            else if !is_ctrl {
                // Since if (pressed) {} main block is not running we update this
                apply_to_range_src = true
            }
        }
    }

    if apply_to_range_src {
        storage.range_src_item = item_data
        // Will be updated at the end of this function anyway.
        storage.range_selected = if selected { 1 } else { 0 }
    }

    // Box-select toggle handling
    if ms.box_select_id != 0 {
        match get_box_select_state(g, ms.box_select_id) {
            case Some(bs) => {
                item_rect := g.last_item_data.rect
                // FIXME: Rename to be more generic.
                if !window.dc.nav_is_scroll_pushable_x {
                    match g.current_table {
                        case Some(table) => {
                            if table.current_column != -1 {
                                /*
                                 * FIXME: We cannot solely use current ClipRect as it includes HostClipRect.
                                 * However we account for ClipRect being larger than current column (e.g. when using
                                 * SpanAllColumns)
                                 * A more generic version would be nice, but window->WorkRect.Min/Max exclude
                                 * CellPadding. (#7994, #9383)
                                 */
                                column :: table_column_at(table, table.current_column)
                                /*
                                 * Upstream tests g.LastItemData.ItemFlags against ImGuiItemStatusFlags_HasClipRect,
                                 * a status flag's bit in the item flags: kept, as its bit.
                                 */
                                has_clip_rect :: (cast[u32](g.last_item_data.item_flags)
                                    & cast[u32](ImGuiItemStatusFlags_HasClipRect))
                                    != 0
                                clip_min_x :: if has_clip_rect {
                                    g.last_item_data.clip_rect.min.x
                                }
                                else {
                                    window.clip_rect.min.x
                                }
                                clip_max_x :: if has_clip_rect {
                                    g.last_item_data.clip_rect.max.x
                                }
                                else {
                                    window.clip_rect.max.x
                                }
                                // When zero sized we expect that bounds have been clamped and thus are unreliable
                                if clip_min_x != clip_max_x {
                                    item_rect.min.x = max(item_rect.min.x, min(column.min_x, clip_min_x))
                                    item_rect.max.x = min(item_rect.max.x, max(column.max_x, clip_max_x))
                                }
                                else {
                                    item_rect.min.x = max(item_rect.min.x, column.min_x)
                                    item_rect.max.x = min(item_rect.max.x, column.max_x)
                                }
                                /*
                                 * GetForegroundDrawList()->AddRect(item_rect.Min, item_rect.Max, IM_COL32(255, 0, 255,
                                 * 255));
                                 */
                            }
                        }
                        case None => {}
                    }
                }
                rect_overlap_curr :: rect_overlaps(bs.box_select_rect_curr, item_rect)
                rect_overlap_prev :: rect_overlaps(bs.box_select_rect_prev, item_rect)
                if (rect_overlap_curr && !rect_overlap_prev && !selected) || (rect_overlap_prev && !rect_overlap_curr) {
                    if storage.last_selection_size <= 0 && bs.is_started_set_nav_id_once {
                        /*
                         * First item act as a pressed: code below will emit selection request and set NavId (whatever
                         * we emit here will be overridden anyway)
                         */
                        pressed = true
                        bs.is_started_set_nav_id_once = false
                    }
                    else {
                        selected = !selected
                        multi_select_add_set_range(ms, selected, +1, item_data, item_data)
                        /*
                         * #ifdef IMGUI_DEBUG_BOXSELECT
                         * GetForegroundDrawList()->AddRectFilled(g.LastItemData.Rect.Min, g.LastItemData.Rect.Max,
                         * selected ? IM_COL32(0, 255, 0, 200) : IM_COL32(255, 0, 0, 200)); #endif
                         */
                    }
                    storage.last_selection_size = max(storage.last_selection_size + 1, 1)
                }
            }
            case None => {}
        }
    }

    /*
     * Right-click handling.
     * FIXME-MULTISELECT: Maybe should be moved to Selectable()? Also see #5816, #8200, #9015
     */
    if hovered
        && is_mouse_clicked(g, .Right)
        && (flags & (ImGuiMultiSelectFlags_NoAutoSelect | ImGuiMultiSelectFlags_NoSelectOnRightClick)) == 0 {
        if g.active_id != 0 && g.active_id != id {
            clear_active_id(g)
        }
        // Until Keyboard/Gamepad Navigation is ported
        if IMGUI_NAVIGATION_PORTED {
            set_focus_id(g, id, window)
        }
        if !pressed && !selected {
            pressed = true
            is_ctrl = false
            is_shift = false
        }
    }

    /*
     * Unlike Space, Enter doesn't alter selection (but can still return a press) unless current item is not selected.
     * The later, "unless current item is not select", may become optional? It seems like a better default if Enter
     * doesn't necessarily open something
     * (unlike e.g. Windows explorer). For use case where Enter always open something, we might decide to make this
     * optional?
     */
    enter_pressed :: pressed && g.nav_activate_id == id && (g.nav_activate_flags & ImGuiActivateFlags_PreferInput) != 0

    // Alter selection
    if pressed && (!enter_pressed || !selected) {
        // Box-select
        input_source :: if g.nav_just_moved_to_id == id || g.nav_activate_id == id {
            g.nav_input_source
        }
        else {
            ImGuiInputSource.Mouse
        }
        if (flags & (ImGuiMultiSelectFlags_BoxSelect1d | ImGuiMultiSelectFlags_BoxSelect2d)) != 0 {
            if !g.box_select_state.is_active
                && !g.box_select_state.is_starting
                && input_source == .Mouse
                && g.io.mouse_clicked_count[0] == 1 {
                box_select_pre_start_drag(g, ms.box_select_id, item_data)
            }
        }

        /*
         * ----------------------------------------------------------------------------------------
         * ACTION                      | Begin  | Pressed/Activated  | End
         * ----------------------------------------------------------------------------------------
         * Keys Navigated:             | Clear  | Src=item, Sel=1               SetRange 1
         * Keys Navigated: Ctrl        | n/a    | n/a
         * Keys Navigated:      Shift  | n/a    | Dst=item, Sel=1,   => Clear + SetRange 1
         * Keys Navigated: Ctrl+Shift  | n/a    | Dst=item, Sel=Src  => Clear + SetRange Src-Dst
         * Keys Activated:             | n/a    | Src=item, Sel=1    => Clear + SetRange 1
         * Keys Activated: Ctrl        | n/a    | Src=item, Sel=!Sel =>         SetRange 1
         * Keys Activated:      Shift  | n/a    | Dst=item, Sel=1    => Clear + SetRange 1
         * ----------------------------------------------------------------------------------------
         * Mouse Pressed:              | n/a    | Src=item, Sel=1,   => Clear + SetRange 1
         * Mouse Pressed:  Ctrl        | n/a    | Src=item, Sel=!Sel =>         SetRange 1
         * Mouse Pressed:       Shift  | n/a    | Dst=item, Sel=1,   => Clear + SetRange 1
         * Mouse Pressed:  Ctrl+Shift  | n/a    | Dst=item, Sel=!Sel =>         SetRange Src-Dst
         * ----------------------------------------------------------------------------------------
         */

        if (flags & ImGuiMultiSelectFlags_NoAutoClear) == 0 {
            request_clear := false
            if is_singleselect {
                request_clear = true
            }
            else if (input_source == .Mouse || g.nav_activate_id == id) && !is_ctrl {
                request_clear = if (flags & ImGuiMultiSelectFlags_NoAutoClearOnReselect) != 0 {
                    !selected
                }
                else {
                    true
                }
            }
            else if (input_source == .Keyboard || input_source == .Gamepad) && is_shift && !is_ctrl {
                // With is_shift==false the RequestClear was done in BeginIO, not necessary to do again.
                request_clear = true
            }
            if request_clear {
                multi_select_add_set_all(ms, false)
            }
        }

        range_direction : i32 = 0
        range_selected := false
        if is_shift && !is_singleselect {
            // IM_ASSERT(storage->HasRangeSrc && storage->HasRangeValue);
            if storage.range_src_item == ImGuiSelectionUserData_Invalid {
                storage.range_src_item = item_data
            }
            if (flags & ImGuiMultiSelectFlags_CheckboxMode_) == 0 {
                /*
                 * Shift+Arrow always select
                 * Ctrl+Shift+Arrow copy source selection state (already stored by BeginMultiSelect() in
                 * storage->RangeSelected)
                 */
                range_selected = if is_ctrl && storage.range_selected != -1 {
                    storage.range_selected != 0
                }
                else {
                    true
                }
            }
            else {
                /*
                 * Shift+Arrow copy source selection state
                 * Shift+Click always copy from target selection state
                 */
                if ms.is_keyboard_set_range {
                    range_selected = if storage.range_selected != -1 { storage.range_selected != 0 } else { true }
                }
                else {
                    range_selected = !selected
                }
            }
            range_direction = if ms.range_src_passed_by { +1 } else { -1 }
        }
        else {
            // Ctrl inverts selection, otherwise always select
            if (flags & ImGuiMultiSelectFlags_CheckboxMode_) == 0 {
                selected = if is_ctrl { !selected } else { true }
            }
            else {
                selected = !selected
            }
            storage.range_src_item = item_data
            range_selected = selected
            range_direction = +1
        }
        multi_select_add_set_range(ms, range_selected, range_direction, storage.range_src_item, item_data)
    }

    /*
     * Update/store the selection state of the Source item (used by Ctrl+Shift, when Source is unselected we perform a
     * range unselect)
     */
    if storage.range_src_item == item_data {
        storage.range_selected = if selected { 1 } else { 0 }
    }

    // Update/store the selection state of focused item
    if g.nav_id == id {
        storage.nav_id_item = item_data
        storage.nav_id_selected = if selected { 1 } else { 0 }
    }
    if storage.nav_id_item == item_data {
        ms.nav_id_passed_by = true
    }

    p_selected^ = selected
    p_pressed^ = pressed
}

/** A table's column by index, which must be there. The port's own. */
table_column_at :: fn(table : ptr[mut ImGuiTable], n : i32) -> ptr[ImGuiTableColumn] {
    at :: cast[usize](n)
    // Bounds: the table's current column is one of its columns, which the checks don't know
    if n < 0 || at >= table.columns.count {
        assert(false, "a column of the table")
        intrinsics.trap()
    }
    return &table.columns[at]
}

/** MultiSelectAddSetAll: replaces the scope's requests with one SetAll: select all, or clear. */
multi_select_add_set_all :: fn(ms : ptr[mut ImGuiMultiSelectTempData], selected : bool) {
    req :: ImGuiSelectionRequest.{
        type_ = .SetAll,
        selected = selected,
        range_direction = 0,
        range_first_item = ImGuiSelectionUserData_Invalid,
        range_last_item = ImGuiSelectionUserData_Invalid,
    }
    // Can always clear previous requests
    runtime.array_reset(&ms.io.requests)
    // Add new request
    runtime.array_add(&ms.io.requests, req)
}

/**
 * MultiSelectAddSetRange: adds a SetRange request for the items from first_item to last_item.
 *
 * @param range_dir +1 when first_item comes before last_item, -1 when after: the request's range_first_item is the
 *     earlier of the two either way.
 */
multi_select_add_set_range :: fn(
    ms : ptr[mut ImGuiMultiSelectTempData],
    selected : bool,
    range_dir : i32,
    first_item : ImGuiSelectionUserData,
    last_item : ImGuiSelectionUserData
) {
    /*
     * Merge contiguous spans into same request (unless NoRangeSelect is set which guarantees single-item ranges)
     * FIXME-OPT: Disabled on 2026/04/09 as this would break with any form of coarse clipping that we don't know about
     * (e.g. TableNextColumn() return value).
     * The low-hanging fruit would be to know that ImGuiSelectionUserData are sequential indices, in which case we can
     * trivially compare PrevSubmittedItem + RangeDir == FirstItem.
     * User can always perform this merge if required.
     * #if 0
     * if (ms->IO.Requests.Size > 0 && first_item == last_item && (ms->Flags & ImGuiMultiSelectFlags_NoRangeSelect) ==
     * 0) {
     *     ImGuiSelectionRequest* prev = &ms->IO.Requests.Data[ms->IO.Requests.Size - 1];
     *     if (prev->Type == ImGuiSelectionRequestType_SetRange && prev->RangeLastItem == ms->PrevSubmittedItem && prev->Selected == selected)
     *     {
     *         prev->RangeLastItem = last_item;
     *         return;
     *     }
     * }
     * #endif
     */

    req :: ImGuiSelectionRequest.{
        type_ = .SetRange,
        selected = selected,
        range_direction = cast[i8](range_dir),
        range_first_item = if range_dir > 0 { first_item } else { last_item },
        range_last_item = if range_dir > 0 { last_item } else { first_item },
    }
    // Add new request
    runtime.array_add(&ms.io.requests, req)
}

/** DebugNodeMultiSelectState: a tree node with a multi-select scope's persistent state, for the metrics window. */
debug_node_multi_select_state :: fn(g : ptr[mut ImGuiContext], storage : ptr[mut ImGuiMultiSelectState]) {
    // Note that fully clipped early out scrolling tables will appear as inactive here.
    is_active :: storage.last_frame_active >= get_frame_count(g) - 2
    if !is_active {
        push_style_color(g, .Text, get_style_color_vec4(g, .TextDisabled))
    }
    open :: tree_node_ptr(
        g,
        cast[rawptr](cast[uintptr](storage.id)),
        "MultiSelect 0x%{08X} in '%'%",
        storage.id,
        match storage.window {
            case Some(it) => window_name(it)
            case None => "N/A"
        },
        if is_active { "" } else { " *Inactive*" }
    )
    if !is_active {
        pop_style_color(g)
    }
    if !open {
        return void
    }
    text(
        g,
        "RangeSrcItem = % (0x%{X}), RangeSelected = %",
        storage.range_src_item,
        storage.range_src_item,
        storage.range_selected
    )
    text(
        g,
        "NavIdItem = % (0x%{X}), NavIdSelected = %",
        storage.nav_id_item,
        storage.nav_id_item,
        storage.nav_id_selected
    )
    // Provided by user
    text(g, "LastSelectionSize = %", storage.last_selection_size)
    tree_pop(g)
}
