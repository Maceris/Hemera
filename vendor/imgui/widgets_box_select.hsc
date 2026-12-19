package imgui

import linear_algebra as linalg from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Box-Select support.
 * This has been extracted away from Multi-Select logic in the hope that it could eventually be used elsewhere, but
 * hasn't been yet.
 * Extra logic in MultiSelectItemFooter() and ImGuiListClipper::Step()
 * - BoxSelectPreStartDrag() [Internal]
 * - BoxSelectActivateDrag() [Internal]
 * - BoxSelectDeactivateDrag() [Internal]
 * - BoxSelectScrollWithMouseDrag() [Internal]
 * - BeginBoxSelect() [Internal]
 * - EndBoxSelect() [Internal]
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_BOX_SELECT_PORTED :: true

// [SECTION] Widgets: Box-Select support

/**
 * Upstream's ImClamp on an ImVec2: each component clamped on its own, the low bound winning where they're inverted.
 * The port's own.
 */
box_select_clamp_vec2 :: fn(v : ImVec2, mn : ImVec2, mx : ImVec2) -> ImVec2 {
    return f32.[base.clamp(v.x, mn.x, mx.x), base.clamp(v.y, mn.y, mx.y)]
}

// Call on the initial click.
/**
 * BoxSelectPreStartDrag: considers starting a box-select of this ID at the mouse, which begin_box_select starts once
 * the mouse is dragged past the threshold.
 *
 * @param clicked_item The item clicked, or ImGuiSelectionUserData_Invalid for a click in the void.
 */
box_select_pre_start_drag :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, clicked_item : ImGuiSelectionUserData) {
    bs :: &g.box_select_state
    bs.id = id
    // Consider starting box-select.
    bs.is_starting = true
    bs.is_started_from_void = clicked_item == ImGuiSelectionUserData_Invalid
    bs.is_started_set_nav_id_once = bs.is_started_from_void
    bs.key_mods = g.io.key_mods
    bs.start_pos_rel = window_pos_abs_to_rel(current_window_must(g), g.io.mouse_pos)
    bs.end_pos_rel = bs.start_pos_rel
    bs.scroll_accum = f32.[0.0, 0.0]
}

/** BoxSelectActivateDrag: the box-select becomes active in window, taking the active ID and the keyboard. */
box_select_activate_drag :: fn(
    g : ptr[mut ImGuiContext],
    bs : ptr[mut ImGuiBoxSelectState],
    window #escaping : ptr[mut ImGuiWindow]
) {
    imgui_debug_log_selection(g, "[selection] BeginBoxSelect() 0X%{08X}: Activate\n", bs.id)
    bs.is_active = true
    bs.window = window
    bs.is_starting = false
    set_active_id(g, bs.id, window)
    set_active_id_using_all_keyboard_keys(g)
    if bs.is_started_from_void && (bs.key_mods & (ImGuiMod_Ctrl | ImGuiMod_Shift)) == 0 {
        bs.request_clear = true
    }
}

/** BoxSelectDeactivateDrag: the box-select ends, giving up the active ID if it holds it. */
box_select_deactivate_drag :: fn(g : ptr[mut ImGuiContext], bs : ptr[mut ImGuiBoxSelectState]) {
    bs.is_active = false
    bs.is_starting = false
    if g.active_id == bs.id {
        imgui_debug_log_selection(g, "[selection] BeginBoxSelect() 0X%{08X}: Deactivate\n", bs.id)
        clear_active_id(g)
    }
    bs.id = 0
}

/**
 * BoxSelectScrollWithMouseDrag: scrolls window toward the mouse where it's outside inner_r, faster the farther out.
 */
box_select_scroll_with_mouse_drag :: fn(
    g : ptr[mut ImGuiContext],
    bs : ptr[mut ImGuiBoxSelectState],
    window : ptr[mut ImGuiWindow],
    inner_r : ImRect
) {
    assert(is_window(bs.window, window), "the box-select's window")
    // each axis
    for n in 0..<2 {
        mouse_pos :: g.io.mouse_pos[n]
        dist :: if mouse_pos > inner_r.max[n] {
            mouse_pos - inner_r.max[n]
        }
        else if mouse_pos < inner_r.min[n] {
            mouse_pos - inner_r.min[n]
        }
        else {
            0.0
        }
        scroll_curr :: window.scroll[n]
        if dist == 0.0 || (dist < 0.0 && scroll_curr < 0.0) || (dist > 0.0 && scroll_curr >= window.scroll_max[n]) {
            continue
        }

        // x1 to x4 depending on distance
        speed_multiplier :: im_linear_remap_clamp(g.font_size, g.font_size * 5.0, 1.0, 4.0, abs(dist))
        scroll_step :: g.font_size * 35.0 * speed_multiplier * im_sign(dist) * g.io.delta_time
        bs.scroll_accum[n] += scroll_step

        // Accumulate into a stored value so we can handle high-framerate
        scroll_step_i :: im_floor(bs.scroll_accum[n])
        if scroll_step_i == 0.0 {
            continue
        }
        if n == 0 {
            set_scroll_x_window(window, scroll_curr + scroll_step_i)
        }
        else {
            set_scroll_y_window(window, scroll_curr + scroll_step_i)
        }
        bs.scroll_accum[n] -= scroll_step_i
    }
}

/**
 * BeginBoxSelect: updates the box-select of box_select_id: starts it once the mouse is dragged past the threshold,
 * ends it once the button is up, and works out this frame's rectangles while it's active.
 *
 * @param scope_rect Where the box-select happens; the mouse is clamped to it with ImGuiMultiSelectFlags_ScopeWindow.
 * @param window The window it's in.
 * @param ms_flags The multi-select's flags: BoxSelect1d or BoxSelect2d say which unclip rectangles to work out.
 * @return Whether the box-select is active this frame.
 */
begin_box_select :: fn(
    g : ptr[mut ImGuiContext],
    scope_rect : ImRect,
    window #escaping : ptr[mut ImGuiWindow],
    box_select_id : ImGuiID,
    ms_flags : ImGuiMultiSelectFlags
) -> bool {
    bs :: &g.box_select_state
    keep_alive_id(g, box_select_id)
    if bs.id != box_select_id {
        return false
    }

    /*
     * IsStarting is set by MultiSelectItemFooter() when considering a possible box-select. We validate it here and
     * lock geometry.
     */
    bs.unclip_mode = false
    bs.request_clear = false
    if bs.is_starting && is_mouse_drag_past_threshold(g, .Left) {
        box_select_activate_drag(g, bs, window)
    }
    else if (bs.is_starting || bs.is_active) && g.io.mouse_down[0] == false {
        box_select_deactivate_drag(g, bs)
    }
    if !bs.is_active {
        return false
    }

    /*
     * Current frame absolute prev/current rectangles are used to toggle selection.
     * They are derived from positions relative to scrolling space, so "previous" rectangle is reprojected for current
     * frame coordinates.
     */
    start_pos_abs :: window_pos_rel_to_abs(window, bs.start_pos_rel)
    // Clamped already
    prev_end_pos_abs :: window_pos_rel_to_abs(window, bs.end_pos_rel)
    curr_end_pos_abs := g.io.mouse_pos
    // Box-select scrolling only happens with ScopeWindow
    if (ms_flags & ImGuiMultiSelectFlags_ScopeWindow) != 0 {
        curr_end_pos_abs = box_select_clamp_vec2(curr_end_pos_abs, scope_rect.min, scope_rect.max)
    }
    bs.box_select_rect_prev.min = linalg.minimum(start_pos_abs, prev_end_pos_abs)
    bs.box_select_rect_prev.max = linalg.maximum(start_pos_abs, prev_end_pos_abs)
    bs.box_select_rect_curr.min = linalg.minimum(start_pos_abs, curr_end_pos_abs)
    bs.box_select_rect_curr.max = linalg.maximum(start_pos_abs, curr_end_pos_abs)
    /*
     * IMGUI_DEBUG_LOG("StartPosRel (%.2f,%.2f) EndPosRel (%.2f,%.2f) -> (%.2f,%.2f)\n", bs->StartPosRel.x,
     * bs->StartPosRel.y, bs->EndPosRel.x, bs->EndPosRel.y, WindowPosAbsToRel(window, g.IO.MousePos).x,
     * WindowPosAbsToRel(window, g.IO.MousePos).y);
     */

    /*
     * Box-select 2D mode detects change of the rectangle.
     * Storing unclip rects which will be tested by widgets supporting box-select. Always update rectangles when active
     * (even if we don't use them).
     * To facilitate understanding this: enable IMGUI_DEBUG_BOXSELECT and visualize all geometry.
     */
    if (ms_flags & (ImGuiMultiSelectFlags_BoxSelect1d | ImGuiMultiSelectFlags_BoxSelect2d)) != 0 {
        // For both sides, compute the area differing between Prev and Curr rectangles.
        inverted :: ImRect.{min = f32.[FLT_MAX, FLT_MAX], max = f32.[-FLT_MAX, -FLT_MAX]}
        bs.unclip_rects[0] = inverted
        bs.unclip_rects[1] = inverted
        for side in 0..<2 {
            d_min :: if side == 0 {
                linalg.minimum(bs.box_select_rect_curr.min, bs.box_select_rect_prev.min)
            }
            else {
                linalg.minimum(bs.box_select_rect_curr.max, bs.box_select_rect_prev.max)
            }
            d_max :: if side == 0 {
                linalg.maximum(bs.box_select_rect_curr.min, bs.box_select_rect_prev.min)
            }
            else {
                linalg.maximum(bs.box_select_rect_curr.max, bs.box_select_rect_prev.max)
            }
            if d_min.x != d_max.x {
                rect_add_x(&bs.unclip_rects[0], d_min.x)
                rect_add_x(&bs.unclip_rects[0], d_max.x)
            }
            if d_min.y != d_max.y {
                rect_add_y(&bs.unclip_rects[1], d_min.y)
                rect_add_y(&bs.unclip_rects[1], d_max.y)
            }
        }

        box_select_intersection := bs.box_select_rect_prev
        rect_add_rect(&box_select_intersection, bs.box_select_rect_curr)
        if (ms_flags & ImGuiMultiSelectFlags_BoxSelect2d) != 0 {
            if bs.box_select_rect_prev.min.x != bs.box_select_rect_curr.min.x
                || bs.box_select_rect_prev.max.x != bs.box_select_rect_curr.max.x {
                rect_add_y(&bs.unclip_rects[0], box_select_intersection.min.y)
                rect_add_y(&bs.unclip_rects[0], box_select_intersection.max.y)
            }
        }
        if (ms_flags & (ImGuiMultiSelectFlags_BoxSelect1d | ImGuiMultiSelectFlags_BoxSelect2d)) != 0 {
            if bs.box_select_rect_prev.min.y != bs.box_select_rect_curr.min.y
                || bs.box_select_rect_prev.max.y != bs.box_select_rect_curr.max.y {
                rect_add_x(&bs.unclip_rects[1], box_select_intersection.min.x)
                rect_add_x(&bs.unclip_rects[1], box_select_intersection.max.x)
            }
        }

        /*
         * Merge both rectangles into one.
         * FIXME-OPT: When UnclipRect.Area() is much larger than the sum of UnclipRects[0]/[1] Areas, widgets should
         * ideally first use UnclipRect as a first coarse cull layer + the individual ones as a second validation.
         */
        bs.unclip_rect = bs.unclip_rects[0]
        rect_add_rect(&bs.unclip_rect, bs.unclip_rects[1])
        // !! Don't use Contains(ImRect)
        if !rect_is_inverted(&bs.unclip_rect)
            && (!rect_contains(window.clip_rect, bs.unclip_rect.min)
                || !rect_contains(window.clip_rect, bs.unclip_rect.max)) {
            bs.unclip_mode = true
        }
        if bs.unclip_mode {
            match g.current_table {
                case Some(table) => {
                    // Until Tables: Main code is ported
                    if TABLES_MAIN_PORTED {
                        // No need submitting both
                        table_apply_external_unclip_rect(table, &bs.unclip_rect)
                    }
                }
                case None => {}
            }
        }
    }

    /*
     * #ifdef IMGUI_DEBUG_BOXSELECT
     * //GetForegroundDrawList()->AddRect(scope_rect.Min, scope_rect.Max, IM_COL32(0, 255, 0, 200), 0.0f, 0, 4.0f);
     * //GetForegroundDrawList()->AddRect(bs->BoxSelectRectPrev.Min, bs->BoxSelectRectPrev.Max, IM_COL32(255,0,0,200),
     * 0.0f, 0, 3.0f); //GetForegroundDrawList()->AddRect(bs->BoxSelectRectCurr.Min, bs->BoxSelectRectCurr.Max,
     * IM_COL32(0,255,0,200), 0.0f, 0, 1.0f); if (ms_flags & (ImGuiMultiSelectFlags_BoxSelect1d |
     * ImGuiMultiSelectFlags_BoxSelect2d)) {
     *     for (ImRect& unclip_r : bs->UnclipRects)
     *         if (!unclip_r.IsInverted())
     *             GetForegroundDrawList()->AddRect(unclip_r.Min, unclip_r.Max, bs->UnclipMode ? IM_COL32(255, 255, 0, 200) : IM_COL32(255, 0, 0, 200), 0.0f, 0, 4.0f);
     *     GetForegroundDrawList()->AddRect(bs->UnclipRect.Min, bs->UnclipRect.Max, bs->UnclipMode ? IM_COL32(255, 255, 0, 200) : IM_COL32(255, 0, 0, 200), 0.0f, 0, 2.0f);
     * }
     * #endif
     */
    return true
}

/**
 * EndBoxSelect: draws the active box-select's rectangle, clipped to scope_rect, and scrolls the window when the mouse
 * is near or past scope_rect's edges (with ImGuiMultiSelectFlags_ScopeWindow, and not BoxSelectNoScroll).
 */
end_box_select :: fn(g : ptr[mut ImGuiContext], scope_rect : ImRect, ms_flags : ImGuiMultiSelectFlags) {
    window :: current_window_must(g)
    bs :: &g.box_select_state
    assert(bs.is_active, "an active box-select")
    bs.unclip_mode = false

    /*
     * Render selection rectangle
     * Clamp stored position according to current scrolling view
     */
    bs.end_pos_rel = window_pos_abs_to_rel(
        window,
        box_select_clamp_vec2(g.io.mouse_pos, scope_rect.min, scope_rect.max)
    )
    box_select_r :: rect_clip_with(bs.box_select_rect_curr, scope_rect)
    draw_window :: find_front_most_visible_child_window(window)
    // FIXME-MULTISELECT: Styling
    draw_list_add_rect_filled(
        draw_window.draw_list,
        box_select_r.min,
        box_select_r.max,
        get_color_u32(g, .SeparatorHovered, 0.30)
    )
    // FIXME-MULTISELECT FIXME-DPI: Styling
    draw_list_add_rect(draw_window.draw_list, box_select_r.min, box_select_r.max, get_color_u32(g, .NavCursor))

    // Scroll
    enable_scroll :: (ms_flags & ImGuiMultiSelectFlags_ScopeWindow) != 0
        && (ms_flags & ImGuiMultiSelectFlags_BoxSelectNoScroll) == 0
    if enable_scroll {
        scroll_r := scope_rect
        rect_expand(&scroll_r, -g.font_size)
        // GetForegroundDrawList()->AddRect(scroll_r.Min, scroll_r.Max, IM_COL32(0, 255, 0, 255));
        if !rect_contains(scroll_r, g.io.mouse_pos) {
            box_select_scroll_with_mouse_drag(g, bs, window, scroll_r)
        }
    }
}
