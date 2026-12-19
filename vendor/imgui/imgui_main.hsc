package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import fonts from "std:fonts"
import linear_algebra as linalg from "std:linear_algebra"
import slices from "std:slices"
import strings from "std:strings"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MAIN CODE (most of the code! lots of stuff, needs tidying up!)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_MAIN_PORTED :: false

// [SECTION] MAIN CODE (most of the code! lots of stuff, needs tidying up!)

/**
 * ImGuiWindow's constructor: a window by its name, its ID the name's hash, and its own draw list.
 *
 * @param name Copied.
 * @return A window from the heap, which free_window frees.
 */
make_window :: fn(g : ptr[mut ImGuiContext], name : string) -> ptr[mut ImGuiWindow] {
    window :: new(ImGuiWindow)
    window.ctx = g.io.ctx
    window.name = im_strdup(g, name)
    window.name_buf_len = cast[i32](window.name.count)
    window.id = im_hash_str(name, 0)
    array_add(&window.id_stack, window.id)
    window.move_id = window_get_id(g, window, "#MOVE")
    window.tab_id = window_get_id(g, window, "#TAB")
    window.draw_list = &window.draw_list_inst
    window.draw_list.owner_name = window_name(window)
    draw_list_set_draw_list_shared_data(window.draw_list, g.draw_list_shared_data)
    return window
}

/** ImGuiWindow's destructor: what the window holds and the window itself freed. */
free_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    assert(window.draw_list == &window.draw_list_inst, "ImGui: a window freed while its draw list is its parent's")
    free_draw_list(&window.draw_list_inst)
    runtime.free_array(window.name)
    runtime.array_free(&window.id_stack)
    runtime.array_free(&window.dc.child_windows)
    runtime.array_free(&window.dc.item_width_stack)
    runtime.array_free(&window.dc.text_wrap_pos_stack)
    // ColumnsStorage.clear_destruct(): each one's columns and splitter, then the array
    for &columns in window.columns_storage {
        runtime.array_free(&columns.columns)
        draw_list_splitter_clear_free_memory(&columns.splitter)
    }
    runtime.array_free(&window.columns_storage)
    storage_clear(g, &window.state_storage)
    free(window)
}

/**
 * The window an optional holds, where upstream's code trusts it's set (a parent window, a root window): its being
 * null is a fault in the caller.
 */
window_must :: fn(window : ptr[mut ImGuiWindow]?) -> ptr[mut ImGuiWindow] {
    return window or_else compute[ptr[mut ImGuiWindow]] {
            assert(false, "ImGui: a window that has to be set isn't")
            intrinsics.trap()
        }
}

/**
 * A window's viewport, which upstream's code trusts is set from its first Begin on ("always set in Begin"): its being
 * null is a fault in the caller.
 */
window_must_viewport :: fn(window : ptr[ImGuiWindow]) -> ptr[mut ImGuiViewportP] {
    return window.viewport or_else compute[ptr[mut ImGuiViewportP]] {
            assert(false, "ImGui: a window without a viewport, before its first Begin")
            intrinsics.trap()
        }
}

/** SetCurrentWindow: the window items go into, null for none; its font size and the stacks it checks set. */
set_current_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]?) {
    g.current_window = window
    g.stack_sizes_in_begin_for_current_window = null
    g.current_table = null
    match window {
        case Some(it) => {
            // Bounds: a current window is on the window stack, which the checks can't see
            count :: g.current_window_stack.count
            if count == 0 {
                intrinsics.trap()
            }
            g.stack_sizes_in_begin_for_current_window = &g.current_window_stack[count - 1].stack_sizes_in_begin
            if it.dc.current_table_idx != -1 {
                g.current_table = pool_get_by_index(&g.tables, it.dc.current_table_idx)
            }
            if (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0 {
                // == SetPixelDensity()
                g.current_pixel_density = window_must_viewport(it).framebuffer_scale.x
                assert(g.current_pixel_density != 0, "ImGui: a viewport with no framebuffer scale")
            }
            backup_skip_items :: it.skip_items
            it.skip_items = false
            update_current_font_size(g, 0)

            it.skip_items = backup_skip_items
            // Until KEYBOARD/GAMEPAD NAVIGATION is ported
            if IMGUI_NAVIGATION_PORTED {
                nav_update_current_window_is_scroll_pushable_x(g)
            }
        }
        case None => {}
    }
}

/** GcCompactTransientMiscBuffers: the context's scratch arrays given back, when io asks to compact everything. */
gc_compact_transient_misc_buffers :: fn(g : ptr[mut ImGuiContext]) {
    runtime.array_free(&g.item_flags_stack)
    runtime.array_free(&g.group_stack)
    text_index_clear(g, &g.input_text_line_index)
    g.multi_select_temp_data_stacked = 0
    runtime.array_free(&g.multi_select_temp_data)
    // Until TABLES' garbage collection is ported
    if TABLES_GARBAGE_COLLECTION_PORTED {
        table_gc_compact_settings(g)
    }
    for atlas in g.font_atlases {
        font_atlas_compact_cache(atlas)
    }
}

/*
 * Free up/compact internal window buffers, we can use this when a window becomes unused.
 * Not freed:
 * - ImGuiWindow, ImGuiWindowSettings, Name, StateStorage, ColumnsStorage (may hold useful data)
 * This should have no noticeable visual effect. When the window reappear however, expect new allocation/buffer
 * growth/copy cost. FIXME: Consider exposing of elaborating GC policy, e.g. being able to trim excessive ImDrawList
 * gaps. (#9303)
 */
gc_compact_transient_window_buffers :: fn(window : ptr[mut ImGuiWindow]) {
    window.memory_compacted = true
    dl :: window.draw_list
    window.memory_draw_list_idx_capacity = min(
        cast[i32](cast[f32](dl.idx_buffer.count) * 1.05),
        cast[i32](dl.idx_buffer.capacity)
    )
    window.memory_draw_list_vtx_capacity = min(
        cast[i32](cast[f32](dl.vtx_buffer.count) * 1.05),
        cast[i32](dl.vtx_buffer.capacity)
    )
    runtime.array_free(&window.id_stack)
    draw_list_clear_free_memory(dl)
    runtime.array_free(&window.dc.child_windows)
    runtime.array_free(&window.dc.item_width_stack)
    runtime.array_free(&window.dc.text_wrap_pos_stack)
}

/** GcAwakeTransientWindowBuffers: a compacted window's draw list given back the room it had. */
gc_awake_transient_window_buffers :: fn(window : ptr[mut ImGuiWindow]) {
    /*
     * We stored capacity of the ImDrawList buffer to reduce growth-caused allocation/copy when awakening.
     * The other buffers tends to amortize much faster.
     */
    window.memory_compacted = false
    runtime.array_reserve(&window.draw_list.idx_buffer, cast[usize](window.memory_draw_list_idx_capacity))
    runtime.array_reserve(&window.draw_list.vtx_buffer, cast[usize](window.memory_draw_list_vtx_capacity))
    window.memory_draw_list_idx_capacity = 0
    window.memory_draw_list_vtx_capacity = 0
}

/**
 * SetActiveID: the item that has the mouse or keyboard, the one before it let go.
 *
 * @param id The item's ID; 0 for none.
 * @param window The window it's in; null with no item.
 */
set_active_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, window #escaping : ptr[mut ImGuiWindow]?) {
    // Clear previous active id
    if g.active_id != 0 {
        // Store deactivate data
        deactivated_data :: &g.io.ctx.deactivated_item_data
        deactivated_data.id = g.active_id
        // FIXME: OK to use LastItemData?
        deactivated_data.elapse_frame = if g.last_item_data.id == g.active_id {
            g.frame_count
        }
        else {
            g.frame_count + 1
        }
        deactivated_data.has_been_edited_before = g.active_id_has_been_edited_before
        deactivated_data.is_alive = g.active_id_is_alive == g.active_id

        /*
         * This could be written in a more general way (e.g associate a hook to ActiveId),
         * but since this is currently quite an exception we'll leave it as is.
         * One common scenario leading to this is: pressing Key ->NavMoveRequestApplyResult() -> ClearActiveID()
         */
        if g.input_text_state.id == g.active_id {
            // Until WIDGETS' InputText is ported
            if WIDGETS_INPUT_TEXT_PORTED {
                input_text_deactivate_hook(g, g.active_id)
            }
        }

        /*
         * While most behaved code would make an effort to not steal active id during window move/drag operations,
         * we at least need to be resilient to it. Canceling the move is rather aggressive and users of 'master' branch
         * may prefer the weird ill-defined half working situation ('docking' did assert), so may need to rework that.
         */
        match g.moving_window {
            case Some(moving_window) => {
                if g.active_id == moving_window.move_id {
                    // IMGUI_DEBUG_LOG_ACTIVEID("SetActiveID() cancel MovingWindow\n");
                    stop_mouse_moving_window(g)
                }
            }
            case None => {}
        }
    }

    // Set active id
    g.active_id_is_just_activated = g.active_id != id
    if g.active_id_is_just_activated {
        /*
         * IMGUI_DEBUG_LOG_ACTIVEID("SetActiveID() 0x%08X in \"%s\"%*s(previously 0x%08X in \"%s\")\n", id, window ?
         * window->Name : "", ImMax(0, 20 - (int)(window ? strlen(window->Name) : 0)), "", g.ActiveId, g.ActiveIdWindow
         * ? g.ActiveIdWindow->Name : "");
         */
        g.active_id_timer = 0
        g.active_id_has_been_pressed_before = false
        g.active_id_has_been_edited_before = false
        g.active_id_mouse_button = -1
        if id != 0 {
            g.last_active_id = id
            g.last_active_id_timer = 0
        }
    }
    g.active_id = id
    g.active_id_allow_overlap = false
    g.active_id_no_clear_on_focus_loss = false
    g.active_id_window = window
    g.active_id_has_been_edited_this_frame = false
    g.active_id_from_shortcut = false
    g.active_id_disabled_id = 0
    if id != 0 {
        g.active_id_is_alive = id
        g.active_id_source = if g.nav_activate_id == id || g.nav_just_moved_to_id == id {
            g.nav_input_source
        }
        else {
            ImGuiInputSource.Mouse
        }
        assert(g.active_id_source != .None, "ImGui: an active ID with no input source")
    }

    /*
     * Clear declaration of inputs claimed by the widget
     * (Please note that this is WIP and not all keys/inputs are thoroughly declared by all widgets yet)
     */
    g.active_id_using_nav_dir_mask = 0x00
    g.active_id_using_all_keyboard_keys = false
}

/** ClearActiveID: no item has the mouse or keyboard. */
clear_active_id :: fn(g : ptr[mut ImGuiContext]) {
    // g.ActiveId = 0;
    set_active_id(g, 0, null)
}

/** SetHoveredID: the hovered item's ID this frame, its hover timers restarted when it wasn't hovered last frame. */
set_hovered_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    g.hovered_id = id
    g.hovered_id_allow_overlap = false
    if id != 0 && g.hovered_id_previous_frame != id {
        g.hovered_id_timer = 0
        g.hovered_id_not_active_timer = 0
    }
}

/** GetHoveredID: the hovered item's ID, this frame's or else last frame's; 0 for none. */
get_hovered_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    return if g.hovered_id != 0 { g.hovered_id } else { g.hovered_id_previous_frame }
}

/** MarkItemEdited: the last item (of this ID) changed its value, for IsItemEdited and IsItemDeactivatedAfterEdit. */
mark_item_edited :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    /*
     * This marking is to be able to provide info for IsItemDeactivatedAfterEdit().
     * ActiveId might have been released by the time we call this (as in the typical press/release button behavior) but
     * still need to fill the data.
     */

    /*
     * IM_ASSERT(g.LastItemData.ID == id); // Failing cases include: "widgets_inputtext_scrolling",
     * "widgets_inputtext_multiline_status", "widgets_selectable_input" = case of e.g TempInputText() overlayed manually
     * with different ID (#2718)
     */
    g.last_item_data.status_flags |= ImGuiItemStatusFlags_EditedInternal
    if (g.last_item_data.item_flags & ImGuiItemFlags_NoMarkEdited) != 0 {
        return void
    }
    g.last_item_data.status_flags |= ImGuiItemStatusFlags_Edited

    if g.active_id == id || g.active_id == 0 {
        // FIXME: Can't we fully rely on LastItemData yet?
        g.any_id_has_been_edited_this_frame = true
        g.active_id_has_been_edited_this_frame = true
        g.active_id_has_been_edited_before = true
    }
    if g.deactivated_item_data.id == id {
        g.deactivated_item_data.has_been_edited_before = true
    }

    /*
     * We accept a MarkItemEdited() on drag and drop targets (see
     * https://github.com/ocornut/imgui/issues/1875#issuecomment-978243343) We accept 'ActiveIdPreviousFrame == id' for
     * InputText() returning an edit after it has been taken ActiveId away (#4714) FIXME: This assert is getting a bit
     * meaningless over time. It helped detect some unusual use cases but eventually it is becoming an unnecessary
     * restriction.
     */
    assert(
        g.drag_drop_active
            || g.active_id == id
            || g.active_id == 0
            || g.deactivated_item_data.id == id
            || g.active_id_previous_frame == id
            || g.nav_just_moved_to_id != 0
            || (g.current_multi_select != null && g.box_select_state.is_active),
        "an item marked edited is the active one, or was"
    )
}

/**
 * IsWindowContentHoverable: whether a window's contents can be hovered: not when a modal, or a popup (unless the flags
 * allow it), is open above it, nor when the mouse is over another viewport.
 */
is_window_content_hoverable :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    flags : ImGuiHoveredFlags = ImGuiHoveredFlags_None
) -> bool {
    /*
     * An active popup disable hovering on other windows (apart from its own children)
     * FIXME-OPT: This could be cached/stored within the window.
     */
    focused_root_window_or_null :: match g.nav_window {
        case Some(nav_window) => nav_window.root_window_dock_tree
        case None => null
    }
    match focused_root_window_or_null {
        case Some(focused_root_window) => {
            if focused_root_window.was_active && focused_root_window != window.root_window_dock_tree {
                /*
                 * For the purpose of those flags we differentiate "standard popup" from "modal popup"
                 * NB: The 'else' is important because Modal windows are also Popups.
                 */
                want_inhibit := false
                if (focused_root_window.flags & ImGuiWindowFlags_Modal) != 0 {
                    want_inhibit = true
                }
                else if (focused_root_window.flags & ImGuiWindowFlags_Popup) != 0
                    && (flags & ImGuiHoveredFlags_AllowWhenBlockedByPopup) == 0 {
                    want_inhibit = true
                }

                // Inhibit hover unless the window is within the stack of our modal/popup
                if want_inhibit {
                    if !is_window_within_begin_stack_of(window.root_window or_else window, focused_root_window) {
                        return false
                    }
                }
            }
        }
        case None => {}
    }

    // Filter by viewport
    if window.viewport != g.mouse_viewport {
        moving_root_window :: match g.moving_window {
            case Some(moving_window) => moving_window.root_window_dock_tree
            case None => null
        }
        if g.moving_window == null || window.root_window_dock_tree != moving_root_window {
            return false
        }
    }

    return true
}

/** CalcDelayFromHoveredFlags: the hover delay the flags ask for, the style's, in seconds; 0 for none. */
calc_delay_from_hovered_flags :: fn(g : ptr[mut ImGuiContext], flags : ImGuiHoveredFlags) -> f32 {
    if (flags & ImGuiHoveredFlags_DelayNormal) != 0 {
        return g.style.hover_delay_normal
    }
    if (flags & ImGuiHoveredFlags_DelayShort) != 0 {
        return g.style.hover_delay_short
    }
    return 0
}

/** ApplyHoverFlagsForTooltip: a tooltip's hover flags, the style's shared ones under the caller's, whose delay wins. */
apply_hover_flags_for_tooltip :: fn(
    user_flags : ImGuiHoveredFlags,
    shared_flags_in : ImGuiHoveredFlags
) -> ImGuiHoveredFlags {
    // Allow instance flags to override shared flags
    shared_flags := shared_flags_in
    if (user_flags & (ImGuiHoveredFlags_DelayNone | ImGuiHoveredFlags_DelayShort | ImGuiHoveredFlags_DelayNormal))
        != 0 {
        shared_flags &= ~(ImGuiHoveredFlags_DelayNone | ImGuiHoveredFlags_DelayShort | ImGuiHoveredFlags_DelayNormal)
    }
    return user_flags | shared_flags
}

/*
 * This is roughly matching the behavior of internal-facing ItemHoverable()
 * - we allow hovering to be true when ActiveId==window->MoveID, so that clicking on non-interactive items such as a
 *   Text() item still returns true with IsItemHovered()
 * - this should work even for non-interactive items that have no ID, so we cannot use LastItemId
 */
/**
 * IsItemHovered: whether the last item is hovered by the mouse (or focused by navigation, when that's in use), and
 * nothing the flags don't allow is in the way.
 *
 * @param flags_in ImGuiHoveredFlags_AllowedMaskForIsItemHovered's flags only; others are an error (ErrorLog).
 */
is_item_hovered :: fn(g : ptr[mut ImGuiContext], flags_in : ImGuiHoveredFlags = ImGuiHoveredFlags_None) -> bool {
    window :: current_window_must(g)
    flags := flags_in
    _ = im_assert_user_error(
        g,
        (flags & ~ImGuiHoveredFlags_AllowedMaskForIsItemHovered) == 0,
        "Invalid flags for IsItemHovered()!"
    )

    if g.nav_highlight_item_under_nav && g.nav_cursor_visible && (flags & ImGuiHoveredFlags_NoNavOverride) == 0 {
        if !is_item_focused(g) {
            return false
        }
        if (g.last_item_data.item_flags & ImGuiItemFlags_Disabled) != 0
            && (flags & ImGuiHoveredFlags_AllowWhenDisabled) == 0 {
            return false
        }

        if (flags & ImGuiHoveredFlags_ForTooltip) != 0 {
            flags = apply_hover_flags_for_tooltip(flags, g.style.hover_flags_for_tooltip_nav)
        }
    }
    else {
        // Test for bounding box overlap, as updated as ItemAdd()
        status_flags :: g.last_item_data.status_flags
        if (status_flags & ImGuiItemStatusFlags_HoveredRect) == 0 {
            return false
        }

        if (flags & ImGuiHoveredFlags_ForTooltip) != 0 {
            flags = apply_hover_flags_for_tooltip(flags, g.style.hover_flags_for_tooltip_mouse)
        }

        /*
         * Done with rectangle culling so we can perform heavier checks now
         * Test if we are hovering the right window (our window could be behind another window)
         * [2021/03/02] Reworked / reverted the revert, finally. Note we want e.g. BeginGroup/ItemAdd/EndGroup to work
         * as well. (#3851) [2017/10/16] Reverted commit 344d48be3 and testing RootWindow instead. I believe it is
         * correct to NOT test for RootWindow but this leaves us unable to use IsItemHovered() after EndChild() itself.
         * Until a solution is found I believe reverting to the test from 2017/09/27 is safe since this was the test
         * that has been running for a long while.
         */
        if g.hovered_window != window && (status_flags & ImGuiItemStatusFlags_HoveredWindow) == 0 {
            if (flags & ImGuiHoveredFlags_AllowWhenOverlappedByWindow) == 0 {
                return false
            }
        }

        // Test if another item is active (e.g. being dragged)
        id :: g.last_item_data.id
        if (flags & ImGuiHoveredFlags_AllowWhenBlockedByActiveItem) == 0 {
            if g.active_id != 0 && g.active_id != id && !g.active_id_allow_overlap && !g.active_id_from_shortcut {
                /*
                 * When ActiveId == MoveId it means that either:
                 * - (1) user clicked on void _or_ an item with no id, which triggers moving window (ActiveId is set
                 *   even when window has _NoMove flag)
                 *   - the (id == 0) test handles it, however, IsItemHovered() will leak between id==0 items (mostly
                 *     visible when using _NoMove). // FIXME: May be fixed.
                 * - (2) user clicked a disabled item. UpdateMouseMovingWindowEndFrame() uses ActiveId == MoveId to
                 *   avoid interference with item logic + sets ActiveIdDisabledId.
                 */
                cancel_is_hovered := true
                if g.active_id == window.move_id && (id == 0 || g.active_id_disabled_id == id) {
                    cancel_is_hovered = false
                }
                // When ActiveId == TabId it means user clicked docking tab for the window.
                if g.active_id == window.tab_id {
                    cancel_is_hovered = false
                }
                if cancel_is_hovered {
                    return false
                }
            }
        }

        /*
         * Test if interactions on this window are blocked by an active popup or modal.
         * The ImGuiHoveredFlags_AllowWhenBlockedByPopup flag will be tested here.
         */
        if !is_window_content_hoverable(g, window, flags)
            && (g.last_item_data.item_flags & ImGuiItemFlags_NoWindowHoverableCheck) == 0 {
            return false
        }

        // Test if the item is disabled
        if (g.last_item_data.item_flags & ImGuiItemFlags_Disabled) != 0
            && (flags & ImGuiHoveredFlags_AllowWhenDisabled) == 0 {
            return false
        }

        /*
         * Special handling for calling after Begin() which represent the title bar or tab.
         * When the window is skipped/collapsed (SkipItems==true) that last item (always ->MoveId submitted by Begin)
         * will never be overwritten so we need to detect the case.
         */
        if id == window.move_id && window.write_accessed {
            return false
        }

        // Test if using AllowOverlap and overlapped
        if (g.last_item_data.item_flags & ImGuiItemFlags_AllowOverlap) != 0 && id != 0 {
            if (flags & ImGuiHoveredFlags_AllowWhenOverlappedByItem) == 0 {
                if g.hovered_id_previous_frame != g.last_item_data.id {
                    return false
                }
            }
        }
    }

    /*
     * Handle hover delay
     * (some ideas: https://www.nngroup.com/articles/timing-exposing-content)
     */
    delay :: calc_delay_from_hovered_flags(g, flags)
    if delay > 0 || (flags & ImGuiHoveredFlags_Stationary) != 0 {
        hover_delay_id :: if g.last_item_data.id != 0 {
            g.last_item_data.id
        }
        else {
            window_get_id_from_pos(window, g.last_item_data.rect.min)
        }
        if (flags & ImGuiHoveredFlags_NoSharedDelay) != 0 && g.hover_item_delay_id_previous_frame != hover_delay_id {
            g.hover_item_delay_timer = 0
        }
        g.hover_item_delay_id = hover_delay_id

        /*
         * When changing hovered item we requires a bit of stationary delay before activating hover timer,
         * but once unlocked on a given item we also moving.
         */
        /*
         * if (g.HoverDelayTimer >= delay && (g.HoverDelayTimer - g.IO.DeltaTime < delay || g.MouseStationaryTimer -
         * g.IO.DeltaTime < g.Style.HoverStationaryDelay)) { IMGUI_DEBUG_LOG("HoverDelayTimer = %f/%f,
         * MouseStationaryTimer = %f\n", g.HoverDelayTimer, delay, g.MouseStationaryTimer); }
         */
        if (flags & ImGuiHoveredFlags_Stationary) != 0 && g.hover_item_unlocked_stationary_id != hover_delay_id {
            return false
        }

        if g.hover_item_delay_timer < delay {
            return false
        }
    }

    return true
}

/*
 * Internal facing ItemHoverable() used when submitting widgets. THIS IS A SUBMISSION NOT A HOVER CHECK.
 * Returns whether the item was hovered, logic differs slightly from IsItemHovered().
 * (this does not rely on LastItemData it can be called from a ButtonBehavior() call not following an ItemAdd() call)
 * FIXME-LEGACY: the 'ImGuiItemFlags item_flags' parameter was added on 2023-06-28.
 * If you used this in your legacy/custom widgets code:
 * - Commonly: if your ItemHoverable() call comes after an ItemAdd() call: pass 'item_flags = g.LastItemData.ItemFlags'.
 * - Rare: otherwise you may pass 'item_flags = 0' (ImGuiItemFlags_None) unless you want to benefit from special
 *   behavior handled by ItemHoverable.
 */
/**
 * ItemHoverable: whether the mouse is over an item in the hovered window and nothing else has it; sets the hovered ID
 * (SetHoveredID) when so, even for a disabled item, which then gives false.
 *
 * @param id The item's ID; 0 tests the hover without setting it.
 * @param item_flags The item's flags, g.last_item_data.item_flags after an ItemAdd.
 */
item_hoverable :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID, item_flags : ImGuiItemFlags) -> bool {
    window :: current_window_must(g)

    /*
     * Detect ID conflicts
     * (this is specifically done here by comparing on hover because it allows us a detection of duplicates that is
     * algorithmically extra cheap, 1 u32 compare per item. No O(log N) lookup whatsoever)
     */
    if id != 0 && g.hovered_id_previous_frame == id && (item_flags & ImGuiItemFlags_AllowDuplicateId) == 0 {
        g.hovered_id_previous_frame_item_count += 1
        if g.debug_draw_id_conflicts_id == id {
            draw_list_add_rect(
                window.draw_list,
                bb.min - f32.[1, 1],
                bb.max + f32.[1, 1],
                im_col32(255, 0, 0, 255),
                0,
                2
            )
        }
    }

    if g.hovered_window != window {
        return false
    }
    if !is_mouse_hovering_rect(g, bb.min, bb.max) {
        return false
    }

    if g.hovered_id != 0 && g.hovered_id != id && !g.hovered_id_allow_overlap {
        return false
    }
    if g.active_id != 0 && g.active_id != id && !g.active_id_allow_overlap {
        if !g.active_id_from_shortcut {
            return false
        }
    }

    // We are done with rectangle culling so we can perform heavier checks now.
    if (item_flags & ImGuiItemFlags_NoWindowHoverableCheck) == 0
        && !is_window_content_hoverable(g, window, ImGuiHoveredFlags_None) {
        g.hovered_id_is_disabled = true
        return false
    }

    /*
     * We exceptionally allow this function to be called with id==0 to allow using it for easy high-level
     * hover test in widgets code. We could also decide to split this function is two.
     */
    if id != 0 {
        // Drag source doesn't report as hovered
        if g.drag_drop_active
            && g.drag_drop_payload.source_id == id
            && (g.drag_drop_source_flags & ImGuiDragDropFlags_SourceNoDisableHover) == 0 {
            return false
        }

        set_hovered_id(g, id)

        /*
         * AllowOverlap mode (rarely used) requires previous frame HoveredId to be null or to match.
         * This allows using patterns where a later submitted widget overlaps a previous one. Generally perceived as a
         * front-to-back hit-test.
         */
        if (item_flags & ImGuiItemFlags_AllowOverlap) != 0 {
            g.hovered_id_allow_overlap = true
            if g.hovered_id_previous_frame != id {
                return false
            }
        }

        /*
         * Display shortcut (only works with mouse)
         * (ImGuiItemStatusFlags_HasShortcut in LastItemData denotes we want a tooltip)
         */
        if id == g.last_item_data.id
            && (g.last_item_data.status_flags & ImGuiItemStatusFlags_HasShortcut) != 0
            && g.active_id != id {
            if is_item_hovered(g, ImGuiHoveredFlags_ForTooltip | ImGuiHoveredFlags_DelayNormal) {
                set_tooltip(g, "%", get_key_chord_name(g, g.last_item_data.shortcut))
            }
        }
    }

    // When disabled we'll return false but still set HoveredId
    if (item_flags & ImGuiItemFlags_Disabled) != 0 {
        // Release active id if turning disabled
        if g.active_id == id && id != 0 {
            clear_active_id(g)
        }
        g.hovered_id_is_disabled = true
        return false
    }

    if id != 0 {
        /*
         * [DEBUG] Item Picker tool!
         * We perform the check here because reaching is path is rare (1~ time a frame),
         * making the cost of this tool near-zero! We could get better call-stack and support picking non-hovered
         * items if we performed the test in ItemAdd(), but that would incur a bigger runtime cost.
         */
        if g.debug_item_picker_active && g.hovered_id_previous_frame == id {
            draw_list_add_rect(get_foreground_draw_list_window(g, window), bb.min, bb.max, im_col32(255, 255, 0, 255))
        }
        if g.debug_item_picker_break_id == id {
            // Upstream breaks into the debugger (IM_DEBUG_BREAK) and goes on; Hemera has no such break, so this traps
            intrinsics.trap()
        }
    }

    if g.nav_highlight_item_under_nav && (item_flags & ImGuiItemFlags_NoNavDisableMouseHover) == 0 {
        return false
    }

    return true
}

/*
 * FIXME: This is inlined/duplicated in ItemAdd()
 * FIXME: The id != 0 path is not used by our codebase, may get rid of it?
 */
/**
 * IsClippedEx: whether an item's rectangle is outside the current window's clip rectangle, and needn't be processed.
 */
is_clipped_ex :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    window :: current_window_must(g)
    if !rect_overlaps(bb, window.clip_rect) {
        if id == 0
            || (id != g.active_id && id != g.active_id_previous_frame && id != g.nav_id && id != g.nav_activate_id) {
            if !g.item_unclip_by_log {
                return true
            }
        }
    }
    return false
}

/*
 * This is also inlined in ItemAdd()
 * Note: if ImGuiItemStatusFlags_HasDisplayRect is set, user needs to set g.LastItemData.DisplayRect.
 */
/** SetLastItemData: the last item's data set, for code that submits an item without ItemAdd. */
set_last_item_data :: fn(
    g : ptr[mut ImGuiContext],
    item_id : ImGuiID,
    item_flags : ImGuiItemFlags,
    status_flags : ImGuiItemStatusFlags,
    item_rect : ImRect
) {
    g.last_item_data.id = item_id
    g.last_item_data.item_flags = item_flags
    g.last_item_data.status_flags = status_flags
    g.last_item_data.rect = item_rect
    g.last_item_data.nav_rect = item_rect
}

/** SetLastItemDataForWindow: the last item made a window's title bar (or its dock tab), as Begin leaves it. */
set_last_item_data_for_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], rect : ImRect) {
    if window.dock_is_active {
        set_last_item_data(
            g,
            window.move_id,
            g.current_item_flags,
            window.dc.dock_tab_item_status_flags,
            window.dc.dock_tab_item_rect
        )
    }
    else {
        set_last_item_data(g, window.move_id, g.current_item_flags, window.dc.window_item_status_flags, rect)
    }
}

/** SetLastItemDataForChildWindowItem: the last item made a child window, as EndChild leaves it in its parent. */
set_last_item_data_for_child_window_item :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    rect : ImRect
) {
    set_last_item_data(g, window.child_id, g.current_item_flags, window.dc.child_item_status_flags, rect)
}

/**
 * CalcWrapWidthForPos: how wide text starting at a position can be before it wraps, at least 1 pixel.
 *
 * @param wrap_pos_x_in Where it wraps, in pixels from the window's left (scrolled); 0 for the work rectangle's right
 *     edge; below 0 for no wrapping, which gives 0.
 */
calc_wrap_width_for_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, wrap_pos_x_in : f32) -> f32 {
    if wrap_pos_x_in < 0 {
        return 0
    }

    window :: current_window_must(g)
    wrap_pos_x := wrap_pos_x_in
    if wrap_pos_x == 0 {
        /*
         * We could decide to setup a default wrapping max point for auto-resizing windows,
         * or have auto-wrap (with unspecified wrapping pos) behave as a ContentSize extending function?
         * if (window->Hidden && (window->Flags & ImGuiWindowFlags_AlwaysAutoResize))
         *     wrap_pos_x = ImMax(window->WorkRect.Min.x + g.FontSize * 10.0f, window->WorkRect.Max.x);
         * else
         */
        wrap_pos_x = window.work_rect.max.x
    }
    else if wrap_pos_x > 0 {
        wrap_pos_x += window.pos.x - window.scroll.x // wrap_pos_x is provided is window local space
    }

    return max(wrap_pos_x - pos.x, cast[f32](1))
}

/*
 * IM_ALLOC() == ImGui::MemAlloc()
 * Upstream: MemAlloc and MemFree go through SetAllocatorFunctions' allocator, counted for the metrics window. The
 * port allocates with new and free, from Hemera's context allocator, so they aren't ported.
 */
mem_alloc :: fn(g : ptr[mut ImGuiContext], size : usize) -> rawptr {
    not_ported("MemAlloc isn't ported: allocations come from Hemera's context allocator")
}

// IM_FREE() == ImGui::MemFree()
mem_free :: fn(g : ptr[mut ImGuiContext], ptr : rawptr) {
    not_ported("MemFree isn't ported: allocations come from Hemera's context allocator")
}

/** DemoMarker: the demo's section a piece of its code is in, told to g.demo_marker_callback when there's one. */
demo_marker :: fn(g : ptr[mut ImGuiContext], file : string, line : i32, section : string) {
    match g.demo_marker_callback {
        case Some(demo_marker_callback) => {
            demo_marker_callback(file, line, section)
        }
        case None => {}
    }
}

/*
 * We record the number of allocation in recent frames, as a way to audit/sanitize our guiding principles of "no
 * allocations on idle/repeating frames"
 */
/**
 * DebugAllocHook: an allocation or a free counted, for the frame it's in.
 *
 * @param ptr Unused, as upstream's.
 * @param size The bytes allocated; ~0 (all bits set, upstream's (size_t)-1) for a free.
 */
debug_alloc_hook :: fn(info : ptr[mut ImGuiDebugAllocInfo], frame_count : i32, ptr : rawptr, size : usize) {
    idx := cast[usize](info.last_entries_idx)
    // Bounds: last_entries_idx only ever holds an index into last_entries_buf, which the checks can't see
    if idx >= info.last_entries_buf.count {
        idx = 0
    }
    if info.last_entries_buf[idx].frame_count != frame_count {
        // (LastEntriesIdx + 1) % IM_COUNTOF(LastEntriesBuf)
        idx += 1
        if idx >= info.last_entries_buf.count {
            idx = 0
        }
        info.last_entries_idx = cast[i16](idx)
        info.last_entries_buf[idx].frame_count = frame_count
        info.last_entries_buf[idx].alloc_count = 0
        info.last_entries_buf[idx].free_count = 0
    }
    entry :: &info.last_entries_buf[idx]

    if size != ~cast[usize](0) {
        // printf("[%05d] MemAlloc(%d) -> 0x%p\n", frame_count, (int)size, ptr);
        entry.alloc_count += 1
        info.total_alloc_count += 1
    }
    else {
        // printf("[%05d] MemFree(0x%p)\n", frame_count, ptr);
        entry.free_count += 1
        info.total_free_count += 1
    }
}

// A conformant backend should return NULL on failure (e.g. clipboard data is not text).
/** GetClipboardText: the platform's clipboard's text; "" when it has none or there's no platform handler. */
get_clipboard_text :: fn(g : ptr[mut ImGuiContext]) -> string {
    match g.platform_io.platform_get_clipboard_text_fn {
        case Some(get_clipboard_text_fn) => {
            return get_clipboard_text_fn(g)
        }
        case None => {
            return ""
        }
    }
}

/** SetClipboardText: text given to the platform's clipboard, when there's a platform handler. */
set_clipboard_text :: fn(g : ptr[mut ImGuiContext], text : string) {
    match g.platform_io.platform_set_clipboard_text_fn {
        case Some(set_clipboard_text_fn) => {
            set_clipboard_text_fn(g, text)
        }
        case None => {}
    }
}

/** GetVersion: upstream's version this is a port of, as "1.93.2 WIP". */
get_version :: fn() -> string {
    return DEAR_IMGUI_VERSION
}

// This variant exists to facilitate backends experimenting with multi-threaded parallel context. (#8069, #6293, #5856)
/** GetIO: the context's io, there for as long as the context is. */
get_io :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiIO] {
    return &g.io.ctx.io
}

// This variant exists to facilitate backends experimenting with multi-threaded parallel context. (#8069, #6293, #5856)
/** GetPlatformIO: the context's platform io, there for as long as the context is. */
get_platform_io :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiPlatformIO] {
    return &g.io.ctx.platform_io
}

// Pass this to your backend rendering function! Valid after Render() and until the next call to NewFrame()
/** GetDrawData: the main viewport's draw data, from render until the next new_frame; null outside that. */
get_draw_data :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImDrawData]? {
    viewport :: main_viewport_p(g)
    return if viewport.draw_data_p.valid { &viewport.draw_data_p } else { null }
}

/** GetTime: seconds since the context's first frame, the sum of io.delta_time. */
get_time :: fn(g : ptr[mut ImGuiContext]) -> f64 {
    return g.time
}

/** GetFrameCount: frames since the context was made, counted by new_frame. */
get_frame_count :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    return g.frame_count
}

/**
 * GetViewportBgFgDrawList: a viewport's background or foreground draw list, made the first time it's asked for and
 * reset the first time each frame.
 *
 * @param drawlist_no 0 for the background, 1 for the foreground.
 * @return The draw list, the viewport's; never null.
 */
get_viewport_bg_fg_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewportP],
    drawlist_no : usize,
    drawlist_name #escaping : string
) -> ptr[mut ImDrawList]? {
    // Create the draw list on demand, because they are not frequently used for all viewports
    assert(drawlist_no < viewport.bg_fg_draw_lists.count, "ImGui: no such background or foreground draw list")
    draw_list :: viewport.bg_fg_draw_lists[drawlist_no] or_else compute[ptr[mut ImDrawList]] {
            made :: new(ImDrawList)
            make_draw_list(made, g.draw_list_shared_data)
            made.owner_name = drawlist_name
            viewport.bg_fg_draw_lists[drawlist_no] = made
            give made
        }

    // Our ImDrawList system requires that there is always a command
    if viewport.bg_fg_draw_lists_last_frame_active[drawlist_no] != g.frame_count {
        draw_list_reset_for_new_frame(draw_list)
        draw_list_set_pixel_density(draw_list, viewport.framebuffer_scale.x)
        atlas :: g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
                assert(false, "ImGui: the context has no font atlas")
                intrinsics.trap()
            }
        draw_list_push_texture(draw_list, atlas.tex_ref)
        draw_list_push_clip_rect(draw_list, viewport.pos, viewport.pos + viewport.size, false)
        viewport.bg_fg_draw_lists_last_frame_active[drawlist_no] = g.frame_count
        viewport.bg_fg_draw_lists_last_time_active[drawlist_no] = cast[f32](g.time)
    }
    return draw_list
}

/**
 * GetBackgroundDrawList: a viewport's background draw list, drawn behind every window.
 *
 * @param viewport The viewport; null for the current window's.
 */
get_background_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewport]? = null
) -> ptr[mut ImDrawList]? {
    chosen :: viewport or_else cast[ptr[mut ImGuiViewport]](window_must_viewport(window_must(g.current_window)))
    return get_viewport_bg_fg_draw_list(g, cast[ptr[mut ImGuiViewportP]](chosen), 0, "##Background")
}

/**
 * GetForegroundDrawList: a viewport's foreground draw list, drawn in front of every window.
 *
 * @param viewport The viewport; null for the current window's.
 */
get_foreground_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewport]? = null
) -> ptr[mut ImDrawList]? {
    chosen :: viewport or_else cast[ptr[mut ImGuiViewport]](window_must_viewport(window_must(g.current_window)))
    return get_viewport_bg_fg_draw_list(g, cast[ptr[mut ImGuiViewportP]](chosen), 1, "##Foreground")
}

/** GetDrawListSharedData: what the context's draw lists share, there for as long as the context is. */
get_draw_list_shared_data :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImDrawListSharedData] {
    return g.draw_list_shared_data
}

/**
 * StartMouseMovingWindow: a click on the window focuses it and makes its move ID active; it's dragged from then on,
 * unless it, or what it's docked in, can't be moved.
 */
start_mouse_moving_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    /*
     * Set ActiveId even if the _NoMove flag is set. Without it, dragging away from a window with _NoMove would
     * activate hover on other windows. We _also_ call this when clicking in a window empty space when
     * io.ConfigWindowsMoveFromTitleBarOnly is set, but clear g.MovingWindow afterward. This is because we want ActiveId
     * to be set even when the window is not permitted to move.
     */
    focus_window(g, window)
    set_active_id(g, window.move_id, window)
    if g.io.config_nav_cursor_visible_auto {
        g.nav_cursor_visible = false
    }
    root_window_dock_tree :: window_must(window.root_window_dock_tree)
    g.active_id_click_offset = g.io.mouse_clicked_pos[0] - root_window_dock_tree.pos
    g.active_id_no_clear_on_focus_loss = true
    set_active_id_using_all_keyboard_keys(g)

    can_move_window := true
    if (window.flags & ImGuiWindowFlags_NoMove) != 0 || (root_window_dock_tree.flags & ImGuiWindowFlags_NoMove) != 0 {
        can_move_window = false
    }
    match window.dock_node_as_host {
        case Some(node) => {
            match node.visible_window {
                case Some(visible_window) => {
                    if (visible_window.flags & ImGuiWindowFlags_NoMove) != 0 {
                        can_move_window = false
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }
    if can_move_window {
        g.moving_window = window
    }
}

/*
 * We use 'undock == false' when dragging from title bar to allow moving groups of floating nodes without undocking
 * them.
 */
start_mouse_moving_window_or_node :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow],
    node : ptr[mut ImGuiDockNode]?,
    undock : bool
) {
    can_undock_node := false
    match node {
        case Some(it) => {
            if undock && can_undock(it) {
                /*
                 * Can undock if:
                 * - part of a hierarchy with more than one visible node (if only one is visible, we'll just move the
                 *   root window)
                 * - part of a dockspace node hierarchy: so we can undock the last single visible node too. Undocking
                 *   from a fixed/central node will create a new node and copy windows.
                 */
                root_node :: dock_node_get_root_node(it)
                // -V1051 PVS-Studio thinks node should be root_node and is wrong about that.
                if root_node.only_node_with_windows != it || root_node.central_node != null {
                    can_undock_node = true
                }
            }
        }
        case None => {}
    }

    clicked :: is_mouse_clicked(g, .Left, false)
    dragging :: is_mouse_dragging(g, .Left, -1)
    if can_undock_node && dragging {
        // Will lead to DockNodeStartMouseMovingWindow() -> StartMouseMovingWindow() being called next frame
        dock_context_queue_undock_node(g, node or_else intrinsics.trap())
    }
    else if !can_undock_node && (clicked || dragging) && g.moving_window != window {
        start_mouse_moving_window(g, window)
    }
}

/**
 * Whether a dock node's visible window can be moved and the node allows undocking, for StartMouseMovingWindowOrNode.
 */
can_undock :: fn(node : ptr[mut ImGuiDockNode]) -> bool {
    visible_window :: node.visible_window or_return false
    return (visible_window.flags & ImGuiWindowFlags_NoMove) == 0
        && (node.merged_flags & ImGuiDockNodeFlags_NoUndocking) == 0
}

/*
 * This is not 100% symmetric with StartMouseMovingWindow().
 * We do NOT clear ActiveID, because:
 * - It would lead to rather confusing recursive code paths. Caller can call ClearActiveID() if desired.
 * - Some code intentionally cancel moving but keep the ActiveID to lock inputs (e.g. code path taken when clicking a
 *   disabled item).
 */
stop_mouse_moving_window :: fn(g : ptr[mut ImGuiContext]) {
    match g.moving_window {
        case Some(window) => {
            // Ref commits 6b7766817, 36055213c for some partial history on checking if viewport != NULL.
            match window.viewport {
                case Some(viewport) => {
                    /*
                     * Try to merge the window back into the main viewport.
                     * This works because MouseViewport should be != MovingWindow->Viewport on release (as per code in
                     * UpdateViewports)
                     */
                    if (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable) != 0 {
                        _ = update_try_merge_window_into_host_viewport(
                            g,
                            window_must(window.root_window_dock_tree),
                            g.mouse_viewport or_else intrinsics.trap()
                        )
                    }

                    /*
                     * Restore the mouse viewport so that we don't hover the viewport _under_ the moved window during
                     * the frame we released the mouse button.
                     */
                    // Until DRAG AND DROP is ported, when no payload is ever accepted
                    if !IMGUI_DRAG_AND_DROP_PORTED || !is_drag_drop_payload_being_accepted(g) {
                        g.mouse_viewport = viewport
                    }

                    // Clear the NoInputs window flag set by the Viewport system in AddUpdateViewport()
                    window_can_use_inputs :: ((window.flags & ImGuiWindowFlags_NoMouseInputs) != 0
                        && (window.flags & ImGuiWindowFlags_NoNavInputs) != 0)
                        == false
                    if window_can_use_inputs {
                        viewport.flags &= ~ImGuiViewportFlags_NoInputs
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }
    g.moving_window = null
}

/*
 * Handle mouse moving window
 * Note: moving window with the navigation keys (Square + d-pad / Ctrl+Tab + Arrows) are processed in
 * NavUpdateWindowing() FIXME: We don't have strong guarantee that g.MovingWindow stay synced with g.ActiveId ==
 * g.MovingWindow->MoveId. This is currently enforced by the fact that BeginDragDropSource() is setting all
 * g.ActiveIdUsingXXXX flags to inhibit navigation inputs, but if we should more thoroughly test cases where g.ActiveId
 * or g.MovingWindow gets changed and not the other.
 */
/** UpdateMouseMovingWindowNewFrame: the window being dragged follows the mouse, until it's let go. */
update_mouse_moving_window_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    match g.moving_window {
        case Some(window) => {
            /*
             * We actually want to move the root window. g.MovingWindow == window we clicked on (could be a child
             * window). We track it to preserve Focus and so that generally ActiveIdWindow == MovingWindow and ActiveId
             * == MovingWindow->MoveId for consistency.
             */
            keep_alive_id(g, g.active_id)
            moving_window :: window_must(window.root_window_dock_tree)

            // When a window stops being submitted while being dragged, it may will its viewport until next Begin()
            window_disappeared :: !moving_window.was_active && !moving_window.active
            if g.io.mouse_down[0] && is_mouse_pos_valid(g, &g.io.ctx.io.mouse_pos) && !window_disappeared {
                pos :: g.io.mouse_pos - g.active_id_click_offset
                if moving_window.pos.x != pos.x || moving_window.pos.y != pos.y {
                    set_window_pos_window(g, moving_window, pos, .Always)
                    /*
                     * Synchronize viewport immediately because some overlays may rely on clipping rectangle before we
                     * Begin() into the window.
                     */
                    if moving_window.viewport_owned {
                        match moving_window.viewport {
                            case Some(viewport) => {
                                viewport.pos = pos
                                viewport_p_update_work_rect(viewport)
                            }
                            case None => {}
                        }
                    }
                }
                focus_window(g, window)
            }
            else {
                stop_mouse_moving_window(g)
                clear_active_id(g)
            }
        }
        case None => {
            /*
             * When clicking/dragging from a window that has the _NoMove flag, we still set the ActiveId in order to
             * prevent hovering others.
             */
            match g.active_id_window {
                case Some(active_id_window) => {
                    if active_id_window.move_id == g.active_id {
                        keep_alive_id(g, g.active_id)
                        if !g.io.mouse_down[0] {
                            clear_active_id(g)
                        }
                    }
                }
                case None => {}
            }
        }
    }
}

/*
 * Initiate focusing and moving window when clicking on empty space or title bar.
 * Initiate focusing window when clicking on a disabled item.
 * Handle left-click and right-click focus.
 */
/** UpdateMouseMovingWindowEndFrame: a click on a window where no item took it focuses it and starts dragging it. */
update_mouse_moving_window_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    if g.active_id != 0 || (g.hovered_id != 0 && !g.hovered_id_is_disabled) {
        return void
    }

    // Unless we just made a window/popup appear
    match g.nav_window {
        case Some(nav_window) => {
            if nav_window.appearing {
                return void
            }
        }
        case None => {}
    }

    hovered_window :: g.hovered_window

    /*
     * Click on empty space to focus window and start moving
     * (after we're done with all our widgets, so e.g. clicking on a docking tab-bar will have set HoveredId already
     * and will not get us here!)
     */
    if is_mouse_clicked_input_flags(g, .Left, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner) {
        match hovered_window {
            case Some(hovered) => {
                /*
                 * Handle the edge case of a popup being closed while clicking in its empty space.
                 * If we try to focus it, FocusWindow() > ClosePopupsOverWindow() will accidentally close any parent
                 * popups because they are not linked together any more.
                 */
                hovered_root :: window_must(hovered.root_window)
                is_closed_popup :: (hovered_root.flags & ImGuiWindowFlags_Popup) != 0
                    && !is_popup_open_id(g, hovered_root.popup_id, ImGuiPopupFlags_AnyPopupLevel)
                is_queued_focus_request :: g.nav_move_submitted && (g.nav_move_flags & ImGuiNavMoveFlags_FocusApi) != 0

                if !is_closed_popup && !is_queued_focus_request {
                    // -V595
                    start_mouse_moving_window(g, hovered)

                    /*
                     * FIXME: In principle we might be able to call StopMouseMovingWindow() below.
                     * Please note how StartMouseMovingWindow() and StopMouseMovingWindow() and not entirely
                     * symmetrical, at the later doesn't clear ActiveId.
                     */

                    /*
                     * Cancel moving if clicked outside of title bar
                     * set by io.ConfigWindowsMoveFromTitleBarOnly
                     */
                    if (hovered.bg_click_flags & ImGuiWindowBgClickFlags_Move) == 0 {
                        if (hovered_root.flags & ImGuiWindowFlags_NoTitleBar) == 0 || hovered_root.dock_is_active {
                            if !rect_contains(window_title_bar_rect(hovered_root), g.io.mouse_clicked_pos[0]) {
                                g.moving_window = null
                            }
                        }
                    }

                    /*
                     * Cancel moving if clicked over an item which was disabled or inhibited by popups
                     * (when g.HoveredIdIsDisabled == true && g.HoveredId == 0 we are inhibited by popups, when
                     * g.HoveredIdIsDisabled == true && g.HoveredId != 0 we are over a disabled item)
                     */
                    if g.hovered_id_is_disabled {
                        g.moving_window = null
                        g.active_id_disabled_id = g.hovered_id
                    }
                }
            }
            case None => {
                if g.nav_window != null {
                    // Clicking on void disable focus
                    focus_window(g, null, ImGuiFocusRequestFlags_UnlessBelowModal)
                }
            }
        }
    }

    /*
     * With right mouse button we close popups without changing focus based on where the mouse is aimed
     * Instead, focus will be restored to the window under the bottom-most closed popup.
     * (The left mouse button path calls FocusWindow on the hovered window, which will lead
     * NewFrame->ClosePopupsOverWindow to trigger)
     */
    if g.hovered_id == 0 && is_mouse_clicked_input_flags(g, .Right, ImGuiInputFlags_None, ImGuiKeyOwner_NoOwner) {
        /*
         * Find the top-most window between HoveredWindow and the top-most Modal Window.
         * This is where we can trim the popup stack.
         */
        modal :: get_top_most_popup_modal(g)
        hovered_window_above_modal :: match hovered_window {
            case Some(hovered) => match modal {
                case Some(it) => is_window_above(g, hovered, it)
                case None => true
            }
            case None => false
        }
        ref_window :: if hovered_window_above_modal { hovered_window } else { modal }
        close_popups_over_window(g, ref_window, true)
    }
}

/*
 * This is called during NewFrame()->UpdateViewportsNewFrame() only.
 * Need to keep in sync with SetWindowPos()
 */
translate_window :: fn(window : ptr[mut ImGuiWindow], delta : ImVec2) {
    window.pos += delta
    rect_translate(&window.clip_rect, delta)
    rect_translate(&window.outer_rect_clipped, delta)
    rect_translate(&window.inner_rect, delta)
    window.dc.cursor_pos += delta
    window.dc.cursor_start_pos += delta
    window.dc.cursor_max_pos += delta
    window.dc.ideal_max_pos += delta
}

/** ScaleWindow: a window's place and sizes scaled about its viewport's corner, as when the viewport's DPI changes. */
scale_window :: fn(window : ptr[mut ImGuiWindow], scale : f32) {
    origin :: window_must_viewport(window).pos
    window.pos = im_floor_vec2((window.pos - origin) * scale + origin)
    window.size = im_trunc_vec2(window.size * scale)
    window.size_full = im_trunc_vec2(window.size_full * scale)
    window.content_size = im_trunc_vec2(window.content_size * scale)
}

/** IsWindowActiveAndVisible: Begun this frame, and not hidden. */
is_window_active_and_visible :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    return window.active && !window.hidden
}

/*
 * The reason this is exposed in imgui_internal.h is: on touch-based system that don't have hovering, we want to
 * dispatch inputs to the right target (imgui vs imgui+app)
 */
/**
 * UpdateHoveredWindowAndCaptureFlags: the window the mouse is over, and whether the application should leave the mouse
 * and the keyboard to the UI (io.want_capture_mouse, io.want_capture_keyboard, io.want_text_input).
 *
 * @param mouse_pos Where the mouse is; io.mouse_pos, but for a touch screen.
 */
update_hovered_window_and_capture_flags :: fn(g : ptr[mut ImGuiContext], mouse_pos : ImVec2) {
    io :: &g.io.ctx.io

    /*
     * FIXME-DPI: This storage was added on 2021/03/31 for test engine, but if we want to multiply
     * WINDOWS_HOVER_PADDING by DpiScale, we need to make this window-agnostic anyhow, maybe need storing inside
     * ImGuiWindow.
     */
    g.windows_border_hover_padding = max(
        max(g.style.touch_extra_padding.x, g.style.touch_extra_padding.y),
        g.style.window_border_hover_padding
    )

    /*
     * Find the window hovered by mouse:
     * - Child windows can extend beyond the limit of their parent so we need to derive HoveredRootWindow from
     *   HoveredWindow.
     * - When moving a window we can skip the search, which also conveniently bypasses the fact that
     *   window->WindowRectClipped is lagging as this point of the frame.
     * - We also support the moved window toggling the NoInputs flag after moving has started in order to be able to
     *   detect windows below it, which is useful for e.g. docking mechanisms.
     */
    clear_hovered_windows := false
    find_hovered_window_ex(g, mouse_pos, false, &g.io.ctx.hovered_window, &g.io.ctx.hovered_window_under_moving_window)
    match g.hovered_window {
        case Some(hovered_window) => {
            assert(
                g.hovered_window == g.moving_window || hovered_window.viewport == g.mouse_viewport,
                "ImGui: the hovered window isn't in the mouse's viewport"
            )
        }
        case None => {}
    }
    g.hovered_window_before_clear = g.hovered_window

    // Modal windows prevents mouse from hovering behind them.
    modal_window :: get_top_most_popup_modal(g)
    match modal_window {
        case Some(modal) => {
            match g.hovered_window {
                case Some(hovered_window) => {
                    // FIXME-MERGE: RootWindowDockTree ?
                    if !is_window_within_begin_stack_of(window_must(hovered_window.root_window), modal) {
                        clear_hovered_windows = true
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }

    // Disabled mouse hovering (we don't currently clear MousePos, we could)
    if (io.config_flags & ImGuiConfigFlags_NoMouse) != 0 {
        clear_hovered_windows = true
    }

    /*
     * We track click ownership. When clicked outside of a window the click is owned by the application and
     * won't report hovering nor request capture even while dragging over our windows afterward.
     */
    has_open_popup :: g.open_popup_stack.count > 0
    has_open_modal :: modal_window != null
    mouse_earliest_down : usize? = null
    mouse_any_down := false
    for i in 0..<cast[usize](ImGuiMouseButton_COUNT) {
        if io.mouse_clicked[i] {
            io.mouse_down_owned[i] = g.hovered_window != null || has_open_popup
            io.mouse_down_owned_unless_popup_close[i] = g.hovered_window != null || has_open_modal
        }
        mouse_any_down |= io.mouse_down[i]
        // Increase release frame for our evaluation of earliest button (#1392)
        if io.mouse_down[i] || io.mouse_released[i] {
            earlier :: match mouse_earliest_down {
                // Bounds: earliest is one of this loop's i, which the checks can't see
                case Some(
                    earliest
                ) => earliest >= ImGuiMouseButton_COUNT || io.mouse_clicked_time[i] < io.mouse_clicked_time[earliest]
                case None => true
            }
            if earlier {
                mouse_earliest_down = i
            }
        }
    }
    mouse_avail :: match mouse_earliest_down {
        // Bounds: earliest is an index of the mouse buttons, which the checks can't see
        case Some(earliest) => earliest >= ImGuiMouseButton_COUNT || io.mouse_down_owned[earliest]
        case None => true
    }
    mouse_avail_unless_popup_close :: match mouse_earliest_down {
        case Some(earliest) => earliest >= ImGuiMouseButton_COUNT || io.mouse_down_owned_unless_popup_close[earliest]
        case None => true
    }

    /*
     * If mouse was first clicked outside of ImGui bounds we also cancel out hovering.
     * FIXME: For patterns of drag and drop across OS windows, we may need to rework/remove this test (first committed
     * 311c0ca9 on 2015/02)
     */
    mouse_dragging_extern_payload :: g.drag_drop_active
        && (g.drag_drop_source_flags & ImGuiDragDropFlags_SourceExtern) != 0
    if !mouse_avail && !mouse_dragging_extern_payload {
        clear_hovered_windows = true
    }

    if clear_hovered_windows {
        g.hovered_window = null
        g.hovered_window_under_moving_window = null
    }

    /*
     * Update io.WantCaptureMouse for the user application (true = dispatch mouse info to Dear ImGui only, false =
     * dispatch mouse to Dear ImGui + underlying app) Update io.WantCaptureMouseAllowPopupClose (experimental) to give a
     * chance for app to react to popup closure with a drag
     */
    if g.want_capture_mouse_next_frame != -1 {
        io.want_capture_mouse = g.want_capture_mouse_next_frame != 0
        io.want_capture_mouse_unless_popup_close = io.want_capture_mouse
    }
    else {
        io.want_capture_mouse = (mouse_avail && (g.hovered_window != null || mouse_any_down)) || has_open_popup
        io.want_capture_mouse_unless_popup_close = (mouse_avail_unless_popup_close
            && (g.hovered_window != null || mouse_any_down))
            || has_open_modal
    }

    /*
     * Update io.WantCaptureKeyboard for the user application (true = dispatch keyboard info to Dear ImGui only, false =
     * dispatch keyboard info to Dear ImGui + underlying app)
     */
    io.want_capture_keyboard = false
    if (io.config_flags & ImGuiConfigFlags_NoKeyboard) == 0 {
        if g.active_id != 0 || modal_window != null {
            io.want_capture_keyboard = true
        }
        else if io.nav_active
            && (io.config_flags & ImGuiConfigFlags_NavEnableKeyboard) != 0
            && io.config_nav_capture_keyboard {
            io.want_capture_keyboard = true
        }
    }
    // Manual override
    if g.want_capture_keyboard_next_frame != -1 {
        io.want_capture_keyboard = g.want_capture_keyboard_next_frame != 0
    }

    /*
     * Update io.WantTextInput flag, this is to allow systems without a keyboard (e.g. mobile, hand-held) to show a
     * software keyboard if possible
     */
    io.want_text_input = if g.want_text_input_next_frame != -1 { g.want_text_input_next_frame != 0 } else { false }
}

/*
 * Called once a frame. Followed by SetCurrentFont() which sets up the remaining data.
 * FIXME-VIEWPORT: the concept of a single ClipRectFullscreen is not ideal!
 */
/** SetupDrawListSharedData: what the draw lists share set for the frame: the full screen, tessellation, flags. */
setup_draw_list_shared_data :: fn(g : ptr[mut ImGuiContext]) {
    data :: g.draw_list_shared_data
    virtual_space := ImRect.{f32.[FLT_MAX, FLT_MAX], f32.[-FLT_MAX, -FLT_MAX]}
    for viewport in g.viewports {
        main_rect :: viewport_p_get_main_rect(viewport)
        rect_add(&virtual_space, main_rect.min)
        rect_add(&virtual_space, main_rect.max)
    }
    data.clip_rect_fullscreen = rect_to_vec4(&virtual_space)
    data.curve_tessellation_max_error = g.style.curve_tessellation_max_error
    draw_list_shared_data_set_circle_tessellation_max_error(data, g.style.circle_tessellation_max_error)
    data.initial_draw_flags = ImDrawFlags_None
    atlas_flags :: match g.io.fonts {
        case Some(fonts) => fonts.flags
        case None => ImFontAtlasFlags_None
    }
    if (atlas_flags & ImFontAtlasFlags_NoBakedLines) != 0 {
        g.style.anti_aliased_lines = false
        g.style.anti_aliased_line_ends = false
    }
    if g.style.anti_aliased_fill {
        data.initial_draw_flags |= ImDrawFlags_AAFill
    }
    if g.style.anti_aliased_lines {
        data.initial_draw_flags |= ImDrawFlags_AALines
    }
    if g.style.anti_aliased_line_ends {
        data.initial_draw_flags |= ImDrawFlags_AALineEnds
    }
    if g.io.config_debug_draw_list_defaults_to_stroke_legacy {
        data.initial_draw_flags |= ImDrawFlags_StrokeLegacy
    }
    if (atlas_flags & ImFontAtlasFlags_NoBakedRoundCorners) == 0 {
        data.initial_draw_flags |= ImDrawFlags_UseTexForRoundCorners | ImDrawFlags_AllowTexForRoundCorners_
    }
    if (g.io.backend_flags & ImGuiBackendFlags_RendererHasVtxOffset) != 0 {
        data.initial_draw_flags |= ImDrawFlags_UseVtxOffset
    }
}

/**
 * NewFrame: a frame started: the queued input applied, last frame's IDs and windows aged, the implicit "Debug" window
 * Begun. Items can be submitted until render.
 */
new_frame :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * Remove pending delete hooks before frame start.
     * This deferred removal avoid issues of removal while iterating the hook vector
     */
    for n in 0..<g.hooks.count #reverse {
        // Bounds: removing a later hook leaves n in bounds, which the checks can't see
        if n >= g.hooks.count {
            continue
        }
        if g.hooks[n].type_ == .PendingRemoval_ {
            runtime.array_remove(&g.hooks, n)
        }
    }

    call_context_hooks(g, .NewFramePre)

    // Check and assert for various common IO and Configuration mistakes
    g.config_flags_last_frame = g.config_flags_curr_frame
    error_check_new_frame_sanity_checks(g)
    g.config_flags_curr_frame = g.io.config_flags

    /*
     * Load settings on first frame, save settings when modified (after a delay)
     * Until SETTINGS is ported
     */
    if IMGUI_SETTINGS_PORTED {
        update_settings(g)
    }

    g.time += cast[f64](g.io.delta_time)
    g.frame_count += 1
    g.session_date = make_packed_date(g.platform_io.platform_session_date)
    g.tooltip_override_count = 0
    g.windows_active_count = 0
    runtime.array_reset(&g.menus_id_submitted_this_frame)

    /*
     * Calculate frame-rate for the user, as a purely luxurious feature
     * Bounds: the index only ever wraps within the array, which the checks can't see
     */
    if cast[usize](g.framerate_sec_per_frame_idx) >= g.framerate_sec_per_frame.count {
        g.framerate_sec_per_frame_idx = 0
    }
    frame_idx :: cast[usize](g.framerate_sec_per_frame_idx)
    g.framerate_sec_per_frame_accum += g.io.delta_time - g.framerate_sec_per_frame[frame_idx]
    g.framerate_sec_per_frame[frame_idx] = g.io.delta_time
    g.framerate_sec_per_frame_idx = (g.framerate_sec_per_frame_idx + 1) % cast[i32](g.framerate_sec_per_frame.count)
    g.framerate_sec_per_frame_count = min(
        g.framerate_sec_per_frame_count + 1,
        cast[i32](g.framerate_sec_per_frame.count)
    )
    g.io.framerate = if g.framerate_sec_per_frame_accum > 0 {
        1.0 / (g.framerate_sec_per_frame_accum / cast[f32](g.framerate_sec_per_frame_count))
    }
    else {
        FLT_MAX
    }

    // Process input queue (trickle as many events as possible), turn events into writes to IO structure
    runtime.array_reset(&g.input_events_trail)
    update_input_events(g, g.io.config_input_trickle_event_queue)

    // Update viewports (after processing input queue, so io.MouseHoveredViewport is set)
    update_viewports_new_frame(g)

    // Update texture list (collect destroyed textures, etc.)
    update_textures_new_frame(g)

    // Setup current font and draw list shared data
    setup_draw_list_shared_data(g)
    update_fonts_new_frame(g)

    g.within_frame_scope = true

    // Mark rendering data as invalid to prevent user who may have a handle on it to use it.
    for viewport in g.viewports {
        viewport.draw_data = null
        viewport.draw_data_p.valid = false
    }

    // Drag and drop keep the source ID alive so even if the source disappear our state is consistent
    if g.drag_drop_active && g.drag_drop_payload.source_id == g.active_id {
        keep_alive_id(g, g.drag_drop_payload.source_id)
    }

    /*
     * [DEBUG]
     * Count is locked while holding Ctrl
     */
    if !g.io.config_debug_highlight_id_conflicts || !g.io.key_ctrl {
        g.debug_draw_id_conflicts_id = 0
    }
    if g.io.config_debug_highlight_id_conflicts && g.hovered_id_previous_frame_item_count > 1 {
        g.debug_draw_id_conflicts_id = g.hovered_id_previous_frame
    }

    // Update HoveredId data
    if g.hovered_id_previous_frame == 0 {
        g.hovered_id_timer = 0
    }
    if g.hovered_id_previous_frame == 0 || (g.hovered_id != 0 && g.active_id == g.hovered_id) {
        g.hovered_id_not_active_timer = 0
    }
    if g.hovered_id != 0 {
        g.hovered_id_timer += g.io.delta_time
    }
    if g.hovered_id != 0 && g.active_id != g.hovered_id {
        g.hovered_id_not_active_timer += g.io.delta_time
    }
    g.hovered_id_previous_frame = g.hovered_id
    g.hovered_id_previous_frame_item_count = 0
    g.hovered_id = 0
    g.hovered_id_allow_overlap = false
    g.hovered_id_is_disabled = false

    /*
     * Clear ActiveID if the item is not alive anymore.
     * In 1.87, the common most call to KeepAliveID() was moved from GetID() to ItemAdd().
     * As a result, custom widget using ButtonBehavior() _without_ ItemAdd() need to call KeepAliveID() themselves.
     */
    if g.active_id != 0 && g.active_id_is_alive != g.active_id && g.active_id_previous_frame == g.active_id {
        /*
         * IMGUI_DEBUG_LOG_ACTIVEID("NewFrame(): ClearActiveID() 0x%08X because it isn't marked alive anymore!\n",
         * g.ActiveId);
         */
        clear_active_id(g)
    }

    // Update ActiveId data (clear reference to active widget if the widget isn't alive anymore)
    if g.active_id != 0 {
        g.active_id_timer += g.io.delta_time
    }
    if g.active_id != 0 && g.active_id == g.last_active_id {
        g.last_active_id_was_selected = g.active_id_was_selected
        g.last_active_id_was_sole_selected = g.active_id_was_sole_selected
    }
    g.last_active_id_timer += g.io.delta_time
    g.active_id_previous_frame = g.active_id
    g.active_id_is_alive = 0
    g.any_id_has_been_edited_this_frame = false
    g.active_id_has_been_edited_this_frame = false
    g.active_id_is_just_activated = false
    if g.temp_input_id != 0 && g.active_id != g.temp_input_id {
        g.temp_input_id = 0
    }
    if g.input_text_reactivate_id != 0 && g.input_text_reactivate_id != g.deactivated_item_data.id {
        g.input_text_reactivate_id = 0
    }
    if g.active_id == 0 {
        g.active_id_using_nav_dir_mask = 0x00
        g.active_id_using_all_keyboard_keys = false
    }
    if g.deactivated_item_data.elapse_frame < g.frame_count {
        g.deactivated_item_data.id = 0
    }
    g.deactivated_item_data.is_alive = false
    if g.input_text_deactivated_state.elapse_frame < g.frame_count {
        g.input_text_deactivated_state.id = 0
    }

    /*
     * Record when we have been stationary as this state is preserved while over same item.
     * FIXME: The way this is expressed means user cannot alter HoverStationaryDelay during the frame to use varying
     * values. To allow this we should store HoverItemMaxStationaryTime+ID and perform the >= check in IsItemHovered()
     * function.
     */
    if g.hover_item_delay_id != 0 && g.mouse_stationary_timer >= g.style.hover_stationary_delay {
        g.hover_item_unlocked_stationary_id = g.hover_item_delay_id
    }
    else if g.hover_item_delay_id == 0 {
        g.hover_item_unlocked_stationary_id = 0
    }
    match g.hovered_window {
        case Some(hovered_window) => {
            if g.mouse_stationary_timer >= g.style.hover_stationary_delay {
                g.hover_window_unlocked_stationary_id = hovered_window.id
            }
        }
        case None => {
            g.hover_window_unlocked_stationary_id = 0
        }
    }

    // Update hover delay for IsItemHovered() with delays and tooltips
    g.hover_item_delay_id_previous_frame = g.hover_item_delay_id
    if g.hover_item_delay_id != 0 {
        g.hover_item_delay_timer += g.io.delta_time
        g.hover_item_delay_clear_timer = 0
        g.hover_item_delay_id = 0
    }
    else if g.hover_item_delay_timer > 0 {
        /*
         * This gives a little bit of leeway before clearing the hover timer, allowing mouse to cross gaps
         * We could expose 0.25f as style.HoverClearDelay but I am not sure of the logic yet, this is particularly
         * subtle.
         */
        g.hover_item_delay_clear_timer += g.io.delta_time
        // ~7 frames at 30 Hz + allow for low framerate
        if g.hover_item_delay_clear_timer >= max(cast[f32](0.25), g.io.delta_time * 2) {
            /*
             * May want a decaying timer, in which case need to clamp at max first, based on max of caller last
             * requested timer.
             */
            g.hover_item_delay_timer = 0
            g.hover_item_delay_clear_timer = 0
        }
    }

    /*
     * Close popups on focus lost (currently wip/opt-in)
     * if (g.IO.AppFocusLost)
     *    ClosePopupsExceptModals();
     */

    // Update keyboard input state
    update_keyboard_inputs(g)

    /*
     * IM_ASSERT(g.IO.KeyCtrl == IsKeyDown(ImGuiKey_LeftCtrl) || IsKeyDown(ImGuiKey_RightCtrl));
     * IM_ASSERT(g.IO.KeyShift == IsKeyDown(ImGuiKey_LeftShift) || IsKeyDown(ImGuiKey_RightShift));
     * IM_ASSERT(g.IO.KeyAlt == IsKeyDown(ImGuiKey_LeftAlt) || IsKeyDown(ImGuiKey_RightAlt));
     * IM_ASSERT(g.IO.KeySuper == IsKeyDown(ImGuiKey_LeftSuper) || IsKeyDown(ImGuiKey_RightSuper));
     */

    // Drag and drop
    g.drag_drop_accept_id_prev = g.drag_drop_accept_id_curr
    g.drag_drop_accept_id_curr = 0
    g.drag_drop_accept_flags_prev = g.drag_drop_accept_flags_curr
    g.drag_drop_accept_flags_curr = ImGuiDragDropFlags_None
    g.drag_drop_accept_id_curr_rect_surface = FLT_MAX
    g.drag_drop_within_source = false
    g.drag_drop_within_target = false
    g.drag_drop_hold_just_pressed_id = 0
    if g.drag_drop_active {
        /*
         * Also works when g.ActiveId==0 (aka leftover payload in progress, no active id)
         * You may disable this externally by hijacking the input route:
         *  'if (GetDragDropPayload() != NULL) { Shortcut(ImGuiKey_Escape, ImGuiInputFlags_RouteGlobal |
         *  ImGuiInputFlags_RouteOverActive); }
         * but you will not get a return value from Shortcut() due to ActiveIdUsingAllKeyboardKeys logic. You can
         * however poll IsKeyPressed(ImGuiKey_Escape) afterwards.
         */
        owner_id :: if g.active_id != 0 { g.active_id } else { im_hash_str("##DragDropCancelHandler", 0) }
        if shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.Escape), ImGuiInputFlags_RouteGlobal, owner_id) {
            clear_active_id(g)
            clear_drag_drop(g)
        }
    }
    g.tooltip_previous_window = null

    /*
     * Update keyboard/gamepad navigation
     * Until KEYBOARD/GAMEPAD NAVIGATION is ported
     */
    if IMGUI_NAVIGATION_PORTED {
        nav_update(g)
    }
    else {
        /*
         * NavUpdate's clearing of the activation request, which ItemHandleShortcut() makes: without it, one shortcut
         * would leave its item activated for good.
         */
        g.nav_activate_id = 0
        g.nav_activate_down_id = 0
        g.nav_activate_pressed_id = 0
        g.nav_activate_flags = ImGuiActivateFlags_None
    }

    // Update mouse input state
    update_mouse_inputs(g)

    /*
     * Undocking
     * (needs to be before UpdateMouseMovingWindowNewFrame so the window is already offset and following the mouse on
     * the detaching frame)
     */
    // Until DOCKING is ported
    if IMGUI_DOCKING_PORTED {
        dock_context_new_frame_update_undocking(g)
    }

    // Mark all windows as not visible and compact unused memory.
    assert(g.windows_focus_order.count <= g.windows.count, "ImGui: more windows in the focus order than there are")
    gc_all :: g.gc_compact_all || g.io.config_memory_compact_timer < 0
    memory_compact_start_time :: if gc_all { FLT_MAX } else { cast[f32](g.time) - g.io.config_memory_compact_timer }
    for window in g.windows {
        window.was_active = window.active
        window.active = false
        window.write_accessed = false
        window.begin_count_previous_frame = window.begin_count
        window.begin_count = 0

        // Garbage collect transient buffers of recently unused windows
        if (!window.was_active || gc_all)
            && !window.memory_compacted
            && window.last_time_active < memory_compact_start_time {
            gc_compact_transient_window_buffers(window)
        }
    }

    /*
     * Find hovered window
     * (needs to be before UpdateMouseMovingWindowNewFrame so we fill g.HoveredWindowUnderMovingWindow on the mouse
     * release frame) (currently needs to be done after the WasActive=Active loop and FindHoveredWindowEx uses ->Active)
     */
    update_hovered_window_and_capture_flags(g, g.io.mouse_pos)

    // Handle user moving window with mouse (at the beginning of the frame to avoid input lag or sheering)
    update_mouse_moving_window_new_frame(g)

    // Background darkening/whitening
    if get_top_most_popup_modal(g) != null || (g.nav_windowing_target != null && g.nav_windowing_highlight_alpha > 0) {
        g.dim_bg_ratio = min(g.dim_bg_ratio + g.io.delta_time * 6, cast[f32](1))
    }
    else {
        g.dim_bg_ratio = max(g.dim_bg_ratio - g.io.delta_time * 10, cast[f32](0))
    }

    g.mouse_cursor = .Arrow
    g.want_capture_mouse_next_frame = -1
    g.want_capture_keyboard_next_frame = -1
    g.want_text_input_next_frame = -1

    // Platform IME data: reset for the frame
    g.platform_ime_data_prev = g.platform_ime_data
    g.platform_ime_data.want_visible = false
    g.platform_ime_data.want_text_input = false

    // Mouse wheel scrolling, scale
    update_mouse_wheel(g)

    /*
     * Garbage collect transient buffers of recently unused tables
     * Until TABLES' garbage collection is ported
     */
    if TABLES_GARBAGE_COLLECTION_PORTED {
        for i in 0..<g.tables_last_time_active.count {
            if g.tables_last_time_active[i] >= 0 && g.tables_last_time_active[i] < memory_compact_start_time {
                table_gc_compact_transient_buffers(g, pool_get_by_index(&g.tables, cast[i32](i)))
            }
        }
        for &table_temp_data in g.tables_temp_data {
            // Unusual: clear every frame because this is rarely used.
            runtime.array_reset(&table_temp_data.reconcile_columns_requests)
            if table_temp_data.last_time_active >= 0 && table_temp_data.last_time_active < memory_compact_start_time {
                table_gc_compact_transient_buffers_table_temp_data(table_temp_data)
            }
        }
    }
    if g.gc_compact_all {
        gc_compact_transient_misc_buffers(g)
    }
    g.gc_compact_all = false

    // Closing the focused window restore focus to the first active root window in descending z-order
    match g.nav_window {
        case Some(nav_window) => {
            if !nav_window.was_active {
                focus_top_most_window_under_one(g, null, null, null, ImGuiFocusRequestFlags_RestoreFocusedChild)
            }
        }
        case None => {}
    }

    /*
     * No window should be open at the beginning of the frame.
     * But in order to allow the user to call NewFrame() multiple times without calling Render(), we are doing an
     * explicit clear.
     */
    runtime.array_reset(&g.current_window_stack)
    runtime.array_reset(&g.begin_popup_stack)
    runtime.array_reset(&g.item_flags_stack)
    // Default flags
    array_add(&g.item_flags_stack, ImGuiItemFlags_Default_)
    g.current_item_flags = ImGuiItemFlags_Default_
    runtime.array_reset(&g.group_stack)

    /*
     * Docking
     * Until DOCKING is ported
     */
    if IMGUI_DOCKING_PORTED {
        dock_context_new_frame_update_docking(g)
    }

    /*
     * [DEBUG] Update debug features
     * Until DEBUG TOOLS is ported
     */
    if IMGUI_DEBUG_TOOLS_PORTED {
        update_debug_tool_item_picker(g)
        update_debug_tool_item_path_query(g)
        update_debug_tool_flash_style_color(g)
    }
    if g.debug_locate_frames > 0 {
        g.debug_locate_frames -= 1
        if g.debug_locate_frames == 0 {
            g.debug_locate_id = 0
            g.debug_break_in_locate_id = false
        }
    }
    if g.debug_log_auto_disable_frames > 0 {
        g.debug_log_auto_disable_frames -= 1
        if g.debug_log_auto_disable_frames == 0 {
            // Until DEBUG LOG is ported
            if IMGUI_DEBUG_LOG_PORTED {
                debug_log(g, "(Debug Log: Auto-disabled some ImGuiDebugLogFlags after 2 frames)\n")
            }
            g.debug_log_flags &= ~g.debug_log_auto_disable_flags
            g.debug_log_auto_disable_flags = ImGuiDebugLogFlags_None
        }
    }

    /*
     * Create implicit/fallback window - which we will only render it if the user has added something to it.
     * We don't use "Debug" to avoid colliding with user trying to create a "Debug" window with custom flags.
     * This fallback is particularly important as it prevents ImGui:: calls from crashing.
     */
    g.within_frame_scope_with_implicit_window = true
    set_next_window_size(g, f32.[400, 400], .FirstUseEver)
    _ = begin(g, "Debug##Default")
    assert(window_must(g.current_window).is_fallback_window, "ImGui: the implicit window isn't the fallback one")

    // Store stack sizes
    g.error_count_current_frame = 0
    error_recovery_store_state(g, &g.io.ctx.stack_sizes_in_new_frame)

    /*
     * [DEBUG] When io.ConfigDebugBeginReturnValue is set, we make Begin()/BeginChild() return false at different level
     * of the window-stack, allowing to validate correct Begin/End behavior in user code.
     */
    if g.io.config_debug_begin_return_value_loop {
        g.debug_begin_return_value_cull_depth = if g.debug_begin_return_value_cull_depth == -1 {
            0
        }
        else {
            cast[i8]((cast[i32](g.debug_begin_return_value_cull_depth) + (if (g.frame_count % 4) == 0 { 1 } else { 0 }))
                % 10)
        }
    }
    else {
        g.debug_begin_return_value_cull_depth = -1
    }

    call_context_hooks(g, .NewFramePost)
}

/*
 * FIXME: Add a more explicit sort order in the window structure.
 * Upstream: ImQsort's comparer, of the windows' pointers; given the windows, for slices.sort_by, as whether the first
 * goes before the second.
 */
/**
 * ChildWindowComparer: whether a child window is drawn before another: popups after, then tooltips, then Begin order.
 */
child_window_comparer :: fn(a : ptr[mut ImGuiWindow], b : ptr[mut ImGuiWindow]) -> bool {
    d_popup :: cast[i64](a.flags & ImGuiWindowFlags_Popup) - cast[i64](b.flags & ImGuiWindowFlags_Popup)
    if d_popup != 0 {
        return d_popup < 0
    }
    d_tooltip :: cast[i64](a.flags & ImGuiWindowFlags_Tooltip) - cast[i64](b.flags & ImGuiWindowFlags_Tooltip)
    if d_tooltip != 0 {
        return d_tooltip < 0
    }
    return a.begin_order_within_parent < b.begin_order_within_parent
}

/** AddWindowToSortBuffer: a window, then its active children in order, each followed by its own. */
add_window_to_sort_buffer :: fn(
    out_sorted_windows : ptr[mut ptr[mut ImGuiWindow][..]],
    window #escaping : ptr[mut ImGuiWindow]
) {
    array_add(out_sorted_windows, window)
    if window.active {
        // Upstream: ImQsort, which isn't stable; slices.sort_by is
        slices.sort_by(window.dc.child_windows, child_window_comparer)
        for child in window.dc.child_windows {
            if child.active {
                add_window_to_sort_buffer(out_sorted_windows, child)
            }
        }
    }
}

/** AddWindowToDrawData: a window's draw list, then its visible children's, added to a layer of its viewport's. */
add_window_to_draw_data :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow], layer : i32) {
    viewport :: window_must_viewport(window)
    g.io.metrics_render_windows += 1
    draw_list :: window.draw_list
    if draw_list.splitter.count > 1 {
        /*
         * Merge if user forgot to merge back. Also required in Docking branch for ImGuiWindowFlags_DockNodeHost
         * windows.
         */
        draw_list_channels_merge(draw_list)
    }
    add_draw_list_to_viewport_layer(g, viewport, cast[usize](layer), draw_list)
    for child in window.dc.child_windows {
        // Clipped children may have been marked not active
        if is_window_active_and_visible(child) {
            add_window_to_draw_data(g, child, layer)
        }
    }
}

/**
 * AddDrawListToDrawDataEx(&viewport->DrawDataP, viewport->DrawDataBuilder.Layers[layer], draw_list), for a layer by
 * its number.
 */
add_draw_list_to_viewport_layer :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewportP],
    layer : usize,
    draw_list #escaping : ptr[mut ImDrawList]
) {
    out_list :: viewport.draw_data_builder.layers[min(layer, viewport.draw_data_builder.layers.count - 1)]
        or_else compute[ptr[mut ptr[mut ImDrawList][..]]] {
            assert(false, "ImGui: a draw data layer before init_viewport_draw_data")
            intrinsics.trap()
        }
    add_draw_list_to_draw_data_ex(&viewport.draw_data_p, out_list, draw_list)
}

/** GetWindowDisplayLayer: the layer a root window's drawn in: 1 for tooltips, in front of the rest, else 0. */
get_window_display_layer :: fn(window : ptr[mut ImGuiWindow]) -> i32 {
    return if (window.flags & ImGuiWindowFlags_Tooltip) != 0 { 1 } else { 0 }
}

// Layer is locked for the root window, however child windows may use a different viewport (e.g. extruding menu)
/** AddRootWindowToDrawData: a root window and its children added to its layer's draw data. */
add_root_window_to_draw_data :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    add_window_to_draw_data(g, window, get_window_display_layer(window))
}

/** FlattenDrawDataIntoSingleLayer: the other layers' draw lists moved after the first's, in order. */
flatten_draw_data_into_single_layer :: fn(builder : ptr[mut ImDrawDataBuilder]) {
    first :: builder.layers[0] or_else compute[ptr[mut ptr[mut ImDrawList][..]]] {
            assert(false, "ImGui: flattening draw data layers before init_viewport_draw_data")
            intrinsics.trap()
        }
    // Upstream: resizes the first layer and copies the rest's pointers in; adding each in turn does the same
    for layer_n in 1..<builder.layers.count {
        match builder.layers[layer_n] {
            case Some(layer) => {
                if layer.count == 0 {
                    continue
                }
                for draw_list in layer^ {
                    array_add(first, draw_list)
                }
                runtime.array_reset(layer)
            }
            case None => {}
        }
    }
}

/** InitViewportDrawData: a viewport's draw data emptied and set from it, valid, for render to fill. */
init_viewport_draw_data :: fn(g : ptr[mut ImGuiContext], viewport #escaping : ptr[mut ImGuiViewportP]) {
    draw_data :: &viewport.draw_data_p

    // Make publicly accessible
    viewport.draw_data = draw_data
    viewport.draw_data_builder.layers[0] = &draw_data.cmd_lists
    viewport.draw_data_builder.layers[1] = &viewport.draw_data_builder.layer_data1
    runtime.array_reset(&draw_data.cmd_lists)
    runtime.array_reset(&viewport.draw_data_builder.layer_data1)

    /*
     * When minimized, we report draw_data->DisplaySize as zero to be consistent with non-viewport mode,
     * and to allow applications/backends to easily skip rendering.
     * FIXME: Note that we however do NOT attempt to report "zero drawlist / vertices" into the ImDrawData structure.
     * This is because the work has been done already, and it's wasted! We should fix that and add optimizations for
     * it earlier in the pipeline, rather than pretend to hide the data at the end of the pipeline.
     */
    is_minimized :: (viewport.flags & ImGuiViewportFlags_IsMinimized) != 0

    draw_data.valid = true
    draw_data.frame_count = g.frame_count
    draw_data.total_vtx_count = 0
    draw_data.total_idx_count = 0
    draw_data.display_pos = viewport.pos
    draw_data.display_size = if is_minimized { f32.[0, 0] } else { viewport.size }
    draw_data.framebuffer_scale = viewport.framebuffer_scale
    draw_data.owner_viewport = cast[ptr[mut ImGuiViewport]](viewport)
    draw_data.textures = &g.io.ctx.platform_io.textures
}

/*
 * Push a clipping rectangle for both ImGui logic (hit-testing etc.) and low-level ImDrawList rendering.
 * - When using this function it is sane to ensure that floats are perfectly rounded to integer values,
 * so that e.g. (int)(max.x-min.x) in the user's renderer produces the correct result.
 * - If the code here changes, may need to update code of functions like NextColumn() and PushColumnClipRect():
 * some frequently called functions which modify both channels and clipping simultaneously tend to use the
 * more specialized SetWindowClipRectBeforeSetChannel() to avoid extraneous updates of underlying ImDrawCmds.
 * - This is analogous to PushFont()/PopFont() in the sense that we are mixing a global stack and a window stack,
 * which in the case of ClipRect is not so problematic but tends to be more restrictive for fonts.
 */
push_clip_rect :: fn(
    g : ptr[mut ImGuiContext],
    clip_rect_min : ImVec2,
    clip_rect_max : ImVec2,
    intersect_with_current_clip_rect : bool
) {
    window :: get_current_window(g)
    draw_list_push_clip_rect(window.draw_list, clip_rect_min, clip_rect_max, intersect_with_current_clip_rect)
    window.clip_rect = current_clip_rect(window.draw_list)
}

/** PopClipRect: back to the clip rectangle before the last push_clip_rect, for the logic and the draw list both. */
pop_clip_rect :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    draw_list_pop_clip_rect(window.draw_list)
    window.clip_rect = current_clip_rect(window.draw_list)
}

/** A draw list's _ClipRectStack.back(), as a rectangle. */
current_clip_rect :: fn(draw_list : ptr[ImDrawList]) -> ImRect {
    clip :: runtime.peek(draw_list.clip_rect_stack)
    return ImRect.{clip.xy, clip.zw}
}

/** RenderDimmedBackgroundBehindWindow: a colour over the viewport, drawn behind a window and in front of the rest. */
render_dimmed_background_behind_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], col : u32) {
    if (col & IM_COL32_A_MASK) == 0 {
        return void
    }

    viewport :: window_must_viewport(window)
    viewport_rect :: viewport_p_get_main_rect(viewport)

    // Draw behind window by moving the draw command at the FRONT of the draw list
    {
        /*
         * Draw lists have been trimmed already, hence the explicit recreation of a draw command if missing.
         * FIXME: This is a little bit complicated, solely to avoid creating/injecting an extra drawlist in drawdata.
         */
        draw_list :: window_must(window.root_window_dock_tree).draw_list
        draw_list_channels_merge(draw_list)
        if draw_list.cmd_buffer.count == 0 {
            draw_list_add_draw_cmd(draw_list)
        }
        // FIXME: Need to strictly ensure ImDrawCmd are not merged (ElemCount==6 checks below will verify that)
        draw_list_push_clip_rect(draw_list, viewport_rect.min - f32.[1, 1], viewport_rect.max + f32.[1, 1], false)
        assert(runtime.peek(draw_list.cmd_buffer).elem_count == 0, "ImGui: the dimming's command isn't empty")
        draw_list_prim_reserve(draw_list, 6, 4)
        draw_list_prim_rect(draw_list, viewport_rect.min, viewport_rect.max, col)
        cmd :: runtime.pop(&draw_list.cmd_buffer)
        runtime.array_insert(&draw_list.cmd_buffer, 0, cmd)
        // We need to create a command as CmdBuffer.back().IdxOffset won't be correct if we append to same command.
        draw_list_add_draw_cmd(draw_list)
        draw_list_pop_clip_rect(draw_list)
    }

    // Draw over sibling docking nodes in the same docking tree
    if window_must(window.root_window).dock_is_active {
        // Until DOCKING is ported, when no window is ever docked
        not_ported("RenderDimmedBackgroundBehindWindow over docked windows isn't ported")
    }
}

/** FindBottomMostVisibleWindowWithinBeginStack: the window drawn furthest back of those Begun within a window. */
find_bottom_most_visible_window_within_begin_stack :: fn(
    g : ptr[mut ImGuiContext],
    parent_window : ptr[mut ImGuiWindow]
) -> ptr[mut ImGuiWindow]? {
    bottom_most_visible_window := parent_window
    display_index :: find_window_display_index(g, parent_window)
    if display_index < 0 {
        return bottom_most_visible_window
    }
    for i in 0..=cast[usize](display_index) #reverse {
        // Bounds: the display index is one of g.windows', which the checks can't see
        if i >= g.windows.count {
            continue
        }
        window :: g.windows[i]
        if (window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
            continue
        }
        if !is_window_within_begin_stack_of(window, parent_window) {
            break
        }
        if is_window_active_and_visible(window)
            && get_window_display_layer(window) <= get_window_display_layer(parent_window) {
            bottom_most_visible_window = window
        }
    }
    return bottom_most_visible_window
}

/*
 * Important: AddWindowToDrawData() has not been called yet, meaning DockNodeHost windows need a
 * DrawList->ChannelsMerge() before usage. We call ChannelsMerge() lazily here as it is faster than doing a full
 * iteration of g.Windows[] prior to calling RenderDimmedBackgrounds().
 */
/** RenderDimmedBackgrounds: the dimming behind a modal popup or the Ctrl+Tab window list, as it fades in and out. */
render_dimmed_backgrounds :: fn(g : ptr[mut ImGuiContext]) {
    modal_window :: get_top_most_and_visible_popup_modal(g)
    if g.dim_bg_ratio <= 0 && g.nav_windowing_highlight_alpha <= 0 {
        return void
    }
    dim_bg_for_modal :: modal_window != null
    dim_bg_for_window_list :: match g.nav_windowing_target_anim {
        case Some(target_anim) => target_anim.active
        case None => false
    }
    if !dim_bg_for_modal && !dim_bg_for_window_list {
        return void
    }

    viewports_already_dimmed : Optional[ptr[mut ImGuiViewportP]][2]
    match modal_window {
        case Some(modal) => {
            // Draw dimming behind modal or a begin stack child, whichever comes first in draw order.
            dim_behind_window :: find_bottom_most_visible_window_within_begin_stack(g, modal) or_else modal
            render_dimmed_background_behind_window(
                g,
                dim_behind_window,
                get_color_u32_u32(g, modal.dc.modal_dim_bg_color, g.dim_bg_ratio)
            )
            viewports_already_dimmed[0] = modal.viewport
        }
        case None => {
            /*
             * dim_bg_for_window_list
             * Draw dimming behind Ctrl+Tab target window and behind Ctrl+Tab UI window
             */
            window :: window_must(g.nav_windowing_target_anim)
            render_dimmed_background_behind_window(g, window, get_color_u32(g, .NavWindowingDimBg, g.dim_bg_ratio))
            viewports_already_dimmed[0] = window.viewport
            match g.nav_windowing_list_window {
                case Some(list_window) => {
                    if list_window.active && list_window.viewport != null && list_window.viewport != window.viewport {
                        render_dimmed_background_behind_window(
                            g,
                            list_window,
                            get_color_u32(g, .NavWindowingDimBg, g.dim_bg_ratio)
                        )
                        viewports_already_dimmed[1] = list_window.viewport
                    }
                }
                case None => {}
            }

            // Draw border around Ctrl+Tab target window
            viewport :: window_must_viewport(window)
            distance :: g.font_size
            bb := window_rect(window)
            rect_expand(&bb, distance)
            if rect_get_width(&bb) >= viewport.size.x && rect_get_height(&bb) >= viewport.size.y {
                // If a window fits the entire viewport, adjust its highlight inward
                rect_expand(&bb, -distance - 1)
            }
            draw_list :: window.draw_list
            draw_list_channels_merge(draw_list)
            if draw_list.cmd_buffer.count == 0 {
                draw_list_add_draw_cmd(draw_list)
            }
            draw_list_push_clip_rect(draw_list, viewport.pos, viewport.pos + viewport.size, false)
            // FIXME-DPI
            draw_list_add_rect(
                draw_list,
                bb.min,
                bb.max,
                get_color_u32(g, .NavWindowingHighlight, g.nav_windowing_highlight_alpha),
                window.window_rounding,
                3,
                ImDrawFlags_None
            )
            draw_list_pop_clip_rect(draw_list)
        }
    }

    // Draw dimming background on _other_ viewports than the ones our windows are in
    for viewport in g.viewports {
        if viewports_already_dimmed[0] == viewport || viewports_already_dimmed[1] == viewport {
            continue
        }
        skip :: match modal_window {
            case Some(modal) => match viewport.window {
                case Some(viewport_window) => is_window_above(g, viewport_window, modal)
                case None => false
            }
            case None => false
        }
        if skip {
            continue
        }
        draw_list :: get_foreground_draw_list(g, cast[ptr[mut ImGuiViewport]](viewport)) or_else intrinsics.trap()
        dim_bg_col :: get_color_u32(
            g,
            if dim_bg_for_modal { ImGuiCol.ModalWindowDimBg } else { ImGuiCol.NavWindowingDimBg },
            g.dim_bg_ratio
        )
        draw_list_add_rect_filled(draw_list, viewport.pos, viewport.pos + viewport.size, dim_bg_col)
    }
}

/*
 * This is normally called by Render(). You may want to call it directly if you want to avoid calling Render() but the
 * gain will be very minimal.
 */
/** EndFrame: the frame's windows ended and sorted, a click on a window acted on, input cleared for the next frame. */
end_frame :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.initialized, "ImGui: end_frame before create_context")

    // Don't process EndFrame() multiple times.
    if g.frame_count_ended == g.frame_count {
        return void
    }
    if !im_assert_user_error(g, g.within_frame_scope, "Forgot to call ImGui::NewFrame()?") {
        return void
    }

    call_context_hooks(g, .EndFramePre)

    // [EXPERIMENTAL] Recover from errors
    if g.io.config_error_recovery {
        error_recovery_try_to_recover_state(g, &g.io.ctx.stack_sizes_in_new_frame)
    }
    error_check_end_frame_sanity_checks(g)
    error_check_end_frame_finalize_error_tooltip(g)

    // Notify Platform/OS when our Input Method Editor cursor has moved (e.g. CJK inputs using Microsoft IME)
    ime_data :: &g.io.ctx.platform_ime_data
    match g.platform_io.platform_set_ime_data_fn {
        case Some(set_ime_data_fn) => {
            if !platform_ime_data_equal(ime_data, &g.io.ctx.platform_ime_data_prev) {
                viewport :: find_viewport_by_id(g, ime_data.viewport_id)
                    or_else get_main_viewport(g) or_else intrinsics.trap()
                /*
                 * IMGUI_DEBUG_LOG_IO("[io] Calling Platform_SetImeDataFn(): WantVisible: %d, InputPos (%.2f,%.2f) for
                 * Viewport 0x%08X\n", ime_data->WantVisible, ime_data->InputPos.x, ime_data->InputPos.y, viewport->ID);
                 */
                set_ime_data_fn(g, viewport, ime_data)
            }
        }
        case None => {}
    }
    g.want_text_input_next_frame = if ime_data.want_text_input { 1 } else { 0 }

    // Hide and unfocus implicit/fallback "Debug" window if it hasn't been used
    g.within_frame_scope_with_implicit_window = false
    match g.current_window {
        case Some(current_window) => {
            if current_window.is_fallback_window && !current_window.write_accessed {
                current_window.active = false
                match g.nav_window {
                    case Some(nav_window) => {
                        if is_window(nav_window.root_window, current_window) {
                            focus_window(g, null)
                        }
                    }
                    case None => {}
                }
            }
        }
        case None => {}
    }
    end(g)

    /*
     * Update navigation: Ctrl+Tab, wrap-around requests
     * Until KEYBOARD/GAMEPAD NAVIGATION is ported
     */
    if IMGUI_NAVIGATION_PORTED {
        nav_end_frame(g)
    }

    /*
     * Update docking
     * Until DOCKING is ported
     */
    if IMGUI_DOCKING_PORTED {
        dock_context_end_frame(g)
    }

    set_current_viewport(g, null, null)

    // Drag and Drop: Elapse payload (if delivered, or if source stops being submitted)
    if g.drag_drop_active {
        is_delivered :: g.drag_drop_payload.delivery
        is_elapsed :: g.drag_drop_source_frame_count + 1 < g.frame_count
            && ((g.drag_drop_source_flags & ImGuiDragDropFlags_PayloadAutoExpire) != 0
                || g.drag_drop_mouse_button == -1
                || !is_mouse_down(g, cast[ImGuiMouseButton](g.drag_drop_mouse_button)))

        if is_delivered || is_elapsed {
            clear_drag_drop(g)
        }
    }

    /*
     * Drag and Drop: Fallback for missing source tooltip. This is not ideal but better than nothing.
     * If you want to handle source item disappearing: instead of submitting your description tooltip
     * in the BeginDragDropSource() block of the dragged item, you can submit them from a safe single spot
     * (e.g. end of your item loop, or before EndFrame) by reading payload data.
     * In the typical case, the contents of drag tooltip should be possible to infer solely from payload data.
     */
    if g.drag_drop_active
        && g.drag_drop_source_frame_count + 1 < g.frame_count
        && (g.drag_drop_source_flags & ImGuiDragDropFlags_SourceNoPreviewTooltip) == 0 {
        g.drag_drop_within_source = true
        set_tooltip(g, "...")
        g.drag_drop_within_source = false
    }

    // End frame
    g.within_frame_scope = false
    g.frame_count_ended = g.frame_count
    update_fonts_end_frame(g)

    // Initiate moving window + handle left-click and right-click focus
    update_mouse_moving_window_end_frame(g)

    // Update user-facing viewport list (g.Viewports -> g.PlatformIO.Viewports after filtering out some)
    update_viewports_end_frame(g)

    /*
     * Sort the window list so that all child windows are after their parent
     * We cannot do that on FocusWindow() because children may not exist yet
     */
    runtime.array_reset(&g.windows_temp_sort_buffer)
    runtime.array_reserve(&g.windows_temp_sort_buffer, g.windows.count)
    for window in g.windows {
        // if a child is active its parent will add it
        if window.active && (window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
            continue
        }
        add_window_to_sort_buffer(&g.windows_temp_sort_buffer, window)
    }

    /*
     * This usually assert if there is a mismatch between the ImGuiWindowFlags_ChildWindow / ParentWindow values and
     * DC.ChildWindows[] in parents, aka we've done something wrong.
     */
    assert(g.windows.count == g.windows_temp_sort_buffer.count, "ImGui: the sorted windows aren't all the windows")
    swapped :: g.windows
    g.windows = g.windows_temp_sort_buffer
    g.windows_temp_sort_buffer = swapped
    g.io.metrics_active_windows = g.windows_active_count

    update_textures_end_frame(g)

    // Unlock font atlas
    for atlas in g.font_atlases {
        atlas.locked = false
    }

    // Clear Input data for next frame
    g.io.mouse_pos_prev = g.io.mouse_pos
    g.io.app_focus_lost = false
    g.io.mouse_wheel = 0
    g.io.mouse_wheel_h = 0
    runtime.array_reset(&g.io.ctx.io.input_queue_characters)

    call_context_hooks(g, .EndFramePost)
}

/** Whether two ImGuiPlatformImeData are the same, as upstream's memcmp compares them. */
platform_ime_data_equal :: fn(a : ptr[ImGuiPlatformImeData], b : ptr[ImGuiPlatformImeData]) -> bool {
    return a.want_visible == b.want_visible
        && a.want_text_input == b.want_text_input
        && a.input_pos.x == b.input_pos.x
        && a.input_pos.y == b.input_pos.y
        && a.input_line_height == b.input_line_height
        && a.viewport_id == b.viewport_id
}

/*
 * Prepare the data for rendering so you can call GetDrawData()
 * (As with anything within the ImGui:: namespace this doesn't touch your GPU or graphics API at all:
 * it is the role of the ImGui_ImplXXXX_RenderDrawData() function provided by the renderer backend)
 */
/** Render: the frame ended, and each viewport's draw lists, back to front, gathered into its draw data. */
render :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.initialized, "ImGui: render before create_context")

    if g.frame_count_ended != g.frame_count {
        end_frame(g)
    }
    if g.frame_count_rendered == g.frame_count {
        return void
    }
    g.frame_count_rendered = g.frame_count

    g.io.metrics_render_windows = 0
    call_context_hooks(g, .RenderPre)

    // Add background ImDrawList (for each active viewport)
    for viewport in g.viewports {
        init_viewport_draw_data(g, viewport)
        if viewport.bg_fg_draw_lists[0] != null && viewport.bg_fg_draw_lists_last_frame_active[0] == g.frame_count {
            background :: get_background_draw_list(g, cast[ptr[mut ImGuiViewport]](viewport)) or_else intrinsics.trap()
            add_draw_list_to_viewport_layer(g, viewport, 0, background)
        }
    }

    // Draw modal/window whitening backgrounds
    render_dimmed_backgrounds(g)

    // Add ImDrawList to render
    windows_to_render_top_most : Optional[ptr[mut ImGuiWindow]][2]
    match g.nav_windowing_target {
        case Some(target) => {
            if (target.flags & ImGuiWindowFlags_NoBringToFrontOnFocus) == 0 {
                windows_to_render_top_most[0] = target.root_window_dock_tree
            }
            windows_to_render_top_most[1] = g.nav_windowing_list_window
        }
        case None => {}
    }
    for window in g.windows {
        if is_window_active_and_visible(window)
            && (window.flags & ImGuiWindowFlags_ChildWindow) == 0
            && !is_window(windows_to_render_top_most[0], window)
            && !is_window(windows_to_render_top_most[1], window) {
            add_root_window_to_draw_data(g, window)
        }
    }
    for maybe_top_most in windows_to_render_top_most {
        match maybe_top_most {
            case Some(top_most) => {
                // NavWindowingTarget is always temporarily displayed as the top-most window
                if is_window_active_and_visible(top_most) {
                    add_root_window_to_draw_data(g, top_most)
                }
            }
            case None => {}
        }
    }

    // Draw software mouse cursor if requested by io.MouseDrawCursor flag
    if g.io.mouse_draw_cursor && g.mouse_cursor != .None {
        render_mouse_cursor(
            g,
            g.io.mouse_pos,
            g.style.mouse_cursor_scale,
            g.mouse_cursor,
            IM_COL32_WHITE,
            IM_COL32_BLACK,
            im_col32(0, 0, 0, 48)
        )
    }

    // Setup ImDrawData structures for end-user
    g.io.metrics_render_vertices = 0
    g.io.metrics_render_indices = 0
    for viewport in g.viewports {
        flatten_draw_data_into_single_layer(&viewport.draw_data_builder)

        // Add foreground ImDrawList (for each active viewport)
        if viewport.bg_fg_draw_lists[1] != null && viewport.bg_fg_draw_lists_last_frame_active[1] == g.frame_count {
            foreground :: get_foreground_draw_list(g, cast[ptr[mut ImGuiViewport]](viewport)) or_else intrinsics.trap()
            add_draw_list_to_viewport_layer(g, viewport, 0, foreground)
        }

        /*
         * We call _PopUnusedDrawCmd() last thing, as RenderDimmedBackgrounds() rely on a valid command being there
         * (especially in docking branch).
         */
        draw_data :: &viewport.draw_data_p
        for draw_list in draw_data.cmd_lists {
            draw_list_pop_unused_draw_cmd(draw_list)
        }
        g.io.metrics_render_vertices += draw_data.total_vtx_count
        g.io.metrics_render_indices += draw_data.total_idx_count
    }

    if (g.io.backend_flags & ImGuiBackendFlags_RendererHasTextures) != 0 {
        for atlas in g.font_atlases {
            im_font_atlas_debug_log_texture_requests(g, atlas)
        }
    }

    call_context_hooks(g, .RenderPost)
}

/*
 * Calculate text size. Text can be multi-line. Optionally ignore text after a ## marker.
 * CalcTextSize("") should return ImVec2(0.0f, g.FontSize)
 */
/**
 * CalcTextSize: a label's size in the current font, its "##" part hidden when asked.
 *
 * @param wrap_width The width lines wrap at, in pixels; 0 or less for none.
 * @return Its size in pixels, the width rounded up to a whole pixel.
 */
calc_text_size :: fn(
    g : ptr[ImGuiContext],
    text : string,
    hide_text_after_double_hash : bool = false,
    wrap_width : f32 = -1.0
) -> ImVec2 {
    bytes :: string_bytes(text)
    // Hide anything after a '##' string
    text_display_end :: if hide_text_after_double_hash { find_rendered_text_end(bytes) } else { bytes.count }

    font_size :: g.font_size
    if text_display_end == 0 {
        return f32.[0.0, font_size]
    }
    font :: g.font or_return f32.[0.0, font_size]
    text_size := font_calc_text_size_a(
        font,
        font_size,
        FLT_MAX,
        wrap_width,
        string_of_bytes(bytes[0..<text_display_end])
    )

    /*
     * Round
     * (see 7b0bf230, 4622fa4b6, #791 for details about this.)
     * FIXME: Add a way to disable this.
     */
    text_size.x = im_ceil_fast(text_size.x)

    return text_size
}

/*
 * Find window given position, search front-to-back
 * - Typically write output back to g.HoveredWindow and g.HoveredWindowUnderMovingWindow.
 * - FIXME: Note that we have an inconsequential lag here: OuterRectClipped is updated in Begin(), so windows moved
 *   programmatically
 * with SetWindowPos() and not SetNextWindowPos() will have that rectangle lagging by a frame at the time
 * FindHoveredWindow() is called, aka before the next Begin(). Moving window isn't affected.
 * - The 'find_first_and_in_any_viewport = true' mode is only used by TestEngine. It is simpler to maintain here.
 */
/**
 * FindHoveredWindowEx.
 *
 * @param pos Where to look, in screen coordinates.
 * @param out_hovered_window Set to the frontmost window under pos, or null.
 * @param out_hovered_window_under_moving_window Set to the frontmost window under pos that's not the one being dragged
 *   or docked in it, or null; null not to ask.
 */
find_hovered_window_ex :: fn(
    g : ptr[mut ImGuiContext],
    pos : ImVec2,
    find_first_and_in_any_viewport : bool,
    out_hovered_window : ptr[mut ptr[mut ImGuiWindow]?],
    out_hovered_window_under_moving_window : ptr[mut ptr[mut ImGuiWindow]?]?
) {
    hovered_window : ptr[mut ImGuiWindow]? = null
    hovered_window_under_moving_window : ptr[mut ImGuiWindow]? = null

    /*
     * Special handling for the window being moved: Ignore the mouse viewport check (because it may reset/lose its
     * viewport during the undocking frame)
     */
    backup_moving_window_viewport : ptr[mut ImGuiViewportP]? = null
    if !find_first_and_in_any_viewport {
        match g.moving_window {
            case Some(moving_window) => {
                backup_moving_window_viewport = moving_window.viewport
                moving_window.viewport = g.mouse_viewport
                if (moving_window.flags & ImGuiWindowFlags_NoMouseInputs) == 0 {
                    hovered_window = moving_window
                }
            }
            case None => {}
        }
    }

    padding_regular :: g.style.touch_extra_padding
    padding_for_resize :: f32.[
        max(g.style.touch_extra_padding.x, g.style.window_border_hover_padding),
        max(g.style.touch_extra_padding.y, g.style.window_border_hover_padding)
    ]
    for window in g.windows #reverse {
        if !window.was_active || window.hidden {
            continue
        }
        if (window.flags & ImGuiWindowFlags_NoMouseInputs) != 0 {
            continue
        }
        assert(window.viewport != null, "ImGui: a window without a viewport")
        if window.viewport != g.mouse_viewport {
            continue
        }

        /*
         * Using the clipped AABB, a child window will typically be clipped by its parent (not always)
         * FIXME: Could use window's AllowResizeFlags to pad independently on each axis?
         */
        hit_padding :: if (window.flags & (ImGuiWindowFlags_NoResize | ImGuiWindowFlags_AlwaysAutoResize)) != 0 {
            padding_regular
        }
        else {
            padding_for_resize
        }
        if !rect_contains_with_pad(&window.outer_rect_clipped, pos, hit_padding) {
            continue
        }

        /*
         * Support for one rectangular hole in any given window
         * FIXME: Consider generalizing hit-testing override (with more generic data, callback, etc.) (#1512)
         */
        if window.hit_test_hole_size.x != 0 {
            hole_pos :: f32.[
                window.pos.x + cast[f32](window.hit_test_hole_offset.x),
                window.pos.y + cast[f32](window.hit_test_hole_offset.y)
            ]
            hole_size :: f32.[cast[f32](window.hit_test_hole_size.x), cast[f32](window.hit_test_hole_size.y)]
            if rect_contains(ImRect.{hole_pos, hole_pos + hole_size}, pos) {
                continue
            }
        }

        if find_first_and_in_any_viewport {
            hovered_window = window
            break
        }
        else {
            if hovered_window == null {
                hovered_window = window
            }
            if hovered_window_under_moving_window == null {
                under :: match g.moving_window {
                    case Some(moving_window) => window.root_window_dock_tree != moving_window.root_window_dock_tree
                    case None => true
                }
                if under {
                    hovered_window_under_moving_window = window
                }
            }
            if hovered_window != null && hovered_window_under_moving_window != null {
                break
            }
        }
    }

    out_hovered_window^ = hovered_window
    match out_hovered_window_under_moving_window {
        case Some(out_under) => {
            out_under^ = hovered_window_under_moving_window
        }
        case None => {}
    }
    if !find_first_and_in_any_viewport {
        match g.moving_window {
            case Some(moving_window) => {
                moving_window.viewport = backup_moving_window_viewport
            }
            case None => {}
        }
    }
}

/** IsItemActive: whether the last item is the active one (held, or being edited). */
is_item_active :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if g.active_id != 0 {
        return g.active_id == g.last_item_data.id
    }
    return false
}

/** IsItemActivated: whether the last item became the active one this frame. */
is_item_activated :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if g.active_id != 0 {
        if g.active_id == g.last_item_data.id && g.active_id_previous_frame != g.last_item_data.id {
            return true
        }
    }
    return false
}

/** IsItemDeactivated: whether the last item stopped being the active one this frame. */
is_item_deactivated :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HasDeactivated) != 0 {
        return (g.last_item_data.status_flags & ImGuiItemStatusFlags_Deactivated) != 0
    }
    return g.deactivated_item_data.id == g.last_item_data.id
        && g.last_item_data.id != 0
        && g.deactivated_item_data.elapse_frame >= g.frame_count
}

/*
 * Since 1.92.9: consider using NoLiveEdit flags if all you need to that values are not written bo backing variable
 * while typing.
 */
/** IsItemDeactivatedAfterEdit: whether the last item stopped being active this frame, having changed its value. */
is_item_deactivated_after_edit :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return is_item_deactivated(g) && g.deactivated_item_data.has_been_edited_before
}

// == (GetItemID() == GetFocusID() && GetFocusID() != 0)
/** IsItemFocused: whether the last item has the keyboard/gamepad navigation's focus. */
is_item_focused :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if g.nav_id != g.last_item_data.id || g.nav_id == 0 {
        return false
    }

    /*
     * Special handling for the dummy item after Begin() which represents the title bar or tab.
     * When the window is collapsed (SkipItems==true) that last item will never be overwritten so we need to detect the
     * case.
     */
    window :: current_window_must(g)
    if g.last_item_data.id == window.id && window.write_accessed {
        return false
    }

    return true
}

/** IsItemDisabled: whether the last item was submitted disabled (BeginDisabled). */
is_item_disabled :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return (g.last_item_data.item_flags & ImGuiItemFlags_Disabled) != 0
}

/*
 * Important: this can be useful but it is NOT equivalent to the behavior of e.g.Button()!
 * Most widgets have specific reactions based on mouse-up/down state, mouse position etc.
 */
/** IsItemClicked: whether a mouse button was clicked this frame over the last item. */
is_item_clicked :: fn(g : ptr[mut ImGuiContext], mouse_button : ImGuiMouseButton = .Left) -> bool {
    return is_mouse_clicked(g, mouse_button, false) && is_item_hovered(g, ImGuiHoveredFlags_None)
}

/** IsItemToggledOpen: whether the last item (a tree node or collapsing header) was opened or closed this frame. */
is_item_toggled_open :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return (g.last_item_data.status_flags & ImGuiItemStatusFlags_ToggledOpen) != 0
}

/*
 * Call after a Selectable() or TreeNode() items inside a BeginMultiSelect()/EndMultiSelect() scope.
 * - Useful if you need the per-item information before reaching EndMultiSelect(), e.g. for rendering purpose.
 * Outside of a multi-select block:
 * - It would be misleading/ambiguous to report this signal, as widgets return e.g. a pressed event,
 * and user code is in charge of altering selection in ways we cannot predict.
 * Prefer using 'if (IsItemClicked() && !IsItemToggledOpen())' for a manual reimplementation of selection.
 */
/** IsItemToggledSelection: whether the last item's selection changed this frame, inside BeginMultiSelect only. */
is_item_toggled_selection :: fn(g : ptr[mut ImGuiContext]) -> bool {
    // Can only be used inside a BeginMultiSelect()/EndMultiSelect()
    assert(g.current_multi_select != null, "inside BeginMultiSelect()/EndMultiSelect()")
    return (g.last_item_data.status_flags & ImGuiItemStatusFlags_ToggledSelection) != 0
}

/*
 * IMPORTANT: If you are trying to check whether your mouse should be dispatched to Dear ImGui or to your underlying
 * app, you should not use this function! Use the 'io.WantCaptureMouse' boolean for that!
 * Refer to FAQ entry "How can I tell whether to dispatch mouse/keyboard to Dear ImGui or my application?" for details.
 */
/** IsAnyItemHovered: whether any item is hovered, this frame or last. */
is_any_item_hovered :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.hovered_id != 0 || g.hovered_id_previous_frame != 0
}

/** IsAnyItemActive: whether any item is active. */
is_any_item_active :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.active_id != 0
}

/** IsAnyItemFocused: whether any item has the navigation focus, with the navigation cursor showing. */
is_any_item_focused :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.nav_id != 0 && g.nav_cursor_visible
}

/** IsItemVisible: whether the last item wasn't clipped. */
is_item_visible :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return (g.last_item_data.status_flags & ImGuiItemStatusFlags_Visible) != 0
}

/** IsItemEdited: whether the last item changed its value this frame. */
is_item_edited :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return (g.last_item_data.status_flags & ImGuiItemStatusFlags_Edited) != 0
}

/*
 * Allow next item to be overlapped by subsequent items.
 * This works by requiring HoveredId to match for two subsequent frames,
 * so if a following items overwrite it our interactions will naturally be disabled.
 */
/** SetNextItemAllowOverlap: the next item may be overlapped by items submitted after it. */
set_next_item_allow_overlap :: fn(g : ptr[mut ImGuiContext]) {
    g.next_item_data.item_flags_set |= ImGuiItemFlags_AllowOverlap
}

/*
 * This is a shortcut for not taking ownership of 100+ keys, frequently used by drag operations.
 * FIXME: It might be undesirable that this will likely disable KeyOwner-aware shortcuts systems. Consider a more
 * fine-tuned version if needed?
 */
/**
 * SetActiveIdUsingAllKeyboardKeys: the active item takes every key and the navigation directions, while it's active.
 */
set_active_id_using_all_keyboard_keys :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.active_id != 0, "an item is active")
    g.active_id_using_nav_dir_mask = (1 << cast[u32](ImGuiDir.Left))
        | (1 << cast[u32](ImGuiDir.Right))
        | (1 << cast[u32](ImGuiDir.Up))
        | (1 << cast[u32](ImGuiDir.Down))
    g.active_id_using_all_keyboard_keys = true
    // Until NAVIGATION is ported
    if IMGUI_NAVIGATION_PORTED {
        nav_move_request_cancel(g)
    }
}

/** GetItemID: the last item's ID, 0 for one without. */
get_item_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    return g.last_item_data.id
}

/** GetItemRectMin: the last item's top left, in screen coordinates. */
get_item_rect_min :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    return g.last_item_data.rect.min
}

/** GetItemRectMax: the last item's bottom right, in screen coordinates. */
get_item_rect_max :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    return g.last_item_data.rect.max
}

/** GetItemRectSize: the last item's size, in pixels. */
get_item_rect_size :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    return rect_get_size(&g.last_item_data.rect)
}

/** GetItemFlags: the last item's item flags. */
get_item_flags :: fn(g : ptr[mut ImGuiContext]) -> ImGuiItemFlags {
    return g.last_item_data.item_flags
}

/*
 * Prior to v1.90 2023/10/16, the BeginChild() function took a 'bool border = false' parameter instead of
 * 'ImGuiChildFlags child_flags = 0'. ImGuiChildFlags_Borders is defined as always == 1 in order to allow old code
 * passing 'true'. Read comments in imgui.h for details!
 */
/**
 * BeginChild: a child window, inside the current one, for items to go into until end_child.
 *
 * @param str_id Its name, hashed with the current ID stack, so the same name in another window is another child.
 * @param size_arg Its size: 0 on an axis fills what's left of the parent on it, or fits the contents with
 *     ImGuiChildFlags_AutoResizeX/Y; a negative value is what's left less that much.
 * @return Whether its contents can be seen. end_child has to be called either way.
 */
begin_child :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    size_arg : ImVec2 = f32.[0, 0],
    child_flags : ImGuiChildFlags = 0,
    window_flags : ImGuiWindowFlags = 0
) -> bool {
    id :: window_get_id(g, get_current_window(g), str_id)
    return begin_child_ex(g, str_id, id, size_arg, child_flags, window_flags)
}

/** BeginChild, by an ID made by the caller: begin_child's, the child named by its ID alone. */
begin_child_id :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    size_arg : ImVec2 = f32.[0, 0],
    child_flags : ImGuiChildFlags = 0,
    window_flags : ImGuiWindowFlags = 0
) -> bool {
    return begin_child_ex(g, null, id, size_arg, child_flags, window_flags)
}

/**
 * BeginChildEx: begin_child's work, for a child known by its ID, and by a name when there is one.
 *
 * @param name What the child's window name is made from, with the parent's name and the ID; null names it by the
 *     ID alone.
 * @param id Its ID; not 0.
 */
begin_child_ex :: fn(
    g : ptr[mut ImGuiContext],
    name : string?,
    id : ImGuiID,
    size_arg : ImVec2,
    child_flags : ImGuiChildFlags,
    window_flags : ImGuiWindowFlags
) -> bool {
    parent_window :: current_window_must(g)
    assert(id != 0, "ImGui: begin_child_ex with ID 0")
    child_flags := child_flags
    window_flags := window_flags

    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasChildFlags) != 0 {
        child_flags = (child_flags | g.next_window_data.child_flags_set) & ~g.next_window_data.child_flags_clear
    }

    /*
     * Sanity check as it is likely that some user will accidentally pass ImGuiWindowFlags into the ImGuiChildFlags
     * argument.
     */
    ImGuiChildFlags_SupportedMask_ :: ImGuiChildFlags_Borders
        | ImGuiChildFlags_AlwaysUseWindowPadding
        | ImGuiChildFlags_ResizeX
        | ImGuiChildFlags_ResizeY
        | ImGuiChildFlags_AutoResizeX
        | ImGuiChildFlags_AutoResizeY
        | ImGuiChildFlags_AlwaysAutoResize
        | ImGuiChildFlags_FrameStyle
        | ImGuiChildFlags_NavFlattened
    assert(
        (child_flags & ~ImGuiChildFlags_SupportedMask_) == 0,
        "Illegal ImGuiChildFlags value. Did you pass ImGuiWindowFlags values instead of ImGuiChildFlags?"
    )
    assert(
        (window_flags & ImGuiWindowFlags_AlwaysAutoResize) == 0,
        "Cannot specify ImGuiWindowFlags_AlwaysAutoResize for BeginChild(). Use ImGuiChildFlags_AlwaysAutoResize!"
    )
    if (child_flags & ImGuiChildFlags_AlwaysAutoResize) != 0 {
        assert(
            (child_flags & (ImGuiChildFlags_ResizeX | ImGuiChildFlags_ResizeY)) == 0,
            "Cannot use ImGuiChildFlags_ResizeX or ImGuiChildFlags_ResizeY with ImGuiChildFlags_AlwaysAutoResize!"
        )
        assert(
            (child_flags & (ImGuiChildFlags_AutoResizeX | ImGuiChildFlags_AutoResizeY)) != 0,
            "Must use ImGuiChildFlags_AutoResizeX or ImGuiChildFlags_AutoResizeY with ImGuiChildFlags_AlwaysAutoResize!"
        )
    }
    if (child_flags & ImGuiChildFlags_AutoResizeX) != 0 {
        child_flags &= ~ImGuiChildFlags_ResizeX
    }
    if (child_flags & ImGuiChildFlags_AutoResizeY) != 0 {
        child_flags &= ~ImGuiChildFlags_ResizeY
    }

    // Set window flags
    window_flags |= ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoDocking
    // Inherit the NoMove flag
    window_flags |= parent_window.flags & ImGuiWindowFlags_NoMove
    if (child_flags & (ImGuiChildFlags_AutoResizeX | ImGuiChildFlags_AutoResizeY | ImGuiChildFlags_AlwaysAutoResize))
        != 0 {
        // FIXME: Would be sane to not make single-axis flag set this. (#9355)
        window_flags |= ImGuiWindowFlags_AlwaysAutoResize
    }
    if (child_flags & (ImGuiChildFlags_ResizeX | ImGuiChildFlags_ResizeY)) == 0 {
        window_flags |= ImGuiWindowFlags_NoResize | ImGuiWindowFlags_NoSavedSettings
    }

    // Special framed style
    if (child_flags & ImGuiChildFlags_FrameStyle) != 0 {
        push_style_color(g, .ChildBg, g.style.colors[cast[usize](ImGuiCol.FrameBg)])
        push_style_var_float(g, .ChildRounding, g.style.frame_rounding)
        push_style_var_float(g, .ChildBorderSize, g.style.frame_border_size)
        push_style_var(g, .WindowPadding, g.style.frame_padding)
        child_flags |= ImGuiChildFlags_Borders | ImGuiChildFlags_AlwaysUseWindowPadding
        window_flags |= ImGuiWindowFlags_NoMove
    }

    /*
     * Forward size
     * Important: Begin() has special processing to switch condition to ImGuiCond_FirstUseEver for a given axis when
     * ImGuiChildFlags_ResizeXXX is set. (the alternative would to store conditional flags per axis, which is possible
     * but more code) Clamp available size so a non-positive default doesn't enable auto-fit on an axis without
     * AutoResizeX/Y.
     */
    size_avail :: linalg.maximum(get_content_region_avail(g), f32.[4, 4])
    size_default :: f32.[
        if (child_flags & ImGuiChildFlags_AutoResizeX) != 0 { 0.0 } else { size_avail.x },
        if (child_flags & ImGuiChildFlags_AutoResizeY) != 0 { 0.0 } else { size_avail.y }
    ]
    size := calc_item_size(g, size_arg, size_default.x, size_default.y)

    /*
     * A SetNextWindowSize() call always has priority (#8020)
     * (since the code in Begin() never supported SizeVal==0.0f aka auto-resize via SetNextWindowSize() call, we don't
     * support it here for now) FIXME: We only support ImGuiCond_Always in this path. Supporting other paths would
     * requires to obtain window pointer.
     */
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSize) != 0
        && (g.next_window_data.size_cond & .Always) != .None {
        if g.next_window_data.size_val.x > 0 {
            size.x = g.next_window_data.size_val.x
            child_flags &= ~ImGuiChildFlags_ResizeX
        }
        if g.next_window_data.size_val.y > 0 {
            size.y = g.next_window_data.size_val.y
            child_flags &= ~ImGuiChildFlags_ResizeY
        }
    }
    set_next_window_size(g, size)
    set_next_window_child_flags(g, child_flags, true)

    /*
     * Build up name. If you need to append to a same child from multiple location in the ID stack, use
     * BeginChild(ImGuiID id) with a stable value. FIXME: 2023/11/14: commented out shorted version. We had an issue
     * with multiple ### in child window path names, which the trailing hash helped workaround. e.g.
     * "ParentName###ParentIdentifier/ChildName###ChildIdentifier" would get hashed incorrectly by ImHashStr(), trailing
     * _%08X somehow fixes it.
     */
    parent_name :: window_name(parent_window)
    // Upstream formats into its temporary buffer; this is a string the port frees after begin.
    temp_window_name :: match name {
        case Some(it) => strings.format("%/%_%{08X}", parent_name, it, id) or_else intrinsics.trap()
        case None => strings.format("%/%{08X}", parent_name, id) or_else intrinsics.trap()
    }

    // Set style
    backup_border_size :: g.style.child_border_size
    if (child_flags & ImGuiChildFlags_Borders) == 0 {
        g.style.child_border_size = 0
    }

    // Begin into window
    ret :: begin(g, temp_window_name, null, window_flags)
    strings.free_string(temp_window_name)

    // Restore style
    g.style.child_border_size = backup_border_size
    if (child_flags & ImGuiChildFlags_FrameStyle) != 0 {
        pop_style_var(g, 3)
        pop_style_color(g, 1)
    }

    child_window :: current_window_must(g)
    child_window.child_id = id

    /*
     * Set the cursor to handle case where the user called SetNextWindowPos()+BeginChild() manually.
     * While this is not really documented/defined, it seems that the expected thing to do.
     */
    if child_window.begin_count == 1 {
        parent_window.dc.cursor_pos = child_window.pos
    }

    /*
     * Process navigation-in immediately so NavInit can run on first frame
     * Can enter a child if (A) it has navigable items or (B) it can be scrolled.
     */
    temp_id_for_activation :: im_hash_str("##Child", id)
    if g.active_id == temp_id_for_activation {
        clear_active_id(g)
    }
    if g.nav_activate_id == id
        && (child_flags & ImGuiChildFlags_NavFlattened) == 0
        && (child_window.dc.nav_layers_active_mask != 0 || child_window.dc.nav_window_has_scroll_y) {
        focus_window(g, child_window)
        // Until KEYBOARD/GAMEPAD NAVIGATION is ported
        if IMGUI_NAVIGATION_PORTED {
            nav_init_window(g, child_window, false)
        }
        // Steal ActiveId with another arbitrary id so that key-press won't activate child item
        set_active_id(g, temp_id_for_activation, child_window)
        g.active_id_source = g.nav_input_source
    }
    return ret
}

/** EndChild: the current child window's done; it's an item of its parent from here, its size the item's. */
end_child :: fn(g : ptr[mut ImGuiContext]) {
    child_window :: current_window_must(g)

    backup_within_end_child_id :: g.within_end_child_id
    // Mismatched BeginChild()/EndChild() calls
    assert((child_window.flags & ImGuiWindowFlags_ChildWindow) != 0, "ImGui: end_child without begin_child")

    g.within_end_child_id = child_window.id
    child_size :: child_window.size
    end(g)
    if child_window.begin_count == 1 {
        parent_window :: current_window_must(g)
        bb :: ImRect.{parent_window.dc.cursor_pos, parent_window.dc.cursor_pos + child_size}
        item_size(g, child_size)
        nav_flattened :: (child_window.child_flags & ImGuiChildFlags_NavFlattened) != 0
        if (child_window.dc.nav_layers_active_mask != 0 || child_window.dc.nav_window_has_scroll_y) && !nav_flattened {
            _ = item_add(g, bb, child_window.child_id)
            render_nav_cursor(g, bb, child_window.child_id, ImGuiNavRenderCursorFlags_None, -1)

            /*
             * When browsing a window that has no activable items (scroll only) we keep a highlight on the child (pass
             * g.NavId to trick into always displaying)
             */
            if child_window.dc.nav_layers_active_mask == 0 && g.nav_window == child_window {
                render_nav_cursor(
                    g,
                    ImRect.{bb.min - f32.[2, 2], bb.max + f32.[2, 2]},
                    g.nav_id,
                    ImGuiNavRenderCursorFlags_Compact,
                    -1
                )
            }
        }
        else {
            /*
             * Not navigable into
             * - This is a bit of a fringe use case, mostly useful for undecorated, non-scrolling contents childs, or
             *   empty childs.
             * - We could later decide to not apply this path if ImGuiChildFlags_FrameStyle or ImGuiChildFlags_Borders
             *   is set.
             */
            _ = item_add(g, bb, child_window.child_id, null, ImGuiItemFlags_NoNav)

            // But when flattened we directly reach items, adjust active layer mask accordingly
            if nav_flattened {
                parent_window.dc.nav_layers_active_mask_next |= child_window.dc.nav_layers_active_mask_next
            }
        }
        if g.hovered_window == child_window {
            g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredWindow
        }
        child_window.dc.child_item_status_flags = g.last_item_data.status_flags
        /*
         * SetLastItemDataForChildWindowItem(child_window, child_window->Rect()); // Not needed, effectively done by
         * ItemAdd()
         */
    }
    else {
        set_last_item_data_for_child_window_item(g, child_window, window_rect(child_window))
    }

    g.within_end_child_id = backup_within_end_child_id
    // To enforce a carriage return
    g.log_line_pos_y = -FLT_MAX
}

/**
 * FindFrontMostVisibleChildWindow: the last child Begun and still shown, looked for down the children; the window
 * itself when it has none.
 */
find_front_most_visible_child_window :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow] {
    for n in 0..<window.dc.child_windows.count #reverse {
        if is_window_active_and_visible(window.dc.child_windows[n]) {
            return find_front_most_visible_child_window(window.dc.child_windows[n])
        }
    }
    return window
}

/** An ImGuiCond less some of its bits, as upstream's flags & ~bits. */
cond_without :: fn(flags : ImGuiCond, bits : ImGuiCond) -> ImGuiCond {
    return cast[ImGuiCond](cast[u32](flags) & ~cast[u32](bits))
}

/** SetWindowConditionAllowFlags: which conditions a Set*() call to the window still takes, added to or taken away. */
set_window_condition_allow_flags :: fn(window : ptr[mut ImGuiWindow], flags : ImGuiCond, enabled : bool) {
    window.set_window_pos_allow_flags = if enabled {
        window.set_window_pos_allow_flags | flags
    }
    else {
        cond_without(window.set_window_pos_allow_flags, flags)
    }
    window.set_window_size_allow_flags = if enabled {
        window.set_window_size_allow_flags | flags
    }
    else {
        cond_without(window.set_window_size_allow_flags, flags)
    }
    window.set_window_collapsed_allow_flags = if enabled {
        window.set_window_collapsed_allow_flags | flags
    }
    else {
        cond_without(window.set_window_collapsed_allow_flags, flags)
    }
    window.set_window_dock_allow_flags = if enabled {
        window.set_window_dock_allow_flags | flags
    }
    else {
        cond_without(window.set_window_dock_allow_flags, flags)
    }
}

/** FindWindowByID: the window with that ID, from any frame; null when there's none. */
find_window_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiWindow]? {
    window :: storage_get_void_ptr(&g.windows_by_id, id)
    if window == null {
        return null
    }
    return cast[ptr[mut ImGuiWindow]](window)
}

/** FindWindowByName: the window by a name, as begin hashes it; none when there's none. */
find_window_by_name :: fn(g : ptr[mut ImGuiContext], name : string) -> ptr[mut ImGuiWindow]? {
    id :: im_hash_str(name, 0)
    return find_window_by_id(g, id)
}

/**
 * A window's name, as Begin was last given it with its title shown: its buffer up to the first 0, as upstream's
 * strlen reads it, since a rename to a shorter name (im_strdupcpy) keeps the buffer and the old name's tail after it.
 */
window_name :: fn(window : ptr[ImGuiWindow]) -> string {
    for i in 0..<window.name.count {
        if window.name[i] == 0 {
            return string_of_bytes(window.name[0..<i])
        }
    }
    return string_of_bytes(window.name)
}

/** ApplyWindowSettings: a window's place, size and collapsed state from its .ini settings, when there are some. */
apply_window_settings :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    settings : ptr[mut ImGuiWindowSettings]?
) {
    match settings {
        case Some(it) => {
            main_viewport :: main_viewport_p(g)
            window.viewport_pos = main_viewport.pos
            if it.viewport_id != 0 {
                window.viewport_id = it.viewport_id
                window.viewport_pos = f32.[cast[f32](it.viewport_pos.x), cast[f32](it.viewport_pos.y)]
            }
            window.pos = im_trunc_vec2(
                f32.[cast[f32](it.pos.x) + window.viewport_pos.x, cast[f32](it.pos.y) + window.viewport_pos.y]
            )
            if it.size.x > 0 && it.size.y > 0 {
                window.size_full = im_trunc_vec2(f32.[cast[f32](it.size.x), cast[f32](it.size.y)])
                window.size = window.size_full
                window.auto_fit_frames_x = 0
                window.auto_fit_frames_y = 0
            }
            window.collapsed = it.collapsed
            window.dock_id = it.dock_id
            window.dock_order = it.dock_order
            set_window_condition_allow_flags(window, .FirstUseEver, false)
        }
        case None => {}
    }

    // So first call to CalcWindowContentSizes() doesn't return crazy values
    window.dc.cursor_start_pos = window.pos
    window.dc.cursor_max_pos = window.pos
    window.dc.ideal_max_pos = window.pos
    if (window.flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 {
        window.auto_fit_frames_x = 2
        window.auto_fit_frames_y = 2
        window.auto_fit_only_grows = false
    }
    else {
        window.auto_fit_frames_x = if window.size.x <= 0 { 2 } else { 0 }
        window.auto_fit_frames_y = if window.size.y <= 0 { 2 } else { 0 }
        window.auto_fit_only_grows = window.auto_fit_frames_x > 0 || window.auto_fit_frames_y > 0
    }
}

/*
 * Note that 'settings' may be NULL.
 * Sets _Once, _Appearing, _FirstUseEver. _FirstUseEver will be cleared again if there are settings.
 */
init_or_load_window_settings :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    settings : ptr[mut ImGuiWindowSettings]?
) {
    /*
     * Initial window state with e.g. default/arbitrary window position
     * Use SetNextWindowPos() with the appropriate condition flag to change the initial position of a window.
     */
    main_viewport :: main_viewport_p(g)
    window.pos = main_viewport.pos + f32.[60, 60]
    window.size = f32.[0, 0]
    window.size_full = f32.[0, 0]
    window.viewport_pos = main_viewport.pos
    all_conditions :: ImGuiCond.Always | .Once | .FirstUseEver | .Appearing
    window.set_window_pos_allow_flags = all_conditions
    window.set_window_size_allow_flags = all_conditions
    window.set_window_collapsed_allow_flags = all_conditions
    window.set_window_dock_allow_flags = all_conditions
    apply_window_settings(g, window, settings)
    match settings {
        case Some(it) => it.last_used_date = g.session_date
        case None => {}
    }
}

/** CreateNewWindow: a window the first time it's Begun, from its .ini settings when it has some. */
create_new_window :: fn(g : ptr[mut ImGuiContext], name : string, flags : ImGuiWindowFlags) -> ptr[mut ImGuiWindow] {
    /*
     * Create window the first time
     * IMGUI_DEBUG_LOG("CreateNewWindow '%s', flags = 0x%08X\n", name, flags);
     */
    window :: make_window(g, name)
    window.flags = flags
    storage_set_void_ptr(&g.windows_by_id, window.id, window)

    settings : ptr[mut ImGuiWindowSettings]? = null
    // Until SETTINGS is ported
    if IMGUI_SETTINGS_PORTED && (flags & ImGuiWindowFlags_NoSavedSettings) == 0 {
        settings = find_window_settings_by_window(g, window)
        match settings {
            case Some(it) => window.settings_offset = chunk_stream_offset_from_ptr(&g.settings_windows, it)
            case None => {}
        }
    }

    init_or_load_window_settings(g, window, settings)

    if (flags & ImGuiWindowFlags_NoBringToFrontOnFocus) != 0 {
        // Quite slow but rare and only once
        array_insert(&g.windows, 0, window)
    }
    else {
        array_add(&g.windows, window)
    }

    return window
}

/** GetWindowForTitleDisplay: the window whose title a window shows: a dock host's visible window, else itself. */
get_window_for_title_display :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow]? {
    match window.dock_node_as_host {
        case Some(node) => return node.visible_window
        case None => return window
    }
}

/** GetWindowForTitleAndMenuHeight: the window whose title and menu bars a window's minimum height counts. */
get_window_for_title_and_menu_height :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow] {
    match window.dock_node_as_host {
        case Some(node) => return node.visible_window or_else window
        case None => return window
    }
}

/** CalcWindowMinSize: the least a window may be, at least its bars' height. */
calc_window_min_size :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    /*
     * We give windows non-zero minimum size to facilitate understanding problematic cases (e.g. empty popups)
     * FIXME: Essentially we want to restrict manual resizing to WindowMinSize+Decoration, and allow api resizing to be
     * smaller. Perhaps should tend further a neater test for this.
     */
    size_min : ImVec2
    if (window.flags & ImGuiWindowFlags_ChildWindow) != 0 && (window.flags & ImGuiWindowFlags_Popup) == 0 {
        size_min.x = if (window.child_flags & ImGuiChildFlags_ResizeX) != 0 {
            g.style.window_min_size.x
        }
        else {
            IMGUI_WINDOW_HARD_MIN_SIZE
        }
        size_min.y = if (window.child_flags & ImGuiChildFlags_ResizeY) != 0 {
            g.style.window_min_size.y
        }
        else {
            IMGUI_WINDOW_HARD_MIN_SIZE
        }
    }
    else {
        size_min.x = if (window.flags & ImGuiWindowFlags_AlwaysAutoResize) == 0 {
            g.style.window_min_size.x
        }
        else {
            IMGUI_WINDOW_HARD_MIN_SIZE
        }
        size_min.y = if (window.flags & ImGuiWindowFlags_AlwaysAutoResize) == 0 {
            g.style.window_min_size.y
        }
        else {
            IMGUI_WINDOW_HARD_MIN_SIZE
        }
    }

    // Reduce artifacts with very small windows
    window_for_height :: get_window_for_title_and_menu_height(window)
    size_min.y = max(
        size_min.y,
        window_for_height.title_bar_height
            + window_for_height.menu_bar_height
            + max(cast[f32](0), g.style.window_rounding - 1)
    )
    return size_min
}

/**
 * CalcWindowSizeAfterConstraint: a size the window's constraints (set_next_window_size_constraints) and least size
 * allow.
 *
 * @param resize_axis_mask The axes being resized, bit 0 for x and bit 1 for y, passed to a size callback.
 */
calc_window_size_after_constraint :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size_desired : ImVec2,
    resize_axis_mask : i32
) -> ImVec2 {
    new_size := size_desired
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSizeConstraint) != 0 {
        // See comments in SetNextWindowSizeConstraints() for details about setting size_min an size_max.
        cr :: g.next_window_data.size_constraint_rect
        new_size.x = if cr.min.x >= 0 && cr.max.x >= 0 {
            base.clamp(new_size.x, cr.min.x, cr.max.x)
        }
        else {
            window.size_full.x
        }
        new_size.y = if cr.min.y >= 0 && cr.max.y >= 0 {
            base.clamp(new_size.y, cr.min.y, cr.max.y)
        }
        else {
            window.size_full.y
        }
        match g.next_window_data.size_callback {
            case Some(callback) => {
                data := ImGuiSizeCallbackData.{}
                data.user_data = g.next_window_data.size_callback_user_data
                data.pos = window.pos
                data.current_size = window.size_full
                data.desired_size = new_size
                data.resize_axis_mask = resize_axis_mask & 0x03
                callback(&data)
                new_size = data.desired_size
            }
            case None => {}
        }
        new_size.x = im_trunc(new_size.x)
        new_size.y = im_trunc(new_size.y)
    }

    // Minimum size
    size_min :: calc_window_min_size(g, window)
    return linalg.maximum(new_size, size_min)
}

/**
 * CalcWindowContentSizes: what the window's items took up last frame, or its explicit content size; kept as it was
 * while it's collapsed or hidden.
 */
calc_window_content_sizes :: fn(
    window : ptr[mut ImGuiWindow],
    content_size_current : ptr[mut ImVec2],
    content_size_ideal : ptr[mut ImVec2]
) {
    preserve_old_content_sizes := false
    if window.collapsed && window.auto_fit_frames_x <= 0 && window.auto_fit_frames_y <= 0 {
        preserve_old_content_sizes = true
    }
    else if window.hidden && window.hidden_frames_cannot_skip_items == 0 && window.hidden_frames_can_skip_items > 0 {
        preserve_old_content_sizes = true
    }
    if preserve_old_content_sizes {
        content_size_current^ = window.content_size
        content_size_ideal^ = window.content_size_ideal
        return void
    }

    dc :: &window.dc
    explicit :: window.content_size_explicit
    content_size_current.x = if explicit.x != 0 {
        explicit.x
    }
    else {
        im_trunc64(dc.cursor_max_pos.x - dc.cursor_start_pos.x)
    }
    content_size_current.y = if explicit.y != 0 {
        explicit.y
    }
    else {
        im_trunc64(dc.cursor_max_pos.y - dc.cursor_start_pos.y)
    }
    content_size_ideal.x = if explicit.x != 0 {
        explicit.x
    }
    else {
        im_trunc64(max(dc.cursor_max_pos.x, dc.ideal_max_pos.x) - dc.cursor_start_pos.x)
    }
    content_size_ideal.y = if explicit.y != 0 {
        explicit.y
    }
    else {
        im_trunc64(max(dc.cursor_max_pos.y, dc.ideal_max_pos.y) - dc.cursor_start_pos.y)
    }
}

/**
 * CalcWindowAutoFitSize: what fits the given contents, with the window's padding and decorations, on the axes asked
 * for, within its viewport's work area.
 *
 * @param axis_mask The axes fitted, bit 0 for x and bit 1 for y; the others keep size_full's.
 */
calc_window_auto_fit_size :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size_contents : ImVec2,
    axis_mask : i32
) -> ImVec2 {
    style :: &g.style
    decoration_w_without_scrollbars :: window.deco_outer_size_x1 + window.deco_outer_size_x2 - window.scrollbar_sizes.x
    decoration_h_without_scrollbars :: window.deco_outer_size_y1 + window.deco_outer_size_y2 - window.scrollbar_sizes.y
    size_pad :: window.window_padding * 2
    size_desired : ImVec2
    size_desired.x = if (axis_mask & 1) != 0 {
        size_contents.x + size_pad.x + decoration_w_without_scrollbars
    }
    else {
        window.size_full.x
    }
    size_desired.y = if (axis_mask & 2) != 0 {
        size_contents.y + size_pad.y + decoration_h_without_scrollbars
    }
    else {
        window.size_full.y
    }

    /*
     * Determine maximum window size
     * Child windows are laid within their parent (unless they are also popups/menus) and thus have no restriction
     */
    size_max := f32.[FLT_MAX, FLT_MAX]
    if (window.flags & ImGuiWindowFlags_ChildWindow) == 0 || (window.flags & ImGuiWindowFlags_Popup) != 0 {
        if !window.viewport_owned {
            size_max = main_viewport_p(g).work_size - style.display_safe_area_padding * 2
        }
        monitor_idx :: window.viewport_allow_platform_monitor_extend
        if monitor_idx >= 0 && monitor_idx < cast[i32](g.platform_io.monitors.count) {
            size_max = g.platform_io.monitors[monitor_idx].work_size - style.display_safe_area_padding * 2
        }
    }

    if (window.flags & ImGuiWindowFlags_Tooltip) != 0 {
        // Tooltip always resize (up to maximum size)
        return linalg.minimum(size_desired, size_max)
    }
    else {
        size_min :: calc_window_min_size(g, window)
        size_auto_fit := linalg.clamp(size_desired, linalg.minimum(size_min, size_max), size_max)

        /*
         * When the window cannot fit all contents (either because of constraints, either because screen is too
         * small), we are growing the size on the other axis to compensate for expected scrollbar. FIXME: Might turn
         * bigger than ViewportSize-WindowPadding.
         */
        size_auto_fit_after_constraint :: calc_window_size_after_constraint(g, window, size_auto_fit, axis_mask)
        /*
         * See #9352. In theory this should use same logic as `window->ScrollbarY = ...` codepath in Begin(). Needs some
         * plumbling.
         */
        size_contents_for_scrollbar_x :: if (axis_mask & 1) != 0 { size_contents.x } else { window.content_size.x }
        size_contents_for_scrollbar_y :: if (axis_mask & 2) != 0 { size_contents.y } else { window.content_size.y }
        will_have_scrollbar_x :: (size_auto_fit_after_constraint.x
            < size_contents_for_scrollbar_x + size_pad.x + decoration_w_without_scrollbars
            && (window.flags & ImGuiWindowFlags_NoScrollbar) == 0
            && (window.flags & ImGuiWindowFlags_HorizontalScrollbar) != 0)
            || (window.flags & ImGuiWindowFlags_AlwaysHorizontalScrollbar) != 0
        will_have_scrollbar_y :: (size_auto_fit_after_constraint.y
            < size_contents_for_scrollbar_y + size_pad.y + decoration_h_without_scrollbars
            && (window.flags & ImGuiWindowFlags_NoScrollbar) == 0)
            || (window.flags & ImGuiWindowFlags_AlwaysVerticalScrollbar) != 0
        if will_have_scrollbar_x {
            size_auto_fit.y += style.scrollbar_size
        }
        if will_have_scrollbar_y {
            size_auto_fit.x += style.scrollbar_size
        }
        return size_auto_fit
    }
}

/** CalcWindowNextAutoFitSize: the size a window would auto-fit to next frame, after its constraints. */
calc_window_next_auto_fit_size :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    size_contents_current : ImVec2
    size_contents_ideal : ImVec2
    calc_window_content_sizes(window, &size_contents_current, &size_contents_ideal)
    size_auto_fit :: calc_window_auto_fit_size(g, window, size_contents_ideal, 0x03)
    size_final :: calc_window_size_after_constraint(g, window, size_auto_fit, 0x03)
    return size_final
}

/** GetWindowBgColorIdx: the style color a window's background is drawn with. */
get_window_bg_color_idx :: fn(window : ptr[mut ImGuiWindow]) -> ImGuiCol {
    if (window.flags & (ImGuiWindowFlags_Tooltip | ImGuiWindowFlags_Popup)) != 0 {
        return .PopupBg
    }
    if (window.flags & ImGuiWindowFlags_ChildWindow) != 0 && !window.dock_is_active {
        return .ChildBg
    }
    return .WindowBg
}

/*
 * Keep the requested or derived anchor after constraints, including resizing the other axis, auto-fit and navigation
 * resizing.
 */
calc_resize_pos_size_after_constraint :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size_desired : ImVec2,
    resize_axis_mask : i32,
    pos_anchor : ImVec2,
    pos_pivot : ImVec2,
    out_pos : ptr[mut ImVec2],
    out_size : ptr[mut ImVec2]
) {
    out_size^ = calc_window_size_after_constraint(g, window, size_desired, resize_axis_mask)
    out_pos^ = if pos_anchor.x != FLT_MAX { pos_anchor - out_size^ * pos_pivot } else { window.pos }
}

/*
 * Originally written for resize grips, hence using "corner" terminology, but also used for borders.
 * - corner_norm selects the target corner/border.
 * - resize_axis_mask selects the dragged axes; constraints on the other axis preserve its top/left edge unless
 *   explicitly anchored.
 */
calc_resize_pos_size_for_location :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    target_pos_arg : ImVec2,
    corner_norm : ImVec2,
    resize_axis_mask : i32,
    clamp_rect : ImRect,
    pos_anchor : ImVec2,
    pos_pivot : ImVec2,
    out_pos : ptr[mut ImVec2],
    out_size : ptr[mut ImVec2]
) {
    // Keep the selected handle within reach. For bottom-right resizing we need Pos+Size >= clamp_rect.Min.
    window_move_from_title_bar :: (window.bg_click_flags & ImGuiWindowBgClickFlags_Move) == 0
        && (window.flags & ImGuiWindowFlags_NoTitleBar) == 0
    clamp_min :: f32.[
        if (resize_axis_mask & 0x01) != 0 && corner_norm.x == 1 { clamp_rect.min.x } else { -FLT_MAX },
        if (resize_axis_mask & 0x02) != 0 && (corner_norm.y == 1 || window_move_from_title_bar) {
            clamp_rect.min.y
        }
        else {
            -FLT_MAX
        }
    ]
    clamp_max :: f32.[
        if (resize_axis_mask & 0x01) != 0 && corner_norm.x == 0 { clamp_rect.max.x } else { FLT_MAX },
        if (resize_axis_mask & 0x02) != 0 && corner_norm.y == 0 { clamp_rect.max.y } else { FLT_MAX }
    ]

    target_pos := linalg.clamp(target_pos_arg, clamp_min, clamp_max)
    // Clamp resizing of childs within parent
    if (window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
        parent_window :: window_must(window.parent_window)
        parent_flags :: parent_window.flags
        limit_rect := parent_window.inner_rect
        rect_expand_vec2(
            &limit_rect,
            f32.[
                -max(parent_window.window_padding.x, parent_window.window_border_size),
                -max(parent_window.window_padding.y, parent_window.window_border_size)
            ]
        )
        if (parent_flags & (ImGuiWindowFlags_HorizontalScrollbar | ImGuiWindowFlags_AlwaysHorizontalScrollbar)) == 0
            || (parent_flags & ImGuiWindowFlags_NoScrollbar) != 0 {
            target_pos.x = base.clamp(target_pos.x, limit_rect.min.x, limit_rect.max.x)
        }
        if (parent_flags & ImGuiWindowFlags_NoScrollbar) != 0 {
            target_pos.y = base.clamp(target_pos.y, limit_rect.min.y, limit_rect.max.y)
        }
    }

    // Use the requested anchor, or preserve the opposite edge/corner.
    pivot :: if pos_anchor.x != FLT_MAX {
        pos_pivot
    }
    else {
        f32.[
            if (resize_axis_mask & 0x01) != 0 { 1 - corner_norm.x } else { 0.0 },
            if (resize_axis_mask & 0x02) != 0 { 1 - corner_norm.y } else { 0.0 }
        ]
    }
    anchor :: if pos_anchor.x != FLT_MAX { pos_anchor } else { window.pos + window.size * pivot }

    /*
     * Solve target_pos = anchor + size * (corner_norm - pivot).
     * - Handles coinciding with the position pivot are disabled by UpdateWindowManualResize().
     * - Anchored resizing can amplify floating-point error near a pinned edge (e.g. 299 wide window, pivot 0.5,0.5:
     *   pressing right border shouldn't override with 298). Round the driven dimensions to pixels before constraints
     *   can truncate a value just below an integer.
     */
    size_expected := window.size
    if (resize_axis_mask & 0x01) != 0 && corner_norm.x != pivot.x {
        size_expected.x = im_round((target_pos.x - anchor.x) / (corner_norm.x - pivot.x))
    }
    if (resize_axis_mask & 0x02) != 0 && corner_norm.y != pivot.y {
        size_expected.y = im_round((target_pos.y - anchor.y) / (corner_norm.y - pivot.y))
    }
    calc_resize_pos_size_after_constraint(g, window, size_expected, resize_axis_mask, anchor, pivot, out_pos, out_size)
}

/** ImLerp(ImVec2, ImVec2, ImVec2): a and b mixed per axis by t's. */
lerp_vec2 :: fn(a : ImVec2, b : ImVec2, t : ImVec2) -> ImVec2 {
    return a + (b - a) * t
}

// Data for resizing from borders and corner grips.
ImGuiResizeHandleDef :: struct {
    axis_mask : i32,
    mouse_cursor : ImGuiMouseCursor,
    /** Handle position: border midpoint or corner                       // == (SegmentN1 + SegmentN2) * 0.5f; */
    pos_n : ImVec2,
    /** Default drag anchor; undriven axes preserve their top/left edge  // == ImMax(InnerDir, ImVec2(0.0f, 0.0f)); */
    pivot_n : ImVec2,
    /** Normal toward inside                                             // == ImVec2(1.0f, 1.0f) - PosN * 2.0f; */
    inner_dir : ImVec2,
    /** End positions, normalized (0,0: upper left). Identical for corner grips. */
    segment_n1 : ImVec2,
    /** End positions, normalized (0,0: upper left). Identical for corner grips. */
    segment_n2 : ImVec2,
    /** Border angle toward outside */
    outer_angle : f32,
    /** Corner grip arc */
    angle_min12 : i32,
    /** Corner grip arc */
    angle_max12 : i32,
}

GResizeHandleDefs :: ImGuiResizeHandleDef.[
    // Left border
    ImGuiResizeHandleDef.{
        0x01,
        .ResizeEW,
        f32.[0, 0.5],
        f32.[1, 0],
        f32.[1, 0],
        f32.[0, 1],
        f32.[0, 0],
        IM_PI * 1.00,
        0,
        0
    },
    // Right border
    ImGuiResizeHandleDef.{
        0x01,
        .ResizeEW,
        f32.[1, 0.5],
        f32.[0, 0],
        f32.[-1, 0],
        f32.[1, 0],
        f32.[1, 1],
        IM_PI * 0.00,
        0,
        0
    },
    // Upper border
    ImGuiResizeHandleDef.{
        0x02,
        .ResizeNS,
        f32.[0.5, 0],
        f32.[0, 1],
        f32.[0, 1],
        f32.[0, 0],
        f32.[1, 0],
        IM_PI * 1.50,
        0,
        0
    },
    // Lower border
    ImGuiResizeHandleDef.{
        0x02,
        .ResizeNS,
        f32.[0.5, 1],
        f32.[0, 0],
        f32.[0, -1],
        f32.[1, 1],
        f32.[0, 1],
        IM_PI * 0.50,
        0,
        0
    },
    // Upper-left (Almost never used)
    ImGuiResizeHandleDef.{0x03, .ResizeNWSE, f32.[0, 0], f32.[1, 1], f32.[1, 1], f32.[0, 0], f32.[0, 0], 0, 6, 9},
    // Upper-right (Almost never used)
    ImGuiResizeHandleDef.{0x03, .ResizeNESW, f32.[1, 0], f32.[0, 1], f32.[-1, 1], f32.[1, 0], f32.[1, 0], 0, 9, 12},
    // Lower-left
    ImGuiResizeHandleDef.{0x03, .ResizeNESW, f32.[0, 1], f32.[1, 0], f32.[1, -1], f32.[0, 1], f32.[0, 1], 0, 3, 6},
    // Lower-right
    ImGuiResizeHandleDef.{0x03, .ResizeNWSE, f32.[1, 1], f32.[0, 0], f32.[-1, -1], f32.[1, 1], f32.[1, 1], 0, 0, 3}
]

/**
 * GetWindowResizeHandleRect: where a border or corner grip of the window can be grabbed.
 *
 * @param handle_n 0..3 the borders, 4..7 the corner grips, as GResizeHandleDefs has them.
 * @param inner_size How far it reaches into the window, in pixels.
 * @param outer_size How far it reaches out of it, in pixels.
 */
get_window_resize_handle_rect :: fn(
    window : ptr[mut ImGuiWindow],
    handle_n : i32,
    inner_size : f32,
    outer_size : f32
) -> ImRect {
    // Bounds: callers keep handle_n to 0..7, which the checks can't follow through them
    if handle_n < 0 || handle_n >= 8 {
        intrinsics.trap()
    }
    def :: GResizeHandleDefs[handle_n]
    win_rect := window_rect(window)
    if def.axis_mask == 0x03 {
        // Corner grip
        corner :: lerp_vec2(win_rect.min, win_rect.max, def.pos_n)
        resize_rect := ImRect.{corner - def.inner_dir * outer_size, corner + def.inner_dir * inner_size}
        if resize_rect.min.x > resize_rect.max.x {
            resize_rect = ImRect.{
                f32.[resize_rect.max.x, resize_rect.min.y],
                f32.[resize_rect.min.x, resize_rect.max.y]
            }
        }
        if resize_rect.min.y > resize_rect.max.y {
            resize_rect = ImRect.{
                f32.[resize_rect.min.x, resize_rect.max.y],
                f32.[resize_rect.max.x, resize_rect.min.y]
            }
        }
        return resize_rect
    }
    else {
        // Border
        if outer_size == 0 {
            win_rect.max -= f32.[1, 1]
        }
        padding :: if def.axis_mask == 0x01 { f32.[outer_size, -inner_size] } else { f32.[-inner_size, outer_size] }
        return ImRect.{
            lerp_vec2(win_rect.min, win_rect.max, linalg.minimum(def.segment_n1, def.segment_n2)) - padding,
            lerp_vec2(win_rect.min, win_rect.max, linalg.maximum(def.segment_n1, def.segment_n2)) + padding
        }
    }
}

/*
 * 0..3: borders (Left, Right, Up, Down)
 * 4..7: corners (Top-Left, Top-Right, Bottom-Left, Bottom-Right)
 * (prior to 1.93.2 the corner order was: Bottom-Right, Bottom-Left, Top-Left, Top-Right)
 * FIXME: for docking this only works for floating dock nodes.
 */
get_window_resize_handle_id :: fn(window : ptr[mut ImGuiWindow], n : i32) -> ImGuiID {
    assert(n >= 0 && n < 8, "ImGui: a resize handle is 0 to 7")
    id := window.id
    if window.dock_is_active {
        id = window_must(window_must_dock_node(window).host_window).id
    }
    id = im_hash_str("#RESIZE", id)
    n_value := n
    id = im_hash_data(view_of(cast[ptr[u8]](&n_value), 4), id)
    return id
}

/** A window's dock node, which upstream's code trusts is set while it's docked. */
window_must_dock_node :: fn(window : ptr[ImGuiWindow]) -> ptr[mut ImGuiDockNode] {
    return window.dock_node or_else compute[ptr[mut ImGuiDockNode]] {
            assert(false, "ImGui: a docked window without a dock node")
            intrinsics.trap()
        }
}

/*
 * You probably shouldn't be using this. If you are, please open a GitHub issue to discuss it.
 * - Programmatic and automatic size changes are currently not reported.
 * - Reported as true while user is interacting with resize handles and will keep return true even if dimensions haven't
 *   changed this frame.
 * Making the function available because:
 * - It's faster than polling for all GetWindowResizeHandleID()/GetWindowResizeCornerID()/GetWindowResizeBorderID()
 *   identifiers.
 * - I would rather have a point of discovery where I can communicate to people alternative solutions.
 * If you want to disable resizing from specific borders/corners, you can now use SetNextWindowAllowResizeFlags().
 * If you want to wait until manual resizing is done in order to recompute some buffers, you might use
 * !IsAnyItemActive() as well. FIXME: for docking this only works for floating dock nodes.
 */
is_window_resizing_manual :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    // return window->ResizeBorderHeld != -1;
    return window.resizing_this_frame
}

// allow_resize_flags: bits 0-3: borders, bits 4-7: corners grips
update_window_calc_allow_resize_flags :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    pos_anchor : ImVec2,
    pos_pivot : ImVec2
) -> i32 {
    flags :: window.flags
    if window.collapsed || window.was_active == false {
        return 0x00
    }
    // If only one of AutoFitFrames is set, it'll be filtered in UpdateWindowManualResize().
    if (flags & ImGuiWindowFlags_NoResize) != 0 || (window.auto_fit_frames_x > 0 && window.auto_fit_frames_y > 0) {
        return 0x00
    }
    if (flags & ImGuiWindowFlags_AlwaysAutoResize) != 0
        && (window.child_flags & (ImGuiChildFlags_ResizeX | ImGuiChildFlags_ResizeY)) == 0 {
        return 0x00
    }

    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasAllowResizeFlags) != 0 {
        return g.next_window_data.allow_resize_flags_val
    }

    /*
     * Figure out which borders/corner grip we can use
     * - Child windows can only be resized when they have the flags set. The resize grip allows resizing in both
     *   directions, so it should appear only if both flags are set.
     */
    allow_resize_flags : i32 = 0x00
    dir_bit :: fn(dir : ImGuiDir) -> i32 {
        return 1 << cast[u32](dir)
    }
    if (flags & ImGuiWindowFlags_ChildWindow) != 0 {
        // Right, Bottom borders
        allow_resize_flags = (if (window.child_flags & ImGuiChildFlags_ResizeX) != 0 { dir_bit(.Right) } else { 0 })
            | (if (window.child_flags & ImGuiChildFlags_ResizeY) != 0 { dir_bit(.Down) } else { 0 })
    }
    else {
        allow_resize_flags = if g.io.config_windows_resize_from_edges {
            dir_bit(.Left) | dir_bit(.Right) | dir_bit(.Up) | dir_bit(.Down)
        }
        else {
            0x00
        }
    }
    if (flags & ImGuiWindowFlags_ChildWindow) != 0 && (flags & ImGuiWindowFlags_Popup) == 0 {
        allow_resize_flags |= if (window.child_flags & ImGuiChildFlags_ResizeX) != 0
            && (window.child_flags & ImGuiChildFlags_ResizeY) != 0 {
            0x80
        }
        else {
            0x00
        }
    }
    else {
        allow_resize_flags |= 0x80 | (if g.io.config_windows_resize_from_edges { 0x40 } else { 0x00 })
    }

    // Disable borders and grips which cannot move away from the positioning pivot.
    if pos_anchor.x != FLT_MAX {
        // Left + TL + BL
        if pos_pivot.x == 0 {
            allow_resize_flags &= ~0x51
        }
        // Right + TR + BR
        if pos_pivot.x == 1 {
            allow_resize_flags &= ~0xA2
        }
        // Top + TL + TR
        if pos_pivot.y == 0 {
            allow_resize_flags &= ~0x34
        }
        // Bottom + BL + BR
        if pos_pivot.y == 1 {
            allow_resize_flags &= ~0xC8
        }
    }

    /*
     * Disable borders during single-axis auto-fit; UpdateWindowManualResize() filters the corner grip axes.
     * Left/Right
     */
    if window.auto_fit_frames_x > 0 {
        allow_resize_flags &= ~0x03
    }
    // Top/Bottom
    if window.auto_fit_frames_y > 0 {
        allow_resize_flags &= ~0x0C
    }

    return allow_resize_flags
}

/*
 * Handle resize for: Resize Grips, Borders, Gamepad
 * Return true when using auto-fit (double-click on resize grip)
 */
update_window_manual_resize :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    allow_resize_flags : i32,
    visibility_rect : ImRect,
    pos_anchor : ImVec2,
    pos_pivot : ImVec2
) -> i32 {
    grip_draw_size :: im_trunc(max(g.font_size * 1.10, window.window_rounding + 1 + g.font_size * 0.2))
    grip_hover_inner_size :: if (allow_resize_flags & 0xF0) != 0 { im_trunc(grip_draw_size * 0.75) } else { 0.0 }
    grip_hover_outer_size :: g.windows_border_hover_padding

    /*
     * Keep handles available, but only let manual input drive axes which are not auto-fitting (allow_resize_axis_mask
     * adds an additional constraint)
     */
    allow_resize_axis_mask : i32 : (if window.auto_fit_frames_x > 0 { 0x00 } else { 0x01 })
        | (if window.auto_fit_frames_y > 0 { 0x00 } else { 0x02 })
    ret_auto_fit_mask : i32 = 0x00

    clamp_rect := visibility_rect
    window_move_from_title_bar :: (window.bg_click_flags & ImGuiWindowBgClickFlags_Move) == 0
        && (window.flags & ImGuiWindowFlags_NoTitleBar) == 0
    if window_move_from_title_bar {
        clamp_rect.min.y -= window.title_bar_height
    }

    // Resize grips and borders are on menu layer
    window.dc.nav_layer_current = .Menu
    pos_target := f32.[FLT_MAX, FLT_MAX]
    size_target := f32.[FLT_MAX, FLT_MAX]
    has_pos_anchor :: pos_anchor.x != FLT_MAX

    /*
     * Clip mouse interaction rectangles within the viewport rectangle (in practice the narrowing is going to happen
     * most of the time).
     * - Not narrowing would mostly benefit the situation where OS windows _without_ decoration have a threshold for
     *   hovering when outside their limits. This is however not the case with current backends under Win32, but a
     *   custom borderless window implementation would benefit from it.
     * - When decorations are enabled we typically benefit from that distance, but then our resize elements would be
     *   conflicting with OS resize elements, so we also narrow.
     * - Note that we are unable to tell if the platform setup allows hovering with a distance threshold (on Win32,
     *   decorated windows have such a threshold).
     * We only clip interaction so we overwrite window->ClipRect, cannot call PushClipRect() yet as DrawList is not yet
     * setup.
     */
    viewport :: window_must_viewport(window)
    clip_with_viewport_rect :: (g.io.backend_flags & ImGuiBackendFlags_HasMouseHoveredViewport) == 0
        || g.io.mouse_hovered_viewport != window.viewport_id
        || (viewport.flags & ImGuiViewportFlags_NoDecoration) == 0
    if clip_with_viewport_rect {
        window.clip_rect = viewport_p_get_main_rect(viewport)
    }

    // Manual resize grips and borders. Process grips first to preserve priority at overlapping corners.
    push_id(g, "#RESIZE")
    for n in 0..<cast[i32](8) {
        // Grips 4..7, then borders 0..3
        handle_n :: (n + 4) & 7
        if (allow_resize_flags & (1 << cast[u32](handle_n))) == 0 {
            continue
        }
        def :: &GResizeHandleDefs[handle_n]
        is_border :: def.axis_mask != 0x03

        /*
         * Using the FlattenChilds button flag we make the resize button accessible even if we are hovering over a child
         * window
         */
        handle_rect :: get_window_resize_handle_rect(window, handle_n, grip_hover_inner_size, grip_hover_outer_size)
        // == GetWindowResizeHandleID(handle_n)
        handle_id :: window_get_id_int(g, window, handle_n)
        _ = item_add(g, handle_rect, handle_id, null, ImGuiItemFlags_NoNav)
        hovered := false
        held := false
        _ = button_behavior(
            g,
            handle_rect,
            handle_id,
            &hovered,
            &held,
            ImGuiButtonFlags_FlattenChildren | ImGuiButtonFlags_NoNavFocus
        )
        // GetForegroundDrawList(window)->AddRect(handle_rect.Min, handle_rect.Max, IM_COL32(255, 255, 0, 255));

        if is_border && hovered && g.hovered_id_timer <= WINDOWS_RESIZE_FROM_EDGES_FEEDBACK_TIMER {
            hovered = false
        }
        if hovered || held {
            set_mouse_cursor(g, def.mouse_cursor)
        }
        if hovered {
            window.resize_handle_hovered = cast[i8](handle_n)
        }
        if !held {
            continue
        }

        // Enable feedback regardless of being limited
        window.resizing_this_frame = true
        window.resize_handle_held = cast[i8](handle_n)
        resize_axis_mask := def.axis_mask & allow_resize_axis_mask
        if resize_axis_mask == 0x00 {
            continue
        }

        // Account for pixel-rounded positioning in the grab offset, keeping the correction fixed for this drag.
        if g.active_id_is_just_activated && has_pos_anchor {
            offset :: window.pos - (pos_anchor - window.size * pos_pivot)
            if (def.axis_mask & 1) != 0 {
                g.active_id_click_offset.x += offset.x
            }
            if (def.axis_mask & 2) != 0 {
                g.active_id_click_offset.y += offset.y
            }
        }

        if g.io.mouse_double_clicked[0] {
            /*
             * Auto-fit when double-clicking
             * - Double-clicking a border auto-fits this axis, preserving the requested anchor or the opposite edge.
             * - Corner grips auto-fit available axes, preserving the requested anchor or the top-left corner.
             */
            pivot :: if has_pos_anchor { pos_pivot } else if is_border { def.pivot_n } else { f32.[0, 0] }
            anchor :: if has_pos_anchor { pos_anchor } else { window.pos + window.size * pivot }
            size_desired := calc_window_auto_fit_size(g, window, window.content_size_ideal, resize_axis_mask)
            if (resize_axis_mask & 0x01) == 0 {
                size_desired.x = window.size_full.x
            }
            if (resize_axis_mask & 0x02) == 0 {
                size_desired.y = window.size_full.y
            }
            calc_resize_pos_size_after_constraint(
                g,
                window,
                size_desired,
                resize_axis_mask,
                anchor,
                pivot,
                &pos_target,
                &size_target
            )
            // Both axes for unrestricted grips
            ret_auto_fit_mask |= resize_axis_mask
            if size_target.x != window.size_full.x {
                ret_auto_fit_mask |= 0x01
            }
            if size_target.y != window.size_full.y {
                ret_auto_fit_mask |= 0x02
            }
            // So handle doesn't show highlighted at new position
            window.resize_handle_hovered = -1
            window.resize_handle_held = -1
            clear_active_id(g)
        }
        else {
            /*
             * Switch to relative resizing mode when handle geometry moved (e.g. resizing a child altering parent
             * scroll), in order to avoid resizing feedback loop. Currently only using relative mode on resizable child
             * windows, as the problem to solve is more likely noticeable for them, but could apply for all windows
             * eventually. FIXME: May want to generalize this idiom at lower-level, so more widgets can use it!
             */
            just_scrolled_manually_while_resizing :: match g.wheeling_window {
                case Some(
                    wheeling
                ) => g.wheeling_window_scrolled_frame == g.frame_count
                    && is_window_child_of(window, wheeling, false, true)
                case None => false
            }
            if g.active_id_is_just_activated || just_scrolled_manually_while_resizing {
                g.window_resize_handle_expected_rect = handle_rect
                g.window_resize_relative_mode = false
            }
            if (window.flags & ImGuiWindowFlags_ChildWindow) != 0
                && (g.window_resize_handle_expected_rect.min != handle_rect.min
                    || g.window_resize_handle_expected_rect.max != handle_rect.max) {
                g.window_resize_relative_mode = true
            }
            /*
             * g.WindowResizeRelativeMode = true; // [DEBUG] Force relative resizing for all mouse drags to compare
             * behavior.
             */

            /*
             * Resize from any of the four corners or borders.
             * We don't use an incremental MouseDelta but rather compute an absolute target size based on mouse
             * position.
             */
            // Match ButtonBehavior() padding above.
            target_offset :: lerp_vec2(window.pos, window.pos + window.size, def.pos_n) - handle_rect.min
            target_abs :: g.io.mouse_pos - g.active_id_click_offset + target_offset
            target := target_abs

            // Keep the opposite corner/edge even if relative resizing suppresses movement on one axis.
            pivot :: if has_pos_anchor { pos_pivot } else { def.pivot_n }
            anchor :: if has_pos_anchor { pos_anchor } else { window.pos + window.size * pivot }
            if g.window_resize_relative_mode {
                // GetForegroundDrawList()->AddText(GetMainViewport()->WorkPos, IM_COL32_WHITE, "Relative Mode");

                /*
                 * Relative resizing must use the same logical handle position as the absolute target above.
                 * When anchored, reconstruct it from the anchor/pivot instead of the pixel-rounded window->Pos,
                 * since ActiveIdClickOffset already accounts for that rounding. Otherwise, use the displayed handle.
                 */
                target = anchor + (def.pos_n - pivot) * window.size + g.io.mouse_delta

                // Ignore each axis independently when moving back toward the ideal absolute position.
                for axis in 0..<2 {
                    if g.io.mouse_delta[axis] == 0
                        || (target[axis] != target_abs[axis]
                            && (g.io.mouse_delta[axis] > 0) == (target[axis] > target_abs[axis])) {
                        resize_axis_mask &= ~(1 << cast[u32](axis))
                    }
                }
            }

            // Clamp, apply
            if resize_axis_mask != 0x00 {
                calc_resize_pos_size_for_location(
                    g,
                    window,
                    target,
                    def.pos_n,
                    resize_axis_mask,
                    clamp_rect,
                    anchor,
                    pivot,
                    &pos_target,
                    &size_target
                )
            }
        }
    }
    pop_id(g)

    // Restore nav layer
    window.dc.nav_layer_current = .Main

    /*
     * Navigation resize (keyboard/gamepad)
     * Must run during Begin(), where this window's size constraints and callback are available.
     */
    if g.nav_windowing_target != null && window_must(g.nav_windowing_target).root_window_dock_tree == window {
        nav_resize_dir := f32.[0, 0]
        if g.nav_input_source == .Keyboard && g.io.key_shift {
            nav_resize_dir = get_key_magnitude2d(g, .LeftArrow, .RightArrow, .UpArrow, .DownArrow)
        }
        if g.nav_input_source == .Gamepad {
            nav_resize_dir = get_key_magnitude2d(
                g,
                .GamepadDpadLeft,
                .GamepadDpadRight,
                .GamepadDpadUp,
                .GamepadDpadDown
            )
        }

        // Prefer the bottom-right grip, then another available grip. Otherwise select a border on each axis.
        nav_resize_grip : i32 : if (allow_resize_flags & 0x80) != 0 {
            3
        }
        else if (allow_resize_flags & 0x40) != 0 {
            2
        }
        else if (allow_resize_flags & 0x20) != 0 {
            1
        }
        else if (allow_resize_flags & 0x10) != 0 {
            0
        }
        else {
            -1
        }
        nav_resize_border_x :: if (allow_resize_flags & (1 << cast[u32](ImGuiDir.Right))) != 0 {
            ImGuiDir.Right
        }
        else {
            ImGuiDir.Left
        }
        nav_resize_border_y :: if (allow_resize_flags & (1 << cast[u32](ImGuiDir.Down))) != 0 {
            ImGuiDir.Down
        }
        else {
            ImGuiDir.Up
        }
        nav_resize_corner :: if nav_resize_grip != -1 {
            GResizeHandleDefs[nav_resize_grip + 4].pos_n
        }
        else {
            f32.[
                if nav_resize_border_x == .Right { 1.0 } else { 0.0 },
                if nav_resize_border_y == .Down { 1.0 } else { 0.0 }
            ]
        }
        if (allow_resize_axis_mask & 0x01) == 0
            || (allow_resize_flags & 0xF3) == 0
            || (has_pos_anchor && nav_resize_corner.x == pos_pivot.x) {
            nav_resize_dir.x = 0
            g.nav_windowing_accum_delta_size.x = 0
        }
        if (allow_resize_axis_mask & 0x02) == 0
            || (allow_resize_flags & 0xFC) == 0
            || (has_pos_anchor && nav_resize_corner.y == pos_pivot.y) {
            nav_resize_dir.y = 0
            g.nav_windowing_accum_delta_size.y = 0
        }
        if nav_resize_dir.x != 0 || nav_resize_dir.y != 0 {
            /*
             * Arrows move the selected handle: moving a left/top handle right/down shrinks the window.
             * Grips preserve their opposite corner; borders preserve the other axis's top/left edge.
             */
            resize_pivot :: if has_pos_anchor {
                pos_pivot
            }
            else {
                f32.[
                    if nav_resize_grip != -1 || nav_resize_dir.x != 0 { 1 - nav_resize_corner.x } else { 0.0 },
                    if nav_resize_grip != -1 || nav_resize_dir.y != 0 { 1 - nav_resize_corner.y } else { 0.0 }
                ]
            }
            resize_anchor :: if has_pos_anchor { pos_anchor } else { window.pos + window.size * resize_pivot }
            nav_resize_dir.x *= if nav_resize_corner.x > resize_pivot.x { 1.0 } else { -1.0 }
            nav_resize_dir.y *= if nav_resize_corner.y > resize_pivot.y { 1.0 } else { -1.0 }
            NAV_RESIZE_SPEED :: 600.0
            resize_step :: NAV_RESIZE_SPEED * g.io.delta_time * get_scale(g)
            g.nav_windowing_accum_delta_size += nav_resize_dir * resize_step
            g.nav_windowing_toggle_layer = false
            g.nav_highlight_item_under_nav = true
            window.resize_handle_held = if nav_resize_grip != -1 {
                cast[i8](nav_resize_grip + 4)
            }
            else if nav_resize_dir.x != 0 {
                cast[i8](nav_resize_border_x)
            }
            else {
                cast[i8](nav_resize_border_y)
            }
            window.resizing_this_frame = true
            accum_floored :: im_trunc_vec2(g.nav_windowing_accum_delta_size)
            if accum_floored.x != 0 || accum_floored.y != 0 {
                /*
                 * FIXME-NAV: Should store and accumulate into a separate size buffer to handle sizing constraints
                 * properly, right now a constraint will make us stuck.
                 */
                resize_axis_mask : i32 : (if accum_floored.x != 0 { 0x01 } else { 0x00 })
                    | (if accum_floored.y != 0 { 0x02 } else { 0x00 })
                corner_target :: resize_anchor + (window.size_full + accum_floored) * (nav_resize_corner - resize_pivot)
                calc_resize_pos_size_for_location(
                    g,
                    window,
                    corner_target,
                    nav_resize_corner,
                    resize_axis_mask,
                    clamp_rect,
                    resize_anchor,
                    resize_pivot,
                    &pos_target,
                    &size_target
                )
                g.nav_windowing_accum_delta_size -= accum_floored
            }
        }
    }

    // Apply back modified position/size to window
    old_pos :: window.pos
    old_size :: window.size_full
    if size_target.x != FLT_MAX && (window.size.x != size_target.x || window.size_full.x != size_target.x) {
        window.size.x = size_target.x
        window.size_full.x = size_target.x
    }
    if size_target.y != FLT_MAX && (window.size.y != size_target.y || window.size_full.y != size_target.y) {
        window.size.y = size_target.y
        window.size_full.y = size_target.y
    }
    if pos_target.x != FLT_MAX && window.pos.x != im_trunc(pos_target.x) {
        window.pos.x = im_trunc(pos_target.x)
    }
    if pos_target.y != FLT_MAX && window.pos.y != im_trunc(pos_target.y) {
        window.pos.y = im_trunc(pos_target.y)
    }
    if old_pos.x != window.pos.x
        || old_pos.y != window.pos.y
        || old_size.x != window.size_full.x
        || old_size.y != window.size_full.y {
        // Until SETTINGS is ported
        if IMGUI_SETTINGS_PORTED {
            mark_ini_settings_dirty(g, window)
        }
    }

    // Recalculate next expected handle coordinates after applying the resize.
    if window.resize_handle_held != -1 {
        g.window_resize_handle_expected_rect = get_window_resize_handle_rect(
            window,
            cast[i32](window.resize_handle_held),
            grip_hover_inner_size,
            grip_hover_outer_size
        )
    }

    return ret_auto_fit_mask
}

/** ClampWindowPos: the window kept where its title bar (or all of it, moved by its background) can be reached. */
clamp_window_pos :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], visibility_rect : ImRect) {
    size_for_clamping := window.size
    move_from_title_bar_only :: (window.bg_click_flags & ImGuiWindowBgClickFlags_Move) == 0
    if move_from_title_bar_only && window.dock_node_as_host != null {
        // Not using window->TitleBarHeight() as DockNodeAsHost will report 0.0f here.
        size_for_clamping.y = get_frame_height(g)
    }
    else if move_from_title_bar_only && (window.flags & ImGuiWindowFlags_NoTitleBar) == 0 {
        size_for_clamping.y = window.title_bar_height
    }
    window.pos = linalg.clamp(window.pos, visibility_rect.min - size_for_clamping, visibility_rect.max)
}

/** RenderWindowOuterSingleBorder: one of a window's borders, 0..3, drawn as GResizeHandleDefs has it. */
render_window_outer_single_border :: fn(
    window : ptr[mut ImGuiWindow],
    border_n : i32,
    border_col : u32,
    border_size : f32
) {
    // Bounds: callers keep border_n to 0..3, which the checks can't follow through them
    if border_n < 0 || border_n >= 4 {
        intrinsics.trap()
    }
    def :: GResizeHandleDefs[border_n]
    rounding :: window.window_rounding
    border_r :: get_window_resize_handle_rect(window, border_n, rounding, 0)
    draw_list_path_arc_to(
        window.draw_list,
        lerp_vec2(border_r.min, border_r.max, def.segment_n1) + f32.[0.5, 0.5] + def.inner_dir * rounding,
        rounding,
        def.outer_angle - IM_PI * 0.25,
        def.outer_angle
    )
    draw_list_path_arc_to(
        window.draw_list,
        lerp_vec2(border_r.min, border_r.max, def.segment_n2) + f32.[0.5, 0.5] + def.inner_dir * rounding,
        rounding,
        def.outer_angle,
        def.outer_angle + IM_PI * 0.25
    )
    draw_list_path_stroke(window.draw_list, border_col, border_size)
}

/** RenderWindowOuterBorders: a window's border, the one being resized highlighted, and the line under its title. */
render_window_outer_borders :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    border_size :: window.window_border_size
    border_col :: get_color_u32(g, .Border)
    if border_size > 0 && (window.flags & ImGuiWindowFlags_NoBackground) == 0 {
        draw_list_add_rect(
            window.draw_list,
            window.pos,
            window.pos + window.size,
            border_col,
            window.window_rounding,
            window.window_border_size
        )
    }
    else if border_size > 0 {
        /*
         * Similar code as 'resize_border_mask' computation in Begin() but we specifically only always draw explicit
         * child resize border.
         */
        if (window.child_flags & ImGuiChildFlags_ResizeX) != 0 {
            render_window_outer_single_border(window, 1, border_col, border_size)
        }
        if (window.child_flags & ImGuiChildFlags_ResizeY) != 0 {
            render_window_outer_single_border(window, 3, border_col, border_size)
        }
    }
    border_hovered :: window.resize_handle_hovered >= 0 && window.resize_handle_hovered <= 3
    border_held :: window.resize_handle_held >= 0 && window.resize_handle_held <= 3
    if border_hovered || border_held {
        border_n :: cast[i32](if border_held { window.resize_handle_held } else { window.resize_handle_hovered })
        border_col_resizing :: get_color_u32(
            g,
            if border_held { ImGuiCol.SeparatorActive } else { ImGuiCol.SeparatorHovered }
        )
        // Thicker than usual
        render_window_outer_single_border(
            window,
            border_n,
            border_col_resizing,
            max(cast[f32](2), window.window_border_size)
        )
    }
    if g.style.frame_border_size > 0 && (window.flags & ImGuiWindowFlags_NoTitleBar) == 0 && !window.dock_is_active {
        y :: window.pos.y + window.title_bar_height - 1
        draw_list_add_line_h(
            window.draw_list,
            window.pos.x + border_size,
            window.pos.x + window.size.x - border_size,
            y,
            border_col,
            g.style.frame_border_size,
            ImDrawFlags_StrokeCenterBiased
        )
    }
}

/*
 * Draw background and borders
 * Draw and handle scrollbars
 */
render_window_decorations :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow],
    title_bar_rect : ImRect,
    title_bar_is_highlight : bool,
    handle_borders_and_resize_grips : bool,
    allow_resize_flags : i32
) {
    style :: &g.style
    flags :: window.flags

    // Ensure that Scrollbar() doesn't read last frame's SkipItems
    assert(window.begin_count == 0, "ImGui: a window's decorations drawn after its first Begin of the frame")
    window.skip_items = false
    window.dc.nav_layer_current = .Menu

    /*
     * Draw window + handle manual resize
     * As we highlight the title bar when want_focus is set, multiple reappearing windows will have their title bar
     * highlighted on their reappearing frame.
     */
    window_rounding :: window.window_rounding
    window_border_size :: window.window_border_size
    if window.collapsed {
        // Title bar only
        backup_border_size :: style.frame_border_size
        g.style.frame_border_size = window.window_border_size
        title_bar_col := get_color_u32(
            g,
            if title_bar_is_highlight && g.nav_cursor_visible {
                ImGuiCol.TitleBgActive
            }
            else {
                ImGuiCol.TitleBgCollapsed
            }
        )
        if window.viewport_owned {
            /*
             * No alpha (we don't support is_docking_transparent_payload here because simpler and less meaningful, but
             * could with a bit of code shuffle/reuse)
             */
            title_bar_col |= IM_COL32_A_MASK
        }
        render_frame(g, title_bar_rect.min, title_bar_rect.max, title_bar_col, true, window_rounding)
        g.style.frame_border_size = backup_border_size
    }
    else {
        // Window background
        if (flags & ImGuiWindowFlags_NoBackground) == 0 {
            is_docking_transparent_payload := false
            if g.drag_drop_active
                && (g.frame_count - g.drag_drop_accept_frame_count) <= 1
                && g.io.config_docking_transparent_payload {
                if payload_is_data_type(&g.drag_drop_payload, IMGUI_PAYLOAD_TYPE_WINDOW)
                    && (cast[ptr[ptr[mut ImGuiWindow]]](g.drag_drop_payload.data))^ == window {
                    is_docking_transparent_payload = true
                }
            }

            bg_col := get_color_u32(g, get_window_bg_color_idx(window))
            if window.viewport_owned {
                // No alpha
                bg_col |= IM_COL32_A_MASK
                if is_docking_transparent_payload {
                    window_must_viewport(window).alpha *= DOCKING_TRANSPARENT_PAYLOAD_ALPHA
                }
            }
            else {
                // Adjust alpha. For docking
                override_alpha := false
                alpha := cast[f32](1)
                if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasBgAlpha) != 0 {
                    alpha = g.next_window_data.bg_alpha_val
                    override_alpha = true
                }
                if is_docking_transparent_payload {
                    // FIXME-DOCK: Should that be an override?
                    alpha *= DOCKING_TRANSPARENT_PAYLOAD_ALPHA
                    override_alpha = true
                }
                if override_alpha {
                    bg_col = (bg_col & ~IM_COL32_A_MASK) | (im_f32_to_int8_sat(alpha) << IM_COL32_A_SHIFT)
                }
            }

            // Render, for docked windows and host windows we ensure BG goes before decorations
            if window.dock_is_active {
                window_must_dock_node(window).last_bg_color = bg_col
            }
            if (flags & ImGuiWindowFlags_DockNodeHost) != 0 {
                bg_col = 0
            }
            if (bg_col & IM_COL32_A_MASK) != 0 {
                bg_rect :: ImRect.{window.pos + f32.[0, window.title_bar_height], window.pos + window.size}
                bg_rounding_flags : ImDrawFlags
                bg_draw_list := window.draw_list
                if window.dock_is_active {
                    host_window :: window_must(window_must_dock_node(window).host_window)
                    bg_rounding_flags = calc_rounding_flags_for_rect_in_rect(bg_rect, window_rect(host_window), 0)
                    bg_draw_list = host_window.draw_list
                }
                else {
                    bg_rounding_flags = if (flags & ImGuiWindowFlags_NoTitleBar) != 0 {
                        ImDrawFlags_RoundAll
                    }
                    else {
                        ImDrawFlags_RoundBottom
                    }
                }
                if window.dock_is_active {
                    draw_list_channels_set_current(bg_draw_list, DOCKING_HOST_DRAW_CHANNEL_BG)
                }
                draw_list_add_rect_filled(
                    bg_draw_list,
                    bg_rect.min,
                    bg_rect.max,
                    bg_col,
                    window_rounding,
                    bg_rounding_flags
                )
                if window.dock_is_active {
                    draw_list_channels_set_current(bg_draw_list, DOCKING_HOST_DRAW_CHANNEL_FG)
                }
            }
        }
        if window.dock_is_active {
            window_must_dock_node(window).is_bg_drawn_this_frame = true
        }

        /*
         * Title bar
         * (when docked, DockNode are drawing their own title bar. Individual windows however do NOT set the _NoTitleBar
         * flag, in order for their pos/size to be matching their undocking state.)
         */
        if (flags & ImGuiWindowFlags_NoTitleBar) == 0 && !window.dock_is_active {
            title_bar_col := get_color_u32(
                g,
                if title_bar_is_highlight { ImGuiCol.TitleBgActive } else { ImGuiCol.TitleBg }
            )
            if window.viewport_owned {
                // No alpha
                title_bar_col |= IM_COL32_A_MASK
            }
            draw_list_add_rect_filled(
                window.draw_list,
                title_bar_rect.min,
                title_bar_rect.max,
                title_bar_col,
                window_rounding,
                ImDrawFlags_RoundTop
            )
        }

        // Menu bar
        if (flags & ImGuiWindowFlags_MenuBar) != 0 {
            /*
             * Soft clipping, in particular child window don't have minimum size covering the menu bar so this is useful
             * for them.
             */
            menu_bar_rect :: rect_clip_with(window_menu_bar_rect(window), window_rect(window))
            draw_list_add_rect_filled(
                window.draw_list,
                menu_bar_rect.min,
                menu_bar_rect.max,
                get_color_u32(g, .MenuBarBg),
                if (flags & ImGuiWindowFlags_NoTitleBar) != 0 { window_rounding } else { 0.0 },
                ImDrawFlags_RoundTop
            )
            if style.frame_border_size > 0 && menu_bar_rect.max.y < window.pos.y + window.size.y {
                draw_list_add_line_h(
                    window.draw_list,
                    menu_bar_rect.min.x + window_border_size,
                    menu_bar_rect.max.x - window_border_size,
                    menu_bar_rect.max.y,
                    get_color_u32(g, .Border),
                    style.frame_border_size,
                    ImDrawFlags_StrokeCenterBiased
                )
            }
        }

        // Docking: Unhide tab bar (small triangle in the corner), drag from small triangle to quickly undock
        match window.dock_node {
            case Some(node) => {
                if window.dock_is_active && dock_node_is_hidden_tab_bar(node) && !dock_node_is_no_tab_bar(node) {
                    unhide_sz_draw :: im_trunc(g.font_size * 0.70)
                    unhide_sz_hit :: im_trunc(g.font_size * 0.55)
                    p :: node.pos
                    r :: ImRect.{p, p + f32.[unhide_sz_hit, unhide_sz_hit]}
                    unhide_id :: window_get_id(g, window, "#UNHIDE")
                    keep_alive_id(g, unhide_id)
                    hovered := false
                    held := false
                    pressed :: button_behavior(g, r, unhide_id, &hovered, &held, ImGuiButtonFlags_FlattenChildren)
                    if pressed {
                        node.want_hidden_tab_bar_toggle = true
                    }
                    else if held && is_mouse_dragging(g, .Left, -1) {
                        // Undock from tab-bar triangle = same as window/collapse menu button
                        start_mouse_moving_window_or_node(g, window, node, true)
                    }

                    /*
                     * FIXME-DOCK: Ideally we'd use ImGuiCol_TitleBgActive/ImGuiCol_TitleBg here, but neither is
                     * guaranteed to be visible enough at this sort of size..
                     */
                    col :: get_color_u32(
                        g,
                        if (held && hovered) || (node.is_focused && !hovered) {
                            ImGuiCol.ButtonActive
                        }
                        else if hovered {
                            ImGuiCol.ButtonHovered
                        }
                        else {
                            ImGuiCol.Button
                        }
                    )
                    draw_list_add_triangle_filled(
                        window.draw_list,
                        p,
                        p + f32.[unhide_sz_draw, 0],
                        p + f32.[0, unhide_sz_draw],
                        col
                    )
                }
            }
            case None => {}
        }

        // Scrollbars
        if window.scrollbar_x {
            scrollbar(g, .X)
        }
        if window.scrollbar_y {
            scrollbar(g, .Y)
        }

        // Render resize grips (after their input handling so we don't have a frame of latency)
        if (allow_resize_flags & 0xF0) != 0 {
            grip_draw_size :: im_trunc(max(g.font_size * 1.10, window.window_rounding + 1 + g.font_size * 0.2))
            for resize_grip_n in 0..<cast[i32](4) {
                if (allow_resize_flags & (1 << cast[u32](resize_grip_n + 4))) == 0 {
                    continue
                }

                // Only Bottom-Right grip (resize_grip_n==3) is visible before hovering/activating
                is_held :: cast[i32](window.resize_handle_held) == resize_grip_n + 4
                is_hovered :: cast[i32](window.resize_handle_hovered) == resize_grip_n + 4
                is_visible :: is_held
                    || is_hovered
                    || (resize_grip_n == 3 && (window.flags & ImGuiWindowFlags_ChildWindow) == 0)
                if !is_visible {
                    continue
                }
                col :: get_color_u32(
                    g,
                    if is_held {
                        ImGuiCol.ResizeGripActive
                    }
                    else if is_hovered {
                        ImGuiCol.ResizeGripHovered
                    }
                    else {
                        ImGuiCol.ResizeGrip
                    }
                )
                if (col & IM_COL32_A_MASK) == 0 {
                    continue
                }
                grip :: &GResizeHandleDefs[resize_grip_n + 4]
                corner :: lerp_vec2(window.pos, window.pos + window.size, grip.pos_n)
                border_inner :: im_round(window_border_size * 0.5)
                side_grip :: resize_grip_n == 1 || resize_grip_n == 2
                draw_list_path_line_to(
                    window.draw_list,
                    corner
                        + grip.inner_dir
                            * (if side_grip {
                                f32.[border_inner, grip_draw_size]
                            }
                            else {
                                f32.[grip_draw_size, border_inner]
                            })
                )
                draw_list_path_line_to(
                    window.draw_list,
                    corner
                        + grip.inner_dir
                            * (if side_grip {
                                f32.[grip_draw_size, border_inner]
                            }
                            else {
                                f32.[border_inner, grip_draw_size]
                            })
                )
                draw_list_path_arc_to_fast(
                    window.draw_list,
                    f32.[
                        corner.x + grip.inner_dir.x * (window_rounding + border_inner),
                        corner.y + grip.inner_dir.y * (window_rounding + border_inner)
                    ],
                    window_rounding,
                    grip.angle_min12,
                    grip.angle_max12
                )
                draw_list_path_fill_convex(window.draw_list, col)
            }
        }

        // Borders (for dock node host they will be rendered over after the tab bar)
        if handle_borders_and_resize_grips && window.dock_node_as_host == null {
            render_window_outer_borders(g, window)
        }
    }
    window.dc.nav_layer_current = .Main
}

/*
 * When inside a dock node, this is handled in DockNodeCalcTabBarLayout() instead.
 * Render title text, collapse button, close button
 */
render_window_title_bar_contents :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    title_bar_rect : ImRect,
    name : string,
    p_open : ptr[mut bool]?
) {
    style :: &g.style
    flags :: window.flags

    has_close_button :: p_open != null
    has_collapse_button :: (flags & ImGuiWindowFlags_NoCollapse) == 0 && style.window_menu_button_position != .None

    /*
     * Close & Collapse button are on the Menu NavLayer and don't default focus (unless there's nothing else on that
     * layer) FIXME-NAV: Might want (or not?) to set the equivalent of ImGuiButtonFlags_NoNavFocus so that mouse clicks
     * on standard title bar items don't necessarily set nav/keyboard ref?
     */
    item_flags_backup :: g.current_item_flags
    g.current_item_flags |= ImGuiItemFlags_NoNavDefaultFocus
    window.dc.nav_layer_current = .Menu

    /*
     * Layout buttons
     * FIXME: Would be nice to generalize the subtleties expressed here into reusable code.
     */
    pad_l := style.frame_padding.x
    pad_r := style.frame_padding.x
    button_sz :: g.font_size
    close_button_pos := f32.[0, 0]
    collapse_button_pos := f32.[0, 0]
    if has_close_button {
        close_button_pos = f32.[title_bar_rect.max.x - pad_r - button_sz, title_bar_rect.min.y + style.frame_padding.y]
        pad_r += button_sz + style.item_inner_spacing.x
    }
    if has_collapse_button && style.window_menu_button_position == .Right {
        collapse_button_pos = f32.[
            title_bar_rect.max.x - pad_r - button_sz,
            title_bar_rect.min.y + style.frame_padding.y
        ]
        pad_r += button_sz + style.item_inner_spacing.x
    }
    if has_collapse_button && style.window_menu_button_position == .Left {
        collapse_button_pos = f32.[title_bar_rect.min.x + pad_l, title_bar_rect.min.y + style.frame_padding.y]
        pad_l += button_sz + style.item_inner_spacing.x
    }

    // Collapse button (submitting first so it gets priority when choosing a navigation init fallback)
    if has_collapse_button {
        if collapse_button(g, window_get_id(g, window, "#COLLAPSE"), collapse_button_pos, null) {
            // Defer actual collapsing to next frame as we are too far in the Begin() function
            window.want_collapse_toggle = true
        }
    }

    // Close button
    match p_open {
        case Some(open) => {
            backup_item_flags :: g.current_item_flags
            g.current_item_flags |= ImGuiItemFlags_NoFocus
            if close_button(g, window_get_id(g, window, "#CLOSE"), close_button_pos) {
                open^ = false
            }
            g.current_item_flags = backup_item_flags
        }
        case None => {}
    }

    window.dc.nav_layer_current = .Main
    g.current_item_flags = item_flags_backup

    /*
     * Title bar text (with: horizontal alignment, avoiding collapse/close button, optional "unsaved document" marker)
     * FIXME: Refactor text alignment facilities along with RenderText helpers, this is WAY too much messy code..
     */
    marker_size_x :: if (flags & ImGuiWindowFlags_UnsavedDocument) != 0 { button_sz * 0.80 } else { 0.0 }
    text_size :: calc_text_size(g, name, true) + f32.[marker_size_x, 0]

    /*
     * As a nice touch we try to ensure that centered title text doesn't get affected by visibility of Close/Collapse
     * button, while uncentered title text will still reach edges correctly.
     */
    if pad_l > style.frame_padding.x {
        pad_l += g.style.item_inner_spacing.x
    }
    if pad_r > style.frame_padding.x {
        pad_r += g.style.item_inner_spacing.x
    }
    if style.window_title_align.x > 0 && style.window_title_align.x < 1 {
        // 0.0f on either edges, 1.0f on center
        centerness :: im_saturate(1 - abs(style.window_title_align.x - 0.5) * 2)
        pad_extend :: min(max(pad_l, pad_r), rect_get_width(&title_bar_rect) - pad_l - pad_r - text_size.x)
        pad_l = max(pad_l, pad_extend * centerness)
        pad_r = max(pad_r, pad_extend * centerness)
    }

    layout_r :: ImRect.{
        f32.[title_bar_rect.min.x + pad_l, title_bar_rect.min.y],
        f32.[title_bar_rect.max.x - pad_r, title_bar_rect.max.y]
    }
    clip_r := ImRect.{
        layout_r.min,
        f32.[min(layout_r.max.x + g.style.item_inner_spacing.x, title_bar_rect.max.x), layout_r.max.y]
    }
    if (flags & ImGuiWindowFlags_UnsavedDocument) != 0 {
        marker_pos : ImVec2
        marker_pos.x = base.clamp(
            layout_r.min.x + (rect_get_width(&layout_r) - text_size.x) * style.window_title_align.x + text_size.x,
            layout_r.min.x,
            layout_r.max.x
        )
        marker_pos.y = (layout_r.min.y + layout_r.max.y) * 0.5
        if marker_pos.x > layout_r.min.x {
            render_bullet(window.draw_list, marker_pos, get_color_u32(g, .UnsavedMarker))
            clip_r.max.x = min(clip_r.max.x, marker_pos.x - cast[f32](cast[i32](marker_size_x * 0.5)))
        }
    }
    /*
     * if (g.IO.KeyShift) window->DrawList->AddRect(layout_r.Min, layout_r.Max, IM_COL32(255, 128, 0, 255)); // [DEBUG]
     * if (g.IO.KeyCtrl) window->DrawList->AddRect(clip_r.Min, clip_r.Max, IM_COL32(255, 128, 0, 255)); // [DEBUG]
     */
    render_text_clipped(g, layout_r.min, layout_r.max, name, &text_size, style.window_title_align, &clip_r)
}

/** UpdateWindowParentAndRootLinks: a window's parent and the roots of its trees, from the parent it's Begun in. */
update_window_parent_and_root_links :: fn(
    window #escaping : ptr[mut ImGuiWindow],
    flags : ImGuiWindowFlags,
    parent_window #escaping : ptr[mut ImGuiWindow]?
) {
    window.parent_window = parent_window
    window.root_window = window
    window.root_window_popup_tree = window
    window.root_window_dock_tree = window
    window.root_window_for_title_bar_highlight = window
    window.root_window_for_nav = window
    match parent_window {
        case Some(parent) => {
            if (flags & ImGuiWindowFlags_ChildWindow) != 0 && (flags & ImGuiWindowFlags_Tooltip) == 0 {
                window.root_window_dock_tree = parent.root_window_dock_tree
                if !window.dock_is_active && (parent.flags & ImGuiWindowFlags_DockNodeHost) == 0 {
                    window.root_window = parent.root_window
                }
            }
            if (flags & ImGuiWindowFlags_Popup) != 0 {
                window.root_window_popup_tree = parent.root_window_popup_tree
            }
            // FIXME: simply use _NoTitleBar ?
            if (flags & ImGuiWindowFlags_Modal) == 0
                && (flags & (ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip)) != 0 {
                window.root_window_for_title_bar_highlight = parent.root_window_for_title_bar_highlight
            }
        }
        case None => {}
    }
    loop {
        root_for_nav :: window_must(window.root_window_for_nav)
        if (root_for_nav.child_flags & ImGuiChildFlags_NavFlattened) == 0 {
            break
        }
        assert(root_for_nav.parent_window != null, "ImGui: a nav-flattened child without a parent")
        window.root_window_for_nav = root_for_nav.parent_window
    }
}

/*
 * [EXPERIMENTAL] Called by Begin(). NextWindowData is valid at this point.
 * This is designed as a toy/test-bed for
 */
update_window_skip_refresh :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    window.skip_refresh = false
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasRefreshPolicy) == 0 {
        return void
    }
    if (g.next_window_data.refresh_flags_val & ImGuiWindowRefreshFlags_TryToAvoidRefresh) != 0 {
        /*
         * FIXME-IDLE: Tests for e.g. mouse clicks or keyboard while focused.
         * If currently appearing
         */
        if window.appearing {
            return void
        }
        // If was hidden (previous frame)
        if window.hidden {
            return void
        }
        if (g.next_window_data.refresh_flags_val & ImGuiWindowRefreshFlags_RefreshOnHover) != 0 {
            match g.hovered_window {
                case Some(hovered) => {
                    hovered_root :: window_must(hovered.root_window)
                    if window.root_window == hovered_root || is_window_within_begin_stack_of(hovered_root, window) {
                        return void
                    }
                }
                case None => {}
            }
        }
        if (g.next_window_data.refresh_flags_val & ImGuiWindowRefreshFlags_RefreshOnFocus) != 0 {
            match g.nav_window {
                case Some(nav) => {
                    nav_root :: window_must(nav.root_window)
                    if window.root_window == nav_root || is_window_within_begin_stack_of(nav_root, window) {
                        return void
                    }
                }
                case None => {}
            }
        }
        // Upstream: window->DrawList = NULL, so drawing into a skipped window faults; it stays &draw_list_inst here.
        window.skip_refresh = true
    }
}

/** SetWindowActiveForSkipRefresh: a skipped window, and its children not hidden, kept active. */
set_window_active_for_skip_refresh :: fn(window : ptr[mut ImGuiWindow]) {
    window.active = true
    for child in window.dc.child_windows {
        if !child.hidden {
            child.active = true
            child.skip_refresh = true
            set_window_active_for_skip_refresh(child)
        }
    }
}

/*
 * Push a new Dear ImGui window to add widgets to.
 * - A default window called "Debug" is automatically stacked at the beginning of every frame so you can use widgets
 *   without explicitly calling a Begin/End pair.
 * - Begin/End can be called multiple times during the frame with the same window name to append content.
 * - The window name is used as a unique identifier to preserve window information across frames (and save rudimentary
 *   information to the .ini file).
 * You can use the "##" or "###" markers to use the same label with different id, or same id with different label. See
 * documentation at the top of this file.
 * - Return false when window is collapsed, so you can early out in your code. You always need to call ImGui::End() even
 *   if false is returned.
 * - Passing 'bool* p_open' displays a Close button on the upper-right corner of the window, the pointed value will be
 *   set to false when the button is pressed.
 */
/**
 * Begin: a window, made the current one, for items to go into until End.
 *
 * @param name Its title, and what it's known by: the same name is the same window from frame to frame; text after "##"
 *     isn't shown, and "###" names it by what follows alone. Not empty.
 * @param p_open Where a close button in its title bar writes false when it's clicked; null shows no close button.
 * @return Whether its contents can be seen: false when collapsed or hidden. End has to be called either way.
 */
begin :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    p_open : ptr[mut bool]? = null,
    flags : ImGuiWindowFlags = ImGuiWindowFlags_None
) -> bool {
    style :: &g.style
    // Window name required
    assert(name.count > 0, "ImGui: begin with an empty name")
    // Forgot to call ImGui::NewFrame()
    assert(g.within_frame_scope, "ImGui: begin outside new_frame and render")
    // Called ImGui::Render() or ImGui::EndFrame() and haven't called ImGui::NewFrame() again yet
    assert(g.frame_count_ended != g.frame_count, "ImGui: begin after end_frame")
    flags := flags

    // Find or create
    found :: find_window_by_name(g, name)
    window_just_created :: found == null
    window :: found or_else create_new_window(g, name, flags)

    // [DEBUG] Debug break requested by user
    if g.debug_break_in_window == window.id {
        // Upstream: IM_DEBUG_BREAK(), a breakpoint the debugger can continue from
        intrinsics.trap()
    }

    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasWindowFlags) != 0 {
        flags = (flags | g.next_window_data.window_flags_set) & ~g.next_window_data.window_flags_clear
    }

    // Automatically disable manual moving/resizing when NoInputs is set
    if (flags & ImGuiWindowFlags_NoInputs) == ImGuiWindowFlags_NoInputs {
        flags |= ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoResize
    }

    current_frame :: g.frame_count
    first_begin_of_the_frame :: window.last_frame_active != current_frame
    window.is_fallback_window = g.current_window_stack.count == 0 && g.within_frame_scope_with_implicit_window

    /*
     * Update the Appearing flag (note: the BeginDocked() path may also set this to true later)
     * Not using !WasActive because the implicit "Debug" window would always toggle off->on
     */
    window_just_activated_by_user := window.last_frame_active < current_frame - 1
    if (flags & ImGuiWindowFlags_Popup) != 0 {
        // Bounds: BeginPopupEx opened the popup before Begin, which the checks can't see
        if g.begin_popup_stack.count >= g.open_popup_stack.count {
            intrinsics.trap()
        }
        popup_ref :: &g.open_popup_stack[g.begin_popup_stack.count]
        // We recycle popups so treat window as activated if popup id changed
        window_just_activated_by_user |= window.popup_id != popup_ref.popup_id
        window_just_activated_by_user |= popup_ref.window != window
    }

    // Update Flags, LastFrameActive, BeginOrderXXX fields
    window_was_appearing :: window.appearing
    if first_begin_of_the_frame {
        update_window_in_focus_order_list(g, window, window_just_created, flags)
        window.appearing = window_just_activated_by_user
        if window.appearing {
            set_window_condition_allow_flags(window, .Appearing, true)
        }
        window.flags_previous_frame = window.flags
        window.flags = flags
        window.child_flags = if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasChildFlags) != 0 {
            g.next_window_data.child_flags_set
        }
        else {
            0
        }
        window.last_frame_active = current_frame
        window.last_time_active = cast[f32](g.time)
        window.begin_order_within_parent = 0
        window.begin_order_within_context = cast[i16](g.windows_active_count)
        g.windows_active_count += 1
    }
    else {
        flags = window.flags
    }

    /*
     * Docking
     * (NB: during the frame dock nodes are created, it is possible that (window->DockIsActive == false) even though
     * (window->DockNode->Windows.Size > 1)
     */
    // Cannot be both
    assert(window.dock_node == null || window.dock_node_as_host == null, "ImGui: a window both docked and a dock host")
    // Until DOCKING is ported
    if IMGUI_DOCKING_PORTED {
        if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasDock) != 0 {
            set_window_dock(g, window, g.next_window_data.dock_id, g.next_window_data.dock_cond)
        }
        if first_begin_of_the_frame {
            has_dock_node :: window.dock_id != 0 || window.dock_node != null
            new_auto_dock_node :: !has_dock_node && get_window_always_want_own_tab_bar(g, window)
            dock_node_was_visible :: window.dock_node_is_visible
            dock_tab_was_visible :: window.dock_tab_is_visible
            window.dock_is_active = false
            window.dock_node_is_visible = false
            window.dock_tab_is_visible = false

            if has_dock_node || new_auto_dock_node {
                begin_docked(g, window, p_open)
                flags = window.flags
                if window.dock_is_active {
                    assert(window.dock_node != null, "ImGui: a docked window without a dock node")
                    // Docking currently overrides constraints
                    g.next_window_data.has_flags &= ~ImGuiNextWindowDataFlags_HasSizeConstraint
                }

                // Amend the Appearing flag
                if window.dock_tab_is_visible
                    && !dock_tab_was_visible
                    && dock_node_was_visible
                    && !window.appearing
                    && !window_was_appearing {
                    window.appearing = true
                    set_window_condition_allow_flags(window, .Appearing, true)
                }
            }
        }
    }

    /*
     * Parent window is latched only on the first call to Begin() of the frame, so further append-calls can be done from
     * a different window stack
     */
    parent_window_in_stack : ptr[mut ImGuiWindow]? = null
    if window.dock_is_active && window_must_dock_node(window).host_window != null {
        parent_window_in_stack = window_must_dock_node(window).host_window
    }
    else if g.current_window_stack.count > 0 {
        parent_window_in_stack = g.current_window_stack[g.current_window_stack.count - 1].window
    }
    parent_window : ptr[mut ImGuiWindow]? = window.parent_window
    if first_begin_of_the_frame {
        parent_window = if (flags & (ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip))
            != 0 {
            parent_window_in_stack
        }
        else {
            null
        }
    }
    assert(
        parent_window != null || (flags & ImGuiWindowFlags_ChildWindow) == 0,
        "ImGui: a child window without a parent"
    )

    // We allow window memory to be compacted so recreate the base stack when needed.
    if window.id_stack.count == 0 {
        array_add(&window.id_stack, window.id)
    }

    // Add to stack
    g.current_window = window
    array_add(&g.current_window_stack, ImGuiWindowStackData.{window = window})
    window_stack_data :: &g.current_window_stack[g.current_window_stack.count - 1]
    window_stack_data.parent_last_item_data_backup = g.last_item_data
    window_stack_data.disabled_override_reenable = (flags & ImGuiWindowFlags_Tooltip) != 0
        && (g.current_item_flags & ImGuiItemFlags_Disabled) != 0
    window_stack_data.disabled_override_reenable_alpha_backup = 0
    error_recovery_store_state(g, &window_stack_data.stack_sizes_in_begin)
    g.stack_sizes_in_begin_for_current_window = &window_stack_data.stack_sizes_in_begin
    if (flags & ImGuiWindowFlags_ChildMenu) != 0 {
        g.begin_menu_depth += 1
    }

    // Update ->RootWindow and others pointers (before any possible call to FocusWindow)
    if first_begin_of_the_frame {
        update_window_parent_and_root_links(window, flags, parent_window)
        window.parent_window_in_begin_stack = parent_window_in_stack

        /*
         * Focus route
         * There's little point to expose a flag to set this: because the interesting cases won't be using
         * parent_window_in_stack, Use for e.g. linking a tool window in a standalone viewport to a document window,
         * regardless of their Begin() stack parenting. (#6798)
         */
        window.parent_window_for_focus_route = if window.root_window != window { parent_window_in_stack } else { null }
        if window.parent_window_for_focus_route == null {
            match window.dock_node {
                case Some(node) => {
                    if (node.merged_flags & ImGuiDockNodeFlags_DockedWindowsInFocusRoute) != 0 {
                        window.parent_window_for_focus_route = node.host_window
                    }
                }
                case None => {}
            }
        }

        // Override with SetNextWindowClass() field or direct call to SetWindowParentWindowForFocusRoute()
        if window.window_class.focus_route_parent_window_id != 0 {
            window.parent_window_for_focus_route = find_window_by_id(
                g,
                window.window_class.focus_route_parent_window_id
            )
            // Invalid value for FocusRouteParentWindowId.
            assert(window.parent_window_for_focus_route != null, "ImGui: no window has the focus route parent's ID")
        }

        // Inherit SetWindowFontScale() from parent until we fix this system...
        window.font_window_scale_parents = 1
        match parent_window {
            case Some(
                parent
            ) => window.font_window_scale_parents = parent.font_window_scale_parents * parent.font_window_scale
            case None => {}
        }
    }

    // Add to focus scope stack
    push_focus_scope(
        g,
        if (window.child_flags & ImGuiChildFlags_NavFlattened) != 0 { g.current_focus_scope_id } else { window.id }
    )
    window.nav_root_focus_scope_id = g.current_focus_scope_id

    // Add to popup stacks: update OpenPopupStack[] data, push to BeginPopupStack[]
    if (flags & ImGuiWindowFlags_Popup) != 0 {
        // Bounds: BeginPopupEx opened the popup before Begin, which the checks can't see
        if g.begin_popup_stack.count >= g.open_popup_stack.count {
            intrinsics.trap()
        }
        popup_ref :: &g.open_popup_stack[g.begin_popup_stack.count]
        popup_ref.window = window
        popup_ref.parent_nav_layer = cast[i32](window_must(parent_window_in_stack).dc.nav_layer_current)
        array_add(&g.begin_popup_stack, popup_ref^)
        window.popup_id = popup_ref.popup_id
    }

    /*
     * Process SetNextWindow***() calls
     * (FIXME: Consider splitting the HasXXX flags into X/Y components)
     */
    window_pos_set_by_api := false
    window_pos_anchor := f32.[FLT_MAX, FLT_MAX]
    window_pos_pivot := f32.[0, 0]
    window_size_x_set_by_api := false
    window_size_y_set_by_api := false
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasPos) != 0 {
        window_pos_set_by_api = (window.set_window_pos_allow_flags & g.next_window_data.pos_cond) != .None
        if window_pos_set_by_api {
            window_pos_anchor = g.next_window_data.pos_val
        }
        if window_pos_set_by_api && im_length_sqr(g.next_window_data.pos_pivot_val) > 0.00001 {
            /*
             * May be processed on the next frame if this is our first frame and we are measuring size
             * FIXME: Look into removing the branch so everything can go through this same code path for consistency.
             */
            window.set_window_pos_val = g.next_window_data.pos_val
            window.set_window_pos_pivot = g.next_window_data.pos_pivot_val
            window.set_window_pos_allow_flags = cond_without(
                window.set_window_pos_allow_flags,
                ImGuiCond.Once | .FirstUseEver | .Appearing
            )
        }
        else {
            set_window_pos_window(g, window, g.next_window_data.pos_val, g.next_window_data.pos_cond)
        }
    }
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasSize) != 0 {
        size_allowed :: (window.set_window_size_allow_flags & g.next_window_data.size_cond) != .None
        window_size_x_set_by_api = size_allowed && g.next_window_data.size_val.x > 0
        window_size_y_set_by_api = size_allowed && g.next_window_data.size_val.y > 0
        // Axis-specific conditions for BeginChild()
        if (window.child_flags & ImGuiChildFlags_ResizeX) != 0
            && (window.set_window_size_allow_flags & .FirstUseEver) == .None {
            g.next_window_data.size_val.x = window.size_full.x
        }
        if (window.child_flags & ImGuiChildFlags_ResizeY) != 0
            && (window.set_window_size_allow_flags & .FirstUseEver) == .None {
            g.next_window_data.size_val.y = window.size_full.y
        }
        set_window_size_window(g, window, g.next_window_data.size_val, g.next_window_data.size_cond)
    }
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasScroll) != 0 {
        if g.next_window_data.scroll_val.x >= 0 {
            window.scroll_target.x = g.next_window_data.scroll_val.x
            window.scroll_target_center_ratio.x = 0
        }
        if g.next_window_data.scroll_val.y >= 0 {
            window.scroll_target.y = g.next_window_data.scroll_val.y
            window.scroll_target_center_ratio.y = 0
        }
    }
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasContentSize) != 0 {
        window.content_size_explicit = g.next_window_data.content_size_val
    }
    else if first_begin_of_the_frame {
        window.content_size_explicit = f32.[0, 0]
    }
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasWindowClass) != 0 {
        window.window_class = g.next_window_data.window_class
    }
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasCollapsed) != 0 {
        set_window_collapsed_window(window, g.next_window_data.collapsed_val, g.next_window_data.collapsed_cond)
    }
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasFocus) != 0 {
        focus_window(g, window)
    }
    if window.appearing {
        set_window_condition_allow_flags(window, .Appearing, false)
    }

    // [EXPERIMENTAL] Skip Refresh mode
    update_window_skip_refresh(g, window)

    // Nested root windows (typically tooltips) override disabled state
    if window_stack_data.disabled_override_reenable && window.root_window == window {
        begin_disabled_override_reenable(g)
    }

    /*
     * We intentionally set g.CurrentWindow to NULL to prevent usage until when the viewport is set, then will call
     * SetCurrentWindow()
     */
    g.current_window = null

    // When reusing window again multiple times a frame, just append content (don't need to setup again)
    if first_begin_of_the_frame && !window.skip_refresh {
        /*
         * Initialize
         * FIXME-WIP: Undocumented behavior of Child+Tooltip for pinned tooltip (#1345)
         */
        window_is_child_tooltip :: (flags & ImGuiWindowFlags_ChildWindow) != 0
            && (flags & ImGuiWindowFlags_Tooltip) != 0
        window_just_appearing_after_hidden_for_resize :: window.hidden_frames_cannot_skip_items > 0
        window.active = true
        window.has_close_button = p_open != null
        window.clip_rect = ImRect.{f32.[-FLT_MAX, -FLT_MAX], f32.[FLT_MAX, FLT_MAX]}
        array_resize(&window.id_stack, 1)
        draw_list_reset_for_new_frame(window.draw_list)
        window.dc.current_table_idx = -1
        if (flags & ImGuiWindowFlags_DockNodeHost) != 0 {
            draw_list_channels_split(window.draw_list, 2)
            // Render decorations on channel 1 as we will render the backgrounds manually later
            draw_list_channels_set_current(window.draw_list, DOCKING_HOST_DRAW_CHANNEL_FG)
        }

        // Restore buffer capacity when woken from a compacted state, to avoid
        if window.memory_compacted {
            gc_awake_transient_window_buffers(window)
        }

        /*
         * Update stored window name when it changes (which can _only_ happen with the "###" operator, so the ID would
         * stay unchanged). The title bar always display the 'name' parameter, so we only update the string storage if
         * it needs to be visible to the end-user elsewhere.
         */
        window_title_visible_elsewhere := false
        viewport_window :: match window.viewport {
            case Some(viewport) => viewport.window
            case None => null
        }
        if (window.viewport != null && viewport_window == window) || window.dock_is_active {
            window_title_visible_elsewhere = true
        }
        else if g.nav_windowing_list_window != null
            && window_must(g.nav_windowing_list_window).was_active
            && (flags & ImGuiWindowFlags_NoNavFocus) == 0 {
            // Window titles visible when using Ctrl+Tab
            window_title_visible_elsewhere = true
        }
        else if (flags & ImGuiWindowFlags_ChildMenu) != 0 {
            window_title_visible_elsewhere = true
        }
        if (window_title_visible_elsewhere || window_just_activated_by_user)
            && !window_just_created
            && !strings.equal(name, window_name(window)) {
            buf_len := cast[usize](window.name_buf_len)
            window.name = im_strdupcpy(g, window.name, &buf_len, name)
            window.name_buf_len = cast[i32](buf_len)
            window.draw_list.owner_name = window_name(window)
        }

        // UPDATE CONTENTS SIZE, UPDATE HIDDEN STATUS

        // Update contents size from last frame for auto-fitting (or use explicit size)
        calc_window_content_sizes(window, &window.content_size, &window.content_size_ideal)

        /*
         * FIXME: These flags are decremented before they are used. This means that in order to have these fields
         * produce their intended behaviors for one frame we must set them to at least 2, which is counter-intuitive.
         * HiddenFramesCannotSkipItems is a more complicated case because it has a single usage before this code block
         * and may be set below before it is finally checked.
         */
        if window.hidden_frames_can_skip_items > 0 {
            window.hidden_frames_can_skip_items -= 1
        }
        if window.hidden_frames_cannot_skip_items > 0 {
            window.hidden_frames_cannot_skip_items -= 1
        }
        if window.hidden_frames_for_render_only > 0 {
            window.hidden_frames_for_render_only -= 1
        }

        // Hide new windows for one frame until they calculate their size
        if window_just_created && (!window_size_x_set_by_api || !window_size_y_set_by_api) {
            window.hidden_frames_cannot_skip_items = 1
        }

        /*
         * Hide popup/tooltip window when re-opening while we measure size (because we recycle the windows)
         * We reset Size/ContentSize for reappearing popups/tooltips early in this function, so further code won't be
         * tempted to use the old size.
         */
        if window_just_activated_by_user && (flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip)) != 0 {
            window.hidden_frames_cannot_skip_items = 1
            if (flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 {
                if !window_size_x_set_by_api {
                    window.size.x = 0
                    window.size_full.x = 0
                }
                if !window_size_y_set_by_api {
                    window.size.y = 0
                    window.size_full.y = 0
                }
                window.content_size = f32.[0, 0]
                window.content_size_ideal = f32.[0, 0]
            }
        }

        /*
         * SELECT VIEWPORT
         * We need to do this before using any style/font sizes, as viewport with a different DPI may affect font sizes.
         */
        window_select_viewport(g, window)
        set_current_viewport(g, window, window_must_viewport(window))
        set_current_window(g, window)

        flags = window.flags

        /*
         * LOCK BORDER SIZE AND PADDING FOR THE FRAME (so that altering them doesn't cause inconsistencies)
         * We read Style data after the call to UpdateSelectWindowViewport() which might be swapping the style.
         */

        if !window.dock_is_active && (flags & ImGuiWindowFlags_ChildWindow) != 0 {
            window.window_border_size = style.child_border_size
        }
        else {
            window.window_border_size = if (flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip)) != 0
                && (flags & ImGuiWindowFlags_Modal) == 0 {
                style.popup_border_size
            }
            else {
                style.window_border_size
            }
        }
        window.window_padding = style.window_padding
        if !window.dock_is_active
            && (flags & ImGuiWindowFlags_ChildWindow) != 0
            && (flags & ImGuiWindowFlags_Popup) == 0
            && (window.child_flags & ImGuiChildFlags_AlwaysUseWindowPadding) == 0
            && window.window_border_size == 0 {
            window.window_padding = f32.[
                0,
                if (flags & ImGuiWindowFlags_MenuBar) != 0 { style.window_padding.y } else { 0.0 }
            ]
        }

        // Lock menu offset so size calculation can use it as menu-bar windows need a minimum size.
        window.dc.menu_bar_offset.x = max(
            max(window.window_padding.x, style.item_spacing.x),
            g.next_window_data.menu_bar_offset_min_val.x
        )
        window.dc.menu_bar_offset.y = g.next_window_data.menu_bar_offset_min_val.y
        window.title_bar_height = if (flags & ImGuiWindowFlags_NoTitleBar) != 0 {
            0.0
        }
        else {
            g.font_size + g.style.frame_padding.y * 2
        }
        window.menu_bar_height = if (flags & ImGuiWindowFlags_MenuBar) != 0 {
            window.dc.menu_bar_offset.y + g.font_size + g.style.frame_padding.y * 2
        }
        else {
            0.0
        }
        // Lock this to discourage calling window->CalcFontSize() outside of current window.
        window.font_ref_size = g.font_size

        /*
         * Depending on condition we use previous or current window size to compare against contents size to decide if a
         * scrollbar should be visible.
         * - Those flags will be altered further down in the function depending on more conditions.
         * - Can't just copy window_size_*_set_by_api -> use_current_size_for_scrollbar_*: because we can't tell if
         *   window was resized with same contents or if contents will adapt to new size. (#7252)
         */
        use_current_size_for_scrollbar_x := window_just_created
        use_current_size_for_scrollbar_y := window_just_created
        if window_size_x_set_by_api && window.content_size_explicit.x != 0 {
            use_current_size_for_scrollbar_x = true
        }
        // #7252
        if window_size_y_set_by_api && window.content_size_explicit.y != 0 {
            use_current_size_for_scrollbar_y = true
        }

        /*
         * Collapse window by double-clicking on title bar
         * At this point we don't have a clipping rectangle setup yet, so we can use the title bar area for hit
         * detection and drawing
         */
        if (flags & ImGuiWindowFlags_NoTitleBar) == 0
            && (flags & ImGuiWindowFlags_NoCollapse) == 0
            && !window.dock_is_active {
            /*
             * We don't use a regular button+id to test for double-click on title bar (mostly due to legacy reason,
             * could be fixed), so verify that we don't have items over the title bar.
             */
            title_bar_rect :: window_title_bar_rect(window)
            if g.hovered_window == window
                && g.hovered_id == 0
                && g.hovered_id_previous_frame == 0
                && g.active_id == 0
                && is_mouse_hovering_rect(g, title_bar_rect.min, title_bar_rect.max) {
                if g.io.mouse_clicked_count[0] == 2 && get_key_owner(g, .MouseLeft) == ImGuiKeyOwner_NoOwner {
                    window.want_collapse_toggle = true
                    /*
                     * Claim input the same way ButtonBehavior() does. Prevent a same-frame move from triggering other
                     * items. (#9439)
                     */
                    set_key_owner(g, .MouseLeft, window.move_id, ImGuiInputFlags_None)
                }
            }
            if window.want_collapse_toggle {
                window.collapsed = !window.collapsed
                if !window.collapsed {
                    use_current_size_for_scrollbar_y = true
                }
                // Until SETTINGS is ported
                if IMGUI_SETTINGS_PORTED {
                    mark_ini_settings_dirty(g, window)
                }
            }
        }
        else {
            window.collapsed = false
        }
        window.want_collapse_toggle = false

        // SIZE

        /*
         * Outer Decoration Sizes
         * (we need to clear ScrollbarSize immediately as CalcWindowAutoFitSize() needs it and can be called from other
         * locations).
         */
        scrollbar_sizes_from_last_frame :: window.scrollbar_sizes
        window.deco_outer_size_x1 = 0
        window.deco_outer_size_x2 = 0
        window.deco_outer_size_y1 = window.title_bar_height + window.menu_bar_height
        window.deco_outer_size_y2 = 0
        window.scrollbar_sizes = f32.[0, 0]

        /*
         * Calculate auto-fit size, handle automatic resize
         * - Using SetNextWindowSize() overrides ImGuiWindowFlags_AlwaysAutoResize, so it can be used on
         *   tooltips/popups, etc.
         * - We still process initial auto-fit on collapsed windows to get a window width, but otherwise don't honor
         *   ImGuiWindowFlags_AlwaysAutoResize when collapsed.
         * - Auto-fit may only grow window during the first few frames.
         */
        size_auto_fit_mask : i32 = 0x00
        {
            always_auto_resize :: (flags & ImGuiWindowFlags_AlwaysAutoResize) != 0
            size_auto_fit_x_always :: !window_size_x_set_by_api && always_auto_resize && !window.collapsed
            size_auto_fit_y_always :: !window_size_y_set_by_api && always_auto_resize && !window.collapsed
            size_auto_fit_x_current :: !window_size_x_set_by_api && window.auto_fit_frames_x > 0
            size_auto_fit_y_current :: !window_size_y_set_by_api && window.auto_fit_frames_y > 0
            if size_auto_fit_x_always || size_auto_fit_x_current {
                size_auto_fit_mask |= 1 << cast[u32](ImGuiAxis.X)
            }
            if size_auto_fit_y_always || size_auto_fit_y_current {
                size_auto_fit_mask |= 1 << cast[u32](ImGuiAxis.Y)
            }
            size_auto_fit :: calc_window_auto_fit_size(g, window, window.content_size_ideal, size_auto_fit_mask)

            old_size :: window.size_full
            if size_auto_fit_x_always || size_auto_fit_x_current {
                if size_auto_fit_x_always {
                    window.size_full.x = size_auto_fit.x
                }
                else {
                    window.size_full.x = if window.auto_fit_only_grows {
                        max(window.size_full.x, size_auto_fit.x)
                    }
                    else {
                        size_auto_fit.x
                    }
                }
                use_current_size_for_scrollbar_x = true
            }
            if size_auto_fit_y_always || size_auto_fit_y_current {
                if size_auto_fit_y_always {
                    window.size_full.y = size_auto_fit.y
                }
                else {
                    window.size_full.y = if window.auto_fit_only_grows {
                        max(window.size_full.y, size_auto_fit.y)
                    }
                    else {
                        size_auto_fit.y
                    }
                }
                use_current_size_for_scrollbar_y = true
            }
            if old_size.x != window.size_full.x || old_size.y != window.size_full.y {
                // Until SETTINGS is ported
                if IMGUI_SETTINGS_PORTED {
                    mark_ini_settings_dirty(g, window)
                }
            }
        }

        // Apply minimum/maximum window size constraints and final size
        window.size_full = calc_window_size_after_constraint(g, window, window.size_full, size_auto_fit_mask)
        window.size = if window.collapsed && (flags & ImGuiWindowFlags_ChildWindow) == 0 {
            title_bar_rect :: window_title_bar_rect(window)
            rect_get_size(&title_bar_rect)
        }
        else {
            window.size_full
        }

        // POSITION

        // Popup latch its initial position, will position itself when it appears next frame
        if window_just_activated_by_user {
            window.auto_pos_last_direction = .None
            // FIXME: BeginPopup() could use SetNextWindowPos()
            if (flags & ImGuiWindowFlags_Popup) != 0
                && (flags & ImGuiWindowFlags_Modal) == 0
                && !window_pos_set_by_api {
                // Bounds: the popup was pushed on the begin popup stack above, which the checks can't see
                if g.begin_popup_stack.count == 0 {
                    intrinsics.trap()
                }
                window.pos = g.begin_popup_stack[g.begin_popup_stack.count - 1].open_popup_pos
            }
        }

        // Position child window
        if (flags & ImGuiWindowFlags_ChildWindow) != 0 {
            parent :: window_must(parent_window)
            assert(parent.active, "ImGui: a child window Begun in a parent that isn't")
            window.begin_order_within_parent = cast[i16](parent.dc.child_windows.count)
            array_add(&parent.dc.child_windows, window)
            if (flags & ImGuiWindowFlags_Popup) == 0 && !window_pos_set_by_api && !window_is_child_tooltip {
                window.pos = parent.dc.cursor_pos
            }
        }

        if window.set_window_pos_val.x != FLT_MAX {
            window_pos_anchor = window.set_window_pos_val
            window_pos_pivot = window.set_window_pos_pivot
            backup_pos_val :: window.set_window_pos_val
            // Position given a pivot (e.g. for centering)
            set_window_pos_window(
                g,
                window,
                window.set_window_pos_val - window.size * window.set_window_pos_pivot,
                .None
            )
            if window.hidden_frames_cannot_skip_items != 0 {
                // Restore set request while hidden, so an updated size will be accounted for. (#9568)
                window.set_window_pos_val = backup_pos_val
            }
        }
        else if (flags & ImGuiWindowFlags_ChildMenu) != 0 {
            window.pos = find_best_window_pos_for_popup(g, window)
        }
        else if (flags & ImGuiWindowFlags_Popup) != 0
            && !window_pos_set_by_api
            && window_just_appearing_after_hidden_for_resize {
            window.pos = find_best_window_pos_for_popup(g, window)
        }
        else if (flags & ImGuiWindowFlags_Tooltip) != 0 && !window_pos_set_by_api && !window_is_child_tooltip {
            window.pos = find_best_window_pos_for_popup(g, window)
        }

        /*
         * Late create viewport if we don't fit within our current host viewport.
         * Until VIEWPORTS is ported
         */
        if IMGUI_VIEWPORTS_PORTED {
            if window.viewport_allow_platform_monitor_extend >= 0
                && !window.viewport_owned
                && (window_must_viewport(window).flags & ImGuiViewportFlags_IsMinimized) == 0 {
                main_rect :: viewport_p_get_main_rect(window_must_viewport(window))
                if !rect_contains_rect(&main_rect, window_rect(window)) {
                    /*
                     * This is based on the assumption that the DPI will be known ahead (same as the DPI of the
                     * selection done in UpdateSelectWindowViewport)
                     */
                    // ImGuiViewport* old_viewport = window->Viewport;
                    window.viewport = add_update_viewport(
                        g,
                        window,
                        window.id,
                        window.pos,
                        window.size,
                        ImGuiViewportFlags_NoFocusOnAppearing
                    )

                    /*
                     * FIXME-DPI
                     * IM_ASSERT(old_viewport->DpiScale == window->Viewport->DpiScale); // FIXME-DPI: Something went
                     * wrong
                     */
                    set_current_viewport(g, window, window_must_viewport(window))
                    set_current_window(g, window)
                }
            }

            if window.viewport_owned {
                window_sync_owned_viewport(g, window, window_must(parent_window_in_stack))
            }
        }

        /*
         * Calculate the range of allowed position for that window (to be movable and visible past safe area padding)
         * When clamping to stay visible, we will enforce that window->Pos stays inside of visibility_rect.
         */
        viewport_rect := viewport_p_get_main_rect(window_must_viewport(window))
        viewport_work_rect :: viewport_p_get_work_rect(window_must_viewport(window))
        visibility_padding :: linalg.maximum(style.display_window_padding, style.display_safe_area_padding)
        visibility_rect := ImRect.{
            viewport_work_rect.min + visibility_padding,
            viewport_work_rect.max - visibility_padding
        }

        /*
         * Clamp position/size so window stays visible within its viewport or monitor
         * Ignore zero-sized display explicitly to avoid losing positions if a window manager reports zero-sized window
         * when initializing or minimizing. FIXME: Similar to code in GetWindowAllowedExtentRect()
         */
        if !window_pos_set_by_api && (flags & ImGuiWindowFlags_ChildWindow) == 0 {
            if !window.viewport_owned && rect_get_width(&viewport_rect) > 0 && rect_get_height(&viewport_rect) > 0 {
                clamp_window_pos(g, window, visibility_rect)
            }
            else if window.viewport_owned && g.platform_io.monitors.count > 0 {
                moving_same_tree :: match g.moving_window {
                    case Some(moving) => window.root_window_dock_tree == moving.root_window_dock_tree
                    case None => false
                }
                if moving_same_tree {
                    // While moving windows we allow them to straddle monitors (#7299, #3071)
                    visibility_rect = g.platform_monitors_full_work_rect
                }
                else {
                    /*
                     * When not moving ensure visible in its monitor
                     * Lost windows (e.g. a monitor disconnected) will naturally move to the fallback/dummy monitor aka
                     * the main viewport.
                     */
                    monitor :: get_viewport_platform_monitor(
                        g,
                        cast[ptr[mut ImGuiViewport]](window_must_viewport(window))
                    )
                        or_else intrinsics.trap()
                    visibility_rect = ImRect.{monitor.work_pos, monitor.work_pos + monitor.work_size}
                }
                rect_expand_vec2(&visibility_rect, -visibility_padding)
                clamp_window_pos(g, window, visibility_rect)
            }
        }
        window.pos = im_trunc_vec2(window.pos)

        /*
         * Lock window rounding for the frame (so that altering them doesn't cause inconsistencies)
         * Large values tend to lead to variety of artifacts and are not recommended.
         */
        if (flags & ImGuiWindowFlags_ChildWindow) != 0 && !window.dock_is_active {
            window.window_rounding = style.child_rounding
        }
        else if window_must(window.root_window_dock_tree).viewport_owned {
            window.window_rounding = 0
        }
        else {
            window.window_rounding = if (flags & ImGuiWindowFlags_Popup) != 0 && (flags & ImGuiWindowFlags_Modal) == 0 {
                style.popup_rounding
            }
            else {
                style.window_rounding
            }
        }

        /*
         * For windows with title bar or menu bar, we clamp to FrameHeight(FontSize + FramePadding.y * 2.0f) to
         * completely hide artifacts.
         */
        /*
         * if ((window->Flags & ImGuiWindowFlags_MenuBar) || !(window->Flags & ImGuiWindowFlags_NoTitleBar))
         *    window->WindowRounding = ImMin(window->WindowRounding, g.FontSize + style.FramePadding.y * 2.0f);
         */

        // Apply window focus (new and reactivated windows are moved to front)
        want_focus := false
        if window_just_activated_by_user && (flags & ImGuiWindowFlags_NoFocusOnAppearing) == 0 {
            if (flags & ImGuiWindowFlags_Popup) != 0 {
                want_focus = true
            }
            else if (window.dock_is_active || (flags & ImGuiWindowFlags_ChildWindow) == 0)
                && (flags & ImGuiWindowFlags_Tooltip) == 0 {
                want_focus = true
            }
        }

        /*
         * [Test Engine] Register whole window in the item system (before submitting further decorations)
         */
        if g.test_engine_hook_items {
            assert(window.id_stack.count == 1, "ImGui: a window's ID stack holds more than its own ID at Begin")
            /*
             * As window.id_stack[0] == window.id here, make sure TestEngine doesn't erroneously see window as parent of
             * itself.
             */
            array_resize(&window.id_stack, 0)
            window.dc.nav_layer_current = .Menu
            imgui_test_engine_item_add(g, window.id, window_rect(window), null)
            imgui_test_engine_item_info(
                g,
                window.id,
                window_name(window),
                if g.hovered_window == window { ImGuiItemStatusFlags_HoveredRect } else { ImGuiItemStatusFlags_None }
            )
            // Upstream sets the size back to 1, keeping [0]; Hemera's resize zeroes what it grows, so it's added again
            array_add(&window.id_stack, window.id)
            window.dc.nav_layer_current = .Main
        }

        /*
         * Decide if we are going to handle borders and resize grips
         * 'window->SkipItems' is not updated yet so for child windows we rely on ParentWindow to avoid submitting
         * decorations. (#8815)
         */
        handle_borders_and_resize_grips :: (window.dock_node_as_host != null || !window.dock_is_active)
            && !((flags & ImGuiWindowFlags_ChildWindow) != 0 && window_must(window.parent_window).skip_items)

        // Handle manual resize: Resize Grips, Borders, Gamepad
        allow_resize_flags : i32 = 0x00
        window.resizing_this_frame = false
        window.resize_handle_hovered = -1
        window.resize_handle_held = -1
        if handle_borders_and_resize_grips {
            allow_resize_flags = update_window_calc_allow_resize_flags(g, window, window_pos_anchor, window_pos_pivot)
        }
        if handle_borders_and_resize_grips && allow_resize_flags != 0x00 {
            auto_fit_mask :: update_window_manual_resize(
                g,
                window,
                allow_resize_flags,
                visibility_rect,
                window_pos_anchor,
                window_pos_pivot
            )
            if (auto_fit_mask & (1 << cast[u32](ImGuiAxis.X))) != 0 {
                use_current_size_for_scrollbar_x = true
            }
            if (auto_fit_mask & (1 << cast[u32](ImGuiAxis.Y))) != 0 {
                use_current_size_for_scrollbar_y = true
            }
        }

        // Synchronize window --> viewport again and one last time (clamping and manual resize may have affected either)
        if window.viewport_owned {
            viewport :: window_must_viewport(window)
            if !viewport.platform_request_move {
                viewport.pos = window.pos
            }
            if !viewport.platform_request_resize {
                viewport.size = window.size
            }
            viewport_p_update_work_rect(viewport)
            viewport_rect = viewport_p_get_main_rect(viewport)
        }

        // Save last known viewport position within the window itself (so it can be saved in .ini file and restored)
        window.viewport_pos = window_must_viewport(window).pos

        // SCROLLBAR VISIBILITY

        /*
         * Update scrollbar visibility (based on the Size that was effective during last frame or the auto-resized
         * Size).
         */
        if !window.collapsed {
            /*
             * When reading the current size we need to read it after size constraints have been applied.
             * Intentionally use previous frame values for InnerRect and ScrollbarSizes.
             * And when we use window->DecorationUp here it doesn't have ScrollbarSizes.y applied yet.
             */
            avail_size_from_current_frame :: f32.[
                window.size_full.x,
                window.size_full.y - (window.deco_outer_size_y1 + window.deco_outer_size_y2)
            ]
            avail_size_from_last_frame :: rect_get_size(&window.inner_rect) + scrollbar_sizes_from_last_frame
            needed_size_from_last_frame :: if window_just_created {
                f32.[0, 0]
            }
            else {
                window.content_size + window.window_padding * 2
            }

            /*
             * Remove scrollbars immediately when enlarging. Preserve previous-size behavior when shrinking measured
             * content.
             */
            if window_size_x_set_by_api && avail_size_from_current_frame.x > avail_size_from_last_frame.x {
                use_current_size_for_scrollbar_x = true
            }
            if window_size_y_set_by_api && avail_size_from_current_frame.y > avail_size_from_last_frame.y {
                use_current_size_for_scrollbar_y = true
            }
            size_for_scrollbars_x :: if use_current_size_for_scrollbar_x {
                avail_size_from_current_frame.x
            }
            else {
                avail_size_from_last_frame.x
            }
            size_for_scrollbars_y :: if use_current_size_for_scrollbar_y {
                avail_size_from_current_frame.y
            }
            else {
                avail_size_from_last_frame.y
            }
            scrollbar_x_prev :: window.scrollbar_x
            /*
             * bool scrollbar_y_from_last_frame = window->ScrollbarY; // FIXME: May want to use that in the ScrollbarX
             * expression? How many pros vs cons?
             */
            window.scrollbar_y = (flags & ImGuiWindowFlags_AlwaysVerticalScrollbar) != 0
                || (needed_size_from_last_frame.y > size_for_scrollbars_y
                    && (flags & ImGuiWindowFlags_NoScrollbar) == 0)
            window.scrollbar_x = (flags & ImGuiWindowFlags_AlwaysHorizontalScrollbar) != 0
                || (needed_size_from_last_frame.x
                    > size_for_scrollbars_x - (if window.scrollbar_y { style.scrollbar_size } else { 0.0 })
                    && (flags & ImGuiWindowFlags_NoScrollbar) == 0
                    && (flags & ImGuiWindowFlags_HorizontalScrollbar) != 0)

            /*
             * Track when ScrollbarX visibility keeps toggling, which is a sign of a feedback loop, and stabilize by
             * enforcing visibility (#3285, #8488) (Feedback loops of this sort can manifest in various situations, but
             * combining horizontal + vertical scrollbar + using a clipper with varying width items is one frequent
             * cause. The better solution is to, either (1) enforce visibility by using
             * ImGuiWindowFlags_AlwaysHorizontalScrollbar or (2) declare stable contents width with
             * SetNextWindowContentSize(), if you can compute it)
             */
            window.scrollbar_x_stabilize_toggled_history <<= 1
            window.scrollbar_x_stabilize_toggled_history |= if scrollbar_x_prev != window.scrollbar_x {
                0x01
            }
            else {
                0x00
            }
            // 4 == half of bits in our U8 history.
            scrollbar_x_stabilize :: window.scrollbar_x_stabilize_toggled_history != 0
                && im_count_set_bits(cast[u32](window.scrollbar_x_stabilize_toggled_history)) >= 4
            if scrollbar_x_stabilize {
                window.scrollbar_x = true
            }
            /*
             * if (scrollbar_x_stabilize && !window->ScrollbarXStabilizeEnabled)
             *    IMGUI_DEBUG_LOG("[scroll] Stabilize ScrollbarX for Window '%s'\n", window->Name);
             */
            window.scrollbar_x_stabilize_enabled = scrollbar_x_stabilize

            if window.scrollbar_x && !window.scrollbar_y {
                window.scrollbar_y = needed_size_from_last_frame.y > size_for_scrollbars_y - style.scrollbar_size
                    && (flags & ImGuiWindowFlags_NoScrollbar) == 0
            }
            window.scrollbar_sizes = f32.[
                if window.scrollbar_y { style.scrollbar_size } else { 0.0 },
                if window.scrollbar_x { style.scrollbar_size } else { 0.0 }
            ]

            // Amend the partially filled window->DecorationXXX values.
            window.deco_outer_size_x2 += window.scrollbar_sizes.x
            window.deco_outer_size_y2 += window.scrollbar_sizes.y
        }

        /*
         * UPDATE RECTANGLES (1- THOSE NOT AFFECTED BY SCROLLING)
         * Update various regions. Variables they depend on should be set above in this function.
         * We set this up after processing the resize grip so that our rectangles doesn't lag by a frame.
         */

        /*
         * Outer rectangle
         * Not affected by window border size. Used by:
         * - FindHoveredWindow() (w/ extra padding when border resize is enabled)
         * - Begin() initial clipping rect for drawing window background and borders.
         * - Begin() clipping whole child
         */
        host_rect :: if (flags & ImGuiWindowFlags_ChildWindow) != 0
            && (flags & ImGuiWindowFlags_Popup) == 0
            && !window_is_child_tooltip {
            window_must(parent_window).clip_rect
        }
        else {
            viewport_rect
        }
        outer_rect :: window_rect(window)
        title_bar_rect :: window_title_bar_rect(window)
        window.outer_rect_clipped = outer_rect
        if window.dock_is_active {
            window.outer_rect_clipped.min.y += window.title_bar_height
        }
        window.outer_rect_clipped = rect_clip_with(window.outer_rect_clipped, host_rect)

        /*
         * Inner rectangle
         * Not affected by window border size. Used by:
         * - InnerClipRect
         * - ScrollToRectEx()
         * - NavUpdatePageUpPageDown()
         * - Scrollbar()
         */
        window.inner_rect.min.x = window.pos.x + window.deco_outer_size_x1
        window.inner_rect.min.y = window.pos.y + window.deco_outer_size_y1
        window.inner_rect.max.x = window.pos.x + window.size.x - window.deco_outer_size_x2
        window.inner_rect.max.y = window.pos.y + window.size.y - window.deco_outer_size_y2

        /*
         * Inner clipping rectangle.
         * - Extend a outside of normal work region up to borders.
         * - This is to allow e.g. Selectable or CollapsingHeader or some separators to cover that space.
         * - It also makes clipped items be more noticeable.
         * - And is consistent on both axis (prior to 2024/05/03 ClipRect used WindowPadding.x * 0.5f on left and right
         *   edge), see #3312
         * - Force round operator last to ensure that e.g. (int)(max.x-min.x) in user's render code produce correct
         *   result.
         * Note that if our window is collapsed we will end up with an inverted (~null) clipping rectangle which is the
         * correct behavior. Affected by window/frame border size. Used by:
         * - Begin() initial clip rect
         */
        top_border_size :: if (flags & ImGuiWindowFlags_MenuBar) != 0 || (flags & ImGuiWindowFlags_NoTitleBar) == 0 {
            style.frame_border_size
        }
        else {
            window.window_border_size
        }

        /*
         * Try to match the fact that our border is drawn centered over the window rectangle, rather than inner.
         * This is why we do a *0.5f here. We don't currently even technically support large values for
         * WindowBorderSize, see e.g #7887 #7888, but may do after we move the window border to become an inner border
         * (and then we can remove the 0.5f here).
         */
        window.inner_clip_rect.min.x = im_floor(0.5 + window.inner_rect.min.x + window.window_border_size * 0.5)
        window.inner_clip_rect.min.y = im_floor(0.5 + window.inner_rect.min.y + top_border_size * 0.5)
        window.inner_clip_rect.max.x = im_floor(window.inner_rect.max.x - window.window_border_size * 0.5)
        window.inner_clip_rect.max.y = im_floor(window.inner_rect.max.y - window.window_border_size * 0.5)
        rect_clip_with_full(&window.inner_clip_rect, host_rect)

        // SCROLLING

        /*
         * Lock down maximum scrolling
         * The value of ScrollMax are ahead from ScrollbarX/ScrollbarY which is intentionally using InnerRect from
         * previous rect in order to accommodate for right/bottom aligned items without creating a scrollbar.
         */
        window.scroll_max.x = max(
            cast[f32](0),
            window.content_size.x + window.window_padding.x * 2 - rect_get_width(&window.inner_rect)
        )
        window.scroll_max.y = max(
            cast[f32](0),
            window.content_size.y + window.window_padding.y * 2 - rect_get_height(&window.inner_rect)
        )

        // Apply scrolling
        window.scroll = calc_next_scroll_from_scroll_target_and_clamp(window)
        window.scroll_target = f32.[FLT_MAX, FLT_MAX]
        window.deco_inner_size_x1 = 0
        window.deco_inner_size_y1 = 0

        // DRAWING

        // Setup draw list and outer clipping rectangle
        assert(
            window.draw_list.cmd_buffer.count == 1 && window.draw_list.cmd_buffer[0].elem_count == 0,
            "ImGui: a window's draw list not reset for the frame"
        )
        draw_list_set_pixel_density(window.draw_list, window_must_viewport(window).framebuffer_scale.x)
        font :: g.font or_else compute[ptr[mut ImFont]] {
                assert(false, "Begin: no current font")
                intrinsics.trap()
            }
        owner_atlas :: font.owner_atlas or_else compute[ptr[mut ImFontAtlas]] {
                assert(false, "Begin: the current font has no atlas")
                intrinsics.trap()
            }
        draw_list_push_texture(window.draw_list, owner_atlas.tex_ref)
        push_clip_rect(g, host_rect.min, host_rect.max, false)

        /*
         * Child windows can render their decoration (bg color, border, scrollbars, etc.) within their parent to save a
         * draw call (since 1.71) When using overlapping child windows, this will break the assumption that child
         * z-order is mapped to submission order. FIXME: User code may rely on explicit sorting of overlapping child
         * window and would need to disable this somehow. Please get in contact if you are affected (github #4493)
         */
        is_undocked_or_docked_visible :: !window.dock_is_active || window.dock_tab_is_visible
        if is_undocked_or_docked_visible {
            render_decorations_in_parent := false
            if (flags & ImGuiWindowFlags_ChildWindow) != 0
                && (flags & ImGuiWindowFlags_Popup) == 0
                && !window_is_child_tooltip {
                /*
                 * - We test overlap with the previous child window only (testing all would end up being O(log N) not a
                 *   good investment here)
                 * - We disable this when the parent window has zero vertices, which is a common pattern leading to
                 *   laying out multiple overlapping childs
                 */
                parent :: window_must(parent_window)
                previous_child_overlapping :: parent.dc.child_windows.count >= 2
                    && rect_overlaps(
                        window_rect(parent.dc.child_windows[parent.dc.child_windows.count - 2]),
                        window_rect(window)
                    )
                parent_is_empty :: parent.draw_list.vtx_buffer.count == 0
                // Bounds: a draw list has a command from its first clip rect push, which the checks can't see
                cmd_count :: window.draw_list.cmd_buffer.count
                if cmd_count == 0 {
                    intrinsics.trap()
                }
                last_cmd :: &window.draw_list.cmd_buffer[cmd_count - 1]
                if last_cmd.elem_count == 0 && !parent_is_empty && !previous_child_overlapping {
                    render_decorations_in_parent = true
                }
            }
            if render_decorations_in_parent {
                window.draw_list = window_must(parent_window).draw_list
            }

            // Handle title bar, scrollbar, resize grips and resize borders
            window_to_highlight :: if g.nav_windowing_target != null { g.nav_windowing_target } else { g.nav_window }
            highlighted :: match window_to_highlight {
                case Some(
                    highlight
                ) => window.root_window_for_title_bar_highlight == highlight.root_window_for_title_bar_highlight
                    || (window.dock_node != null && window.dock_node == highlight.dock_node)
                case None => false
            }
            title_bar_is_highlight :: want_focus || highlighted
            render_window_decorations(
                g,
                window,
                title_bar_rect,
                title_bar_is_highlight,
                handle_borders_and_resize_grips,
                allow_resize_flags
            )

            if render_decorations_in_parent {
                window.draw_list = &window.draw_list_inst
            }
        }

        // UPDATE RECTANGLES (2- THOSE AFFECTED BY SCROLLING)

        /*
         * Work rectangle.
         * Affected by window padding and border size. Used by:
         * - Columns() for right-most edge
         * - TreeNode(), CollapsingHeader() for right-most edge
         * - BeginTabBar() for right-most edge
         */
        allow_scrollbar_x :: (flags & ImGuiWindowFlags_NoScrollbar) == 0
            && (flags & ImGuiWindowFlags_HorizontalScrollbar) != 0
        allow_scrollbar_y :: (flags & ImGuiWindowFlags_NoScrollbar) == 0
        work_rect_size_x :: if window.content_size_explicit.x != 0 {
            window.content_size_explicit.x
        }
        else {
            max(
                if allow_scrollbar_x { window.content_size.x } else { 0.0 },
                window.size.x - window.window_padding.x * 2 - (window.deco_outer_size_x1 + window.deco_outer_size_x2)
            )
        }
        work_rect_size_y :: if window.content_size_explicit.y != 0 {
            window.content_size_explicit.y
        }
        else {
            max(
                if allow_scrollbar_y { window.content_size.y } else { 0.0 },
                window.size.y - window.window_padding.y * 2 - (window.deco_outer_size_y1 + window.deco_outer_size_y2)
            )
        }
        window.work_rect.min.x = im_trunc(
            window.inner_rect.min.x - window.scroll.x + max(window.window_padding.x, window.window_border_size)
        )
        window.work_rect.min.y = im_trunc(
            window.inner_rect.min.y - window.scroll.y + max(window.window_padding.y, window.window_border_size)
        )
        window.work_rect.max.x = window.work_rect.min.x + work_rect_size_x
        window.work_rect.max.y = window.work_rect.min.y + work_rect_size_y
        window.parent_work_rect = window.work_rect

        /*
         * [LEGACY] Content Region
         * FIXME-OBSOLETE: window->ContentRegionRect.Max is currently very misleading / partly faulty, but some
         * BeginChild() patterns relies on it. Unless explicit content size is specified by user, this currently
         * represent the region leading to no scrolling. Used by:
         * - Mouse wheel scrolling + many other things
         */
        window.content_region_rect.min.x = window.pos.x
            - window.scroll.x
            + window.window_padding.x
            + window.deco_outer_size_x1
        window.content_region_rect.min.y = window.pos.y
            - window.scroll.y
            + window.window_padding.y
            + window.deco_outer_size_y1
        window.content_region_rect.max.x = window.content_region_rect.min.x
            + (if window.content_size_explicit.x != 0 {
                window.content_size_explicit.x
            }
            else {
                window.size.x - window.window_padding.x * 2 - (window.deco_outer_size_x1 + window.deco_outer_size_x2)
            })
        window.content_region_rect.max.y = window.content_region_rect.min.y
            + (if window.content_size_explicit.y != 0 {
                window.content_size_explicit.y
            }
            else {
                window.size.y - window.window_padding.y * 2 - (window.deco_outer_size_y1 + window.deco_outer_size_y2)
            })

        /*
         * Setup drawing context
         * (NB: That term "drawing context / DC" lost its meaning a long time ago. Initially was meant to hold transient
         * data only. Nowadays difference between window-> and window->DC-> is dubious.)
         */
        window.dc.indent.x = window.deco_outer_size_x1 + window.window_padding.x - window.scroll.x
        window.dc.group_offset.x = 0
        window.dc.columns_offset.x = 0

        /*
         * Record the loss of precision of CursorStartPos which can happen due to really large scrolling amount.
         * This is used by clipper to compensate and fix the most common use case of large scroll area. Easy and cheap,
         * next best thing compared to switching everything to double or ImU64.
         */
        start_pos_highp_x :: cast[f64](window.pos.x)
            + cast[f64](window.window_padding.x)
            - cast[f64](window.scroll.x)
            + cast[f64](window.deco_outer_size_x1)
            + cast[f64](window.dc.columns_offset.x)
        start_pos_highp_y :: cast[f64](window.pos.y)
            + cast[f64](window.window_padding.y)
            - cast[f64](window.scroll.y)
            + cast[f64](window.deco_outer_size_y1)
        window.dc.cursor_start_pos = f32.[cast[f32](start_pos_highp_x), cast[f32](start_pos_highp_y)]
        window.dc.cursor_start_pos_lossyness = f32.[
            cast[f32](start_pos_highp_x - cast[f64](window.dc.cursor_start_pos.x)),
            cast[f32](start_pos_highp_y - cast[f64](window.dc.cursor_start_pos.y))
        ]
        window.dc.cursor_pos = window.dc.cursor_start_pos
        window.dc.cursor_pos_prev_line = window.dc.cursor_pos
        window.dc.cursor_max_pos = window.dc.cursor_start_pos
        window.dc.ideal_max_pos = window.dc.cursor_start_pos
        window.dc.curr_line_size = f32.[0, 0]
        window.dc.prev_line_size = f32.[0, 0]
        window.dc.curr_line_text_base_offset = 0
        window.dc.prev_line_text_base_offset = 0
        window.dc.is_same_line = false
        window.dc.is_set_pos = false

        window.dc.nav_layer_current = .Main
        window.dc.nav_layers_active_mask = window.dc.nav_layers_active_mask_next
        window.dc.nav_layers_active_mask_next = 0x00
        window.dc.nav_is_scroll_pushable_x = true
        window.dc.nav_hide_highlight_one_frame = false
        window.dc.nav_window_has_scroll_y = window.scroll_max.y > 0

        window.dc.menu_bar_appending = false
        menu_columns_update(&window.dc.menu_columns, style.item_spacing.x, window_just_activated_by_user)
        window.dc.tree_depth = 0
        window.dc.tree_has_stack_data_depth_mask = 0x00
        window.dc.tree_records_clipped_nodes_y2_mask = 0x00
        array_resize(&window.dc.child_windows, 0)
        window.dc.state_storage = &window.state_storage
        window.dc.current_columns = null
        window.dc.layout_type = .Vertical
        window.dc.parent_layout_type = .Vertical
        match parent_window {
            case Some(parent) => window.dc.parent_layout_type = parent.dc.layout_type
            case None => {}
        }

        /*
         * Default item width. Make it proportional to window size if window can be manually resized.
         * (we cannot use AutoFitFramesX/AutoFitFramesY which is a temporary state)
         */
        is_resizable_width : bool
        if (flags & ImGuiWindowFlags_ChildWindow) != 0 && !window.dock_is_active {
            is_resizable_width = window.size.x > 0
                && (window.child_flags & (ImGuiChildFlags_AutoResizeX | ImGuiChildFlags_AlwaysAutoResize)) == 0
        }
        else {
            is_resizable_width = window.size.x > 0 && (flags & ImGuiWindowFlags_AlwaysAutoResize) == 0
        }
        if is_resizable_width {
            window.dc.item_width_default = im_trunc(window.size.x * 0.65)
        }
        else {
            window.dc.item_width_default = im_trunc(g.font_size * 16)
        }
        window.dc.item_width = window.dc.item_width_default
        array_resize(&window.dc.item_width_stack, 0)
        // Disabled
        window.dc.text_wrap_pos = -1
        array_resize(&window.dc.text_wrap_pos_stack, 0)
        if (flags & ImGuiWindowFlags_Modal) != 0 {
            window.dc.modal_dim_bg_color = color_convert_float4_to_u32(get_style_color_vec4(g, .ModalWindowDimBg))
        }

        if window.auto_fit_frames_x > 0 {
            window.auto_fit_frames_x -= 1
        }
        if window.auto_fit_frames_y > 0 {
            window.auto_fit_frames_y -= 1
        }

        // Clear SetNextWindowXXX data (can aim to move this higher in the function)
        next_window_data_clear_flags(&g.next_window_data)

        /*
         * Apply focus (we need to call FocusWindow() AFTER setting DC.CursorStartPos so our initial navigation
         * reference rectangle can start around there) We ImGuiFocusRequestFlags_UnlessBelowModal to:
         * - Avoid focusing a window that is created outside of a modal. This will prevent active modal from being
         *   closed.
         * - Position window behind the modal that is not a begin-parent of this window.
         */
        if want_focus {
            focus_window(g, window, ImGuiFocusRequestFlags_UnlessBelowModal)
        }
        if want_focus && g.nav_window == window {
            /*
             * <-- this is in the way for us to be able to defer and sort reappearing FocusWindow() calls
             * Until KEYBOARD/GAMEPAD NAVIGATION is ported
             */
            if IMGUI_NAVIGATION_PORTED {
                nav_init_window(g, window, false)
            }
        }

        /*
         * Close requested by platform window (apply to all windows in this viewport)
         * FIXME: Investigate removing the 'window->Viewport != GetMainViewport()' test, which seems superfluous.
         */
        match p_open {
            case Some(open) => {
                viewport :: window_must_viewport(window)
                if viewport.platform_request_close && viewport != main_viewport_p(g) {
                    no_dock_space :: match window.dock_node {
                        case Some(node) => (node.merged_flags & ImGuiDockNodeFlags_DockSpace) == 0
                        case None => true
                    }
                    if no_dock_space {
                        /*
                         * IMGUI_DEBUG_LOG_VIEWPORT("[viewport] Window '%s' closed by PlatformRequestClose\n",
                         * window->Name);
                         */
                        open^ = false
                        /*
                         * Assume user mapped PlatformRequestClose on Alt-F4 so we disable Alt for menu toggle. False
                         * positive not an issue. // FIXME-NAV: Try removing.
                         */
                        g.nav_windowing_toggle_layer = false
                    }
                }
            }
            case None => {}
        }

        /*
         * Pressing Ctrl+C copy window content into the clipboard
         * [EXPERIMENTAL] Breaks on nested Begin/End pairs. We need to work that out and add better logging scope.
         * [EXPERIMENTAL] Text outputs has many issues.
         */
        if g.io.config_windows_copy_contents_with_ctrl_c {
            nav_root_is_window :: match g.nav_window {
                case Some(nav) => nav.root_window == window
                case None => false
            }
            if nav_root_is_window
                && g.active_id == 0
                && shortcut(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.C), ImGuiInputFlags_None) {
                log_to_clipboard(g, 0)
            }
        }

        // Title bar
        if (flags & ImGuiWindowFlags_NoTitleBar) == 0 && !window.dock_is_active {
            render_window_title_bar_contents(
                g,
                window,
                ImRect.{
                    f32.[title_bar_rect.min.x + window.window_border_size, title_bar_rect.min.y],
                    f32.[title_bar_rect.max.x - window.window_border_size, title_bar_rect.max.y]
                },
                name,
                p_open
            )
        }
        else if (flags & ImGuiWindowFlags_NoTitleBar) == 0 && window.dock_is_active {
            title_bytes :: string_bytes(window_name(window))
            log_text(g, "%\n", string_of_bytes(title_bytes[0..<find_rendered_text_end(title_bytes)]))
        }

        // Clear hit test shape every frame
        window.hit_test_hole_size.x = 0
        window.hit_test_hole_size.y = 0

        if (flags & ImGuiWindowFlags_Tooltip) != 0 {
            g.tooltip_previous_window = window
        }

        // Until DOCKING is ported
        if IMGUI_DOCKING_PORTED && (g.io.config_flags & ImGuiConfigFlags_DockingEnable) != 0 {
            /*
             * Docking: Dragging a dockable window (or any of its children) turns it into a drag and drop source.
             * We need to do this _before_ we overwrite window->DC.LastItemId below because
             * BeginDockableDragDropSource() also overwrites it.
             */
            if g.moving_window == window
                && (window_must(window.root_window_dock_tree).flags & ImGuiWindowFlags_NoDocking) == 0 {
                begin_dockable_drag_drop_source(g, window)
            }

            /*
             * Docking: Any dockable window can act as a target. For dock node hosts we call
             * BeginDockableDragDropTarget() in DockNodeUpdate() instead.
             */
            if g.drag_drop_active && (flags & ImGuiWindowFlags_NoDocking) == 0 {
                moving_other_tree :: match g.moving_window {
                    case Some(moving) => moving.root_window_dock_tree != window
                    case None => true
                }
                if moving_other_tree {
                    if window.root_window_dock_tree == window && (window.flags & ImGuiWindowFlags_DockNodeHost) == 0 {
                        begin_dockable_drag_drop_target(g, window)
                    }
                }
            }
        }

        /*
         * Set default BgClickFlags
         * This is set at the end of this function, so UpdateWindowManualResize()/ClampWindowPos() may use last-frame
         * value if overridden by user code. FIXME: The general intent is that we will later expose config options to
         * default to enable scrolling + select scrolling mouse button.
         */
        window.bg_click_flags = if (flags & ImGuiWindowFlags_ChildWindow) != 0 {
            window_must(parent_window).bg_click_flags
        }
        else if g.io.config_windows_move_from_title_bar_only {
            ImGuiWindowBgClickFlags_None
        }
        else {
            ImGuiWindowBgClickFlags_Move
        }

        /*
         * We fill last item data based on Title Bar/Tab, in order for IsItemHovered() and IsItemActive() to be usable
         * after Begin(). This is useful to allow creating context menus on title bar only, etc.
         */
        window.dc.window_item_status_flags = ImGuiItemStatusFlags_None
        if is_mouse_hovering_rect(g, title_bar_rect.min, title_bar_rect.max, false) {
            window.dc.window_item_status_flags |= ImGuiItemStatusFlags_HoveredRect
        }
        set_last_item_data_for_window(g, window, title_bar_rect)

        // [DEBUG]
        if g.debug_locate_id != 0 && (window.id == g.debug_locate_id || window.move_id == g.debug_locate_id) {
            debug_locate_item_resolve_with_last_item(g)
        }

        // [Test Engine] Register title bar / tab with MoveId.
        if (window.flags & ImGuiWindowFlags_NoTitleBar) == 0 {
            window.dc.nav_layer_current = .Menu
            imgui_test_engine_item_add(g, g.last_item_data.id, g.last_item_data.rect, &g.last_item_data)
            window.dc.nav_layer_current = .Main
        }
    }
    else {
        // Skip refresh always mark active
        if window.skip_refresh {
            set_window_active_for_skip_refresh(window)
        }

        // Append
        set_current_viewport(g, window, window.viewport)
        set_current_window(g, window)
        next_window_data_clear_flags(&g.next_window_data)
        set_last_item_data_for_window(g, window, window_title_bar_rect(window))
    }

    if (flags & ImGuiWindowFlags_DockNodeHost) == 0 && !window.skip_refresh {
        push_clip_rect(g, window.inner_clip_rect.min, window.inner_clip_rect.max, true)
    }

    /*
     * Clear 'accessed' flag last thing (After PushClipRect which will set the flag. We want the flag to stay false when
     * the default "Debug" window is unused)
     */
    window.write_accessed = false
    window.begin_count += 1

    // Update visibility
    if first_begin_of_the_frame && !window.skip_refresh {
        /*
         * When we are about to select this tab (which will only be visible on the _next frame_), flag it with a
         * non-zero HiddenFramesCannotSkipItems. This will have the important effect of actually returning true in
         * Begin() and not setting SkipItems, allowing an earlier submission of the window contents. This is analogous
         * to regular windows being hidden from one frame. It is especially important as e.g. nested TabBars would
         * otherwise generate flicker in the form of one empty frame, or focus requests won't be processed.
         */
        if window.dock_is_active && !window.dock_tab_is_visible {
            if window.last_frame_just_focused == g.frame_count {
                window.hidden_frames_cannot_skip_items = 1
            }
            else {
                window.hidden_frames_can_skip_items = 1
            }
        }

        if (flags & ImGuiWindowFlags_ChildWindow) != 0 && (flags & ImGuiWindowFlags_ChildMenu) == 0 {
            /*
             * Child window can be out of sight and have "negative" clip windows.
             * Mark them as collapsed so commands are skipped earlier (we can't manually collapse them because they have
             * no title bar).
             */
            assert(
                (flags & ImGuiWindowFlags_NoTitleBar) != 0 || window.dock_is_active,
                "ImGui: a child window with a title bar"
            )
            nav_window_same_root :: match g.nav_window {
                case Some(nav) => nav.root_window_for_nav == window.root_window_for_nav
                case None => false
            }
            nav_request :: (window.child_flags & ImGuiChildFlags_NavFlattened) != 0
                && g.nav_any_request
                && nav_window_same_root
            if !g.log_enabled && !nav_request {
                if window.outer_rect_clipped.min.x >= window.outer_rect_clipped.max.x
                    || window.outer_rect_clipped.min.y >= window.outer_rect_clipped.max.y {
                    if window.auto_fit_frames_x > 0 || window.auto_fit_frames_y > 0 {
                        window.hidden_frames_cannot_skip_items = 1
                    }
                    else {
                        window.hidden_frames_can_skip_items = 1
                    }
                }
            }

            // Hide along with parent or if parent is collapsed
            match parent_window {
                case Some(parent) => {
                    if parent.collapsed || parent.hidden_frames_can_skip_items > 0 {
                        window.hidden_frames_can_skip_items = 1
                    }
                    if parent.hidden_frames_cannot_skip_items > 0 {
                        window.hidden_frames_cannot_skip_items = 1
                    }
                }
                case None => {}
            }
        }

        /*
         * Don't render if style alpha is 0.0 at the time of Begin(). This is arbitrary and inconsistent but has been
         * there for a long while (may remove at some point)
         */
        if style.alpha <= 0 {
            window.hidden_frames_can_skip_items = 1
        }

        // Update the Hidden flag
        hidden_regular :: window.hidden_frames_can_skip_items > 0 || window.hidden_frames_cannot_skip_items > 0
        window.hidden = hidden_regular || window.hidden_frames_for_render_only > 0

        // Disable inputs for requested number of frames
        if window.disable_inputs_frames > 0 {
            window.disable_inputs_frames -= 1
            window.flags |= ImGuiWindowFlags_NoInputs
        }

        // Update the SkipItems flag, used to early out of all items functions (no layout required)
        skip_items := false
        if window.collapsed || !window.active || hidden_regular {
            if window.auto_fit_frames_x <= 0
                && window.auto_fit_frames_y <= 0
                && window.hidden_frames_cannot_skip_items <= 0 {
                skip_items = true
            }
        }
        window.skip_items = skip_items

        // Restore NavLayersActiveMaskNext to previous value when not visible, so a CTRL+Tab back can use a safe value.
        if window.skip_items {
            window.dc.nav_layers_active_mask_next = window.dc.nav_layers_active_mask
        }

        /*
         * Sanity check: there are two spots which can set Appearing = true
         * - when 'window_just_activated_by_user' is set -> HiddenFramesCannotSkipItems is set -> SkipItems always false
         * - in BeginDocked() path when DockNodeIsVisible == DockTabIsVisible == true -> hidden _should_ be all zero //
         *   FIXME: Not formally proven, hence the assert.
         */
        if window.skip_items && !window.appearing {
            // Please report on GitHub if this triggers: https://github.com/ocornut/imgui/issues/4177
            assert(window.appearing == false, "ImGui: an appearing window skipping its items")
        }
    }
    else if first_begin_of_the_frame {
        // Skip refresh mode
        window.skip_items = true
    }

    /*
     * [DEBUG] io.ConfigDebugBeginReturnValue override return value to test Begin/End and BeginChild/EndChild behaviors.
     * (The implicit fallback window is NOT automatically ended allowing it to always be able to receive commands
     * without crashing)
     */
    if !window.is_fallback_window {
        if (g.io.config_debug_begin_return_value_once && window_just_created)
            || (g.io.config_debug_begin_return_value_loop
                && g.debug_begin_return_value_cull_depth == cast[i32](g.current_window_stack.count)) {
            if window.auto_fit_frames_x > 0 {
                window.auto_fit_frames_x += 1
            }
            if window.auto_fit_frames_y > 0 {
                window.auto_fit_frames_y += 1
            }
            return false
        }
    }

    return !window.skip_items
}

/** End: the current window's done; its clip rectangle, focus scope and stack entry popped, its parent current again. */
end :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)

    // Error checking: verify that user hasn't called End() too many times!
    if g.current_window_stack.count <= 1 && g.within_frame_scope_with_implicit_window {
        _ = im_assert_user_error(g, g.current_window_stack.count > 1, "Calling End() too many times!")
        return void
    }
    // Bounds: Begin pushed the current window, which the checks can't see
    if g.current_window_stack.count == 0 {
        intrinsics.trap()
    }
    window_stack_data :: &g.current_window_stack[g.current_window_stack.count - 1]

    // Error checking: verify that user doesn't directly call End() on a child window.
    if (window.flags & ImGuiWindowFlags_Popup) != 0 {
        _ = im_assert_user_error(g, g.within_end_popup_id == window.id, "Must call EndPopup() and not End()!")
    }
    if (window.flags & ImGuiWindowFlags_ChildWindow) != 0
        && (window.flags & ImGuiWindowFlags_DockNodeHost) == 0
        && !window.dock_is_active {
        _ = im_assert_user_error(g, g.within_end_child_id == window.id, "Must call EndChild() and not End()!")
    }

    // Close anything that is open
    if window.dc.current_columns != null {
        end_columns(g)
    }
    // Pop inner window clip rectangle
    if (window.flags & ImGuiWindowFlags_DockNodeHost) == 0 && !window.skip_refresh {
        pop_clip_rect(g)
    }
    pop_focus_scope(g)
    if window_stack_data.disabled_override_reenable && window.root_window == window {
        end_disabled_override_reenable(g)
    }

    if window.skip_refresh {
        // Upstream asserts window->DrawList is NULL here; it stays &draw_list_inst in the port.
        window.draw_list = &window.draw_list_inst
    }

    /*
     * Stop logging
     * FIXME: add more options for scope of logging
     */
    if g.log_window == window {
        log_finish(g)
    }

    if window.dc.is_set_pos {
        error_check_using_set_cursor_pos_to_extend_parent_boundaries(g)
    }

    // Docking: report contents sizes to parent to allow for auto-resize
    match window.dock_node {
        case Some(node) => {
            if window.dock_tab_is_visible {
                // FIXME-DOCK
                match node.host_window {
                    case Some(host_window) => {
                        host_window.dc.cursor_max_pos = window.dc.cursor_max_pos
                            + window.window_padding
                            - host_window.window_padding
                    }
                    case None => {}
                }
            }
        }
        case None => {}
    }

    // Pop from window stack
    g.last_item_data = window_stack_data.parent_last_item_data_backup
    if (window.flags & ImGuiWindowFlags_ChildMenu) != 0 {
        g.begin_menu_depth -= 1
    }
    if (window.flags & ImGuiWindowFlags_Popup) != 0 {
        _ = runtime.pop(&g.begin_popup_stack)
    }

    // Error handling, state recovery
    if g.io.config_error_recovery {
        error_recovery_try_to_recover_window_state(g, &window_stack_data.stack_sizes_in_begin)
    }

    _ = runtime.pop(&g.current_window_stack)
    set_current_window(
        g,
        if g.current_window_stack.count == 0 {
            null
        }
        else {
            g.current_window_stack[g.current_window_stack.count - 1].window
        }
    )
    match g.current_window {
        case Some(current) => {
            set_current_viewport(g, current, current.viewport)
        }
        case None => {}
    }
}

/**
 * PushItemFlag: an item flag set or cleared for the items after this, until PopItemFlag.
 *
 * @param option The flag, or flags.
 * @param enabled Whether it's set, or cleared.
 */
push_item_flag :: fn(g : ptr[mut ImGuiContext], option : ImGuiItemFlags, enabled : bool) {
    item_flags := g.current_item_flags
    assert(item_flags == runtime.peek(g.item_flags_stack[..]), "the current item flags are the stack's top")
    if enabled {
        item_flags |= option
    }
    else {
        item_flags &= ~option
    }
    g.current_item_flags = item_flags
    array_add(&g.item_flags_stack, item_flags)
}

/** PopItemFlag: the item flags before the last PushItemFlag back; an error (ErrorLog) when there was none. */
pop_item_flag :: fn(g : ptr[mut ImGuiContext]) {
    if !im_assert_user_error(g, g.item_flags_stack.count > 1, "Calling PopItemFlag() too many times!") {
        return void
    }
    _ = runtime.pop(&g.item_flags_stack)
    g.current_item_flags = runtime.peek(g.item_flags_stack[..])
}

/*
 * BeginDisabled()/EndDisabled()
 * - Those can be nested but it cannot be used to enable an already disabled section (a single BeginDisabled(true) in
 *   the stack is enough to keep everything disabled)
 * - Visually this is currently altering alpha, but it is expected that in a future styling system this would work
 *   differently.
 * - Feedback welcome at https://github.com/ocornut/imgui/issues/211
 * - BeginDisabled(false)/EndDisabled() essentially does nothing but is provided to facilitate use of boolean
 *   expressions.
 * (as a micro-optimization: if you have tens of thousands of BeginDisabled(false)/EndDisabled() pairs, you might want
 * to reformulate your code to avoid making those calls)
 * - Note: mixing up BeginDisabled() and PushItemFlag(ImGuiItemFlags_Disabled) is currently NOT SUPPORTED.
 */
/**
 * BeginDisabled: the items until EndDisabled disabled, and drawn faded by the style's disabled alpha.
 *
 * @param disabled Whether they are; false changes nothing, but still needs its EndDisabled.
 */
begin_disabled :: fn(g : ptr[mut ImGuiContext], disabled : bool = true) {
    was_disabled :: (g.current_item_flags & ImGuiItemFlags_Disabled) != 0
    if !was_disabled && disabled {
        g.disabled_alpha_backup = g.style.alpha
        g.style.alpha *= g.style.disabled_alpha // PushStyleVar(ImGuiStyleVar_Alpha, g.Style.Alpha * g.Style.DisabledAlpha);
    }
    if was_disabled || disabled {
        g.current_item_flags |= ImGuiItemFlags_Disabled
    }
    array_add(&g.item_flags_stack, g.current_item_flags) // FIXME-OPT: can we simply skip this and use DisabledStackSize?
    g.disabled_stack_size += 1
}

/** EndDisabled: the BeginDisabled before it ended; an error (ErrorLog) when there was none. */
end_disabled :: fn(g : ptr[mut ImGuiContext]) {
    if !im_assert_user_error(g, g.disabled_stack_size > 0, "Calling EndDisabled() too many times!") {
        return void
    }
    g.disabled_stack_size -= 1
    was_disabled :: (g.current_item_flags & ImGuiItemFlags_Disabled) != 0
    // PopItemFlag();
    _ = runtime.pop(&g.item_flags_stack)
    g.current_item_flags = runtime.peek(g.item_flags_stack[..])
    if was_disabled && (g.current_item_flags & ImGuiItemFlags_Disabled) == 0 {
        g.style.alpha = g.disabled_alpha_backup // PopStyleVar();
    }
}

/*
 * Could have been called BeginDisabledDisable() but it didn't want to be award nominated for most awkward function
 * name. Ideally we would use a shared e.g. BeginDisabled()->BeginDisabledEx() but earlier needs to be optimal.
 * The whole code for this is awkward, will reevaluate if we find a way to implement SetNextItemDisabled().
 */
/** BeginDisabledOverrideReenable: the items until its End enabled again, inside a disabled block. */
begin_disabled_override_reenable :: fn(g : ptr[mut ImGuiContext]) {
    assert((g.current_item_flags & ImGuiItemFlags_Disabled) != 0, "inside a disabled block")
    assert(g.current_window_stack.count > 0, "inside a window")
    g.current_window_stack[g.current_window_stack.count - 1].disabled_override_reenable_alpha_backup = g.style.alpha
    g.style.alpha = g.disabled_alpha_backup
    g.current_item_flags &= ~ImGuiItemFlags_Disabled
    array_add(&g.item_flags_stack, g.current_item_flags)
    g.disabled_stack_size += 1
}

/** EndDisabledOverrideReenable: the block BeginDisabledOverrideReenable began ended, disabled again. */
end_disabled_override_reenable :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.disabled_stack_size > 0, "inside BeginDisabledOverrideReenable")
    g.disabled_stack_size -= 1
    _ = runtime.pop(&g.item_flags_stack)
    g.current_item_flags = runtime.peek(g.item_flags_stack[..])
    g.style.alpha = runtime.peek(g.current_window_stack[..]).disabled_override_reenable_alpha_backup
}

// ATTENTION THIS IS IN LEGACY LOCAL SPACE.
/**
 * PushTextWrapPos: where text after this wraps, until PopTextWrapPos.
 *
 * @param wrap_local_pos_x In pixels from the window's left, scrolled; 0 for the window's right edge, below 0 for none.
 */
push_text_wrap_pos :: fn(g : ptr[mut ImGuiContext], wrap_local_pos_x : f32 = 0.0) {
    window :: current_window_must(g)
    array_add(&window.dc.text_wrap_pos_stack, window.dc.text_wrap_pos)
    window.dc.text_wrap_pos = wrap_local_pos_x
}

/** PopTextWrapPos: the text wrap position before the last PushTextWrapPos back; an error (ErrorLog) when none. */
pop_text_wrap_pos :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if !im_assert_user_error(g, window.dc.text_wrap_pos_stack.count > 0, "Calling PopTextWrapPos() too many times!") {
        return void
    }
    window.dc.text_wrap_pos = runtime.pop(&window.dc.text_wrap_pos_stack)
}

/** GetCombinedRootWindow: the root of a window's tree, through popups' and docking's trees when asked. */
get_combined_root_window :: fn(
    window_in : ptr[mut ImGuiWindow],
    popup_hierarchy : bool,
    dock_hierarchy : bool
) -> ptr[mut ImGuiWindow] {
    window := window_in
    last_window : ptr[mut ImGuiWindow]? = null
    loop {
        last_window = window
        window = window_must(window.root_window)
        if popup_hierarchy {
            window = window_must(window.root_window_popup_tree)
        }
        if dock_hierarchy {
            window = window_must(window.root_window_dock_tree)
        }
    }
    while last_window != window
    return window
}

/** IsWindowChildOf: whether potential_parent is the window or one of its parents, up to its combined root. */
is_window_child_of :: fn(
    window_in : ptr[mut ImGuiWindow],
    potential_parent : ptr[mut ImGuiWindow],
    popup_hierarchy : bool,
    dock_hierarchy : bool
) -> bool {
    window_root :: get_combined_root_window(window_in, popup_hierarchy, dock_hierarchy)
    if window_root == potential_parent {
        return true
    }
    window : ptr[mut ImGuiWindow]? = window_in
    loop {
        current :: window or_return false
        if current == potential_parent {
            return true
        }
        // end of chain
        if current == window_root {
            return false
        }
        window = current.parent_window
    }
}

/** IsWindowInBeginStack: whether the window's been Begun and not yet Ended. */
is_window_in_begin_stack :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    for n in 0..<g.current_window_stack.count #reverse {
        if g.current_window_stack[n].window == window {
            return true
        }
    }
    return false
}

/** IsWindowWithinBeginStackOf: whether potential_parent was Begun around the window, or is its root. */
is_window_within_begin_stack_of :: fn(
    window_in : ptr[mut ImGuiWindow],
    potential_parent : ptr[mut ImGuiWindow]
) -> bool {
    if window_in.root_window == potential_parent {
        return true
    }
    window : ptr[mut ImGuiWindow]? = window_in
    loop {
        current :: window or_return false
        if current == potential_parent {
            return true
        }
        window = current.parent_window_in_begin_stack
    }
}

/** IsWindowAbove: whether potential_above is drawn over potential_below, by display layer and then order. */
is_window_above :: fn(
    g : ptr[mut ImGuiContext],
    potential_above : ptr[mut ImGuiWindow],
    potential_below : ptr[mut ImGuiWindow]
) -> bool {
    /*
     * It would be saner to ensure that display layer is always reflected in the g.Windows[] order, which would likely
     * requires altering all manipulations of that array
     */
    display_layer_delta :: get_window_display_layer(potential_above) - get_window_display_layer(potential_below)
    if display_layer_delta != 0 {
        return display_layer_delta > 0
    }

    for i in 0..<g.windows.count #reverse {
        candidate_window :: g.windows[i]
        if candidate_window == potential_above {
            return true
        }
        if candidate_window == potential_below {
            return false
        }
    }
    return false
}

/*
 * Is current window hovered and hoverable (e.g. not blocked by a popup/modal)? See ImGuiHoveredFlags_ for options.
 * IMPORTANT: If you are trying to check whether your mouse should be dispatched to Dear ImGui or to your underlying
 * app, you should not use this function! Use the 'io.WantCaptureMouse' boolean for that!
 * Refer to FAQ entry "How can I tell whether to dispatch mouse/keyboard to Dear ImGui or my application?" for details.
 */
is_window_hovered :: fn(g : ptr[mut ImGuiContext], flags : ImGuiHoveredFlags = 0) -> bool {
    flags := flags
    _ = im_assert_user_error(
        g,
        (flags & ~ImGuiHoveredFlags_AllowedMaskForIsWindowHovered) == 0,
        "Invalid flags for IsWindowHovered()!"
    )

    ref_window :: g.hovered_window or_return false

    if (flags & ImGuiHoveredFlags_AnyWindow) == 0 {
        // Not inside a Begin()/End()
        cur_window := current_window_must(g)
        popup_hierarchy :: (flags & ImGuiHoveredFlags_NoPopupHierarchy) == 0
        dock_hierarchy :: (flags & ImGuiHoveredFlags_DockHierarchy) != 0
        if (flags & ImGuiHoveredFlags_RootWindow) != 0 {
            cur_window = get_combined_root_window(cur_window, popup_hierarchy, dock_hierarchy)
        }

        result : bool
        if (flags & ImGuiHoveredFlags_ChildWindows) != 0 {
            result = is_window_child_of(ref_window, cur_window, popup_hierarchy, dock_hierarchy)
        }
        else {
            result = ref_window == cur_window
        }
        if !result {
            return false
        }
    }

    if !is_window_content_hoverable(g, ref_window, flags) {
        return false
    }
    if (flags & ImGuiHoveredFlags_AllowWhenBlockedByActiveItem) == 0 {
        if g.active_id != 0 && !g.active_id_allow_overlap && g.active_id != ref_window.move_id {
            return false
        }
    }

    /*
     * When changing hovered window we requires a bit of stationary delay before activating hover timer.
     * FIXME: We don't support delay other than stationary one for now, other delay would need a way
     * to fulfill the possibility that multiple IsWindowHovered() with varying flag could return true
     * for different windows of the hierarchy. Possibly need a Hash(Current+Flags) ==> (Timer) cache.
     * We can implement this for _Stationary because the data is linked to HoveredWindow rather than CurrentWindow.
     */
    if (flags & ImGuiHoveredFlags_ForTooltip) != 0 {
        flags = apply_hover_flags_for_tooltip(flags, g.style.hover_flags_for_tooltip_mouse)
    }
    if (flags & ImGuiHoveredFlags_Stationary) != 0 && g.hover_window_unlocked_stationary_id != ref_window.id {
        return false
    }

    return true
}

/** GetWindowDockID: the current window's dock ID, 0 when it isn't docked. */
get_window_dock_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    return current_window_must(g).dock_id
}

/** IsWindowDocked: whether the current window is docked this frame. */
is_window_docked :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return current_window_must(g).dock_is_active
}

/** GetWindowWidth: the current window's width, in pixels. */
get_window_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: current_window_must(g)
    return window.size.x
}

/** GetWindowHeight: the current window's height, in pixels; its title bar's when collapsed. */
get_window_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: current_window_must(g)
    return window.size.y
}

/** GetWindowPos: the current window's top left corner, in screen pixels. */
get_window_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    window :: current_window_must(g)
    return window.pos
}

/**
 * SetWindowPos(ImGuiWindow*, ...): a window moved, its top left to pos, when cond allows it.
 *
 * @param cond When it applies: .None or .Always every time, or one other condition, not combined.
 */
set_window_pos_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    pos : ImVec2,
    cond : ImGuiCond = .None
) {
    // Test condition (NB: bit 0 is always true) and clear flags for next time
    if cond != .None && (window.set_window_pos_allow_flags & cond) == .None {
        return void
    }

    // Make sure the user doesn't attempt to combine multiple condition flags.
    assert(cond == .None || im_is_power_of_two(cast[i32](cond)), "ImGui: one condition at a time")
    window.set_window_pos_allow_flags = cond_without(
        window.set_window_pos_allow_flags,
        ImGuiCond.Once | .FirstUseEver | .Appearing
    )
    window.set_window_pos_val = f32.[FLT_MAX, FLT_MAX]

    // Set
    old_pos :: window.pos
    window.pos = im_trunc_vec2(pos)
    offset :: window.pos - old_pos
    if offset.x == 0 && offset.y == 0 {
        return void
    }
    // Until SETTINGS is ported
    if IMGUI_SETTINGS_PORTED {
        mark_ini_settings_dirty(g, window)
    }
    /*
     * FIXME: share code with TranslateWindow(), need to confirm whether the 3 rect modified by TranslateWindow() are
     * desirable here. As we happen to move the window while it is being appended to (which is a bad idea - will smear)
     * let's at least offset the cursor
     */
    window.dc.cursor_pos += offset
    /*
     * And more importantly we need to offset CursorMaxPos/CursorStartPos this so ContentSize calculation doesn't get
     * affected.
     */
    window.dc.cursor_max_pos += offset
    window.dc.ideal_max_pos += offset
    window.dc.cursor_start_pos += offset
}

/** SetWindowPos: set_window_pos_window on the current window. */
set_window_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, cond : ImGuiCond = .None) {
    window :: current_window_must(g)
    set_window_pos_window(g, window, pos, cond)
}

/** SetWindowPos(const char*, ...): set_window_pos_window on the window by that name, when there is one. */
set_window_pos_str :: fn(g : ptr[mut ImGuiContext], name : string, pos : ImVec2, cond : ImGuiCond = .None) {
    match find_window_by_name(g, name) {
        case Some(window) => set_window_pos_window(g, window, pos, cond)
        case None => {}
    }
}

/** GetWindowSize: the current window's size, in pixels; its title bar's when collapsed. */
get_window_size :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    window :: current_window_must(g)
    return window.size
}

/**
 * SetWindowSize(ImGuiWindow*, ...): a window's size, when cond allows it.
 *
 * @param size In pixels; 0 on an axis fits that axis to the contents.
 * @param cond When it applies: .None or .Always every time, or one other condition, not combined.
 */
set_window_size_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size : ImVec2,
    cond : ImGuiCond = .None
) {
    // Test condition (NB: bit 0 is always true) and clear flags for next time
    if cond != .None && (window.set_window_size_allow_flags & cond) == .None {
        return void
    }

    // Make sure the user doesn't attempt to combine multiple condition flags.
    assert(cond == .None || im_is_power_of_two(cast[i32](cond)), "ImGui: one condition at a time")
    window.set_window_size_allow_flags = cond_without(
        window.set_window_size_allow_flags,
        ImGuiCond.Once | .FirstUseEver | .Appearing
    )

    /*
     * Enable auto-fit (not done in BeginChild() path unless appearing or combined with
     * ImGuiChildFlags_AlwaysAutoResize)
     */
    auto_fit_allowed :: (window.flags & ImGuiWindowFlags_ChildWindow) == 0
        || window.appearing
        || (window.child_flags & ImGuiChildFlags_AlwaysAutoResize) != 0
    if auto_fit_allowed {
        window.auto_fit_frames_x = if size.x <= 0 { 2 } else { 0 }
    }
    if auto_fit_allowed {
        window.auto_fit_frames_y = if size.y <= 0 { 2 } else { 0 }
    }

    // Set
    old_size :: window.size_full
    if size.x <= 0 {
        window.auto_fit_only_grows = false
    }
    else {
        window.size_full.x = im_trunc(size.x)
    }
    if size.y <= 0 {
        window.auto_fit_only_grows = false
    }
    else {
        window.size_full.y = im_trunc(size.y)
    }
    if old_size.x != window.size_full.x || old_size.y != window.size_full.y {
        // Until SETTINGS is ported
        if IMGUI_SETTINGS_PORTED {
            mark_ini_settings_dirty(g, window)
        }
    }
}

/** SetWindowSize: set_window_size_window on the current window. */
set_window_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, cond : ImGuiCond = .None) {
    set_window_size_window(g, current_window_must(g), size, cond)
}

/** SetWindowSize(const char*, ...): set_window_size_window on the window by that name, when there is one. */
set_window_size_str :: fn(g : ptr[mut ImGuiContext], name : string, size : ImVec2, cond : ImGuiCond = .None) {
    match find_window_by_name(g, name) {
        case Some(window) => set_window_size_window(g, window, size, cond)
        case None => {}
    }
}

/** SetWindowCollapsed(ImGuiWindow*, ...): a window collapsed or opened at its next Begin, when cond allows it. */
set_window_collapsed_window :: fn(window : ptr[mut ImGuiWindow], collapsed : bool, cond : ImGuiCond = .None) {
    // Test condition (NB: bit 0 is always true) and clear flags for next time
    if cond != .None && (window.set_window_collapsed_allow_flags & cond) == .None {
        return void
    }
    window.set_window_collapsed_allow_flags = cond_without(
        window.set_window_collapsed_allow_flags,
        ImGuiCond.Once | .FirstUseEver | .Appearing
    )

    // Queue applying in Begin()
    if window.want_collapse_toggle {
        window.collapsed = !window.collapsed
    }
    window.want_collapse_toggle = window.collapsed != collapsed
}

/** SetWindowHitTestHole: a rectangle of the window, from pos relative to it, that the mouse sees through. */
set_window_hit_test_hole :: fn(window : ptr[mut ImGuiWindow], pos : ImVec2, size : ImVec2) {
    // We don't support multiple holes/hit test filters
    assert(window.hit_test_hole_size.x == 0, "ImGui: a window with two hit test holes")
    window.hit_test_hole_size = i16.[cast[i16](size.x), cast[i16](size.y)]
    hole_offset :: pos - window.pos
    window.hit_test_hole_offset = i16.[cast[i16](hole_offset.x), cast[i16](hole_offset.y)]
}

/** SetWindowHiddenAndSkipItemsForCurrentFrame: the window hidden, and its items skipped, this frame. */
set_window_hidden_and_skip_items_for_current_frame :: fn(window : ptr[mut ImGuiWindow]) {
    window.hidden = true
    window.skip_items = true
    window.hidden_frames_can_skip_items = 1
}

/** SetWindowCollapsed: set_window_collapsed_window on the current window. */
set_window_collapsed :: fn(g : ptr[mut ImGuiContext], collapsed : bool, cond : ImGuiCond = .None) {
    set_window_collapsed_window(current_window_must(g), collapsed, cond)
}

/** IsWindowCollapsed: whether the current window is collapsed. */
is_window_collapsed :: fn(g : ptr[mut ImGuiContext]) -> bool {
    window :: current_window_must(g)
    return window.collapsed
}

/** IsWindowAppearing: whether the current window is appearing this frame, Begun after not being. */
is_window_appearing :: fn(g : ptr[mut ImGuiContext]) -> bool {
    window :: current_window_must(g)
    return window.appearing
}

/** SetWindowCollapsed(const char*, ...): set_window_collapsed_window on the window by that name, when there is one. */
set_window_collapsed_str :: fn(g : ptr[mut ImGuiContext], name : string, collapsed : bool, cond : ImGuiCond = .None) {
    match find_window_by_name(g, name) {
        case Some(window) => set_window_collapsed_window(window, collapsed, cond)
        case None => {}
    }
}

/*
 * SetNextWindowPos() anchors resizing at its pivot when applied, disabling handles on pinned edges. Call every frame to
 * keep this anchor.
 */
/**
 * SetNextWindowPos: where the next window Begun goes.
 *
 * @param pos In screen pixels.
 * @param cond When it applies: .None or .Always every time, or one other condition, not combined.
 * @param pivot Which point of the window goes at pos: (0, 0) its top left, (0.5, 0.5) its center.
 */
set_next_window_pos :: fn(
    g : ptr[mut ImGuiContext],
    pos : ImVec2,
    cond : ImGuiCond = .None,
    pivot : ImVec2 = f32.[0, 0]
) {
    // Make sure the user doesn't attempt to combine multiple condition flags.
    assert(cond == .None || im_is_power_of_two(cast[i32](cond)), "ImGui: one condition at a time")
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasPos
    g.next_window_data.pos_val = pos
    g.next_window_data.pos_pivot_val = pivot
    g.next_window_data.pos_cond = if cond != .None { cond } else { .Always }
    g.next_window_data.pos_undock = true
}

/**
 * SetNextWindowSize: the next window Begun's size.
 *
 * @param size In pixels; 0 on an axis fits that axis to the contents.
 * @param cond When it applies: .None or .Always every time, or one other condition, not combined.
 */
set_next_window_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, cond : ImGuiCond = .None) {
    // Make sure the user doesn't attempt to combine multiple condition flags.
    assert(cond == .None || im_is_power_of_two(cast[i32](cond)), "ImGui: one condition at a time")
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasSize
    g.next_window_data.size_val = size
    g.next_window_data.size_cond = if cond != .None { cond } else { .Always }
}

/*
 * For each axis:
 * - Use 0.0f as min or FLT_MAX as max if you don't want limits, e.g. size_min = (500.0f, 0.0f), size_max = (FLT_MAX,
 *   FLT_MAX) sets a minimum width.
 * - Use -1 for both min and max of same axis to preserve current size which itself is a constraint.
 * - See "Demo->Examples->Constrained-resizing window" for examples.
 */
set_next_window_size_constraints :: fn(
    g : ptr[mut ImGuiContext],
    size_min : ImVec2,
    size_max : ImVec2,
    custom_callback : ImGuiSizeCallback? = null,
    custom_callback_user_data #escaping : rawptr = null
) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasSizeConstraint
    g.next_window_data.size_constraint_rect = ImRect.{size_min, size_max}
    g.next_window_data.size_callback = custom_callback
    g.next_window_data.size_callback_user_data = custom_callback_user_data
}

/*
 * Content size = inner scrollable rectangle, padded with WindowPadding.
 * SetNextWindowContentSize(ImVec2(100,100)) + ImGuiWindowFlags_AlwaysAutoResize will always allow submitting a 100x100
 * item.
 */
set_next_window_content_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasContentSize
    g.next_window_data.content_size_val = im_trunc_vec2(size)
}

/** SetNextWindowScroll: the next window Begun's scroll, in pixels; a negative axis keeps its own. */
set_next_window_scroll :: fn(g : ptr[mut ImGuiContext], scroll : ImVec2) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasScroll
    g.next_window_data.scroll_val = scroll
}

/** SetNextWindowCollapsed: the next window Begun collapsed or opened, when cond allows it. */
set_next_window_collapsed :: fn(g : ptr[mut ImGuiContext], collapsed : bool, cond : ImGuiCond = .None) {
    // Make sure the user doesn't attempt to combine multiple condition flags.
    assert(cond == .None || im_is_power_of_two(cast[i32](cond)), "ImGui: one condition at a time")
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasCollapsed
    g.next_window_data.collapsed_val = collapsed
    g.next_window_data.collapsed_cond = if cond != .None { cond } else { .Always }
}

/** SetNextWindowBgAlpha: the next window Begun's background alpha, 0 to 1, over its style color's. */
set_next_window_bg_alpha :: fn(g : ptr[mut ImGuiContext], alpha : f32) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasBgAlpha
    g.next_window_data.bg_alpha_val = alpha
}

/** SetNextWindowViewport: the viewport, by ID, the next window Begun goes in. */
set_next_window_viewport :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasViewport
    g.next_window_data.viewport_id = id
}

/** SetNextWindowDockID: the dock node, by ID, the next window Begun docks into, when cond allows it. */
set_next_window_dock_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, cond : ImGuiCond = .None) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasDock
    g.next_window_data.dock_cond = if cond != .None { cond } else { .Always }
    g.next_window_data.dock_id = id
}

/** SetNextWindowClass: the next window Begun's class, copied. */
set_next_window_class :: fn(g : ptr[mut ImGuiContext], window_class : ptr[ImGuiWindowClass]) {
    // Cannot set both set and clear for the same bit
    assert(
        (window_class.viewport_flags_override_set & window_class.viewport_flags_override_clear) == 0,
        "ImGui: a window class sets and clears the same viewport flag"
    )
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasWindowClass
    g.next_window_data.window_class = window_class^
}

// This is experimental and meant to be a toy for exploring a future/wider range of features.
set_next_window_refresh_policy :: fn(g : ptr[mut ImGuiContext], flags : ImGuiWindowRefreshFlags) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasRefreshPolicy
    g.next_window_data.refresh_flags_val = flags
}

/** SetNextWindowFlags: window flags the next window Begun gets set, or cleared, over what it's Begun with. */
set_next_window_flags :: fn(g : ptr[mut ImGuiContext], flags : ImGuiWindowFlags, enabled : bool) {
    next :: &g.next_window_data
    if (next.has_flags & ImGuiNextWindowDataFlags_HasWindowFlags) == 0 {
        // Upstream assigns ImGuiChildFlags_None, also 0
        next.window_flags_set = ImGuiWindowFlags_None
        next.window_flags_clear = ImGuiWindowFlags_None
    }
    next.window_flags_set = if enabled { next.window_flags_set | flags } else { next.window_flags_set & ~flags }
    next.window_flags_clear = if !enabled { next.window_flags_clear | flags } else { next.window_flags_clear & ~flags }
    next.has_flags |= ImGuiNextWindowDataFlags_HasWindowFlags
}

/** SetNextWindowChildFlags: child flags the next child window Begun gets set, or cleared, over what it's Begun with. */
set_next_window_child_flags :: fn(g : ptr[mut ImGuiContext], flags : ImGuiChildFlags, enabled : bool) {
    next :: &g.next_window_data
    if (next.has_flags & ImGuiNextWindowDataFlags_HasChildFlags) == 0 {
        next.child_flags_set = ImGuiChildFlags_None
        next.child_flags_clear = ImGuiChildFlags_None
    }
    next.child_flags_set = if enabled { next.child_flags_set | flags } else { next.child_flags_set & ~flags }
    next.child_flags_clear = if !enabled { next.child_flags_clear | flags } else { next.child_flags_clear & ~flags }
    next.has_flags |= ImGuiNextWindowDataFlags_HasChildFlags
}

/*
 * 0-3: borders (ImGuiDir_Left, etc.), 4-7: corners (tl, tr, bl, br). Intentionally not exposed as named flags.
 * Bypass pivot based filtering: a call to SetNextWindowPos() pivot would lock certain directions.
 * Selects the handles available to mouse and keyboard/gamepad resizing.
 */
set_next_window_allow_resize_flags :: fn(g : ptr[mut ImGuiContext], resize_flags : i32) {
    g.next_window_data.has_flags |= ImGuiNextWindowDataFlags_HasAllowResizeFlags
    g.next_window_data.allow_resize_flags_val = resize_flags
}

/** GetWindowDrawList: the current window's draw list, to draw into it directly. */
get_window_draw_list :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImDrawList] {
    window :: get_current_window(g)
    return window.draw_list
}

/** GetWindowDpiScale: the current viewport's DPI scale. */
get_window_dpi_scale :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.current_dpi_scale
}

/** GetWindowViewport: the viewport the current window is in. */
get_window_viewport :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiViewport] {
    current_viewport :: g.current_viewport or_else intrinsics.trap()
    assert(
        current_viewport == current_window_must(g).viewport,
        "ImGui: the current viewport isn't the current window's"
    )
    return cast[ptr[mut ImGuiViewport]](current_viewport)
}

/** GetFont: the current font; null before the first new_frame. */
get_font :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImFont]? {
    return g.font
}

/** GetFontBaked: the current font at the current size; null before the first new_frame. */
get_font_baked :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImFontBaked]? {
    return g.font_baked
}

/*
 * Get current font size (= height in pixels) of current font, with global scale factors applied.
 * - Use style.FontSizeBase to get value before global scale factors.
 * - recap: ImGui::GetFontSize() == style.FontSizeBase * (style.FontScaleMain * style.FontScaleDpi *
 *   other_scaling_factors)
 */
get_font_size :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.font_size
}

/** GetFontTexUvWhitePixel: where a white pixel is in the font atlas, in texture coordinates. */
get_font_tex_uv_white_pixel :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    return g.draw_list_shared_data.tex_uv_white_pixel
}

/** PushFocusScope: a focus scope for the items until pop_focus_scope, by its ID. */
push_focus_scope :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    data := ImGuiFocusScopeData.{}
    data.id = id
    data.window_id = current_window_must(g).id
    array_add(&g.focus_scope_stack, data)
    g.current_focus_scope_id = id
}

/** PopFocusScope: back to the focus scope before the last push_focus_scope. */
pop_focus_scope :: fn(g : ptr[mut ImGuiContext]) {
    in_begin :: g.stack_sizes_in_begin_for_current_window or_else intrinsics.trap()
    if !im_assert_user_error(
        g,
        g.focus_scope_stack.count > cast[usize](in_begin.size_of_focus_scope_stack),
        "Calling PopFocusScope() too many times!"
    ) {
        return void
    }
    _ = runtime.pop(&g.focus_scope_stack)
    g.current_focus_scope_id = if g.focus_scope_stack.count > 0 { runtime.peek(g.focus_scope_stack[..]).id } else { 0 }
}

/** IsInNavFocusRoute: whether the focus scope is the navigation's, or one it's inside. */
is_in_nav_focus_route :: fn(g : ptr[mut ImGuiContext], focus_scope_id : ImGuiID) -> bool {
    if g.nav_focus_scope_id == focus_scope_id {
        return true
    }
    for focus_scope in g.nav_focus_route {
        if focus_scope.id == focus_scope_id {
            return true
        }
    }
    return false
}

/** SetNavFocusScope: the focus scope navigation's in, and the route of scopes from it out, which shortcuts go by. */
set_nav_focus_scope :: fn(g : ptr[mut ImGuiContext], focus_scope_id : ImGuiID) {
    g.nav_focus_scope_id = focus_scope_id
    // Invalidate
    array_reset(&g.nav_focus_route)
    if focus_scope_id == 0 {
        return void
    }
    nav_window :: match g.nav_window {
        case Some(it) => it
        case None => {
            assert(false, "ImGui: set_nav_focus_scope with no navigation window")
            return void
        }
    }

    // Store current path (in reverse order)
    if focus_scope_id == g.current_focus_scope_id {
        // Top of focus stack contains local focus scopes inside current window
        current_window_id :: match g.current_window {
            case Some(it) => it.id
            case None => 0
        }
        for n in 0..<g.focus_scope_stack.count #reverse {
            if g.focus_scope_stack[n].window_id != current_window_id {
                break
            }
            array_add(&g.nav_focus_route, g.focus_scope_stack[n])
        }
    }
    else if focus_scope_id == nav_window.nav_root_focus_scope_id {
        array_add(&g.nav_focus_route, ImGuiFocusScopeData.{id = focus_scope_id, window_id = nav_window.id})
    }
    else {
        return void
    }

    // Then follow on manually set ParentWindowForFocusRoute field (#6798)
    window_or_none := nav_window.parent_window_for_focus_route
    loop {
        window :: match window_or_none {
            case Some(it) => it
            case None => break
        }
        array_add(&g.nav_focus_route, ImGuiFocusScopeData.{id = window.nav_root_focus_scope_id, window_id = window.id})
        window_or_none = window.parent_window_for_focus_route
    }
    // Maximum depth is technically 251 as per calc_routing_score(): 254 - 3
    assert(g.nav_focus_route.count < 100, "ImGui: a focus route over 100 scopes deep")
}

// Focus = move navigation cursor, set scrolling, set focus window.
focus_item :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    imgui_debug_log_focus(g, "FocusItem(0x%{08x}) in window \"%\"\n", g.last_item_data.id, string_of_bytes(window.name))
    // FIXME: Opt-in flags for this?
    if g.drag_drop_active || g.moving_window != null {
        imgui_debug_log_focus(g, "FocusItem() ignored while DragDropActive!\n")
        return void
    }

    move_flags :: ImGuiNavMoveFlags_IsTabbing
        | ImGuiNavMoveFlags_FocusApi
        | ImGuiNavMoveFlags_NoSetNavCursorVisible
        | ImGuiNavMoveFlags_NoSelect
    scroll_flags :: if window.appearing {
        ImGuiScrollFlags_KeepVisibleEdgeX | ImGuiScrollFlags_AlwaysCenterY
    }
    else {
        ImGuiScrollFlags_KeepVisibleEdgeX | ImGuiScrollFlags_KeepVisibleEdgeY
    }
    set_nav_window(g, window)
    nav_move_request_submit(g, ImGuiDir.None, ImGuiDir.Up, move_flags, scroll_flags)
    nav_move_request_resolve_with_last_item(g, &g.nav_move_result_local)
}

/** ActivateItemByID: the item of that ID activated, as if clicked, when it's next submitted. */
activate_item_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    g.nav_next_activate_id = id
    g.nav_next_activate_flags = ImGuiActivateFlags_None
}

/*
 * Note: this will likely be called ActivateItem() once we rework our Focus/Activation system!
 * But ActivateItem() should function without altering scroll/focus?
 */
set_keyboard_focus_here :: fn(g : ptr[mut ImGuiContext], offset : i32 = 0) {
    window :: current_window_must(g)
    // -1 is allowed but not below
    assert(offset >= -1, "ImGui: SetKeyboardFocusHere's offset is -1 or more")
    imgui_debug_log_focus(g, "SetKeyboardFocusHere(%) in window \"%\"\n", offset, string_of_bytes(window.name))

    /*
     * It makes sense in the vast majority of cases to never interrupt a drag and drop.
     * When we refactor this function into ActivateItem() we may want to make this an option.
     * MovingWindow is protected from most user inputs using set_active_id_using_nav_and_keys(), but
     * is also automatically dropped in the event g.active_id is stolen.
     */
    if g.drag_drop_active || g.moving_window != null {
        imgui_debug_log_focus(g, "SetKeyboardFocusHere() ignored while DragDropActive!\n")
        return void
    }

    set_nav_window(g, window)

    move_flags :: ImGuiNavMoveFlags_IsTabbing
        | ImGuiNavMoveFlags_Activate
        | ImGuiNavMoveFlags_FocusApi
        | ImGuiNavMoveFlags_NoSetNavCursorVisible
    scroll_flags :: if window.appearing {
        ImGuiScrollFlags_KeepVisibleEdgeX | ImGuiScrollFlags_AlwaysCenterY
    }
    else {
        ImGuiScrollFlags_KeepVisibleEdgeX | ImGuiScrollFlags_KeepVisibleEdgeY
    }
    // FIXME-NAV: Once we refactor tabbing, add LegacyApi flag to not activate non-inputable.
    nav_move_request_submit(
        g,
        ImGuiDir.None,
        if offset < 0 { ImGuiDir.Up } else { ImGuiDir.Down },
        move_flags,
        scroll_flags
    )
    if offset == -1 {
        nav_move_request_resolve_with_last_item(g, &g.nav_move_result_local)
    }
    else {
        g.nav_tabbing_dir = 1
        g.nav_tabbing_counter = offset + 1
    }
}

/** SetItemDefaultFocus: makes the last item the default focused item of a window appearing. */
set_item_default_focus :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if !window.appearing {
        return void
    }
    if g.nav_window != window.root_window_for_nav
        || (!g.nav_init_request && g.nav_init_result.id == 0)
        || g.nav_layer != window.dc.nav_layer_current {
        return void
    }

    g.nav_init_request = false
    nav_apply_item_to_result(g, &g.nav_init_result)
    nav_update_any_request_flag(g)

    /*
     * Scroll could be done in nav_init_request_apply_result() via an opt-in flag (we however don't want regular init
     * requests to scroll)
     */
    if !rect_contains_rect(&window.clip_rect, g.last_item_data.rect) {
        scroll_to_rect_ex(g, window, g.last_item_data.rect, ImGuiScrollFlags_None)
    }
}

/** SetStateStorage: where the current window's items keep their state; null for the window's own. */
set_state_storage :: fn(g : ptr[mut ImGuiContext], tree #escaping : ptr[mut ImGuiStorage]?) {
    window :: current_window_must(g)
    window.dc.state_storage = tree or_else &window.state_storage
}

/** GetStateStorage: where the current window's items keep their state. */
get_state_storage :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiStorage]? {
    window :: current_window_must(g)
    return window.dc.state_storage
}

/** IsRectVisible: whether a rectangle of that size, at the cursor, isn't clipped away. */
is_rect_visible :: fn(g : ptr[mut ImGuiContext], size : ImVec2) -> bool {
    window :: current_window_must(g)
    return rect_overlaps(window.clip_rect, ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + size})
}

/** IsRectVisible(min, max): whether the rectangle, in screen pixels, isn't clipped away. */
is_rect_visible_vec2 :: fn(g : ptr[mut ImGuiContext], rect_min : ImVec2, rect_max : ImVec2) -> bool {
    window :: current_window_must(g)
    return rect_overlaps(window.clip_rect, ImRect.{rect_min, rect_max})
}
