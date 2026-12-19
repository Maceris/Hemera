package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DRAG AND DROP.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DRAG_AND_DROP_PORTED :: true

// [SECTION] DRAG AND DROP

is_drag_drop_active :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.drag_drop_active
}

clear_drag_drop :: fn(g : ptr[mut ImGuiContext]) {
    if g.drag_drop_active {
        imgui_debug_log_activeid(g, "[dragdrop] ClearDragDrop()\n")
    }
    g.drag_drop_active = false
    payload_clear(&g.drag_drop_payload)
    g.drag_drop_accept_flags_curr = ImGuiDragDropFlags_None
    g.drag_drop_accept_id_curr = 0
    g.drag_drop_accept_id_prev = 0
    g.drag_drop_accept_id_curr_rect_surface = FLT_MAX
    g.drag_drop_accept_frame_count = -1

    runtime.array_free(&g.drag_drop_payload_buf_heap)
    intrinsics.mem_zero(cast[mut rawptr](&g.drag_drop_payload_buf_local), size_of(u8[16]))
}

begin_tooltip_hidden :: fn(g : ptr[mut ImGuiContext]) -> bool {
    ret :: begin(
        g,
        "##Tooltip_Hidden",
        null,
        ImGuiWindowFlags_Tooltip
            | ImGuiWindowFlags_NoInputs
            | ImGuiWindowFlags_NoTitleBar
            | ImGuiWindowFlags_NoMove
            | ImGuiWindowFlags_NoResize
            | ImGuiWindowFlags_NoSavedSettings
            | ImGuiWindowFlags_AlwaysAutoResize
    )
    set_window_hidden_and_skip_items_for_current_frame(current_window_must(g))
    return ret
}

/*
 * When this returns true you need to: a) call SetDragDropPayload() exactly once, b) you may render the payload
 * visual/description, c) call EndDragDropSource()
 * If the item has an identifier:
 * - This assume/require the item to be activated (typically via ButtonBehavior).
 * - Therefore if you want to use this with a mouse button other than left mouse button, it is up to the item itself to
 *   activate with another button.
 * - We then pull and use the mouse button that was used to activate the item and use it to carry on the drag.
 * If the item has no identifier:
 * - Currently always assume left mouse button.
 */
begin_drag_drop_source :: fn(g : ptr[mut ImGuiContext], flags : ImGuiDragDropFlags = ImGuiDragDropFlags_None) -> bool {
    /*
     * FIXME-DRAGDROP: While in the common-most "drag from non-zero active id" case we can tell the mouse button,
     * in both SourceExtern and id==0 cases we may requires something else (explicit flags or some heuristic).
     */
    mouse_button : i32 = cast[i32](ImGuiMouseButton.Left)

    source_drag_active := false
    source_id : ImGuiID = 0
    source_parent_id : ImGuiID = 0
    if (flags & ImGuiDragDropFlags_SourceExtern) == 0 {
        window :: current_window_must(g)
        source_id = g.last_item_data.id
        if source_id != 0 {
            // Common path: items with ID
            if g.active_id != source_id {
                return false
            }
            if g.active_id_mouse_button != -1 {
                mouse_button = cast[i32](g.active_id_mouse_button)
            }
            if !drag_drop_mouse_down(g, mouse_button) || window.skip_items {
                return false
            }
            g.active_id_allow_overlap = false
        }
        else {
            // Uncommon path: items without ID
            if !drag_drop_mouse_down(g, mouse_button) || window.skip_items {
                return false
            }
            if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HoveredRect) == 0
                && (g.active_id == 0 || g.active_id_window != window) {
                return false
            }

            /*
             * If you want to use BeginDragDropSource() on an item with no unique identifier for interaction, such as
             * Text() or Image(), you need to:
             * A) Read the explanation below, B) Use the ImGuiDragDropFlags_SourceAllowNullID flag.
             */
            if (flags & ImGuiDragDropFlags_SourceAllowNullID) == 0 {
                assert(false, "BeginDragDropSource: an item without an ID needs ImGuiDragDropFlags_SourceAllowNullID")
                return false
            }

            /*
             * Magic fallback to handle items with no assigned ID, e.g. Text(), Image()
             * We build a throwaway ID based on current ID stack + relative AABB of items in window.
             * THE IDENTIFIER WON'T SURVIVE ANY REPOSITIONING/RESIZING OF THE WIDGET, so if your widget moves your
             * dragging operation will be canceled.
             * We don't need to maintain/call ClearActiveID() as releasing the button will early out this function and
             * trigger !ActiveIdIsAlive.
             * Rely on keeping other window->LastItemXXX fields intact.
             */
            source_id = window_get_id_from_rectangle(window, g.last_item_data.rect)
            g.last_item_data.id = source_id
            keep_alive_id(g, source_id)
            is_hovered :: item_hoverable(g, g.last_item_data.rect, source_id, g.last_item_data.item_flags)
            if is_hovered && g.io.mouse_clicked[cast[usize](mouse_button)] {
                set_active_id(g, source_id, window)
                focus_window(g, window)
            }
            /*
             * Allow the underlying widget to display/return hovered during the mouse release frame, else we would get
             * a flicker.
             */
            if g.active_id == source_id {
                g.active_id_allow_overlap = is_hovered
            }
        }
        if g.active_id != source_id {
            return false
        }
        source_parent_id = runtime.peek(window.id_stack[..])
        source_drag_active = is_mouse_dragging(g, cast[ImGuiMouseButton](mouse_button))

        // Disable navigation and key inputs while dragging + cancel existing request if any
        set_active_id_using_all_keyboard_keys(g)
    }
    else {
        // When ImGuiDragDropFlags_SourceExtern is set:
        source_id = im_hash_str("#SourceExtern", 0)
        source_drag_active = true
        mouse_button = if g.io.mouse_down[0] { 0 } else { -1 }
        keep_alive_id(g, source_id)
        set_active_id(g, source_id, null)
    }

    // Can't nest BeginDragDropSource() and BeginDragDropTarget()
    assert(!g.drag_drop_within_target, "BeginDragDropSource: within BeginDragDropTarget")
    if !source_drag_active {
        return false
    }

    // Activate drag and drop
    if !g.drag_drop_active {
        assert(source_id != 0, "BeginDragDropSource: no source ID")
        clear_drag_drop(g)
        imgui_debug_log_activeid(
            g,
            "[dragdrop] BeginDragDropSource() DragDropActive = true, source_id = 0x%{08X}%\n",
            source_id,
            if (flags & ImGuiDragDropFlags_SourceExtern) != 0 { " (EXTERN)" } else { "" }
        )
        payload :: &g.drag_drop_payload
        payload.source_id = source_id
        payload.source_parent_id = source_parent_id
        g.drag_drop_active = true
        g.drag_drop_source_flags = flags
        g.drag_drop_mouse_button = mouse_button
        if payload.source_id == g.active_id {
            g.active_id_no_clear_on_focus_loss = true
        }
    }
    g.drag_drop_source_frame_count = g.frame_count
    g.drag_drop_within_source = true

    if (flags & ImGuiDragDropFlags_SourceNoPreviewTooltip) == 0 {
        /*
         * Target can request the Source to not display its tooltip (we use a dedicated flag to make this request
         * explicit)
         * We unfortunately can't just modify the source flags and skip the call to BeginTooltip, as caller may be
         * emitting contents.
         */
        ret : bool
        if g.drag_drop_accept_id_prev != 0
            && (g.drag_drop_accept_flags_prev & ImGuiDragDropFlags_AcceptNoPreviewTooltip) != 0 {
            ret = begin_tooltip_hidden(g)
        }
        else {
            ret = begin_tooltip(g)
        }
        /*
         * FIXME-NEWBEGIN: If this ever becomes false, we need to Begin("##Hidden", NULL,
         * ImGuiWindowFlags_NoSavedSettings) + SetWindowHiddenAndSkipItemsForCurrentFrame().
         */
        assert(ret, "BeginDragDropSource: the preview tooltip didn't begin")
    }

    if (flags & ImGuiDragDropFlags_SourceNoDisableHover) == 0 && (flags & ImGuiDragDropFlags_SourceExtern) == 0 {
        g.last_item_data.status_flags &= ~ImGuiItemStatusFlags_HoveredRect
    }

    return true
}

/** g.IO.MouseDown[mouse_button], for a button of ImGuiMouseButton's numbers. The port's own. */
drag_drop_mouse_down :: fn(g : ptr[mut ImGuiContext], mouse_button : i32) -> bool {
    return mouse_button >= 0 && mouse_button < ImGuiMouseButton_COUNT && g.io.mouse_down[cast[usize](mouse_button)]
}

end_drag_drop_source :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.drag_drop_active, "EndDragDropSource: no drag and drop active")
    assert(g.drag_drop_within_source, "Not after a BeginDragDropSource()?")

    if (g.drag_drop_source_flags & ImGuiDragDropFlags_SourceNoPreviewTooltip) == 0 {
        end_tooltip(g)
    }

    // Discard the drag if have not called SetDragDropPayload()
    if g.drag_drop_payload.data_frame_count == -1 {
        clear_drag_drop(g)
    }
    g.drag_drop_within_source = false
}

/**
 * Use 'cond' to choose to submit payload on drag start or every frame
 *
 * @param type_ The payload's type, at most 32 bytes; types starting with '_' are Dear ImGui's own.
 * @param data The payload's bytes, copied; null with a data_size of 0 for none.
 * @param data_size How many bytes data has.
 * @param cond_in .Always (or .None, the same) copies the payload every call; .Once only on the first.
 * @return Whether a target accepted the payload this frame or the last.
 */
set_drag_drop_payload :: fn(
    g : ptr[mut ImGuiContext],
    type_ : string,
    data : rawptr,
    data_size : usize,
    cond_in : ImGuiCond = .None
) -> bool {
    payload :: &g.drag_drop_payload
    cond := cond_in
    if cond == .None {
        cond = .Always
    }

    assert(type_.count < payload.data_type.count, "Payload type can be at most 32 characters long")
    assert((data != null && data_size > 0) || (data == null && data_size == 0), "SetDragDropPayload: data and size")
    assert(cond == .Always || cond == .Once, "SetDragDropPayload: cond is .Always or .Once")
    // Not called between BeginDragDropSource() and EndDragDropSource()
    assert(payload.source_id != 0, "SetDragDropPayload: not called between BeginDragDropSource and EndDragDropSource")

    if cond == .Always || payload.data_frame_count == -1 {
        // Copy payload
        im_strncpy(payload.data_type, type_, payload.data_type.count)
        runtime.array_resize(&g.drag_drop_payload_buf_heap, 0)
        if data_size > size_of(u8[16]) {
            // Store in heap
            runtime.array_resize(&g.drag_drop_payload_buf_heap, data_size)
            payload.data = cast[rawptr](runtime.resizable(&g.drag_drop_payload_buf_heap).data)
            intrinsics.mem_copy(cast[mut rawptr](payload.data), data, data_size)
        }
        else if data_size > 0 {
            // Store locally
            intrinsics.mem_zero(cast[mut rawptr](&g.drag_drop_payload_buf_local), size_of(u8[16]))
            // The context's own buffer, reached through io.ctx as a pointer kept in it must be (README)
            payload.data = cast[rawptr](&g.io.ctx.drag_drop_payload_buf_local)
            intrinsics.mem_copy(cast[mut rawptr](payload.data), data, data_size)
        }
        else {
            payload.data = null
        }
        payload.data_size = cast[i32](data_size)
    }
    payload.data_frame_count = g.frame_count

    // Return whether the payload has been accepted
    return (g.drag_drop_accept_frame_count == g.frame_count) || (g.drag_drop_accept_frame_count == g.frame_count - 1)
}

begin_drag_drop_target_custom :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    if !g.drag_drop_active {
        return false
    }

    window :: current_window_must(g)
    hovered_window :: g.hovered_window_under_moving_window or_return false
    if window.root_window_dock_tree != hovered_window.root_window_dock_tree {
        return false
    }
    assert(id != 0, "BeginDragDropTargetCustom: an ID of 0")
    if !is_mouse_hovering_rect(g, bb.min, bb.max) || (id == g.drag_drop_payload.source_id) {
        return false
    }
    if window.skip_items {
        return false
    }

    // Can't nest BeginDragDropSource() and BeginDragDropTarget()
    assert(
        !g.drag_drop_within_target && !g.drag_drop_within_source,
        "BeginDragDropTargetCustom: within another drag and drop source or target"
    )
    g.drag_drop_target_rect = bb
    // May want to be overridden by user depending on use case?
    g.drag_drop_target_clip_rect = window.clip_rect
    g.drag_drop_target_id = id
    g.drag_drop_target_full_viewport = 0
    g.drag_drop_within_target = true
    return true
}

/*
 * Typical usage would be:
 * if (!ImGui::IsWindowHovered(ImGuiHoveredFlags_AnyWindow | ImGuiHoveredFlags_AllowWhenBlockedByActiveItem))
 * if (ImGui::BeginDragDropTargetViewport(ImGui::GetMainViewport(), NULL))
 * But we are leaving the hover test to the caller for maximum flexibility.
 */
/**
 * @param p_bb The target's rectangle; null for the viewport's work rectangle.
 */
begin_drag_drop_target_viewport :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewport],
    p_bb : ptr[ImRect]? = null
) -> bool {
    if !g.drag_drop_active {
        return false
    }

    bb :: match p_bb {
        case Some(it) => it^
        case None => viewport_p_get_work_rect(cast[ptr[ImGuiViewportP]](viewport))
    }
    id :: viewport.id
    mouse_viewport :: g.mouse_viewport or_return false
    if cast[rawptr](mouse_viewport) != cast[rawptr](viewport)
        || !is_mouse_hovering_rect(g, bb.min, bb.max, false)
        || (id == g.drag_drop_payload.source_id) {
        return false
    }

    // Can't nest BeginDragDropSource() and BeginDragDropTarget()
    assert(
        !g.drag_drop_within_target && !g.drag_drop_within_source,
        "BeginDragDropTargetViewport: within another drag and drop source or target"
    )
    g.drag_drop_target_rect = bb
    g.drag_drop_target_clip_rect = bb
    g.drag_drop_target_id = id
    g.drag_drop_target_full_viewport = id
    g.drag_drop_within_target = true
    return true
}

/*
 * We don't use BeginDragDropTargetCustom() and duplicate its code because:
 * 1) we use LastItemData's ImGuiItemStatusFlags_HoveredRect which handles items that push a temporarily clip rectangle
 *    in their code. Calling BeginDragDropTargetCustom(LastItemRect) would not handle them.
 * 2) and it's faster. as this code may be very frequently called, we want to early out as fast as we can.
 * Also note how the HoveredWindow test is positioned differently in both functions (in both functions we optimize for
 * the cheapest early out case)
 */
begin_drag_drop_target :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if !g.drag_drop_active {
        return false
    }

    window :: current_window_must(g)
    if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HoveredRect) == 0 {
        return false
    }
    hovered_window :: g.hovered_window_under_moving_window or_return false
    if window.root_window_dock_tree != hovered_window.root_window_dock_tree || window.skip_items {
        return false
    }

    display_rect :: if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HasDisplayRect) != 0 {
        g.last_item_data.display_rect
    }
    else {
        g.last_item_data.rect
    }
    id := g.last_item_data.id
    if id == 0 {
        id = window_get_id_from_rectangle(window, display_rect)
        keep_alive_id(g, id)
    }
    if g.drag_drop_payload.source_id == id {
        return false
    }

    // Can't nest BeginDragDropSource() and BeginDragDropTarget()
    assert(
        !g.drag_drop_within_target && !g.drag_drop_within_source,
        "BeginDragDropTarget: within another drag and drop source or target"
    )
    g.drag_drop_target_rect = display_rect
    g.drag_drop_target_clip_rect = if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HasClipRect) != 0 {
        g.last_item_data.clip_rect
    }
    else {
        window.clip_rect
    }
    g.drag_drop_target_id = id
    g.drag_drop_within_target = true
    return true
}

is_drag_drop_payload_being_accepted :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.drag_drop_active && g.drag_drop_accept_id_prev != 0
}

/**
 * Accept contents of a given type. If ImGuiDragDropFlags_AcceptBeforeDelivery is set you can peek into the payload
 * before the mouse button is released.
 *
 * @param type_ The payload type to accept; null for any.
 * @return The payload, the context's, good until the drag and drop ends; null when it isn't of type_, a smaller target
 *     took it, or it isn't delivered yet (without AcceptBeforeDelivery).
 */
accept_drag_drop_payload :: fn(
    g : ptr[mut ImGuiContext],
    type_ : string?,
    flags_in : ImGuiDragDropFlags = ImGuiDragDropFlags_None
) -> ptr[ImGuiPayload]? {
    payload :: &g.drag_drop_payload
    // Not called between BeginDragDropTarget() and EndDragDropTarget() ?
    assert(g.drag_drop_active, "AcceptDragDropPayload: not between BeginDragDropTarget and EndDragDropTarget?")
    // Forgot to call EndDragDropTarget() ?
    assert(payload.data_frame_count != -1, "AcceptDragDropPayload: forgot to call EndDragDropTarget?")
    match type_ {
        case Some(it) => {
            if !payload_is_data_type(payload, it) {
                return null
            }
        }
        case None => {}
    }

    /*
     * Accept smallest drag target bounding box, this allows us to nest drag targets conveniently without ordering
     * constraints.
     * NB: We currently accept NULL id as target. However, overlapping targets requires a unique ID to function!
     */
    was_accepted_previously :: g.drag_drop_accept_id_prev == g.drag_drop_target_id
    r :: g.drag_drop_target_rect
    r_surface :: rect_get_width(&r) * rect_get_height(&r)
    if r_surface > g.drag_drop_accept_id_curr_rect_surface {
        return null
    }

    flags := flags_in
    g.drag_drop_accept_flags_curr = flags
    g.drag_drop_accept_id_curr = g.drag_drop_target_id
    g.drag_drop_accept_id_curr_rect_surface = r_surface
    // IMGUI_DEBUG_LOG("AcceptDragDropPayload(): %08X: accept\n", g.DragDropTargetId);

    // Render default drop visuals
    payload.preview = was_accepted_previously
    /*
     * Source can also inhibit the preview (useful for external sources that live for 1 frame)
     */
    flags |= g.drag_drop_source_flags & ImGuiDragDropFlags_AcceptNoDrawDefaultRect
    draw_target_rect :: payload.preview && (flags & ImGuiDragDropFlags_AcceptNoDrawDefaultRect) == 0
    if draw_target_rect && g.drag_drop_target_full_viewport != 0 {
        render_drag_drop_target_rect_for_viewport(g, g.drag_drop_target_full_viewport, g.drag_drop_target_rect)
    }
    else if draw_target_rect {
        render_drag_drop_target_rect_for_item(g, r)
    }

    g.drag_drop_accept_frame_count = g.frame_count
    if (g.drag_drop_source_flags & ImGuiDragDropFlags_SourceExtern) != 0 && g.drag_drop_mouse_button == -1 {
        payload.delivery = was_accepted_previously && (g.drag_drop_source_frame_count < g.frame_count)
    }
    else {
        /*
         * For extern drag sources affecting OS window focus, it's easier to just test !IsMouseDown() instead of
         * IsMouseReleased()
         */
        payload.delivery = was_accepted_previously
            && !is_mouse_down(g, cast[ImGuiMouseButton](g.drag_drop_mouse_button))
    }
    if !payload.delivery && (flags & ImGuiDragDropFlags_AcceptBeforeDelivery) == 0 {
        return null
    }

    if payload.delivery {
        imgui_debug_log_activeid(
            g,
            "[dragdrop] AcceptDragDropPayload(): 0x%{08X}: payload delivery\n",
            g.drag_drop_target_id
        )
    }
    return payload
}

// FIXME-STYLE FIXME-DRAGDROP: Settle on a proper default visuals for drop target.
render_drag_drop_target_rect_for_item :: fn(g : ptr[mut ImGuiContext], bb : ImRect) {
    window :: current_window_must(g)
    // Clip THEN expand so we have a way to visualize that target is not entirely visible.
    bb_display := rect_clip_with(bb, g.drag_drop_target_clip_rect)
    rect_expand(&bb_display, g.style.drag_drop_target_padding)
    push_clip_rect :: !rect_contains_rect(&window.clip_rect, bb_display)
    if push_clip_rect {
        draw_list_push_clip_rect_full_screen(window.draw_list)
    }
    render_drag_drop_target_rect_ex(g, window.draw_list, bb_display, g.style.drag_drop_target_rounding)
    if push_clip_rect {
        draw_list_pop_clip_rect(window.draw_list)
    }
}

render_drag_drop_target_rect_for_viewport :: fn(g : ptr[mut ImGuiContext], viewport_id : ImGuiID, bb : ImRect) {
    viewport :: find_viewport_by_id(g, viewport_id) or_else compute[ptr[mut ImGuiViewport]] {
            assert(false, "RenderDragDropTargetRectForViewport: no viewport of that ID")
            intrinsics.trap()
        }
    bb_padded := bb
    rect_expand(&bb_padded, -g.style.drag_drop_target_padding)
    draw_list :: get_foreground_draw_list(g, viewport) or_return void
    render_drag_drop_target_rect_ex(g, draw_list, bb_padded, g.style.drag_drop_target_rounding)
}

render_drag_drop_target_rect_ex :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    bb : ImRect,
    rounding : f32
) {
    draw_list_add_rect_filled(draw_list, bb.min, bb.max, get_color_u32(g, .DragDropTargetBg), rounding, 0)
    draw_list_add_rect(
        draw_list,
        bb.min,
        bb.max,
        get_color_u32(g, .DragDropTarget),
        rounding,
        g.style.drag_drop_target_border_size
    )
}

/**
 * Peek directly into the current payload from anywhere.
 *
 * @return The payload, the context's; null when no drag and drop is active or its source hasn't set one yet.
 */
get_drag_drop_payload :: fn(g : ptr[mut ImGuiContext]) -> ptr[ImGuiPayload]? {
    return if g.drag_drop_active && g.drag_drop_payload.data_frame_count != -1 { &g.drag_drop_payload } else { null }
}

end_drag_drop_target :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.drag_drop_active, "EndDragDropTarget: no drag and drop active")
    assert(g.drag_drop_within_target, "EndDragDropTarget: not after a BeginDragDropTarget()?")
    g.drag_drop_within_target = false

    // Clear drag and drop state payload right after delivery
    if g.drag_drop_payload.delivery {
        clear_drag_drop(g)
    }
}
