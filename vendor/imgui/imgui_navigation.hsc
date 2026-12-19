package imgui

import linear_algebra as linalg from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section KEYBOARD/GAMEPAD NAVIGATION
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_NAVIGATION_PORTED :: false

// [SECTION] KEYBOARD/GAMEPAD NAVIGATION

set_nav_cursor_visible :: fn(g : ptr[mut ImGuiContext], visible : bool) {
    not_ported("SetNavCursorVisible isn't ported")
}

// (was called NavRestoreHighlightAfterMove() before 1.91.4)
set_nav_cursor_visible_after_move :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetNavCursorVisibleAfterMove isn't ported")
}

/**
 * SetNavWindow: the window keyboard and gamepad navigation, and keyboard input, go to; any navigation request is
 * dropped.
 *
 * @param window The window; none for no window.
 */
set_nav_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]?) {
    if g.nav_window != window {
        imgui_debug_log_focus(g, "[focus] SetNavWindow(\"%\")\n", match window {
            case Some(it) => string_of_bytes(it.name)
            case None => "<NULL>"
        })
        g.nav_window = window
        g.nav_last_valid_selection_user_data = ImGuiSelectionUserData_Invalid
    }
    g.nav_init_request = false
    g.nav_move_submitted = false
    g.nav_move_scoring_items = false
    nav_update_any_request_flag(g)
}

nav_highlight_activated :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("NavHighlightActivated isn't ported")
}

nav_clear_preferred_pos_for_axis :: fn(g : ptr[mut ImGuiContext], axis : ImGuiAxis) {
    not_ported("NavClearPreferredPosForAxis isn't ported")
}

set_nav_id :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    nav_layer : ImGuiNavLayer,
    focus_scope_id : ImGuiID,
    rect_rel : ImRect
) {
    not_ported("SetNavID isn't ported")
}

set_focus_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, window : ptr[mut ImGuiWindow]) {
    not_ported("SetFocusID isn't ported")
}

im_get_dir_quadrant_from_delta :: fn(dx : f32, dy : f32) -> ImGuiDir {
    not_ported("ImGetDirQuadrantFromDelta isn't ported")
}

nav_score_item_dist_interval :: fn(cand_min : f32, cand_max : f32, curr_min : f32, curr_max : f32) -> f32 {
    not_ported("NavScoreItemDistInterval isn't ported")
}

// Scoring function for keyboard/gamepad directional navigation. Based on https://gist.github.com/rygorous/6981057
nav_score_item :: fn(g : ptr[mut ImGuiContext], result : ptr[mut ImGuiNavItemData], nav_bb : ImRect) -> bool {
    not_ported("NavScoreItem isn't ported")
}

nav_apply_item_to_result :: fn(g : ptr[mut ImGuiContext], result : ptr[mut ImGuiNavItemData]) {
    window :: current_window_must(g)
    result.window = window
    result.id = g.last_item_data.id
    result.focus_scope_id = g.current_focus_scope_id
    result.item_flags = g.last_item_data.item_flags
    result.rect_rel = window_rect_abs_to_rel(window, g.last_item_data.nav_rect)
    if (result.item_flags & ImGuiItemFlags_HasSelectionUserData) != 0 {
        assert(
            g.next_item_data.selection_user_data != ImGuiSelectionUserData_Invalid,
            "ImGui: an item with selection user data has it set"
        )
        /*
         * INTENTIONAL: At this point this field is not cleared in next_item_data. Avoid unnecessary copy to
         * last_item_data.
         */
        result.selection_user_data = g.next_item_data.selection_user_data
    }
}

/*
 * True when current work location may be scrolled horizontally when moving left / right.
 * This is generally always true UNLESS within a column. We don't have a vertical equivalent.
 */
nav_update_current_window_is_scroll_pushable_x :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateCurrentWindowIsScrollPushableX isn't ported")
}

/*
 * We get there when either NavId == id, or when g.NavAnyRequest is set (which is updated by NavUpdateAnyRequestFlag
 * above) This is called after LastItemData is set, but NextItemData is also still valid.
 */
nav_process_item :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavProcessItem isn't ported")
}

/*
 * Handle "scoring" of an item for a tabbing/focusing request initiated by NavUpdateCreateTabbingRequest().
 * Note that SetKeyboardFocusHere() API calls are considered tabbing requests!
 * - Case 1: no nav/active id:    set result to first eligible item, stop storing.
 * - Case 2: tab forward:         on ref id set counter, on counter elapse store result
 * - Case 3: tab forward wrap:    set result to first eligible item (preemptively), on ref id set counter, on next frame
 *   if counter hasn't elapsed store result. // FIXME-TABBING: Could be done as a next-frame forwarded request
 * - Case 4: tab backward:        store all results, on ref id pick prev, stop storing
 * - Case 5: tab backward wrap:   store all results, on ref id if no result keep storing until last // FIXME-TABBING:
 *   Could be done as next-frame forwarded requested
 */
nav_process_item_for_tabbing_request :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    item_flags : ImGuiItemFlags,
    move_flags : ImGuiNavMoveFlags
) {
    not_ported("NavProcessItemForTabbingRequest isn't ported")
}

nav_move_request_but_no_result_yet :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("NavMoveRequestButNoResultYet isn't ported")
}

// FIXME: ScoringRect is not set
nav_move_request_submit :: fn(
    g : ptr[mut ImGuiContext],
    move_dir : ImGuiDir,
    clip_dir : ImGuiDir,
    move_flags : ImGuiNavMoveFlags,
    scroll_flags : ImGuiScrollFlags
) {
    not_ported("NavMoveRequestSubmit isn't ported")
}

nav_move_request_resolve_with_last_item :: fn(g : ptr[mut ImGuiContext], result : ptr[mut ImGuiNavItemData]) {
    not_ported("NavMoveRequestResolveWithLastItem isn't ported")
}

// Called by TreePop() to implement ImGuiTreeNodeFlags_NavLeftJumpsToParent
nav_move_request_resolve_with_past_tree_node :: fn(
    g : ptr[mut ImGuiContext],
    result : ptr[mut ImGuiNavItemData],
    tree_node_data : ptr[ImGuiTreeNodeStackData]
) {
    not_ported("NavMoveRequestResolveWithPastTreeNode isn't ported")
}

nav_move_request_cancel :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavMoveRequestCancel isn't ported")
}

// Forward will reuse the move request again on the next frame (generally with modifications done to it)
nav_move_request_forward :: fn(
    g : ptr[mut ImGuiContext],
    move_dir : ImGuiDir,
    clip_dir : ImGuiDir,
    move_flags : ImGuiNavMoveFlags,
    scroll_flags : ImGuiScrollFlags
) {
    not_ported("NavMoveRequestForward isn't ported")
}

/*
 * Navigation wrap-around logic is delayed to the end of the frame because this operation is only valid after entire
 * popup is assembled and in case of appended popups it is not clear which EndPopup() call is final.
 */
nav_move_request_try_wrapping :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    wrap_flags : ImGuiNavMoveFlags
) {
    not_ported("NavMoveRequestTryWrapping isn't ported")
}

/*
 * FIXME: This could be replaced by updating a frame number in each window when (window == NavWindow) and (NavLayer ==
 * 0). This way we could find the last focused window among our children. It would be much less confusing this way?
 */
nav_save_last_child_nav_window_into_parent :: fn(nav_window : ptr[mut ImGuiWindow]) {
    not_ported("NavSaveLastChildNavWindowIntoParent isn't ported")
}

/*
 * Restore the last focused child.
 * Call when we are expected to land on the Main Layer (0) after FocusWindow()
 */
nav_restore_last_child_nav_window :: fn(window #escaping : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow]? {
    match window.nav_last_child_nav_window {
        case Some(last_child) => {
            if last_child.was_active {
                return last_child
            }
        }
        case None => {}
    }
    // Until DOCKING is ported
    if IMGUI_DOCKING_PORTED {
        match window.dock_node_as_host {
            case Some(dock_node) => {
                match dock_node.tab_bar {
                    case Some(tab_bar) => {
                        match tab_bar_find_most_recently_selected_tab_for_active_window(tab_bar) {
                            case Some(tab) => return tab.window
                            case None => {}
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }
    return window
}

nav_restore_layer :: fn(g : ptr[mut ImGuiContext], layer : ImGuiNavLayer) {
    not_ported("NavRestoreLayer isn't ported")
}

nav_update_any_request_flag :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * Upstream also has || (IMGUI_DEBUG_NAV_SCORING && g.nav_window != NULL): a debugging switch, off, that isn't
     * ported
     */
    g.nav_any_request = g.nav_move_scoring_items || g.nav_init_request
    if g.nav_any_request {
        assert(g.nav_window != null, "ImGui: a navigation request with no navigation window")
    }
}

// This needs to be called before we submit any widget (aka in or before Begin)
nav_init_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], force_reinit : bool) {
    not_ported("NavInitWindow isn't ported")
}

/*
 * Positioning logic altered slightly for remote activation: for Popup we want to use item rect, for Tooltip we leave
 * things alone. (#9138) When calling for ImGuiWindowFlags_Popup we use LastItemData.
 */
nav_calc_preferred_ref_pos_source :: fn(g : ptr[mut ImGuiContext], window_type : ImGuiWindowFlags) -> ImGuiInputSource {
    window :: g.nav_window

    activated_shortcut :: g.active_id != 0 && g.active_id_from_shortcut && g.active_id == g.last_item_data.id
    if (window_type & ImGuiWindowFlags_Popup) != 0 && activated_shortcut {
        return .Keyboard
    }

    if !g.nav_cursor_visible || !g.nav_highlight_item_under_nav || window == null {
        return .Mouse
    }
    else {
        // or Nav in general
        return .Keyboard
    }
}

nav_calc_preferred_ref_pos :: fn(g : ptr[mut ImGuiContext], window_type : ImGuiWindowFlags) -> ImVec2 {
    source :: nav_calc_preferred_ref_pos_source(g, window_type)

    if source == .Mouse {
        /*
         * Mouse (we need a fallback in case the mouse becomes invalid after being used)
         * The +1.0f offset when stored by OpenPopupEx() allows reopening this or another popup (same or another mouse
         * button) while not moving the mouse, it is pretty standard.
         * In theory we could move that +1.0f offset in OpenPopupEx()
         */
        p :: if is_mouse_pos_valid(g, &g.io.mouse_pos) { g.io.mouse_pos } else { g.mouse_last_valid_pos }
        return f32.[p.x + 1.0, p.y]
    }
    else {
        /*
         * When navigation is active and mouse is disabled, pick a position around the bottom left of the currently
         * navigated item
         */
        activated_shortcut :: g.active_id != 0 && g.active_id_from_shortcut && g.active_id == g.last_item_data.id
        ref_rect : ImRect
        if activated_shortcut && (window_type & ImGuiWindowFlags_Popup) != 0 {
            ref_rect = g.last_item_data.nav_rect
        }
        else {
            match g.nav_window {
                case Some(window) => {
                    ref_rect = window_rect_rel_to_abs(window, window.nav_rect_rel[cast[usize](g.nav_layer)])
                }
                case None => {}
            }
        }

        // Take account of upcoming scrolling (maybe set mouse pos should be done in EndFrame?)
        match g.nav_window {
            case Some(window) => {
                if window.last_frame_active != g.frame_count
                    && (window.scroll_target.x != FLT_MAX || window.scroll_target.y != FLT_MAX) {
                    next_scroll :: calc_next_scroll_from_scroll_target_and_clamp(window)
                    rect_translate(&ref_rect, window.scroll - next_scroll)
                }
            }
            case None => {}
        }
        pos := f32.[
            ref_rect.min.x + min(g.style.frame_padding.x * 4, rect_get_width(&ref_rect)),
            ref_rect.max.y - min(g.style.frame_padding.y, rect_get_height(&ref_rect))
        ]
        match g.nav_window {
            case Some(window) => {
                match window.viewport {
                    case Some(viewport) => {
                        pos = linalg.clamp(pos, viewport.pos, viewport.pos + viewport.size)
                    }
                    case None => {}
                }
            }
            case None => {}
        }
        /*
         * ImTrunc() is important because non-integer mouse position application in backend might be lossy and result
         * in undesirable non-zero delta.
         */
        return im_trunc_vec2(pos)
    }
}

get_nav_tweak_pressed_amount :: fn(g : ptr[mut ImGuiContext], axis : ImGuiAxis) -> f32 {
    repeat_delay : f32 = 0
    repeat_rate : f32 = 0
    get_typematic_repeat_rate(g, ImGuiInputFlags_RepeatRateNavTweak, &repeat_delay, &repeat_rate)

    key_less : ImGuiKey = .None
    key_more : ImGuiKey = .None
    if g.nav_input_source == .Gamepad {
        key_less = if axis == .X { ImGuiKey.GamepadDpadLeft } else { ImGuiKey.GamepadDpadUp }
        key_more = if axis == .X { ImGuiKey.GamepadDpadRight } else { ImGuiKey.GamepadDpadDown }
    }
    else {
        key_less = if axis == .X { ImGuiKey.LeftArrow } else { ImGuiKey.UpArrow }
        key_more = if axis == .X { ImGuiKey.RightArrow } else { ImGuiKey.DownArrow }
    }
    amount := cast[f32](get_key_pressed_amount(g, key_more, repeat_delay, repeat_rate))
        - cast[f32](get_key_pressed_amount(g, key_less, repeat_delay, repeat_rate))
    // Cancel when opposite directions are held, regardless of repeat phase
    if amount != 0 && is_key_down(g, key_less) && is_key_down(g, key_more) {
        amount = 0
    }
    return amount
}

nav_update :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdate isn't ported")
}

nav_init_request_apply_result :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavInitRequestApplyResult isn't ported")
}

// Bias scoring rect ahead of scoring + update preferred pos (if missing) using source position
nav_bias_scoring_rect :: fn(
    g : ptr[mut ImGuiContext],
    r : ptr[mut ImRect],
    preferred_pos_rel : ptr[mut ImVec2],
    move_dir : ImGuiDir,
    move_flags : ImGuiNavMoveFlags
) {
    not_ported("NavBiasScoringRect isn't ported")
}

nav_update_create_move_request :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateCreateMoveRequest isn't ported")
}

nav_update_create_tabbing_request :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateCreateTabbingRequest isn't ported")
}

// Apply result from previous frame navigation directional move request. Always called from NavUpdate()
nav_move_request_apply_result :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavMoveRequestApplyResult isn't ported")
}

/*
 * Process Escape/NavCancel input (to close a popup, get back to parent, clear focus)
 * FIXME: In order to support e.g. Escape to clear a selection we'll need:
 * - either to store the equivalent of ActiveIdUsingKeyInputMask for a FocusScope and test for it.
 * - either to move most/all of those tests to the epilogue/end functions of the scope they are dealing with (e.g. exit
 *   child window in EndChild()) or in EndFrame(), to allow an earlier intercept
 */
nav_update_cancel_request :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateCancelRequest isn't ported")
}

nav_update_context_menu_request :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateContextMenuRequest isn't ported")
}

/*
 * Handle PageUp/PageDown/Home/End keys
 * Called from NavUpdateCreateMoveRequest() which will use our output to create a move request
 * FIXME-NAV: This doesn't work properly with NavFlattened siblings as we use NavWindow rectangle for reference
 * FIXME-NAV: how to get Home/End to aim at the beginning/end of a 2D grid?
 */
nav_update_page_up_page_down :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("NavUpdatePageUpPageDown isn't ported")
}

nav_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavEndFrame isn't ported")
}

nav_update_create_wrapping_request :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateCreateWrappingRequest isn't ported")
}

/*
 * Can we focus this window with Ctrl+Tab (or PadMenu + PadFocusPrev/PadFocusNext)
 * Note that NoNavFocus makes the window not reachable with Ctrl+Tab but it can still be focused with mouse or
 * programmatically. If you want a window to never be focused, you may use the e.g. NoInputs flag.
 */
is_window_nav_focusable :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("IsWindowNavFocusable isn't ported")
}

find_window_nav_focusable :: fn(
    g : ptr[mut ImGuiContext],
    i_start : i32,
    i_stop : i32,
    dir : i32
) -> ptr[mut ImGuiWindow]? {
    not_ported("FindWindowNavFocusable isn't ported")
}

nav_update_windowing_target :: fn(g : ptr[mut ImGuiContext], focus_change_dir : i32) {
    not_ported("NavUpdateWindowingTarget isn't ported")
}

// Apply focus and close overlay
nav_update_windowing_apply_focus :: fn(g : ptr[mut ImGuiContext], apply_focus_window : ptr[mut ImGuiWindow]) {
    not_ported("NavUpdateWindowingApplyFocus isn't ported")
}

/*
 * Windowing management mode
 * Keyboard: Ctrl+Tab (change focus/move/resize), Alt (toggle menu layer)
 * Gamepad:  Hold Menu/Square (change focus/move/resize), Tap Menu/Square (toggle menu layer)
 */
nav_update_windowing :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateWindowing isn't ported")
}

// Window has already passed the IsWindowNavFocusable()
get_fallback_window_name_for_windowing_list :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> string {
    not_ported("GetFallbackWindowNameForWindowingList isn't ported")
}

// Overlay displayed when using Ctrl+Tab. Called by EndFrame().
nav_update_windowing_overlay :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("NavUpdateWindowingOverlay isn't ported")
}
