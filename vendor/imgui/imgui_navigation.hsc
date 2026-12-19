package imgui

import runtime from "base:runtime"
import linear_algebra as linalg from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section KEYBOARD/GAMEPAD NAVIGATION.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_NAVIGATION_PORTED :: true

// [SECTION] KEYBOARD/GAMEPAD NAVIGATION

/*
 * FIXME-NAV: The existence of SetNavID vs SetFocusID vs FocusWindow() needs to be clarified/reworked.
 * In our terminology those should be interchangeable, yet right now this is super confusing.
 * Those two functions are merely a legacy artifact, so at minimum naming should be clarified.
 */

/**
 * SetNavCursorVisible: whether the navigation cursor shows; never in a window with NoNavInputs, always with
 * io.config_nav_cursor_visible_always.
 */
set_nav_cursor_visible :: fn(g : ptr[mut ImGuiContext], visible_in : bool) {
    visible := visible_in
    nav_window_no_inputs :: match g.nav_window {
        case Some(it) => (it.flags & ImGuiWindowFlags_NoNavInputs) != 0
        case None => false
    }
    if nav_window_no_inputs {
        visible = false
    }
    else if g.io.config_nav_cursor_visible_always {
        visible = true
    }
    g.nav_cursor_visible = visible
}

// (was called NavRestoreHighlightAfterMove() before 1.91.4)
set_nav_cursor_visible_after_move :: fn(g : ptr[mut ImGuiContext]) {
    nav_window_no_inputs :: match g.nav_window {
        case Some(it) => (it.flags & ImGuiWindowFlags_NoNavInputs) != 0
        case None => false
    }
    if nav_window_no_inputs {
        g.nav_cursor_visible = false
    }
    else if g.nav_input_source == .Keyboard && (g.io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) == 0 {
        g.nav_cursor_visible = false
    }
    else if g.nav_input_source == .Gamepad && (g.io.config_flags & ImGuiConfigFlags_NavEnableGamepad) == 0 {
        g.nav_cursor_visible = false
    }
    else if g.io.config_nav_cursor_visible_auto {
        g.nav_cursor_visible = true
    }
    g.nav_highlight_item_under_nav = true
    g.nav_mouse_pos_dirty = true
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
            case Some(it) => window_name(it)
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

/** NavHighlightActivated: the item of that ID highlighted as activated, for NAV_ACTIVATE_HIGHLIGHT_TIMER seconds. */
nav_highlight_activated :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    g.nav_highlight_activated_id = id
    g.nav_highlight_activated_timer = NAV_ACTIVATE_HIGHLIGHT_TIMER
}

/** NavClearPreferredPosForAxis: the navigation window's preferred scoring position forgotten on that axis. */
nav_clear_preferred_pos_for_axis :: fn(g : ptr[mut ImGuiContext], axis : ImGuiAxis) {
    root :: window_must(window_must(g.nav_window).root_window_for_nav)
    axis_index :: cast[usize](axis)
    // Bounds: upstream indexes an ImVec2 by the axis, which is X or Y here, never None
    if axis_index >= 2 {
        assert(false, "ImGui: NavClearPreferredPosForAxis on ImGuiAxis.None")
        return void
    }
    root.nav_preferred_scoring_pos_rel[cast[usize](g.nav_layer)][axis_index] = FLT_MAX
}

/**
 * SetNavID: the navigation's item, layer and focus scope, in the navigation window, which has to be set.
 *
 * @param rect_rel The item's rectangle, relative to the window (window_rect_abs_to_rel).
 */
set_nav_id :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    nav_layer : ImGuiNavLayer,
    focus_scope_id : ImGuiID,
    rect_rel : ImRect
) {
    nav_window :: window_must(g.nav_window)
    assert(nav_layer == .Main || nav_layer == .Menu, "ImGui: a navigation layer that's Main or Menu")
    g.nav_id = id
    g.nav_layer = nav_layer
    set_nav_focus_scope(g, focus_scope_id)
    nav_window.nav_last_ids[cast[usize](nav_layer)] = id
    nav_window.nav_rect_rel[cast[usize](nav_layer)] = rect_rel

    // Clear preferred scoring position (NavMoveRequestApplyResult() will tend to restore it)
    nav_clear_preferred_pos_for_axis(g, .X)
    nav_clear_preferred_pos_for_axis(g, .Y)
}

/** SetFocusID: the item of that ID, in that window, focused for navigation; the window becomes the navigation's. */
set_focus_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, window #escaping : ptr[mut ImGuiWindow]) {
    assert(id != 0, "ImGui: SetFocusID with no ID")

    if g.nav_window != window {
        set_nav_window(g, window)
    }

    /*
     * Assume that SetFocusID() is called in the context where its window.dc.nav_layer_current and
     * g.current_focus_scope_id are valid.
     * Note that window may be != g.current_window (e.g. SetFocusID call in InputTextEx for multi-line text)
     */
    nav_layer :: window.dc.nav_layer_current
    g.nav_id = id
    g.nav_layer = nav_layer
    set_nav_focus_scope(g, g.current_focus_scope_id)
    window.nav_last_ids[cast[usize](nav_layer)] = id
    if g.last_item_data.id == id {
        window.nav_rect_rel[cast[usize](nav_layer)] = window_rect_abs_to_rel(window, g.last_item_data.nav_rect)
    }
    g.nav_id_item_flags = if g.last_item_data.id == id { g.last_item_data.item_flags } else { ImGuiItemFlags_None }
    if id == g.active_id_is_alive {
        g.nav_id_is_alive = true
    }

    if g.active_id_source == .Keyboard || g.active_id_source == .Gamepad {
        g.nav_highlight_item_under_nav = true
    }
    else if g.io.config_nav_cursor_visible_auto {
        g.nav_cursor_visible = false
    }

    // Clear preferred scoring position (NavMoveRequestApplyResult() will tend to restore it)
    nav_clear_preferred_pos_for_axis(g, .X)
    nav_clear_preferred_pos_for_axis(g, .Y)
}

im_get_dir_quadrant_from_delta :: fn(dx : f32, dy : f32) -> ImGuiDir {
    if abs(dx) > abs(dy) {
        return if dx > 0.0 { ImGuiDir.Right } else { ImGuiDir.Left }
    }
    return if dy > 0.0 { ImGuiDir.Down } else { ImGuiDir.Up }
}

nav_score_item_dist_interval :: fn(cand_min : f32, cand_max : f32, curr_min : f32, curr_max : f32) -> f32 {
    if cand_max < curr_min {
        return cand_max - curr_min
    }
    if curr_max < cand_min {
        return cand_min - curr_max
    }
    return 0.0
}

/** ImLerp on two numbers, a + (b - a) * t. */
nav_lerp :: fn(a : f32, b : f32, t : f32) -> f32 {
    return a + (b - a) * t
}

/*
 * Scoring function for keyboard/gamepad directional navigation. Based on https://gist.github.com/rygorous/6981057
 * Upstream's IMGUI_DEBUG_NAV_SCORING drawing and logging, a debugging switch that's off, isn't ported.
 */
nav_score_item :: fn(g : ptr[mut ImGuiContext], result : ptr[mut ImGuiNavItemData], nav_bb : ImRect) -> bool {
    window :: current_window_must(g)
    if g.nav_layer != window.dc.nav_layer_current {
        return false
    }

    /*
     * FIXME: Those are not good variables names
     * Current item nav rectangle
     */
    cand := nav_bb
    /*
     * Current modified source rect (NB: we've applied max.x = min.x in nav_update() to inhibit the effect of having
     * varied item width)
     */
    curr :: g.nav_scoring_rect
    g.nav_scoring_debug_count += 1

    // When entering through a NavFlattened border, we consider child window items as fully clipped for scoring
    if window.parent_window != null && window.parent_window == g.nav_window {
        nav_window :: window_must(g.nav_window)
        assert(
            ((window.child_flags | nav_window.child_flags) & ImGuiChildFlags_NavFlattened) != 0,
            "ImGui: scoring a child's item from its parent, which only a NavFlattened child does"
        )
        if !rect_overlaps(window.clip_rect, cand) {
            return false
        }
        // This allows the scored item to not overlap other candidates in the parent window
        rect_clip_with_full(&cand, window.clip_rect)
    }

    /*
     * Compute distance between boxes
     * FIXME-NAV: Introducing biases for vertical navigation, needs to be removed.
     */
    dbx := nav_score_item_dist_interval(cand.min.x, cand.max.x, curr.min.x, curr.max.x)
    // Scale down on Y to keep using box-distance for vertically touching items
    dby :: nav_score_item_dist_interval(
        nav_lerp(cand.min.y, cand.max.y, 0.2),
        nav_lerp(cand.min.y, cand.max.y, 0.8),
        nav_lerp(curr.min.y, curr.max.y, 0.2),
        nav_lerp(curr.min.y, curr.max.y, 0.8)
    )
    if dby != 0.0 && dbx != 0.0 {
        dbx = (dbx / 1000.0) + (if dbx > 0.0 { 1.0 } else { -1.0 })
    }
    dist_box :: abs(dbx) + abs(dby)

    /*
     * Compute distance between centers (this is off by a factor of 2, but we only compare center distances with each
     * other so it doesn't matter)
     */
    dcx :: (cand.min.x + cand.max.x) - (curr.min.x + curr.max.x)
    dcy :: (cand.min.y + cand.max.y) - (curr.min.y + curr.max.y)
    // L1 metric (need this for our connectedness guarantee)
    dist_center :: abs(dcx) + abs(dcy)

    // Determine which quadrant of 'curr' our candidate item 'cand' lies in based on distance
    quadrant : ImGuiDir = .None
    dax : f32 = 0.0
    day : f32 = 0.0
    dist_axial : f32 = 0.0
    if dbx != 0.0 || dby != 0.0 {
        /*
         * For non-overlapping boxes, use distance between boxes
         * FIXME-NAV: Quadrant may be incorrect because of (1) dbx bias and (2) curr.max.y bias applied by
         * nav_bias_scoring_rect() where typically curr.max.y==curr.min.y
         * One typical case where this happens, with style.window_menu_button_position == ImGuiDir.Right, pressing Left
         * to navigate from Close to Collapse tends to fail.
         * Also see #6344. Calling im_get_dir_quadrant_from_delta() with unbiased values may be good but side-effects
         * are plenty.
         */
        dax = dbx
        day = dby
        dist_axial = dist_box
        quadrant = im_get_dir_quadrant_from_delta(dbx, dby)
    }
    else if dcx != 0.0 || dcy != 0.0 {
        // For overlapping boxes with different centers, use distance between centers
        dax = dcx
        day = dcy
        dist_axial = dist_center
        quadrant = im_get_dir_quadrant_from_delta(dcx, dcy)
    }
    else {
        /*
         * Degenerate case: two overlapping buttons with same center, break ties arbitrarily (note that LastItemId here
         * is really the _previous_ item order, but it doesn't matter)
         */
        quadrant = if g.last_item_data.id < g.nav_id { ImGuiDir.Left } else { ImGuiDir.Right }
    }

    move_dir :: g.nav_move_dir

    // Is it in the quadrant we're interested in moving to?
    new_best := false
    if quadrant == move_dir {
        // Does it beat the current best candidate?
        if dist_box < result.dist_box {
            result.dist_box = dist_box
            result.dist_center = dist_center
            return true
        }
        if dist_box == result.dist_box {
            // Try using distance between center points to break ties
            if dist_center < result.dist_center {
                result.dist_center = dist_center
                new_best = true
            }
            else if dist_center == result.dist_center {
                /*
                 * Still tied! we need to be extra-careful to make sure everything gets linked properly. We
                 * consistently break ties by symbolically moving "later" items (with higher index) to the
                 * right/downwards by an infinitesimal amount since we the current "best" button already (so it must
                 * have a lower index), this is fairly easy. This rule ensures that all buttons with dx==dy==0 will end
                 * up being linked in order of appearance along the x axis.
                 */
                // moving bj to the right/down decreases distance
                if (if move_dir == .Up || move_dir == .Down { dby } else { dbx }) < 0.0 {
                    new_best = true
                }
            }
        }
    }

    /*
     * Axial check: if 'curr' has no link at all in some direction and 'cand' lies roughly in that direction, add a
     * tentative link. This will only be kept if no "real" matches are found, so it only augments the graph produced by
     * the above method using extra links. (important, since it doesn't guarantee strong connectedness)
     * This is just to avoid buttons having no links in a particular direction when there's a suitable neighbor. you
     * get good graphs without this too.
     * 2017/09/29: FIXME: This now currently only enabled inside menu bars, ideally we'd disable it everywhere. Menus in
     * particular need to catch failure. For general navigation it feels awkward.
     * Disabling it may lead to disconnected graphs when nodes are very spaced out on different axis. Perhaps consider
     * offering this as an option?
     */
    // Check axial match
    if result.dist_box == FLT_MAX && dist_axial < result.dist_axial {
        if g.nav_layer == .Menu && (window_must(g.nav_window).flags & ImGuiWindowFlags_ChildMenu) == 0 {
            if (move_dir == .Left && dax < 0.0)
                || (move_dir == .Right && dax > 0.0)
                || (move_dir == .Up && day < 0.0)
                || (move_dir == .Down && day > 0.0) {
                result.dist_axial = dist_axial
                new_best = true
            }
        }
    }

    return new_best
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
    window :: current_window_must(g)
    window.dc.nav_is_scroll_pushable_x = g.current_table == null && window.dc.current_columns == null
}

/*
 * We get there when either nav_id == id, or when g.nav_any_request is set (which is updated by
 * nav_update_any_request_flag above)
 * This is called after last_item_data is set, but next_item_data is also still valid.
 */
nav_process_item :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    id :: g.last_item_data.id
    item_flags :: g.last_item_data.item_flags

    // When inside a container that isn't scrollable with Left<>Right, clip nav_rect accordingly (#2221, #8816, #7994)
    nav_bb := g.last_item_data.nav_rect
    if !window.dc.nav_is_scroll_pushable_x {
        nav_bb.min.x = base.clamp(nav_bb.min.x, window.clip_rect.min.x, window.clip_rect.max.x)
        nav_bb.max.x = base.clamp(nav_bb.max.x, window.clip_rect.min.x, window.clip_rect.max.x)
    }

    // Process Init Request
    if g.nav_init_request && g.nav_layer == window.dc.nav_layer_current && (item_flags & ImGuiItemFlags_Disabled) == 0 {
        /*
         * Even if 'ImGuiItemFlags_NoNavDefaultFocus' is on (typically collapse/close button) we record the first
         * ResultId so they can be used as a fallback
         */
        candidate_for_nav_default_focus :: (item_flags & ImGuiItemFlags_NoNavDefaultFocus) == 0
        if candidate_for_nav_default_focus || g.nav_init_result.id == 0 {
            nav_apply_item_to_result(g, &g.nav_init_result)
        }
        if candidate_for_nav_default_focus {
            // Found a match, clear request
            g.nav_init_request = false
            nav_update_any_request_flag(g)
        }
    }

    /*
     * Process Move Request (scoring for navigation)
     * FIXME-NAV: Consider policy for double scoring (scoring from nav_scoring_rect + scoring from a rect wrapped
     * according to current wrapping policy)
     */
    if g.nav_move_scoring_items && (item_flags & ImGuiItemFlags_Disabled) == 0 {
        if (g.nav_move_flags & ImGuiNavMoveFlags_FocusApi) != 0 || (window.flags & ImGuiWindowFlags_NoNavInputs) == 0 {
            is_tabbing :: (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0
            if is_tabbing {
                nav_process_item_for_tabbing_request(g, id, item_flags, g.nav_move_flags)
            }
            else if g.nav_id != id || (g.nav_move_flags & ImGuiNavMoveFlags_AllowCurrentNavId) != 0 {
                result :: if window == g.nav_window { &g.nav_move_result_local } else { &g.nav_move_result_other }
                if nav_score_item(g, result, nav_bb) {
                    nav_apply_item_to_result(g, result)
                }

                // Features like PageUp/PageDown need to maintain a separate score for the visible set of items.
                VISIBLE_RATIO :: 0.70
                if (g.nav_move_flags & ImGuiNavMoveFlags_AlsoScoreVisibleSet) != 0 {
                    // window.clip_rect
                    r :: window.inner_rect
                    if rect_overlaps(r, nav_bb) {
                        if base.clamp(nav_bb.max.y, r.min.y, r.max.y) - base.clamp(nav_bb.min.y, r.min.y, r.max.y)
                            >= (nav_bb.max.y - nav_bb.min.y) * VISIBLE_RATIO {
                            if nav_score_item(g, &g.nav_move_result_local_visible, nav_bb) {
                                nav_apply_item_to_result(g, &g.nav_move_result_local_visible)
                            }
                        }
                    }
                }
            }
        }
    }

    // Update information for currently focused/navigated item
    if g.nav_id == id {
        if g.nav_window != window {
            // Always refresh g.nav_window, because some operations such as focus_item() may not have a window.
            set_nav_window(g, window)
        }
        g.nav_layer = window.dc.nav_layer_current
        // Will set g.nav_focus_scope_id AND store g.NavFocusScopePath
        set_nav_focus_scope(g, g.current_focus_scope_id)
        g.nav_focus_scope_id = g.current_focus_scope_id
        g.nav_id_is_alive = true
        g.nav_id_item_flags = item_flags
        if (g.last_item_data.item_flags & ImGuiItemFlags_HasSelectionUserData) != 0 {
            assert(
                g.next_item_data.selection_user_data != ImGuiSelectionUserData_Invalid,
                "ImGui: an item with selection user data has it set"
            )
            /*
             * INTENTIONAL: At this point this field is not cleared in next_item_data. Avoid unnecessary copy to
             * last_item_data.
             */
            g.nav_last_valid_selection_user_data = g.next_item_data.selection_user_data
        }
        // Store item bounding box (relative to window position)
        window.nav_rect_rel[cast[usize](window.dc.nav_layer_current)] = window_rect_abs_to_rel(window, nav_bb)
    }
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
    if (move_flags & ImGuiNavMoveFlags_FocusApi) == 0 {
        if g.nav_layer != current_window_must(g).dc.nav_layer_current {
            return void
        }
        if g.nav_focus_scope_id != g.current_focus_scope_id {
            return void
        }
    }

    /*
     * - Can always land on an item when using API call.
     * - Tabbing with _NavEnableKeyboard (space/enter/arrows): goes through every item.
     * - Tabbing without _NavEnableKeyboard: goes through inputable items only.
     */
    can_stop := false
    if (move_flags & ImGuiNavMoveFlags_FocusApi) != 0 {
        can_stop = true
    }
    else {
        can_stop = (item_flags & ImGuiItemFlags_NoTabStop) == 0
            && ((g.io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
                || (item_flags & ImGuiItemFlags_Inputable) != 0)
    }

    /*
     * Always store in nav_move_result_local (unlike directional request which uses nav_move_result_other on
     * sibling/flattened windows)
     */
    result :: &g.nav_move_result_local
    if g.nav_tabbing_dir == 1 {
        // Tab Forward or set_keyboard_focus_here() with >= 0
        if can_stop && g.nav_tabbing_result_first.id == 0 {
            nav_apply_item_to_result(g, &g.nav_tabbing_result_first)
        }
        counter_elapsed := false
        if can_stop && g.nav_tabbing_counter > 0 {
            g.nav_tabbing_counter -= 1
            counter_elapsed = g.nav_tabbing_counter == 0
        }
        if counter_elapsed {
            nav_move_request_resolve_with_last_item(g, result)
        }
        else if g.nav_id == id {
            g.nav_tabbing_counter = 1
        }
    }
    else if g.nav_tabbing_dir == -1 {
        // Tab Backward
        if g.nav_id == id {
            if result.id != 0 {
                g.nav_move_scoring_items = false
                nav_update_any_request_flag(g)
            }
        }
        else if can_stop {
            // Keep applying until reaching nav_id
            nav_apply_item_to_result(g, result)
        }
    }
    else if g.nav_tabbing_dir == 0 {
        if can_stop && g.nav_id == id {
            nav_move_request_resolve_with_last_item(g, result)
        }
        // Tab init
        if can_stop && g.nav_tabbing_result_first.id == 0 {
            nav_apply_item_to_result(g, &g.nav_tabbing_result_first)
        }
    }
}

/** NavMoveRequestButNoResultYet: whether a move request is still scoring items, with no candidate found so far. */
nav_move_request_but_no_result_yet :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.nav_move_scoring_items && g.nav_move_result_local.id == 0 && g.nav_move_result_other.id == 0
}

// FIXME: ScoringRect is not set
nav_move_request_submit :: fn(
    g : ptr[mut ImGuiContext],
    move_dir : ImGuiDir,
    clip_dir : ImGuiDir,
    move_flags_in : ImGuiNavMoveFlags,
    scroll_flags : ImGuiScrollFlags
) {
    assert(g.nav_window != null, "ImGui: a move request with no navigation window")
    /*
     * IMGUI_DEBUG_LOG_NAV("[nav] NavMoveRequestSubmit: dir %c, window \"%s\"\n", "-WENS"[move_dir + 1],
     * g.NavWindow->Name);
     */

    move_flags := move_flags_in
    if (move_flags & ImGuiNavMoveFlags_IsTabbing) != 0 {
        move_flags |= ImGuiNavMoveFlags_AllowCurrentNavId
    }

    g.nav_move_submitted = true
    g.nav_move_scoring_items = true
    g.nav_move_dir = move_dir
    g.nav_move_dir_for_debug = move_dir
    g.nav_move_clip_dir = clip_dir
    g.nav_move_flags = move_flags
    g.nav_move_scroll_flags = scroll_flags
    g.nav_move_forward_to_next_frame = false
    g.nav_move_key_mods = if (move_flags & ImGuiNavMoveFlags_FocusApi) != 0 { 0 } else { g.io.key_mods }
    nav_item_data_clear(&g.nav_move_result_local)
    nav_item_data_clear(&g.nav_move_result_local_visible)
    nav_item_data_clear(&g.nav_move_result_other)
    g.nav_tabbing_counter = 0
    nav_item_data_clear(&g.nav_tabbing_result_first)
    nav_update_any_request_flag(g)
}

/** NavMoveRequestResolveWithLastItem: the move request done, its result the last item. */
nav_move_request_resolve_with_last_item :: fn(g : ptr[mut ImGuiContext], result : ptr[mut ImGuiNavItemData]) {
    // Ensure request doesn't need more processing
    g.nav_move_scoring_items = false
    nav_apply_item_to_result(g, result)
    nav_update_any_request_flag(g)
}

// Called by TreePop() to implement ImGuiTreeNodeFlags_NavLeftJumpsToParent
nav_move_request_resolve_with_past_tree_node :: fn(
    g : ptr[mut ImGuiContext],
    result : ptr[mut ImGuiNavItemData],
    tree_node_data : ptr[ImGuiTreeNodeStackData]
) {
    g.nav_move_scoring_items = false
    g.last_item_data.id = tree_node_data.id
    // Losing selection_user_data, recovered next-frame (cheaper).
    g.last_item_data.item_flags = tree_node_data.item_flags & ~ImGuiItemFlags_HasSelectionUserData
    g.last_item_data.nav_rect = tree_node_data.nav_rect
    // Result this instead of implementing a NavApplyPastTreeNodeToResult()
    nav_apply_item_to_result(g, result)
    nav_clear_preferred_pos_for_axis(g, .Y)
    nav_update_any_request_flag(g)
}

/** NavMoveRequestCancel: the move request dropped. */
nav_move_request_cancel :: fn(g : ptr[mut ImGuiContext]) {
    g.nav_move_submitted = false
    g.nav_move_scoring_items = false
    nav_update_any_request_flag(g)
}

// Forward will reuse the move request again on the next frame (generally with modifications done to it)
nav_move_request_forward :: fn(
    g : ptr[mut ImGuiContext],
    move_dir : ImGuiDir,
    clip_dir : ImGuiDir,
    move_flags : ImGuiNavMoveFlags,
    scroll_flags : ImGuiScrollFlags
) {
    assert(!g.nav_move_forward_to_next_frame, "ImGui: a move request forwarded twice in a frame")
    nav_move_request_cancel(g)
    g.nav_move_forward_to_next_frame = true
    g.nav_move_dir = move_dir
    g.nav_move_clip_dir = clip_dir
    g.nav_move_flags = move_flags | ImGuiNavMoveFlags_Forwarded
    g.nav_move_scroll_flags = scroll_flags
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
    // Call with _WrapX, _WrapY, _LoopX, _LoopY
    assert(
        (wrap_flags & ImGuiNavMoveFlags_WrapMask_) != 0 && (wrap_flags & ~ImGuiNavMoveFlags_WrapMask_) == 0,
        "ImGui: NavMoveRequestTryWrapping takes only wrap or loop flags"
    )

    /*
     * In theory we should test for nav_move_request_but_no_result_yet() but there's no point doing it:
     * as nav_end_frame() will do the same test. It will end up calling nav_update_create_wrapping_request().
     */
    if g.nav_window == window && g.nav_move_scoring_items && g.nav_layer == window.dc.nav_layer_current {
        g.nav_move_flags = (g.nav_move_flags & ~ImGuiNavMoveFlags_WrapMask_) | wrap_flags
    }
}

/*
 * FIXME: This could be replaced by updating a frame number in each window when (window == NavWindow) and (NavLayer ==
 * 0). This way we could find the last focused window among our children. It would be much less confusing this way?
 */
nav_save_last_child_nav_window_into_parent :: fn(nav_window #escaping : ptr[mut ImGuiWindow]) {
    parent_or_none : ptr[mut ImGuiWindow]? = nav_window
    loop {
        parent :: match parent_or_none {
            case Some(it) => it
            case None => break
        }
        if parent.root_window == parent || (parent.flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_ChildMenu)) != 0 {
            break
        }
        parent_or_none = parent.parent_window
    }
    match parent_or_none {
        case Some(parent) => {
            if parent != nav_window {
                parent.nav_last_child_nav_window = nav_window
            }
        }
        case None => {}
    }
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

/** NavRestoreLayer: navigation back on that layer of the navigation window, on its last item there or a new init. */
nav_restore_layer :: fn(g : ptr[mut ImGuiContext], layer : ImGuiNavLayer) {
    if layer == .Main {
        prev_nav_window :: g.nav_window
        // FIXME-NAV: Should clear ongoing nav requests?
        g.nav_window = nav_restore_last_child_nav_window(window_must(g.nav_window))
        g.nav_last_valid_selection_user_data = ImGuiSelectionUserData_Invalid
        match prev_nav_window {
            case Some(prev) => {
                imgui_debug_log_focus(
                    g,
                    "[focus] NavRestoreLayer: from \"%\" to SetNavWindow(\"%\")\n",
                    window_name(prev),
                    window_name(window_must(g.nav_window))
                )
            }
            case None => {}
        }
    }
    window :: window_must(g.nav_window)
    if window.nav_last_ids[cast[usize](layer)] != 0 {
        set_nav_id(g, window.nav_last_ids[cast[usize](layer)], layer, 0, window.nav_rect_rel[cast[usize](layer)])
    }
    else {
        g.nav_layer = layer
        nav_init_window(g, window, true)
    }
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
    // FIXME: ChildWindow test here is wrong for docking
    assert(window == g.nav_window, "ImGui: NavInitWindow on a window that isn't the navigation's")

    if (window.flags & ImGuiWindowFlags_NoNavInputs) != 0 {
        g.nav_id = 0
        set_nav_focus_scope(g, window.nav_root_focus_scope_id)
        return void
    }

    init_for_nav := false
    if window == window.root_window
        || (window.flags & ImGuiWindowFlags_Popup) != 0
        || window.nav_last_ids[0] == 0
        || force_reinit {
        init_for_nav = true
    }
    imgui_debug_log_nav(
        g,
        "[nav] NavInitRequest: from NavInitWindow(), init_for_nav=%, window=\"%\", layer=%\n",
        cast[i32](init_for_nav),
        window_name(window),
        cast[i32](g.nav_layer)
    )
    if init_for_nav {
        set_nav_id(g, 0, g.nav_layer, window.nav_root_focus_scope_id, ImRect.{})
        g.nav_init_request = true
        g.nav_init_request_from_move = false
        g.nav_init_result.id = 0
        nav_update_any_request_flag(g)
    }
    else {
        g.nav_id = window.nav_last_ids[0]
        set_nav_focus_scope(g, window.nav_root_focus_scope_id)
    }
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

/** The keys whose press makes the gamepad the navigation's input source, in NavUpdate. */
NAV_GAMEPAD_KEYS_TO_CHANGE_SOURCE :: ImGuiKey.[
    .GamepadFaceRight,
    .GamepadFaceLeft,
    .GamepadFaceUp,
    .GamepadFaceDown,
    .GamepadDpadRight,
    .GamepadDpadLeft,
    .GamepadDpadUp,
    .GamepadDpadDown
]

/** The keys whose press makes the keyboard the navigation's input source, in NavUpdate. */
NAV_KEYBOARD_KEYS_TO_CHANGE_SOURCE :: ImGuiKey.[.Space, .Enter, .Escape, .RightArrow, .LeftArrow, .UpArrow, .DownArrow]

/*
 * NavUpdate: each frame's navigation, from NewFrame: the last frame's init and move results applied, Ctrl+Tab, Escape,
 * activation, and this frame's move and tabbing requests made.
 * Upstream's IMGUI_DEBUG_NAV_RECTS drawing, a debugging switch that's off, isn't ported.
 */
nav_update :: fn(g : ptr[mut ImGuiContext]) {
    io :: &g.io

    io.want_set_mouse_pos = false
    /*
     * if (g.NavScoringDebugCount > 0) IMGUI_DEBUG_LOG_NAV("[nav] NavScoringDebugCount %d for '%s' layer %d (Init:%d,
     * Move:%d)\n", g.NavScoringDebugCount, g.NavWindow ? g.NavWindow->Name : "NULL", g.NavLayer, g.NavInitRequest ||
     * g.NavInitResultId != 0, g.NavMoveRequest);
     */

    /*
     * Set input source based on which keys are last pressed (as some features differs when used with Gamepad vs
     * Keyboard)
     * FIXME-NAV: Now that keys are separated maybe we can get rid of nav_input_source?
     */
    nav_gamepad_active :: (io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
        && (io.backend_flags & ImGuiBackendFlags_HasGamepad) != 0
    if nav_gamepad_active && g.nav_input_source != .Gamepad {
        for key in NAV_GAMEPAD_KEYS_TO_CHANGE_SOURCE {
            if is_key_down(g, key) {
                g.nav_input_source = .Gamepad
            }
        }
    }
    nav_keyboard_active :: (io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
    if nav_keyboard_active && g.nav_input_source != .Keyboard {
        for key in NAV_KEYBOARD_KEYS_TO_CHANGE_SOURCE {
            if is_key_down(g, key) {
                g.nav_input_source = .Keyboard
            }
        }
    }

    // Process navigation init request (select first/default focus)
    g.nav_just_moved_to_id = 0
    g.nav_just_moved_to_focus_scope_id = 0
    g.nav_just_moved_from_focus_scope_id = 0
    if g.nav_init_result.id != 0 {
        nav_init_request_apply_result(g)
    }
    g.nav_init_request = false
    g.nav_init_request_from_move = false
    g.nav_init_result.id = 0

    // Process navigation move request
    if g.nav_move_submitted {
        nav_move_request_apply_result(g)
    }
    g.nav_tabbing_counter = 0
    g.nav_move_submitted = false
    g.nav_move_scoring_items = false
    if g.nav_cursor_hide_frames > 0 {
        g.nav_cursor_hide_frames -= 1
        if g.nav_cursor_hide_frames == 0 {
            g.nav_cursor_visible = true
        }
    }

    /*
     * Schedule mouse position update (will be done at the bottom of this function, after 1) processing all move
     * requests and 2) updating scrolling)
     */
    set_mouse_pos := false
    if g.nav_mouse_pos_dirty && g.nav_id_is_alive {
        if g.nav_cursor_visible && g.nav_highlight_item_under_nav && g.nav_window != null {
            set_mouse_pos = true
        }
    }
    g.nav_mouse_pos_dirty = false
    assert(g.nav_layer == .Main || g.nav_layer == .Menu, "ImGui: a navigation layer that's Main or Menu")

    /*
     * Store our return window (for returning from Menu Layer to Main Layer) and clear it as soon as we step back in our
     * own Layer 0
     */
    match g.nav_window {
        case Some(nav_window) => {
            nav_save_last_child_nav_window_into_parent(nav_window)
            if nav_window.nav_last_child_nav_window != null && g.nav_layer == .Main {
                nav_window.nav_last_child_nav_window = null
            }
        }
        case None => {}
    }

    // Update Ctrl+Tab and Windowing features (hold Square to move/resize/etc.)
    nav_update_windowing(g)

    // Set output flags for user application
    nav_window_has_inputs :: match g.nav_window {
        case Some(it) => (it.flags & ImGuiWindowFlags_NoNavInputs) == 0
        case None => false
    }
    io.nav_active = (nav_keyboard_active || nav_gamepad_active) && nav_window_has_inputs
    io.nav_visible = (io.nav_active && g.nav_id != 0 && g.nav_cursor_visible) || g.nav_windowing_target != null

    // Process NavCancel input (to close a popup, get back to parent, clear focus)
    nav_update_cancel_request(g)
    nav_update_context_menu_request(g)

    // Process manual activation request
    g.nav_activate_id = 0
    g.nav_activate_down_id = 0
    g.nav_activate_pressed_id = 0
    g.nav_activate_flags = ImGuiActivateFlags_None
    nav_window_takes_inputs :: match g.nav_window {
        case Some(it) => (it.flags & ImGuiWindowFlags_NoNavInputs) == 0
        case None => false
    }
    if g.nav_id != 0 && g.nav_cursor_visible && g.nav_windowing_target == null && nav_window_takes_inputs {
        key_activate :: imgui_key_nav_gamepad_activate(g)
        activate_down :: (nav_keyboard_active && is_key_down_id(g, .Space, ImGuiKeyOwner_NoOwner))
            || (nav_gamepad_active && is_key_down_id(g, key_activate, ImGuiKeyOwner_NoOwner))
        activate_pressed :: activate_down
            && ((nav_keyboard_active
                && is_key_pressed_input_flags(g, .Space, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner))
                || (nav_gamepad_active
                    && is_key_pressed_input_flags(g, key_activate, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner)))
        input_pressed_keyboard :: nav_keyboard_active
            && (is_key_pressed_input_flags(g, .Enter, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner)
                || is_key_pressed_input_flags(g, .KeypadEnter, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner))
        input_pressed_gamepad := false
        // requires ImGuiItemFlags_Inputable to avoid retriggering regular buttons.
        if activate_down
            && nav_gamepad_active
            && is_key_down_id(g, key_activate, ImGuiKeyOwner_NoOwner)
            && (g.nav_id_item_flags & ImGuiItemFlags_Inputable) != 0 {
            if get_key_data(g, key_activate).down_duration_prev < NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY
                && get_key_data(g, key_activate).down_duration >= NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY {
                input_pressed_gamepad = true
            }
        }

        if g.active_id == 0 && activate_pressed {
            g.nav_activate_id = g.nav_id
            g.nav_activate_flags = ImGuiActivateFlags_PreferTweak
        }
        if (g.active_id == 0 || g.active_id == g.nav_id) && (input_pressed_keyboard || input_pressed_gamepad) {
            g.nav_activate_id = g.nav_id
            g.nav_activate_flags = ImGuiActivateFlags_PreferInput
        }
        /*
         * FIXME-NAV: Unsure why input_pressed_xxx (migrated from input_down which was already dubious)
         */
        if (g.active_id == 0 || g.active_id == g.nav_id)
            && (activate_down || input_pressed_keyboard || input_pressed_gamepad) {
            g.nav_activate_down_id = g.nav_id
        }
        if (g.active_id == 0 || g.active_id == g.nav_id)
            && (activate_pressed || input_pressed_keyboard || input_pressed_gamepad) {
            g.nav_activate_pressed_id = g.nav_id
            nav_highlight_activated(g, g.nav_id)
        }
    }
    if g.nav_window != null && !nav_window_takes_inputs {
        g.nav_cursor_visible = false
    }
    else if g.io.config_nav_cursor_visible_always && g.nav_cursor_hide_frames == 0 {
        g.nav_cursor_visible = true
    }
    if g.nav_activate_id != 0 {
        assert(g.nav_activate_down_id == g.nav_activate_id, "ImGui: an activation that isn't down")
    }

    // Highlight
    if g.nav_highlight_activated_timer > 0.0 {
        g.nav_highlight_activated_timer = max(cast[f32](0.0), g.nav_highlight_activated_timer - io.delta_time)
    }
    if g.nav_highlight_activated_timer == 0.0 {
        g.nav_highlight_activated_id = 0
    }

    /*
     * Process programmatic activation request
     * FIXME-NAV: Those should eventually be queued (unlike focus they don't cancel each others)
     */
    if g.nav_next_activate_id != 0 {
        g.nav_activate_id = g.nav_next_activate_id
        g.nav_activate_down_id = g.nav_next_activate_id
        g.nav_activate_pressed_id = g.nav_next_activate_id
        g.nav_activate_flags = g.nav_next_activate_flags
    }
    g.nav_next_activate_id = 0

    // Process move requests
    nav_update_create_move_request(g)
    if g.nav_move_dir == .None {
        nav_update_create_tabbing_request(g)
    }
    nav_update_any_request_flag(g)
    g.nav_id_is_alive = false

    // Scrolling
    match g.nav_window {
        case Some(window) => {
            if (window.flags & ImGuiWindowFlags_NoNavInputs) == 0 && g.nav_windowing_target == null {
                /*
                 * *Fallback* manual-scroll with Nav directional keys when window has no navigable item
                 * We need round the scrolling speed because sub-pixel scroll isn't reliably supported.
                 */
                scroll_speed :: im_round(window.font_ref_size * 100 * io.delta_time)
                move_dir :: g.nav_move_dir
                if window.dc.nav_layers_active_mask == 0x00 && window.dc.nav_window_has_scroll_y && move_dir != .None {
                    if move_dir == .Left || move_dir == .Right {
                        sign : f32 = if move_dir == .Left { -1.0 } else { 1.0 }
                        set_scroll_x_window(window, im_trunc(window.scroll.x + sign * scroll_speed))
                    }
                    if move_dir == .Up || move_dir == .Down {
                        sign : f32 = if move_dir == .Up { -1.0 } else { 1.0 }
                        set_scroll_y_window(window, im_trunc(window.scroll.y + sign * scroll_speed))
                    }
                }

                /*
                 * *Normal* Manual scroll with LStick
                 * Next movement request will clamp the nav_id reference rectangle to the visible area, so navigation
                 * will resume within those bounds.
                 */
                if nav_gamepad_active {
                    scroll_dir :: get_key_magnitude2d(
                        g,
                        .GamepadLStickLeft,
                        .GamepadLStickRight,
                        .GamepadLStickUp,
                        .GamepadLStickDown
                    )
                    tweak_factor : f32 = if is_key_down(g, ImGuiKey_NavGamepadTweakSlow) {
                        1.0 / 10.0
                    }
                    else if is_key_down(g, ImGuiKey_NavGamepadTweakFast) {
                        10.0
                    }
                    else {
                        1.0
                    }
                    if scroll_dir.x != 0.0 && window.scrollbar_x {
                        set_scroll_x_window(
                            window,
                            im_trunc(window.scroll.x + scroll_dir.x * scroll_speed * tweak_factor)
                        )
                    }
                    if scroll_dir.y != 0.0 {
                        set_scroll_y_window(
                            window,
                            im_trunc(window.scroll.y + scroll_dir.y * scroll_speed * tweak_factor)
                        )
                    }
                }
            }
        }
        case None => {}
    }

    // Always prioritize mouse highlight if navigation is disabled
    if !nav_keyboard_active && !nav_gamepad_active {
        g.nav_cursor_visible = false
        g.nav_highlight_item_under_nav = false
        set_mouse_pos = false
    }

    /*
     * Update mouse position if requested
     * (This will take into account the possibility that a Scroll was queued in the window to offset our absolute mouse
     * position before scroll has been applied)
     */
    if set_mouse_pos && io.config_nav_move_set_mouse_pos && (io.backend_flags & ImGuiBackendFlags_HasSetMousePos) != 0 {
        teleport_mouse_pos(g, nav_calc_preferred_ref_pos(g, ImGuiWindowFlags_Popup))
    }

    // [DEBUG]
    g.nav_scoring_debug_count = 0
}

/** NavInitRequestApplyResult: the last frame's init request's result made the navigation's item. */
nav_init_request_apply_result :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * In very rare cases g.nav_window may be null (e.g. clearing focus after requesting an init request, which does
     * happen when releasing Alt while clicking on void)
     */
    nav_window :: match g.nav_window {
        case Some(it) => it
        case None => return void
    }

    result :: &g.nav_init_result
    if g.nav_id != result.id {
        g.nav_just_moved_from_focus_scope_id = g.nav_focus_scope_id
        g.nav_just_moved_to_id = result.id
        g.nav_just_moved_to_focus_scope_id = result.focus_scope_id
        g.nav_just_moved_to_key_mods = 0
        g.nav_just_moved_to_is_tabbing = false
        g.nav_just_moved_to_is_init = true
        g.nav_just_moved_to_has_selection_data = (result.item_flags & ImGuiItemFlags_HasSelectionUserData) != 0
    }

    /*
     * Apply result from previous navigation init request (will typically select the first item, unless
     * set_item_default_focus() has been called)
     * FIXME-NAV: On _NavFlattened windows, g.nav_window will only be updated during subsequent frame. Not a problem
     * currently.
     */
    imgui_debug_log_nav(
        g,
        "[nav] NavInitRequest: ApplyResult: NavID 0x%{08X} in Layer % Window \"%\"\n",
        result.id,
        cast[i32](g.nav_layer),
        window_name(nav_window)
    )
    set_nav_id(g, result.id, g.nav_layer, result.focus_scope_id, result.rect_rel)
    // Mark as alive from previous frame as we got a result
    g.nav_id_is_alive = true
    if result.selection_user_data != ImGuiSelectionUserData_Invalid {
        g.nav_last_valid_selection_user_data = result.selection_user_data
    }
    if g.nav_init_request_from_move {
        set_nav_cursor_visible_after_move(g)
    }
}

// Bias scoring rect ahead of scoring + update preferred pos (if missing) using source position
nav_bias_scoring_rect :: fn(
    g : ptr[mut ImGuiContext],
    r : ptr[mut ImRect],
    preferred_pos_rel : ptr[mut ImVec2],
    move_dir : ImGuiDir,
    move_flags : ImGuiNavMoveFlags
) {
    // Bias initial rect
    rel_to_abs_offset :: window_must(g.nav_window).dc.cursor_start_pos

    /*
     * Initialize bias on departure if we don't have any. So mouse-click + arrow will record bias.
     * - We default to L/U bias, so moving down from a large source item into several columns will land on left-most
     *   column.
     * - But each successful move sets new bias on one axis, only cleared when using mouse.
     */
    if (move_flags & ImGuiNavMoveFlags_Forwarded) == 0 {
        if preferred_pos_rel.x == FLT_MAX {
            preferred_pos_rel.x = min(r.min.x + 1.0, r.max.x) - rel_to_abs_offset.x
        }
        if preferred_pos_rel.y == FLT_MAX {
            preferred_pos_rel.y = rect_get_center(r).y - rel_to_abs_offset.y
        }
    }

    // Apply general bias on the other axis
    if (move_dir == .Up || move_dir == .Down) && preferred_pos_rel.x != FLT_MAX {
        r.min.x = preferred_pos_rel.x + rel_to_abs_offset.x
        r.max.x = r.min.x
    }
    else if (move_dir == .Left || move_dir == .Right) && preferred_pos_rel.y != FLT_MAX {
        r.min.y = preferred_pos_rel.y + rel_to_abs_offset.y
        r.max.y = r.min.y
    }
}

/** NavUpdateCreateMoveRequest: this frame's directional move request, from the arrows, the d-pad or a forward. */
nav_update_create_move_request :: fn(g : ptr[mut ImGuiContext]) {
    io :: &g.io
    window_or_none :: g.nav_window
    nav_gamepad_active :: (io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
        && (io.backend_flags & ImGuiBackendFlags_HasGamepad) != 0
    nav_keyboard_active :: (io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0

    if g.nav_move_forward_to_next_frame && window_or_none != null {
        /*
         * Forwarding previous request (which has been modified, e.g. wrap around menus rewrite the requests with a
         * starting rectangle at the other side of the window)
         * (preserve most state, which were already set by the nav_move_request_forward() function)
         */
        assert(g.nav_move_dir != .None && g.nav_move_clip_dir != .None, "ImGui: a forwarded move has a direction")
        assert((g.nav_move_flags & ImGuiNavMoveFlags_Forwarded) != 0, "ImGui: a forwarded move is marked Forwarded")
        imgui_debug_log_nav(g, "[nav] NavMoveRequestForward %\n", cast[i32](g.nav_move_dir))
    }
    else {
        // Initiate directional inputs request
        g.nav_move_dir = .None
        g.nav_move_flags = ImGuiNavMoveFlags_None
        g.nav_move_scroll_flags = ImGuiScrollFlags_None
        match window_or_none {
            case Some(window) => {
                if g.nav_windowing_target == null && (window.flags & ImGuiWindowFlags_NoNavInputs) == 0 {
                    repeat_mode :: ImGuiInputFlags_Repeat | ImGuiInputFlags_RepeatRateNavMove
                    if !is_active_id_using_nav_dir(g, .Left)
                        && ((nav_gamepad_active
                            && is_key_pressed_input_flags(g, .GamepadDpadLeft, repeat_mode, ImGuiKeyOwner_NoOwner))
                            || (nav_keyboard_active
                                && is_key_pressed_input_flags(g, .LeftArrow, repeat_mode, ImGuiKeyOwner_NoOwner))) {
                        g.nav_move_dir = .Left
                    }
                    if !is_active_id_using_nav_dir(g, .Right)
                        && ((nav_gamepad_active
                            && is_key_pressed_input_flags(g, .GamepadDpadRight, repeat_mode, ImGuiKeyOwner_NoOwner))
                            || (nav_keyboard_active
                                && is_key_pressed_input_flags(g, .RightArrow, repeat_mode, ImGuiKeyOwner_NoOwner))) {
                        g.nav_move_dir = .Right
                    }
                    if !is_active_id_using_nav_dir(g, .Up)
                        && ((nav_gamepad_active
                            && is_key_pressed_input_flags(g, .GamepadDpadUp, repeat_mode, ImGuiKeyOwner_NoOwner))
                            || (nav_keyboard_active
                                && is_key_pressed_input_flags(g, .UpArrow, repeat_mode, ImGuiKeyOwner_NoOwner))) {
                        g.nav_move_dir = .Up
                    }
                    if !is_active_id_using_nav_dir(g, .Down)
                        && ((nav_gamepad_active
                            && is_key_pressed_input_flags(g, .GamepadDpadDown, repeat_mode, ImGuiKeyOwner_NoOwner))
                            || (nav_keyboard_active
                                && is_key_pressed_input_flags(g, .DownArrow, repeat_mode, ImGuiKeyOwner_NoOwner))) {
                        g.nav_move_dir = .Down
                    }
                }
            }
            case None => {}
        }
        g.nav_move_clip_dir = g.nav_move_dir
        g.nav_scoring_no_clip_rect = ImRect.{f32.[FLT_MAX, FLT_MAX], f32.[-FLT_MAX, -FLT_MAX]}
    }

    /*
     * Update PageUp/PageDown/Home/End scroll
     * FIXME-NAV: Consider enabling those keys even without the master ImGuiConfigFlags_NavEnableKeyboard flag?
     */
    scoring_page_offset_y : f32 = 0.0
    if window_or_none != null && g.nav_move_dir == .None && nav_keyboard_active {
        scoring_page_offset_y = nav_update_page_up_page_down(g)
    }

    // Upstream's IMGUI_DEBUG_NAV_SCORING request on holding Ctrl, a debugging switch that's off, isn't ported.

    // Submit
    g.nav_move_forward_to_next_frame = false
    if g.nav_move_dir != .None {
        nav_move_request_submit(g, g.nav_move_dir, g.nav_move_clip_dir, g.nav_move_flags, g.nav_move_scroll_flags)
    }

    /*
     * Moving with no reference triggers an init request (will be used as a fallback if the direction fails to find a
     * match)
     */
    if g.nav_move_submitted && g.nav_id == 0 {
        imgui_debug_log_nav(
            g,
            "[nav] NavInitRequest: from move, window \"%\", layer=%\n",
            match window_or_none {
                case Some(it) => window_name(it)
                case None => "<NULL>"
            },
            cast[i32](g.nav_layer)
        )
        g.nav_init_request = true
        g.nav_init_request_from_move = true
        g.nav_init_result.id = 0
        // NO check for _NoNavInputs here as we assume MoveRequests cannot be created.
        if g.io.config_nav_cursor_visible_auto {
            g.nav_cursor_visible = true
        }
    }

    window := match window_or_none {
        case Some(it) => it
        case None => {
            g.nav_scoring_rect = ImRect.{}
            return void
        }
    }
    layer :: cast[usize](g.nav_layer)

    /*
     * When using gamepad, we project the reference nav bounding box into window visible area.
     * This is to allow resuming navigation inside the visible area after doing a large amount of scrolling,
     * since with gamepad all movements are relative (can't focus a visible object like we can with the mouse).
     */
    // && (g.nav_move_flags & ImGuiNavMoveFlags_Forwarded))
    if g.nav_move_submitted && g.nav_input_source == .Gamepad && g.nav_layer == .Main {
        clamp_x :: (g.nav_move_flags & (ImGuiNavMoveFlags_LoopX | ImGuiNavMoveFlags_WrapX)) == 0
        clamp_y :: (g.nav_move_flags & (ImGuiNavMoveFlags_LoopY | ImGuiNavMoveFlags_WrapY)) == 0
        inner_rect_rel := window_rect_abs_to_rel(
            window,
            ImRect.{window.inner_rect.min - f32.[1, 1], window.inner_rect.max + f32.[1, 1]}
        )

        /*
         * Take account of changing scroll to handle triggering a new move request on a scrolling frame. (#6171)
         * Otherwise 'inner_rect_rel' would be off on the move result frame.
         */
        rect_translate(&inner_rect_rel, calc_next_scroll_from_scroll_target_and_clamp(window) - window.scroll)

        if (clamp_x || clamp_y) && !rect_contains_rect(&inner_rect_rel, window.nav_rect_rel[layer]) {
            imgui_debug_log_nav(g, "[nav] NavMoveRequest: clamp NavRectRel for gamepad move\n")
            pad_x :: min(rect_get_width(&inner_rect_rel), window.font_ref_size * 0.5)
            // Terrible approximation for the intent of starting navigation from first fully visible item
            pad_y :: min(rect_get_height(&inner_rect_rel), window.font_ref_size * 0.5)
            inner_rect_rel.min.x = if clamp_x { inner_rect_rel.min.x + pad_x } else { -FLT_MAX }
            inner_rect_rel.max.x = if clamp_x { inner_rect_rel.max.x - pad_x } else { FLT_MAX }
            inner_rect_rel.min.y = if clamp_y { inner_rect_rel.min.y + pad_y } else { -FLT_MAX }
            inner_rect_rel.max.y = if clamp_y { inner_rect_rel.max.y - pad_y } else { FLT_MAX }
            rect_clip_with_full(&window.nav_rect_rel[layer], inner_rect_rel)
            g.nav_id = 0
        }
    }

    /*
     * Prepare scoring rectangle.
     * For scoring we use a single segment on the left side our current item bounding box (not touching the edge to
     * avoid box overlap with zero-spaced items)
     */
    nav_rect_rel :: if !rect_is_inverted(&window.nav_rect_rel[layer]) { window.nav_rect_rel[layer] } else { ImRect.{} }
    scoring_rect := window_rect_rel_to_abs(window, nav_rect_rel)

    if (g.nav_move_flags & ImGuiNavMoveFlags_IsPageMove) != 0 {
        // When we start from a visible location, score visible items and prioritize this result.
        if rect_contains_rect(&window.inner_rect, scoring_rect) {
            g.nav_move_flags |= ImGuiNavMoveFlags_AlsoScoreVisibleSet
        }
        g.nav_scoring_no_clip_rect = scoring_rect
        rect_translate_y(&scoring_rect, scoring_page_offset_y)
        rect_add_rect(&g.nav_scoring_no_clip_rect, scoring_rect)
    }

    // [DEBUG] Pre-bias: fill scoring_rect, grown by 1, on the foreground draw list, IM_COL32(255, 100, 0, 80)
    if g.nav_move_submitted {
        root_for_nav :: window_must(window.root_window_for_nav)
        nav_bias_scoring_rect(
            g,
            &scoring_rect,
            &root_for_nav.nav_preferred_scoring_pos_rel[layer],
            g.nav_move_dir,
            g.nav_move_flags
        )
    }
    /*
     * Ensure we have a non-inverted bounding box here will allow us to remove extraneous ImFabs() calls in
     * nav_score_item().
     */
    assert(!rect_is_inverted(&scoring_rect), "ImGui: an inverted scoring rectangle")
    // [DEBUG] Post-bias: the same; then nav_scoring_no_clip_rect, if not inverted, IM_COL32(100, 255, 0, 80)
    g.nav_scoring_rect = scoring_rect
    // g.nav_scoring_no_clip_rect.Add(scoring_rect);
}

/** NavUpdateCreateTabbingRequest: this frame's tabbing request, from Tab or Shift+Tab. */
nav_update_create_tabbing_request :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.nav_move_dir == .None, "ImGui: a tabbing request while a move is made")
    window :: match g.nav_window {
        case Some(it) => it
        case None => return void
    }
    if g.nav_windowing_target != null
        || (window.flags & ImGuiWindowFlags_NoNavInputs) != 0
        || !g.config_nav_enable_tabbing {
        return void
    }

    tab_pressed :: is_key_pressed_input_flags(g, .Tab, ImGuiInputFlags_Repeat, ImGuiKeyOwner_NoOwner)
        && !g.io.key_ctrl
        && !g.io.key_alt
    if !tab_pressed {
        return void
    }

    /*
     * Initiate tabbing request
     * (this is ALWAYS ENABLED, regardless of ImGuiConfigFlags_NavEnableKeyboard flag!)
     * See nav_process_item_for_tabbing_request() for a description of the various forward/backward tabbing cases with
     * and without wrapping.
     */
    nav_keyboard_active :: (g.io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
    if nav_keyboard_active {
        g.nav_tabbing_dir = if g.io.key_shift { -1 } else if !g.nav_cursor_visible && g.active_id == 0 { 0 } else { 1 }
    }
    else {
        g.nav_tabbing_dir = if g.io.key_shift { -1 } else if g.active_id == 0 { 0 } else { 1 }
    }
    move_flags :: ImGuiNavMoveFlags_IsTabbing | ImGuiNavMoveFlags_Activate
    scroll_flags :: if window.appearing {
        ImGuiScrollFlags_KeepVisibleEdgeX | ImGuiScrollFlags_AlwaysCenterY
    }
    else {
        ImGuiScrollFlags_KeepVisibleEdgeX | ImGuiScrollFlags_KeepVisibleEdgeY
    }
    clip_dir :: if g.nav_tabbing_dir < 0 { ImGuiDir.Up } else { ImGuiDir.Down }
    // FIXME-NAV: Once we refactor tabbing, add LegacyApi flag to not activate non-inputable.
    nav_move_request_submit(g, .None, clip_dir, move_flags, scroll_flags)
    g.nav_tabbing_counter = -1
}

// Apply result from previous frame navigation directional move request. Always called from NavUpdate()
nav_move_request_apply_result :: fn(g : ptr[mut ImGuiContext]) {
    // Upstream's IMGUI_DEBUG_NAV_SCORING early out, a debugging switch that's off, isn't ported.

    // Select which result to use
    result_or_none : ptr[mut ImGuiNavItemData]? = null
    if g.nav_move_result_local.id != 0 {
        result_or_none = &g.nav_move_result_local
    }
    else if g.nav_move_result_other.id != 0 {
        result_or_none = &g.nav_move_result_other
    }

    // Tabbing forward wrap
    if (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0 && result_or_none == null {
        if (g.nav_tabbing_counter == 1 || g.nav_tabbing_dir == 0) && g.nav_tabbing_result_first.id != 0 {
            result_or_none = &g.nav_tabbing_result_first
        }
    }

    /*
     * In a situation when there are no results but nav_id != 0, re-enable the Navigation highlight (because g.nav_id
     * is not considered as a possible result)
     */
    axis :: if g.nav_move_dir == .Up || g.nav_move_dir == .Down { ImGuiAxis.Y } else { ImGuiAxis.X }
    result := match result_or_none {
        case Some(it) => it
        case None => {
            if (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0 {
                g.nav_move_flags |= ImGuiNavMoveFlags_NoSetNavCursorVisible
            }
            if g.nav_id != 0 && (g.nav_move_flags & ImGuiNavMoveFlags_NoSetNavCursorVisible) == 0 {
                set_nav_cursor_visible_after_move(g)
            }
            // On a failed move, clear preferred pos for this axis.
            nav_clear_preferred_pos_for_axis(g, axis)
            imgui_debug_log_nav(g, "[nav] NavMoveSubmitted but not led to a result!\n")
            return void
        }
    }

    /*
     * PageUp/PageDown behavior first jumps to the bottom/top mostly visible item, _otherwise_ use the result from the
     * previous/next page.
     */
    if (g.nav_move_flags & ImGuiNavMoveFlags_AlsoScoreVisibleSet) != 0 {
        if g.nav_move_result_local_visible.id != 0 && g.nav_move_result_local_visible.id != g.nav_id {
            result = &g.nav_move_result_local_visible
        }
    }

    // Maybe entering a flattened child from the outside? In this case solve the tie using the regular scoring rules.
    if result != &g.nav_move_result_other && g.nav_move_result_other.id != 0 {
        other_window :: window_must(g.nav_move_result_other.window)
        if other_window.parent_window != null && other_window.parent_window == g.nav_window {
            if g.nav_move_result_other.dist_box < result.dist_box
                || (g.nav_move_result_other.dist_box == result.dist_box
                    && g.nav_move_result_other.dist_center < result.dist_center) {
                result = &g.nav_move_result_other
            }
        }
    }
    assert(g.nav_window != null && result.window != null, "ImGui: a move result with a window")
    result_window :: window_must(result.window)

    // Scroll to keep newly navigated item fully into view.
    if g.nav_layer == .Main {
        rect_abs :: window_rect_rel_to_abs(result_window, result.rect_rel)
        _ = scroll_to_rect_ex(g, result_window, rect_abs, g.nav_move_scroll_flags)

        if (g.nav_move_flags & ImGuiNavMoveFlags_ScrollToEdgeY) != 0 {
            // FIXME: Should remove this? Or make more precise: use scroll_to_rect_ex() with edge?
            scroll_target :: if g.nav_move_dir == .Up { result_window.scroll_max.y } else { 0.0 }
            set_scroll_y_window(result_window, scroll_target)
        }
    }

    if g.nav_window != result_window {
        imgui_debug_log_focus(g, "[focus] NavMoveRequest: SetNavWindow(\"%\")\n", window_name(result_window))
        g.nav_window = result_window
        g.nav_last_valid_selection_user_data = ImGuiSelectionUserData_Invalid
    }

    /*
     * Clear active id unless requested not to
     * FIXME: ImGuiNavMoveFlags_NoClearActiveId is currently unused as we don't have a clear strategy to preserve active
     * id after interaction, so this is mostly provided as a gateway for further experiments (see #1418, #2890)
     */
    if g.active_id != result.id && (g.nav_move_flags & ImGuiNavMoveFlags_NoClearActiveId) == 0 {
        clear_active_id(g)
    }

    /*
     * Don't set nav_just_moved_to_id if just landed on the same spot (which may happen with
     * ImGuiNavMoveFlags_AllowCurrentNavId)
     * PageUp/PageDown however sets always set NavJustMovedTo (vs Home/End which doesn't) mimicking Windows behavior.
     */
    if (g.nav_id != result.id || (g.nav_move_flags & ImGuiNavMoveFlags_IsPageMove) != 0)
        && (g.nav_move_flags & ImGuiNavMoveFlags_NoSelect) == 0 {
        g.nav_just_moved_from_focus_scope_id = g.nav_focus_scope_id
        g.nav_just_moved_to_id = result.id
        g.nav_just_moved_to_focus_scope_id = result.focus_scope_id
        g.nav_just_moved_to_key_mods = g.nav_move_key_mods
        g.nav_just_moved_to_is_tabbing = (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0
        g.nav_just_moved_to_is_init = false
        g.nav_just_moved_to_has_selection_data = (result.item_flags & ImGuiItemFlags_HasSelectionUserData) != 0
        /*
         * IMGUI_DEBUG_LOG_NAV("[nav] NavJustMovedFromFocusScopeId = 0x%08X, NavJustMovedToFocusScopeId = 0x%08X\n",
         * g.NavJustMovedFromFocusScopeId, g.NavJustMovedToFocusScopeId);
         */
    }

    // Apply new NavID/Focus
    imgui_debug_log_nav(
        g,
        "[nav] NavMoveRequest: result NavID 0x%{08X} in Layer % Window \"%\"\n",
        result.id,
        cast[i32](g.nav_layer),
        window_name(result_window)
    )
    layer :: cast[usize](g.nav_layer)
    root_for_nav :: window_must(result_window.root_window_for_nav)
    preferred_scoring_pos_rel := root_for_nav.nav_preferred_scoring_pos_rel[layer]
    set_nav_id(g, result.id, g.nav_layer, result.focus_scope_id, result.rect_rel)
    if result.selection_user_data != ImGuiSelectionUserData_Invalid {
        g.nav_last_valid_selection_user_data = result.selection_user_data
    }

    /*
     * Restore last preferred position for current axis
     * (storing in root_window_for_nav-> as the info is desirable at the beginning of a Move Request. In theory all
     * storage should use root_window_for_nav..)
     */
    if (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) == 0 {
        // Bounds: axis is X or Y here, as it's made above, which the checks can't see through the cast
        axis_index : usize = if axis == .Y { 1 } else { 0 }
        preferred_scoring_pos_rel[axis_index] = rect_get_center(&result.rect_rel)[axis_index]
        root_for_nav.nav_preferred_scoring_pos_rel[layer] = preferred_scoring_pos_rel
    }

    // Tabbing: Activates Inputable, otherwise only Focus
    if (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0 && (result.item_flags & ImGuiItemFlags_Inputable) == 0 {
        g.nav_move_flags &= ~ImGuiNavMoveFlags_Activate
    }

    // Activate
    if (g.nav_move_flags & ImGuiNavMoveFlags_Activate) != 0 {
        g.nav_next_activate_id = result.id
        g.nav_next_activate_flags = ImGuiActivateFlags_None
        if (g.nav_move_flags & ImGuiNavMoveFlags_FocusApi) != 0 {
            g.nav_next_activate_flags |= ImGuiActivateFlags_FromFocusApi
        }
        if (g.nav_move_flags & ImGuiNavMoveFlags_IsTabbing) != 0 {
            g.nav_next_activate_flags |= ImGuiActivateFlags_PreferInput
                | ImGuiActivateFlags_TryToPreserveState
                | ImGuiActivateFlags_FromTabbing
        }
    }

    // Make nav cursor visible
    if (g.nav_move_flags & ImGuiNavMoveFlags_NoSetNavCursorVisible) == 0 {
        set_nav_cursor_visible_after_move(g)
    }
}

/*
 * Process Escape/NavCancel input (to close a popup, get back to parent, clear focus)
 * FIXME: In order to support e.g. Escape to clear a selection we'll need:
 * - either to store the equivalent of ActiveIdUsingKeyInputMask for a FocusScope and test for it.
 * - either to move most/all of those tests to the epilogue/end functions of the scope they are dealing with (e.g. exit
 *   child window in EndChild()) or in EndFrame(), to allow an earlier intercept
 */
nav_update_cancel_request :: fn(g : ptr[mut ImGuiContext]) {
    nav_gamepad_active :: (g.io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
        && (g.io.backend_flags & ImGuiBackendFlags_HasGamepad) != 0
    nav_keyboard_active :: (g.io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
    if !(nav_keyboard_active && is_key_pressed_input_flags(g, .Escape, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner))
        && !(nav_gamepad_active
            && is_key_pressed_input_flags(
                g,
                imgui_key_nav_gamepad_cancel(g),
                ImGuiInputFlags_None,
                ImGuiKeyOwner_NoOwner
            )) {
        return void
    }

    imgui_debug_log_nav(g, "[nav] NavUpdateCancelRequest()\n")
    exits_child := false
    match g.nav_window {
        case Some(nav_window) => {
            root_for_nav :: window_must(nav_window.root_window_for_nav)
            exits_child = nav_window != nav_window.root_window
                && (root_for_nav.flags & ImGuiWindowFlags_Popup) == 0
                && root_for_nav.parent_window != null
        }
        case None => {}
    }
    top_popup_closes := false
    if g.open_popup_stack.count > 0 {
        match runtime.peek(g.open_popup_stack[..]).window {
            case Some(it) => {
                top_popup_closes = (it.flags & ImGuiWindowFlags_Modal) == 0
            }
            case None => {}
        }
    }
    if g.active_id != 0 {
        clear_active_id(g)
    }
    else if g.nav_layer != .Main {
        // Leave the "menu" layer
        nav_restore_layer(g, .Main)
        set_nav_cursor_visible_after_move(g)
    }
    else if exits_child {
        // Exit child window
        child_window :: window_must(window_must(g.nav_window).root_window_for_nav)
        parent_window :: window_must(child_window.parent_window)
        assert(child_window.child_id != 0, "ImGui: a child window has its ChildId")
        focus_window(g, parent_window)
        set_nav_id(g, child_window.child_id, .Main, 0, window_rect_abs_to_rel(parent_window, window_rect(child_window)))
        set_nav_cursor_visible_after_move(g)
    }
    else if top_popup_closes {
        // Close open popup/menu
        close_popup_to_level(g, cast[i32](g.open_popup_stack.count) - 1, true)
    }
    else {
        /*
         * Clear nav_last_id for popups but keep it for regular child window so we can leave one and come back where we
         * were
         * FIXME-NAV: This should happen on window appearing.
         */
        if g.io.config_nav_escape_clear_focus_item || g.io.config_nav_escape_clear_focus_window {
            match g.nav_window {
                case Some(nav_window) => {
                    // || !(g.NavWindow->Flags & ImGuiWindowFlags_ChildWindow)))
                    if (nav_window.flags & ImGuiWindowFlags_Popup) != 0 {
                        nav_window.nav_last_ids[0] = 0
                    }
                }
                case None => {}
            }
        }

        // Clear nav focus
        if g.io.config_nav_escape_clear_focus_item || g.io.config_nav_escape_clear_focus_window {
            g.nav_id = 0
        }
        if g.io.config_nav_escape_clear_focus_window {
            focus_window(g, null)
        }
    }
}

/**
 * NavUpdateContextMenuRequest: the Menu key, Shift+F10 or the gamepad's context menu button asks for a context menu.
 */
nav_update_context_menu_request :: fn(g : ptr[mut ImGuiContext]) {
    g.nav_open_context_menu_item_id = 0
    g.nav_open_context_menu_window_id = 0
    nav_keyboard_active :: (g.io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
    nav_gamepad_active :: (g.io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
    if !nav_keyboard_active && !nav_gamepad_active {
        return void
    }
    nav_window :: match g.nav_window {
        case Some(it) => it
        case None => return void
    }

    request := false
    request = request
        || (nav_keyboard_active
            && (is_key_released_id(g, .Menu, ImGuiKeyOwner_NoOwner)
                || (is_key_pressed_input_flags(g, .F10, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner)
                    && g.io.key_mods == ImGuiMod_Shift)))
    request = request
        || (nav_gamepad_active
            && is_key_pressed_input_flags(
                g,
                ImGuiKey_NavGamepadContextMenu,
                ImGuiInputFlags_None,
                ImGuiKeyOwner_NoOwner
            ))
    if !request {
        return void
    }
    g.nav_open_context_menu_item_id = g.nav_id
    g.nav_open_context_menu_window_id = nav_window.id

    /*
     * Allow triggering for Begin()..BeginPopupContextItem(). A possible alternative would be to use g.nav_layer ==
     * ImGuiNavLayer.Menu.
     */
    if g.nav_id == window_get_id(g, nav_window, "#CLOSE") || g.nav_id == window_get_id(g, nav_window, "#COLLAPSE") {
        g.nav_open_context_menu_item_id = nav_window.move_id
    }

    g.nav_input_source = .Keyboard
    set_nav_cursor_visible_after_move(g)
}

/*
 * Handle PageUp/PageDown/Home/End keys
 * Called from NavUpdateCreateMoveRequest() which will use our output to create a move request
 * FIXME-NAV: This doesn't work properly with NavFlattened siblings as we use NavWindow rectangle for reference
 * FIXME-NAV: how to get Home/End to aim at the beginning/end of a 2D grid?
 */
nav_update_page_up_page_down :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: window_must(g.nav_window)
    if (window.flags & ImGuiWindowFlags_NoNavInputs) != 0 || g.nav_windowing_target != null {
        return 0.0
    }

    page_up_held :: is_key_down_id(g, .PageUp, ImGuiKeyOwner_NoOwner)
    page_down_held :: is_key_down_id(g, .PageDown, ImGuiKeyOwner_NoOwner)
    home_pressed :: is_key_pressed_input_flags(g, .Home, ImGuiInputFlags_Repeat, ImGuiKeyOwner_NoOwner)
    end_pressed :: is_key_pressed_input_flags(g, .End, ImGuiInputFlags_Repeat, ImGuiKeyOwner_NoOwner)
    // Proceed if either (not both) are pressed, otherwise early out
    if page_up_held == page_down_held && home_pressed == end_pressed {
        return 0.0
    }

    if g.nav_layer != .Main {
        nav_restore_layer(g, .Main)
    }

    if (window.dc.nav_layers_active_mask & (1 << cast[u32](ImGuiNavLayer.Main))) == 0
        && window.dc.nav_window_has_scroll_y {
        // Fallback manual-scroll when window has no navigable item
        if is_key_pressed_input_flags(g, .PageUp, ImGuiInputFlags_Repeat, ImGuiKeyOwner_NoOwner) {
            set_scroll_y_window(window, window.scroll.y - rect_get_height(&window.inner_rect))
        }
        else if is_key_pressed_input_flags(g, .PageDown, ImGuiInputFlags_Repeat, ImGuiKeyOwner_NoOwner) {
            set_scroll_y_window(window, window.scroll.y + rect_get_height(&window.inner_rect))
        }
        else if home_pressed {
            set_scroll_y_window(window, 0.0)
        }
        else if end_pressed {
            set_scroll_y_window(window, window.scroll_max.y)
        }
    }
    else {
        nav_rect_rel :: &window.nav_rect_rel[cast[usize](g.nav_layer)]
        page_offset_y :: max(
            cast[f32](0.0),
            rect_get_height(&window.inner_rect) - window.font_ref_size * 1.0 + rect_get_height(nav_rect_rel)
        )
        nav_scoring_rect_offset_y : f32 = 0.0
        if is_key_pressed(g, .PageUp, true) {
            nav_scoring_rect_offset_y = -page_offset_y
            /*
             * Because our scoring rect is offset up, we request the down direction (so we can always land on the last
             * item)
             */
            g.nav_move_dir = .Down
            g.nav_move_clip_dir = .Up
            // ImGuiNavMoveFlags_AlsoScoreVisibleSet may be added later
            g.nav_move_flags = ImGuiNavMoveFlags_AllowCurrentNavId | ImGuiNavMoveFlags_IsPageMove
        }
        else if is_key_pressed(g, .PageDown, true) {
            nav_scoring_rect_offset_y = page_offset_y
            /*
             * Because our scoring rect is offset down, we request the up direction (so we can always land on the last
             * item)
             */
            g.nav_move_dir = .Up
            g.nav_move_clip_dir = .Down
            // ImGuiNavMoveFlags_AlsoScoreVisibleSet may be added later
            g.nav_move_flags = ImGuiNavMoveFlags_AllowCurrentNavId | ImGuiNavMoveFlags_IsPageMove
        }
        else if home_pressed {
            /*
             * FIXME-NAV: handling of Home/End is assuming that the top/bottom most item will be visible with
             * scroll.y == 0/scroll_max.y
             * Scrolling will be handled via the ImGuiNavMoveFlags_ScrollToEdgeY flag, we don't scroll immediately to
             * avoid scrolling happening before nav result.
             * Preserve current horizontal position if we have any.
             */
            nav_rect_rel.min.y = 0.0
            nav_rect_rel.max.y = 0.0
            if rect_is_inverted(nav_rect_rel) {
                nav_rect_rel.min.x = 0.0
                nav_rect_rel.max.x = 0.0
            }
            g.nav_move_dir = .Down
            g.nav_move_flags = ImGuiNavMoveFlags_AllowCurrentNavId | ImGuiNavMoveFlags_ScrollToEdgeY
            // FIXME-NAV: MoveClipDir left to _None, intentional?
        }
        else if end_pressed {
            nav_rect_rel.min.y = window.content_size.y
            nav_rect_rel.max.y = window.content_size.y
            if rect_is_inverted(nav_rect_rel) {
                nav_rect_rel.min.x = 0.0
                nav_rect_rel.max.x = 0.0
            }
            g.nav_move_dir = .Up
            g.nav_move_flags = ImGuiNavMoveFlags_AllowCurrentNavId | ImGuiNavMoveFlags_ScrollToEdgeY
            // FIXME-NAV: MoveClipDir left to _None, intentional?
        }
        return nav_scoring_rect_offset_y
    }
    return 0.0
}

/** NavEndFrame: from EndFrame: the Ctrl+Tab list shown, and a move with no result wrapped around in menus. */
nav_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    // Show Ctrl+Tab list window
    if g.nav_windowing_target != null {
        nav_update_windowing_overlay(g)
    }

    /*
     * Perform wrap-around in menus
     * FIXME-NAV: Wrap may need to apply a weight bias on the other axis. e.g. 4x4 grid with 2 last items missing on
     * last item won't handle LoopY/WrapY correctly.
     * FIXME-NAV: Wrap (not Loop) support could be handled by the scoring function and then WrapX would function
     * without an extra frame.
     */
    if g.nav_window != null
        && nav_move_request_but_no_result_yet(g)
        && (g.nav_move_flags & ImGuiNavMoveFlags_WrapMask_) != 0
        && (g.nav_move_flags & ImGuiNavMoveFlags_Forwarded) == 0 {
        nav_update_create_wrapping_request(g)
    }
}

/** NavUpdateCreateWrappingRequest: a move with no result forwarded to the next frame from the window's other side. */
nav_update_create_wrapping_request :: fn(g : ptr[mut ImGuiContext]) {
    window :: window_must(g.nav_window)
    layer :: cast[usize](g.nav_layer)

    do_forward := false
    bb_rel := window.nav_rect_rel[layer]
    clip_dir := g.nav_move_dir

    move_flags :: g.nav_move_flags
    /*
     * const ImGuiAxis move_axis = (g.NavMoveDir == ImGuiDir_Up || g.NavMoveDir == ImGuiDir_Down) ? ImGuiAxis_Y :
     * ImGuiAxis_X;
     */

    // Menu layer does not maintain scrolling / content size (#9178)
    wrap_size :: if g.nav_layer == .Menu { window.size } else { window.content_size + window.window_padding }

    if g.nav_move_dir == .Left && (move_flags & (ImGuiNavMoveFlags_WrapX | ImGuiNavMoveFlags_LoopX)) != 0 {
        bb_rel.min.x = wrap_size.x
        bb_rel.max.x = wrap_size.x
        if (move_flags & ImGuiNavMoveFlags_WrapX) != 0 {
            // Previous row
            rect_translate_y(&bb_rel, -rect_get_height(&bb_rel))
            clip_dir = .Up
        }
        do_forward = true
    }
    if g.nav_move_dir == .Right && (move_flags & (ImGuiNavMoveFlags_WrapX | ImGuiNavMoveFlags_LoopX)) != 0 {
        bb_rel.min.x = -window.window_padding.x
        bb_rel.max.x = -window.window_padding.x
        if (move_flags & ImGuiNavMoveFlags_WrapX) != 0 {
            // Next row
            rect_translate_y(&bb_rel, rect_get_height(&bb_rel))
            clip_dir = .Down
        }
        do_forward = true
    }
    if g.nav_move_dir == .Up && (move_flags & (ImGuiNavMoveFlags_WrapY | ImGuiNavMoveFlags_LoopY)) != 0 {
        bb_rel.min.y = wrap_size.y
        bb_rel.max.y = wrap_size.y
        if (move_flags & ImGuiNavMoveFlags_WrapY) != 0 {
            // Previous column
            rect_translate_x(&bb_rel, -rect_get_width(&bb_rel))
            clip_dir = .Left
        }
        do_forward = true
    }
    if g.nav_move_dir == .Down && (move_flags & (ImGuiNavMoveFlags_WrapY | ImGuiNavMoveFlags_LoopY)) != 0 {
        bb_rel.min.y = -window.window_padding.y
        bb_rel.max.y = -window.window_padding.y
        if (move_flags & ImGuiNavMoveFlags_WrapY) != 0 {
            // Next column
            rect_translate_x(&bb_rel, rect_get_width(&bb_rel))
            clip_dir = .Right
        }
        do_forward = true
    }
    if !do_forward {
        return void
    }
    window.nav_rect_rel[layer] = bb_rel
    nav_clear_preferred_pos_for_axis(g, .X)
    nav_clear_preferred_pos_for_axis(g, .Y)
    nav_move_request_forward(g, g.nav_move_dir, clip_dir, move_flags, g.nav_move_scroll_flags)
}

/*
 * Can we focus this window with Ctrl+Tab (or PadMenu + PadFocusPrev/PadFocusNext)
 * Note that NoNavFocus makes the window not reachable with Ctrl+Tab but it can still be focused with mouse or
 * programmatically. If you want a window to never be focused, you may use the e.g. NoInputs flag.
 */
is_window_nav_focusable :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    return window.was_active && window.root_window == window && (window.flags & ImGuiWindowFlags_NoNavFocus) == 0
}

// FIXME-OPT O(N)
find_window_nav_focusable :: fn(
    g : ptr[mut ImGuiContext],
    i_start : i32,
    i_stop : i32,
    dir : i32
) -> ptr[mut ImGuiWindow]? {
    i := i_start
    loop {
        window :: g.windows_focus_order[i]
        if is_window_nav_focusable(window) {
            return window
        }
        i += dir
    }
    while i >= 0 && cast[usize](i) < g.windows_focus_order.count && i != i_stop
    return null
}

/** -INT_MAX, upstream's i_stop for a search that never stops early. */
NAV_FOCUSABLE_NO_STOP : i32 : -0x7FFFFFFF

nav_update_windowing_target :: fn(g : ptr[mut ImGuiContext], focus_change_dir : i32) {
    target :: window_must(g.nav_windowing_target)
    if (target.flags & ImGuiWindowFlags_Modal) != 0 {
        return void
    }

    i_current :: find_window_focus_index(g, target)
    window_target := find_window_nav_focusable(g, i_current + focus_change_dir, NAV_FOCUSABLE_NO_STOP, focus_change_dir)
    if window_target == null {
        window_target = find_window_nav_focusable(
            g,
            if focus_change_dir < 0 { cast[i32](g.windows_focus_order.count) - 1 } else { 0 },
            i_current,
            focus_change_dir
        )
    }
    // Don't reset windowing target if there's a single window in the list
    match window_target {
        case Some(it) => {
            g.nav_windowing_target = it
            g.nav_windowing_target_anim = it
            g.nav_windowing_accum_delta_pos = f32.[0.0, 0.0]
            g.nav_windowing_accum_delta_size = f32.[0.0, 0.0]
        }
        case None => {}
    }
    g.nav_windowing_toggle_layer = false
}

// Apply focus and close overlay
nav_update_windowing_apply_focus :: fn(
    g : ptr[mut ImGuiContext],
    apply_focus_window_in #escaping : ptr[mut ImGuiWindow]
) {
    /*
     * FIXME: Many actions here could be part of a higher-level/reused function. Why aren't they in FocusWindow() ?
     * Investigate for each of them: ClearActiveID(), NavRestoreHighlightAfterMove(), NavRestoreLastChildNavWindow(),
     * ClosePopupsOverWindow(), NavInitWindow()
     */
    focus_changes :: match g.nav_window {
        case Some(it) => apply_focus_window_in != it.root_window
        case None => true
    }
    if focus_changes {
        previous_viewport : ptr[mut ImGuiViewportP]? = match g.nav_window {
            case Some(it) => it.viewport
            case None => null
        }
        clear_active_id(g)
        set_nav_cursor_visible_after_move(g)
        close_popups_over_window(g, apply_focus_window_in, false)
        focus_window(g, apply_focus_window_in, ImGuiFocusRequestFlags_RestoreFocusedChild)
        assert(g.nav_window != null, "ImGui: a navigation window after focusing one")
        apply_focus_window :: window_must(g.nav_window)
        // FIXME: This is the equivalent of the 'if (g.NavId == 0) { NavInitWindow() }' in DockNodeUpdateTabBar().
        if apply_focus_window.nav_last_ids[0] == 0 {
            nav_init_window(g, apply_focus_window, false)
        }

        /*
         * If the window has ONLY a menu layer (no main layer), select it directly
         * Use nav_layers_active_mask_next since windows didn't have a chance to be Begin()-ed on this frame,
         * so Ctrl+Tab where the keys are only held for 1 frame will be able to use correct layers mask since
         * the target window as already been previewed once.
         * FIXME-NAV: This should be done in NavInit.. or in FocusWindow... However in both of those cases,
         * we won't have a guarantee that windows has been visible before and therefore nav_layers_active_mask*
         * won't be valid.
         */
        if apply_focus_window.dc.nav_layers_active_mask_next == cast[i16](1 << cast[u32](ImGuiNavLayer.Menu)) {
            g.nav_layer = .Menu
        }

        // Request OS level focus
        if apply_focus_window.viewport != previous_viewport {
            match g.platform_io.platform_set_window_focus {
                case Some(set_window_focus) => {
                    set_window_focus(cast[ptr[mut ImGuiViewport]](window_must_viewport(apply_focus_window)))
                }
                case None => {}
            }
        }
    }
    g.nav_windowing_target = null
}

/** The keys whose press and release toggles the menu layer, in NavUpdateWindowing. */
NAV_WINDOWING_TOGGLE_KEYS :: ImGuiKey.[.LeftAlt, .RightAlt]

/*
 * Windowing management mode
 * Keyboard: Ctrl+Tab (change focus/move/resize), Alt (toggle menu layer)
 * Gamepad:  Hold Menu/Square (change focus/move/resize), Tap Menu/Square (toggle menu layer)
 */
nav_update_windowing :: fn(g : ptr[mut ImGuiContext]) {
    io :: &g.io

    apply_focus_window : ptr[mut ImGuiWindow]? = null
    apply_toggle_layer := false

    modal_window :: get_top_most_popup_modal(g)
    // FIXME: This prevent Ctrl+Tab from being usable with windows that are inside the Begin-stack of that modal.
    allow_windowing :: modal_window == null
    if !allow_windowing {
        g.nav_windowing_target = null
    }

    // Fade out
    if g.nav_windowing_target_anim != null && g.nav_windowing_target == null {
        g.nav_windowing_highlight_alpha = max(g.nav_windowing_highlight_alpha - io.delta_time * 10.0, 0.0)
        if g.dim_bg_ratio <= 0.0 && g.nav_windowing_highlight_alpha <= 0.0 {
            g.nav_windowing_target_anim = null
        }
    }

    /*
     * Start Ctrl+Tab or Square+L/R window selection
     * (g.config_nav_windowing_key_next/g.config_nav_windowing_key_prev defaults are ImGuiMod_Ctrl|ImGuiKey.Tab and
     * ImGuiMod_Ctrl|ImGuiMod_Shift|ImGuiKey.Tab)
     */
    owner_id :: im_hash_str("##NavUpdateWindowing", 0)
    nav_gamepad_active :: (io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
        && (io.backend_flags & ImGuiBackendFlags_HasGamepad) != 0
    nav_keyboard_active :: (io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
    keyboard_next_window :: allow_windowing
        && g.config_nav_windowing_key_next != 0
        && shortcut_id(
            g,
            g.config_nav_windowing_key_next,
            ImGuiInputFlags_Repeat | ImGuiInputFlags_RouteAlways,
            owner_id
        )
    keyboard_prev_window :: allow_windowing
        && g.config_nav_windowing_key_prev != 0
        && shortcut_id(
            g,
            g.config_nav_windowing_key_prev,
            ImGuiInputFlags_Repeat | ImGuiInputFlags_RouteAlways,
            owner_id
        )
    start_toggling_with_gamepad :: nav_gamepad_active
        && g.nav_windowing_target == null
        && shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey_NavGamepadMenu), ImGuiInputFlags_RouteAlways, owner_id)
    start_windowing_with_gamepad :: allow_windowing && start_toggling_with_gamepad
    // Note: enabled even without NavEnableKeyboard!
    start_windowing_with_keyboard :: allow_windowing
        && g.nav_windowing_target == null
        && (keyboard_next_window || keyboard_prev_window)
    just_started_windowing_from_null_focus := false
    if start_toggling_with_gamepad {
        // Gamepad starts toggling layer
        g.nav_windowing_toggle_layer = true
        g.nav_windowing_toggle_key = ImGuiKey_NavGamepadMenu
        g.nav_windowing_input_source = .Gamepad
        g.nav_input_source = .Gamepad
    }
    if start_windowing_with_gamepad || start_windowing_with_keyboard {
        start_window : ptr[mut ImGuiWindow]? = null
        match g.nav_window {
            case Some(it) => {
                if is_window_nav_focusable(it) {
                    start_window = it
                }
            }
            case None => {}
        }
        if start_window == null {
            start_window = find_window_nav_focusable(
                g,
                cast[i32](g.windows_focus_order.count) - 1,
                NAV_FOCUSABLE_NO_STOP,
                -1
            )
        }
        match start_window {
            case Some(window) => {
                if start_windowing_with_keyboard || g.config_nav_windowing_with_gamepad {
                    // Current location
                    g.nav_windowing_target = window.root_window
                    g.nav_windowing_target_anim = window.root_window
                }
                g.nav_windowing_timer = 0.0
                g.nav_windowing_highlight_alpha = 0.0
                g.nav_windowing_accum_delta_pos = f32.[0.0, 0.0]
                g.nav_windowing_accum_delta_size = f32.[0.0, 0.0]
                g.nav_windowing_input_source = if start_windowing_with_keyboard {
                    ImGuiInputSource.Keyboard
                }
                else {
                    ImGuiInputSource.Gamepad
                }
                g.nav_input_source = g.nav_windowing_input_source
                if g.nav_window == null {
                    just_started_windowing_from_null_focus = true
                }

                /*
                 * Manually register ownership of our mods. Using a global route in the Shortcut() calls instead would
                 * probably be correct but may have more side-effects.
                 */
                if keyboard_next_window || keyboard_prev_window {
                    set_key_owners_for_key_chord(
                        g,
                        (g.config_nav_windowing_key_next | g.config_nav_windowing_key_prev) & ImGuiMod_Mask_,
                        owner_id
                    )
                }
            }
            case None => {}
        }
    }

    // Gamepad update
    if (g.nav_windowing_target != null || g.nav_windowing_toggle_layer) && g.nav_windowing_input_source == .Gamepad {
        if g.nav_windowing_target != null {
            /*
             * Highlight only appears after a brief time holding the button, so that a fast tap on
             * ImGuiKey_NavGamepadMenu (to toggle nav_layer) doesn't add visual noise
             * However inputs are accepted immediately, so you press ImGuiKey_NavGamepadMenu + L1/R1 fast.
             */
            g.nav_windowing_timer += io.delta_time
            g.nav_windowing_highlight_alpha = max(
                g.nav_windowing_highlight_alpha,
                im_saturate((g.nav_windowing_timer - NAV_WINDOWING_HIGHLIGHT_DELAY) / 0.05)
            )

            // Select window to focus
            focus_change_dir : i32 = (if is_key_pressed(g, .GamepadL1) { 1 } else { 0 })
                - (if is_key_pressed(g, .GamepadR1) { 1 } else { 0 })
            if focus_change_dir != 0 && !just_started_windowing_from_null_focus {
                nav_update_windowing_target(g, focus_change_dir)
                g.nav_windowing_highlight_alpha = 1.0
            }
        }

        /*
         * Single press toggles nav_layer, long press with L/R apply actual focus on release (until then the window was
         * merely rendered top-most)
         */
        if !is_key_down(g, ImGuiKey_NavGamepadMenu) {
            // Once button was held long enough we don't consider it a tap-to-toggle-layer press anymore.
            g.nav_windowing_toggle_layer = g.nav_windowing_toggle_layer && g.nav_windowing_highlight_alpha < 1.0
            if g.nav_windowing_toggle_layer && g.nav_window != null {
                apply_toggle_layer = true
            }
            else if !g.nav_windowing_toggle_layer {
                apply_focus_window = g.nav_windowing_target
            }
            g.nav_windowing_target = null
            g.nav_windowing_toggle_layer = false
        }
    }

    // Keyboard: Focus
    if g.nav_windowing_target != null && g.nav_windowing_input_source == .Keyboard {
        /*
         * Visuals only appears after a brief time after pressing TAB the first time, so that a fast Ctrl+Tab doesn't
         * add visual noise
         */
        shared_mods :: ((if g.config_nav_windowing_key_next != 0 {
            g.config_nav_windowing_key_next
        }
        else {
            ImGuiMod_Mask_
        })
            & (if g.config_nav_windowing_key_prev != 0 { g.config_nav_windowing_key_prev } else { ImGuiMod_Mask_ }))
            & ImGuiMod_Mask_
        /*
         * Next/Prev shortcut currently needs a shared modifier to "hold", otherwise Prev actions would keep cycling
         * between two windows.
         */
        assert(shared_mods != 0, "ImGui: the windowing keys share a modifier")
        g.nav_windowing_timer += io.delta_time
        // 1.0f
        g.nav_windowing_highlight_alpha = max(
            g.nav_windowing_highlight_alpha,
            im_saturate((g.nav_windowing_timer - NAV_WINDOWING_HIGHLIGHT_DELAY) / 0.05)
        )
        if (keyboard_next_window || keyboard_prev_window) && !just_started_windowing_from_null_focus {
            nav_update_windowing_target(g, if keyboard_next_window { -1 } else { 1 })
        }
        else if (io.key_mods & shared_mods) != shared_mods {
            apply_focus_window = g.nav_windowing_target
        }
    }

    // Keyboard: Press and Release Alt to toggle menu layer
    windowing_toggle_layer_start := false
    match g.nav_window {
        case Some(nav_window) => {
            if (nav_window.flags & ImGuiWindowFlags_NoNavInputs) == 0 {
                for windowing_toggle_key in NAV_WINDOWING_TOGGLE_KEYS {
                    if nav_keyboard_active
                        && is_key_pressed_input_flags(
                            g,
                            windowing_toggle_key,
                            ImGuiInputFlags_None,
                            ImGuiKeyOwner_NoOwner
                        ) {
                        windowing_toggle_layer_start = true
                        g.nav_windowing_toggle_layer = true
                        g.nav_windowing_toggle_key = windowing_toggle_key
                        g.nav_windowing_input_source = .Keyboard
                        g.nav_input_source = .Keyboard
                        break
                    }
                }
            }
        }
        case None => {}
    }
    if g.nav_windowing_toggle_layer && g.nav_windowing_input_source == .Keyboard {
        /*
         * We cancel toggling nav layer when any text has been typed (generally while holding Alt). (See #370)
         * We cancel toggling nav layer when other modifiers are pressed. (See #4439)
         * - AltGR is Alt+Ctrl on some layout but we can't reliably detect it (not all backends/systems/layout emit it
         *   as Alt+Ctrl).
         * We cancel toggling nav layer if an owner has claimed the key.
         */
        if io.input_queue_characters.count > 0 || io.key_ctrl || io.key_shift || io.key_super {
            g.nav_windowing_toggle_layer = false
        }
        else if !windowing_toggle_layer_start && g.last_keyboard_key_press_time == g.time {
            g.nav_windowing_toggle_layer = false
        }
        else if !test_key_owner(g, g.nav_windowing_toggle_key, ImGuiKeyOwner_NoOwner)
            || !test_key_owner(g, cast[ImGuiKey](cast[u32](ImGuiMod_Alt)), ImGuiKeyOwner_NoOwner) {
            g.nav_windowing_toggle_layer = false
        }

        /*
         * Apply layer toggle on Alt release
         * Important: as before version <18314 we lacked an explicit IO event for focus gain/loss, we also compare
         * mouse validity to detect old backends clearing mouse pos on focus loss.
         */
        if is_key_released(g, g.nav_windowing_toggle_key) && g.nav_windowing_toggle_layer {
            if g.active_id == 0 || g.active_id_allow_overlap {
                if is_mouse_pos_valid(g, &io.mouse_pos) == is_mouse_pos_valid(g, &io.mouse_pos_prev) {
                    apply_toggle_layer = true
                }
            }
        }
        if !is_key_down(g, g.nav_windowing_toggle_key) {
            g.nav_windowing_toggle_layer = false
        }
    }

    // Move window
    match g.nav_windowing_target {
        case Some(target) => {
            if (target.flags & ImGuiWindowFlags_NoMove) == 0 {
                nav_move_dir := f32.[0.0, 0.0]
                if g.nav_input_source == .Keyboard && !io.key_shift {
                    nav_move_dir = get_key_magnitude2d(g, .LeftArrow, .RightArrow, .UpArrow, .DownArrow)
                }
                if g.nav_input_source == .Gamepad {
                    nav_move_dir = get_key_magnitude2d(
                        g,
                        .GamepadLStickLeft,
                        .GamepadLStickRight,
                        .GamepadLStickUp,
                        .GamepadLStickDown
                    )
                }
                if nav_move_dir.x != 0.0 || nav_move_dir.y != 0.0 {
                    NAV_MOVE_SPEED :: 800.0
                    move_step :: NAV_MOVE_SPEED * io.delta_time * get_scale(g)
                    g.nav_windowing_accum_delta_pos += nav_move_dir * move_step
                    g.nav_highlight_item_under_nav = true
                    accum_floored :: im_trunc_vec2(g.nav_windowing_accum_delta_pos)
                    if accum_floored.x != 0.0 || accum_floored.y != 0.0 {
                        moving_window :: window_must(target.root_window_dock_tree)
                        set_window_pos_window(g, moving_window, moving_window.pos + accum_floored, .Always)
                        g.nav_windowing_accum_delta_pos -= accum_floored
                    }
                }
            }
        }
        case None => {}
    }

    // Apply final focus
    match apply_focus_window {
        case Some(it) => nav_update_windowing_apply_focus(g, it)
        case None => {}
    }

    // Apply menu/layer toggle
    if apply_toggle_layer && g.nav_window != null {
        clear_active_id(g)

        // Move to parent menu if necessary
        new_nav_window := window_must(g.nav_window)
        loop {
            parent :: match new_nav_window.parent_window {
                case Some(it) => it
                case None => break
            }
            if (new_nav_window.dc.nav_layers_active_mask & (1 << cast[u32](ImGuiNavLayer.Menu))) != 0
                || (new_nav_window.flags & ImGuiWindowFlags_ChildWindow) == 0
                || (new_nav_window.flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_ChildMenu)) != 0 {
                break
            }
            new_nav_window = parent
        }
        if new_nav_window != g.nav_window {
            old_nav_window :: g.nav_window
            focus_window(g, new_nav_window)
            new_nav_window.nav_last_child_nav_window = old_nav_window
        }

        // Toggle layer
        nav_window :: window_must(g.nav_window)
        new_nav_layer :: if (nav_window.dc.nav_layers_active_mask & (1 << cast[u32](ImGuiNavLayer.Menu))) != 0 {
            cast[ImGuiNavLayer](cast[u32](g.nav_layer) ~ 1)
        }
        else {
            ImGuiNavLayer.Main
        }
        if new_nav_layer != g.nav_layer {
            /*
             * Reinitialize navigation when entering menu bar with the Alt key (FIXME: could be a properly of the
             * layer?)
             */
            preserve_layer_1_nav_id :: new_nav_window.dock_node_as_host != null
            if new_nav_layer == .Menu && !preserve_layer_1_nav_id {
                nav_window.nav_last_ids[cast[usize](new_nav_layer)] = 0
            }
            nav_restore_layer(g, new_nav_layer)
            set_nav_cursor_visible_after_move(g)
        }
    }
}

// Window has already passed the IsWindowNavFocusable()
get_fallback_window_name_for_windowing_list :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> string {
    if (window.flags & ImGuiWindowFlags_Popup) != 0 {
        return localize_get_msg(g, .WindowingPopup)
    }
    if (window.flags & ImGuiWindowFlags_MenuBar) != 0 && window_name(window) == "##MainMenuBar" {
        return localize_get_msg(g, .WindowingMainMenuBar)
    }
    if window.dock_node_as_host != null {
        // Not normally shown to user.
        return "(Dock node)"
    }
    return localize_get_msg(g, .WindowingUntitled)
}

// Overlay displayed when using Ctrl+Tab. Called by EndFrame().
nav_update_windowing_overlay :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.nav_windowing_target != null, "ImGui: the Ctrl+Tab overlay with no target")

    if g.nav_windowing_timer < NAV_WINDOWING_LIST_APPEAR_DELAY {
        return void
    }

    // g.NavWindow ? g.NavWindow->Viewport :
    viewport :: main_viewport_p(g)
    set_next_window_size_constraints(g, f32.[viewport.size.x * 0.20, viewport.size.y * 0.20], f32.[FLT_MAX, FLT_MAX])
    set_next_window_pos(g, viewport_get_center(cast[ptr[ImGuiViewport]](viewport)), .Always, f32.[0.5, 0.5])
    push_style_var(g, .WindowPadding, g.style.window_padding * 2.0)
    _ = begin(
        g,
        "##NavWindowingOverlay",
        null,
        ImGuiWindowFlags_NoTitleBar
            | ImGuiWindowFlags_NoFocusOnAppearing
            | ImGuiWindowFlags_NoResize
            | ImGuiWindowFlags_NoMove
            | ImGuiWindowFlags_NoInputs
            | ImGuiWindowFlags_AlwaysAutoResize
            | ImGuiWindowFlags_NoSavedSettings
    )
    g.nav_windowing_list_window = g.current_window
    if g.context_name[0] != 0 {
        name_count := cast[usize](0)
        loop {
            name_count += 1
        }
        while name_count < g.context_name.count && g.context_name[name_count] != 0
        separator_text(g, string_of_bytes(g.context_name[0..<name_count]))
    }
    for n in 0..<g.windows_focus_order.count #reverse {
        // Bounds: selectable leaves windows_focus_order as it is, which the checks can't see
        if n >= g.windows_focus_order.count {
            continue
        }
        window :: g.windows_focus_order[n]
        if !is_window_nav_focusable(window) {
            continue
        }
        label := window_name(window)
        if find_rendered_text_end(string_bytes(label)) == 0 {
            label = get_fallback_window_name_for_windowing_list(g, window)
        }
        _ = selectable(g, label, g.nav_windowing_target == window)
    }
    end(g)
    pop_style_var(g)
}
