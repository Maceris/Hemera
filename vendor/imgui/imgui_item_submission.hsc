package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ITEM SUBMISSION.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_ITEM_SUBMISSION_PORTED :: true

// [SECTION] ITEM SUBMISSION

/*
 * Code not using ItemAdd() may need to call this manually otherwise ActiveId will be cleared. In IMGUI_VERSION_NUM <
 * 18717 this was called by GetID().
 */
/**
 * KeepAliveID: an item seen this frame, so it stays the active ID, or the deactivated one, rather than being cleared.
 */
keep_alive_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    if g.active_id == id {
        g.active_id_is_alive = id
    }
    if g.deactivated_item_data.id == id {
        g.deactivated_item_data.is_alive = true
    }
}

/*
 * Declare item bounding box for clipping and interaction.
 * Note that the size can be different than the one provided to ItemSize(). Typically, widgets that spread over
 * available surface declare their minimum size requirement to ItemSize() and provide a larger region to ItemAdd() which
 * is used drawing/interaction.
 * THIS IS IN THE PERFORMANCE CRITICAL PATH (UNTIL THE CLIPPING TEST AND EARLY-RETURN)
 */
/**
 * ItemAdd: an item submitted, its data made the last item's (g.last_item_data), kept alive, and offered to navigation.
 *
 * @param bb The item's rectangle, in screen coordinates, for clipping and hovering.
 * @param id The item's ID, or 0 for one that can't be interacted with.
 * @param nav_bb_arg The rectangle navigation scores it by, or null for bb.
 * @param extra_flags Item flags added to the current ones and those set for the next item.
 * @return Whether it's visible, or has to be processed anyway (active, or navigated to): false when it's clipped, and
 *     the caller needn't draw it.
 */
item_add :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    nav_bb_arg : ptr[ImRect]? = null,
    extra_flags : ImGuiItemFlags = 0
) -> bool {
    window :: current_window_must(g)

    /*
     * Set item data
     * (DisplayRect is left untouched, made valid when ImGuiItemStatusFlags_HasDisplayRect is set)
     */
    g.last_item_data.id = id
    g.last_item_data.rect = bb
    g.last_item_data.nav_rect = (nav_bb_arg or_else &bb)^
    g.last_item_data.item_flags = g.current_item_flags | g.next_item_data.item_flags_set | extra_flags
    g.last_item_data.status_flags = ImGuiItemStatusFlags_None
    /*
     * Note: we don't copy 'g.next_item_data.selection_user_data' to an hypothetical
     * g.last_item_data.selection_user_data: since the former is not cleared.
     */

    if id != 0 {
        keep_alive_id(g, id)

        /*
         * Directional navigation processing
         * Runs prior to clipping early-out
         *  (a) So that NavInitRequest can be honored, for newly opened windows to select a default widget
         *  (b) So that we can scroll up/down past clipped items. This adds a small O(N) cost to regular navigation
         *      requests unfortunately, but it is still limited to one window. It may not scale very well for windows
         *      with tens of thousands of items, but at least NavMoveRequest is only set on user interaction, aka
         *      maximum once a frame. We could early out with "if (is_clipped && !g.NavInitRequest) return false;" but
         *      then we wouldn't be able to reach unclipped widgets. This would work if user had explicit scrolling
         *      control (e.g. mapped on a stick).
         * We intentionally don't check if g.nav_window != NULL because g.nav_any_request should only be set when it is
         * non null. If we crash on a NULL g.nav_window we need to fix the bug elsewhere.
         */
        if (g.last_item_data.item_flags & ImGuiItemFlags_NoNav) == 0 {
            /*
             * FIXME-NAV: investigate changing the window tests into a simple 'if (g.NavFocusScopeId ==
             * g.CurrentFocusScopeId)' test.
             */
            window.dc.nav_layers_active_mask_next |= cast[i16](1 << cast[u32](window.dc.nav_layer_current))
            // Until KEYBOARD/GAMEPAD NAVIGATION is ported
            if IMGUI_NAVIGATION_PORTED && (g.nav_id == id || g.nav_any_request) {
                nav_window :: g.nav_window or_else compute[ptr[mut ImGuiWindow]] {
                        assert(false, "a navigation request has a window")
                        intrinsics.trap()
                    }
                if nav_window.root_window_for_nav == window.root_window_for_nav {
                    if window == nav_window
                        || ((window.child_flags | nav_window.child_flags) & ImGuiChildFlags_NavFlattened) != 0 {
                        nav_process_item(g)
                    }
                }
            }
        }

        if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasShortcut) != 0 {
            item_handle_shortcut(g, id)
        }
    }

    // Lightweight clear of SetNextItemXXX data.
    g.next_item_data.has_flags = ImGuiNextItemDataFlags_None
    g.next_item_data.item_flags_set = ImGuiItemFlags_None

    if id != 0 {
        imgui_test_engine_item_add(g, id, g.last_item_data.nav_rect, &g.last_item_data)
    }

    /*
     * Clipping test
     * (this is an inline copy of IsClippedEx() so we can reuse the is_rect_visible value, otherwise we'd do 'if
     * (IsClippedEx(bb, id)) return false') g.nav_activate_id is not necessarily == g.nav_id, in the case of remote
     * activation (e.g. shortcuts)
     */
    is_rect_visible :: rect_overlaps(bb, window.clip_rect)
    if !is_rect_visible {
        if id == 0
            || (id != g.active_id && id != g.active_id_previous_frame && id != g.nav_id && id != g.nav_activate_id) {
            if !g.item_unclip_by_log {
                return false
            }
        }
    }

    // [DEBUG]
    if id != 0 {
        if id == g.debug_locate_id {
            debug_locate_item_resolve_with_last_item(g)
        }

        /*
         * [DEBUG] People keep stumbling on this problem and using "" as identifier in the root of a window instead of
         * "##something". Empty identifier are valid and useful in a small amount of cases, but 99.9% of the time you
         * want
         * to use "##something". READ THE FAQ: https://dearimgui.com/faq
         */
        assert(
            id != window.id,
            "Cannot have an empty ID at the root of a window. If you need an empty label, use ## and read the FAQ about how the ID Stack works!"
        )

        /*
         * [DEBUG] Highlight all conflicts WITHOUT needing to hover. THIS WILL SLOW DOWN DEAR IMGUI. DON'T KEEP
         * ACTIVATED. This will only work for items submitted with ItemAdd(). Some very rare/odd/unrecommended code
         * patterns are calling ButtonBehavior() without ItemAdd().
         */
        // Upstream highlights them under IMGUI_DEBUG_HIGHLIGHT_ALL_ID_CONFLICTS, a build option, which isn't ported.
    }

    if id != 0 && g.deactivated_item_data.id == id {
        g.deactivated_item_data.elapse_frame = g.frame_count
    }

    /*
     * We need to calculate this now to take account of the current clipping rectangle (as items like Selectable may
     * change them)
     */
    if is_rect_visible {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_Visible
    }
    if is_mouse_hovering_rect(g, bb.min, bb.max) {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredRect
    }
    return true
}
