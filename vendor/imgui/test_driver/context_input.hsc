package imgui_test_driver

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * The driver's ImGuiTestContext methods for input: the mouse, the keyboard, typing, navigation, and the clipboard a
 * test sees. Each goes through Dear ImGui's IO event queue (io_add_*_event), as a backend would, and runs the frames
 * the event needs to be seen.
 */

// [SECTION] Mouse

/**
 * MouseMove(): move the mouse over an item, or a window, as item_ref_id makes it reachable, and run a frame.
 *
 * An item is first scrolled into view in its window (unless NoScroll), and its window made big enough to show it if
 * scrolling can't. The mouse goes to the item's middle, or an edge the flags ask for (MoveToEdgeL and the rest), and
 * to a window's middle. Its window is focused, which brings it to the front, only if another window covers that
 * point, or a popup of another window tree is focused, which keeps it from being hovered (and not with NoFocusWindow):
 * otherwise the focus stays where it is, so a NoNav overlay the mouse goes to stays open. Then the item has to be the
 * one hovered, or for a window, the window (or a child window in it) the one hovered, unless NoCheckHoveredId; while
 * another item is held (active), nothing else can be, and the check is skipped.
 */
mouse_move :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    _ = mouse_move_item(ctx, item_ref_id(ctx, ref, flags), flags)
}

/** MouseMove(ImGuiID). */
mouse_move_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    _ = mouse_move_item(ctx, id, flags)
}

/**
 * MouseMove(ImGuiID), and whether there was such an item (or window) to move to: what the item actions go on from.
 * A failure is recorded if there's none, unless flags has NoError.
 */
mouse_move_item :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> bool {
    g :: ctx.ui_context
    all_flags :: flags | ctx.op_flags
    /*
     * A window's own ID: Begin reports it as an item, but nothing hovers it as one, so it's moved over as a window
     * (its middle), and checked as one
     */
    is_window :: id != 0 && imgui.find_window_by_id(g, id) != null
    info := if is_window { window_info_id(ctx, id, flags) } else { item_info_id(ctx, id, flags) }
    if info.id == 0 {
        return false
    }
    window :: info.window or_return false
    /*
     * A popup focused in another window tree keeps the target's items from being hovered: focusing the target's
     * window closes it, as clicking there would
     */
    if (all_flags & ImGuiTestOpFlags_NoFocusWindow) == 0 && is_blocked_by_popup(g, window) {
        window_focus_window(ctx, root_window_of(window))
        info = mouse_target_refresh(ctx, info, is_window)
    }
    // A window that just appeared is placed and fitted by its next Begin: read the item where it settles
    if window.appearing {
        yield(ctx)
        info = mouse_target_refresh(ctx, info, is_window)
    }
    if !is_window && (all_flags & ImGuiTestOpFlags_NoScroll) == 0 {
        info = mouse_target_into_view(ctx, info)
    }
    // The item's platform window is the one the mouse goes into, whatever is stacked over it
    mouse_set_viewport(ctx, window)
    pos := mouse_target_pos(info, all_flags)
    scroll := window.scroll
    mouse_move_to_pos(ctx, pos)
    /*
     * The target's window scrolled while the mouse went to it, as a box-select drag that started outside the window
     * scrolls it: go again to where the target is now, into view again if it scrolled out. A target that moved
     * otherwise is left, as a tab or a column a drag reorders moves under the mouse.
     */
    for attempt in 0..<TARGET_MOVED_RETRIES_MAX {
        if window.scroll == scroll {
            break
        }
        info = mouse_target_refresh(ctx, info, is_window)
        if mouse_target_pos(info, all_flags) == pos {
            break
        }
        if !is_window && (all_flags & ImGuiTestOpFlags_NoScroll) == 0 {
            info = mouse_target_into_view(ctx, info)
        }
        pos = mouse_target_pos(info, all_flags)
        scroll = window.scroll
        mouse_move_to_pos(ctx, pos)
    }
    // Covered by another window: bring the target's to the front, and move again, as it may have moved
    if (all_flags & ImGuiTestOpFlags_NoFocusWindow) == 0 && !is_hovering_window(g, root_window_of(window)) {
        window_focus_window(ctx, root_window_of(window))
        info = mouse_target_refresh(ctx, info, is_window)
        pos = mouse_target_pos(info, all_flags)
        mouse_move_to_pos(ctx, pos)
        /*
         * Still covered, as a window focusing doesn't bring to the front (NoBringToFrontOnFocus) is: move each window
         * over the point out of the way, its corner past the point
         */
        for attempt in 0..<COVERING_WINDOWS_MAX {
            if is_hovering_window(g, root_window_of(window)) || g.hovered_window == null {
                break
            }
            match g.hovered_window {
                case Some(covering) => {
                    imgui.set_window_pos_window(g, root_window_of(covering), pos + COVERING_WINDOW_SHIFT, .None)
                }
                case None => {}
            }
            yield(ctx)
            info = mouse_target_refresh(ctx, info, is_window)
            pos = mouse_target_pos(info, all_flags)
            mouse_move_to_pos(ctx, pos)
        }
    }
    /*
     * A frame more: the item was hovered in the frame the mouse arrived in, and what hovering it does (a menu opened
     * while another of its menu set is open, which BeginMenu only opens a frame after closing the other) shows in the
     * next; hovered_id_previous_frame is the item then, too
     */
    yield(ctx)
    if (all_flags & ImGuiTestOpFlags_NoCheckHoveredId) == 0 && (g.active_id == 0 || g.active_id == info.id) {
        if is_window {
            if !is_hovering_window(g, window) {
                report(ctx, "MouseMove: the window isn't hovered", flags)
            }
        }
        else if g.hovered_id != info.id {
            report(ctx, "MouseMove: the item isn't hovered", flags)
        }
    }
    return true
}

/** How many times mouse_move goes again to a target that moved while the mouse went to it, at most. */
TARGET_MOVED_RETRIES_MAX :: 3

/** How many windows covering an item mouse_move moves out of the way, at most. */
COVERING_WINDOWS_MAX :: 4

/** Where mouse_move puts a covering window it moves out of the way: its corner this far past the mouse, in pixels. */
COVERING_WINDOW_SHIFT :: f32.[20, 20]

/** Whether the focused window is a popup in another window tree than a window's, which keeps it from being hovered. */
is_blocked_by_popup :: fn(g : ptr[mut imgui.ImGuiContext], window : ptr[mut imgui.ImGuiWindow]) -> bool {
    focused :: g.nav_window or_return false
    focused_root :: root_window_of(focused)
    return focused_root != root_window_of(window) && (focused_root.flags & imgui.ImGuiWindowFlags_Popup) != 0
}

/** Whether the window hovered is a window, or a child window in it at any depth. */
is_hovering_window :: fn(g : ptr[mut imgui.ImGuiContext], window : ptr[mut imgui.ImGuiWindow]) -> bool {
    hovered :: g.hovered_window or_return false
    return is_window_within(hovered, window)
}

/** A mouse target read again as it is now: the window's, or the item's if it was submitted lately; else unchanged. */
mouse_target_refresh :: fn(
    ctx : ptr[mut ImGuiTestContext],
    info : ImGuiTestItemInfo,
    is_window : bool
) -> ImGuiTestItemInfo {
    if is_window {
        window :: info.window or_return info
        return window_item_info(window)
    }
    return current_item(ctx, info.id) or_else info
}

/**
 * Bring an item into its window's view, as upstream's item actions do before acting: scroll it in (its window, and
 * the windows it's in), and if it's still all clipped, as in a window too small to scroll its main layer, make the
 * window big enough (window_resize) when it can be resized. An item of the menu layer (a menu bar's) doesn't scroll:
 * if nothing of it shows, as in a window narrower than its menu bar, the window is made big enough.
 *
 * @return The item as it is after.
 */
mouse_target_into_view :: fn(ctx : ptr[mut ImGuiTestContext], info_in : ImGuiTestItemInfo) -> ImGuiTestItemInfo {
    g :: ctx.ui_context
    info := mouse_target_tab_into_view(ctx, info_in)
    window :: info.window or_return info
    if info.nav_layer == .Main {
        clip :: window.inner_clip_rect
        rect :: info.rect_full
        inside :: rect.min.x >= clip.min.x
            && rect.min.y >= clip.min.y
            && rect.max.x <= clip.max.x
            && rect.max.y <= clip.max.y
        if inside {
            return info
        }
        _ = imgui.scroll_to_rect_ex(g, window, rect)
        yield(ctx)
        info = current_item(ctx, info.id) or_else info
    }
    if !rect_is_empty(info.rect_clipped) {
        return info
    }
    /*
     * Scrolled as far as it goes, but past the main viewport's bottom or right, as in a window taller than the space
     * under it: teleport its root window up or left so the item is in view, its title bar kept on screen
     */
    viewport :: imgui.get_main_viewport(g)
    view_max :: viewport.pos + viewport.size
    root :: root_window_of(window)
    shift := f32.[0, 0]
    if info.rect_full.max.x > view_max.x {
        shift.x = max(view_max.x - info.rect_full.max.x, viewport.pos.x - root.pos.x)
    }
    if info.rect_full.max.y > view_max.y {
        shift.y = max(view_max.y - info.rect_full.max.y, viewport.pos.y - root.pos.y)
    }
    if shift.x < 0 || shift.y < 0 {
        imgui.set_window_pos_window(g, root, imgui.im_floor_vec2(root.pos + shift), .None)
        yield(ctx)
        info = current_item(ctx, info.id) or_else info
        if !rect_is_empty(info.rect_clipped) {
            return info
        }
    }
    // Nothing of it shows, and scrolling can't help: grow the window, if it's resizable, to show it
    if (window.flags & (imgui.ImGuiWindowFlags_NoResize | imgui.ImGuiWindowFlags_ChildWindow)) != 0 {
        return info
    }
    padding :: imgui.get_style(g).window_padding
    grow : imgui.ImVec2 = f32.[0, 0]
    grow.x = max(0, info.rect_full.max.x + padding.x - window.inner_clip_rect.max.x)
    grow.y = max(0, info.rect_full.max.y + padding.y - window.inner_clip_rect.max.y)
    if grow.x == 0 && grow.y == 0 {
        return info
    }
    window_resize_window(ctx, window, window.size + grow)
    yield(ctx)
    return current_item(ctx, info.id) or_else info
}

/** How many frames mouse_target_tab_into_view waits for a tab bar's scrolling to reach the tab. */
TAB_SCROLL_WAIT_FRAMES :: 120

/**
 * Bring a tab a tab bar scrolled out of view (ImGuiTabBarFlags_FittingPolicyScroll) back into it, as the tab bar does
 * for a tab selected with the keyboard: next_scroll_to_tab_id asks its layout to scroll to it, and the frames its
 * scrolling animation takes are run. An item that isn't a tab, or a tab that shows whole, is left as it is.
 *
 * @return The item as it is after.
 */
mouse_target_tab_into_view :: fn(ctx : ptr[mut ImGuiTestContext], info : ImGuiTestItemInfo) -> ImGuiTestItemInfo {
    g :: ctx.ui_context
    if info.rect_clipped.min.x <= info.rect_full.min.x && info.rect_clipped.max.x >= info.rect_full.max.x {
        return info
    }
    for i in 0..<g.tab_bars.buf.count {
        tab_bar :: &g.tab_bars.buf[i]
        if tab_bar.id == 0 || imgui.tab_bar_find_tab_by_id(tab_bar, info.id) == null {
            continue
        }
        tab_bar.next_scroll_to_tab_id = info.id
        yield(ctx)
        for frame in 0..<TAB_SCROLL_WAIT_FRAMES {
            if tab_bar.scrolling_anim == tab_bar.scrolling_target {
                break
            }
            yield(ctx)
        }
        // A frame for the tab to be submitted where the scroll put it
        yield(ctx)
        return current_item(ctx, info.id) or_else info
    }
    return info
}

/** Whether a rectangle has no area. */
rect_is_empty :: fn(rect : imgui.ImRect) -> bool {
    return rect.max.x <= rect.min.x || rect.max.y <= rect.min.y
}

/**
 * Where mouse_move puts the mouse for a target: the middle of what of it shows (all of it if nothing shows), or the
 * edge the flags ask for, one pixel in.
 */
mouse_target_pos :: fn(info : ImGuiTestItemInfo, flags : ImGuiTestOpFlags) -> imgui.ImVec2 {
    rect := info.rect_clipped
    if rect_is_empty(rect) {
        rect = info.rect_full
    }
    pos := (rect.min + rect.max) * 0.5
    if (flags & ImGuiTestOpFlags_MoveToEdgeL) != 0 {
        pos.x = rect.min.x + 1
    }
    if (flags & ImGuiTestOpFlags_MoveToEdgeR) != 0 {
        pos.x = rect.max.x - 1
    }
    if (flags & ImGuiTestOpFlags_MoveToEdgeU) != 0 {
        pos.y = rect.min.y + 1
    }
    if (flags & ImGuiTestOpFlags_MoveToEdgeD) != 0 {
        pos.y = rect.max.y - 1
    }
    return pos
}

/**
 * How far the mouse goes in a frame, at most, as mouse_move_to_pos moves it, in pixels: 600 pixels a second at
 * FRAME_DELTA_TIME. The suite's timing expectations were written against an engine that moves the mouse at a user's
 * pace: a tab pulled out of its dock node 54 pixels has to undock while the mouse still moves
 * (docking_undock_focus_retention), which 20-pixel steps don't give.
 */
MOUSE_MOVE_STEP : f32 : 10

/**
 * How many frames a mouse_move_to_pos takes, at most, so a move across platform windows far apart doesn't take
 * thousands: one longer than MOUSE_MOVE_STEP times this takes longer steps.
 */
MOUSE_MOVE_FRAMES_MAX :: 300

/**
 * MouseMoveToPos(): move the mouse to a point, in screen pixels, as a user does: along a straight line from where it
 * is, a frame for each step of MOUSE_MOVE_STEP pixels or less (MOUSE_MOVE_FRAMES_MAX frames at most), so each frame
 * sees it move (io.MouseDelta), what it passes over is hovered on the way, and a window dragged moves over several
 * frames. The last frame has it at the point. A mouse that's at the point already is moved a pixel off and back, so a
 * frame still sees it move, which ends a navigation highlight that took the hover from the item under it
 * (NavHighlightItemUnderNav, nav_highlight). A mouse that hasn't been placed yet is placed there at once.
 */
mouse_move_to_pos :: fn(ctx : ptr[mut ImGuiTestContext], pos : imgui.ImVec2) {
    start :: ctx.mouse_pos
    if !imgui.is_mouse_pos_valid(ctx.ui_context, &start) {
        mouse_teleport_to_pos(ctx, pos)
        return void
    }
    delta :: imgui.im_floor_vec2(pos) - imgui.im_floor_vec2(start)
    distance :: intrinsics.square_root(imgui.im_length_sqr(delta))
    if distance == 0 {
        mouse_teleport_to_pos(ctx, pos + f32.[1, 0])
        mouse_teleport_to_pos(ctx, pos)
        return void
    }
    frames :: clamp(cast[i32](imgui.im_ceil(distance / MOUSE_MOVE_STEP)), 1, MOUSE_MOVE_FRAMES_MAX)
    for step in 1..<frames {
        mouse_teleport_to_pos(ctx, start + (pos - start) * (cast[f32](step) / cast[f32](frames)))
    }
    mouse_teleport_to_pos(ctx, pos)
    /*
     * With no button held, a frame more with the mouse at rest there, so the frame before saw it there too: what it
     * passed over last isn't hovered the frame before (hovered_id_previous_frame, is_any_item_hovered). A drag goes
     * on at once, as what it drags reacts to each frame (a tab or a column reordered as it passes)
     */
    if !imgui.is_any_mouse_down(ctx.ui_context) {
        yield(ctx)
    }
}

/** MouseTeleportToPos(): move the mouse to a point at once, and run a frame unless NoYield. */
mouse_teleport_to_pos :: fn(
    ctx : ptr[mut ImGuiTestContext],
    pos : imgui.ImVec2,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    ctx.mouse_pos = pos
    imgui.io_add_mouse_pos_event(&ctx.ui_context.io, pos.x, pos.y)
    mouse_report_viewport(ctx)
    if ((flags | ctx.op_flags) & ImGuiTestOpFlags_NoYield) == 0 {
        yield(ctx)
    }
}

/**
 * Report the viewport the mouse is over (io_add_mouse_viewport_event), with multiple viewports: the one
 * mouse_viewport_id names if its platform window has the mouse's point and takes inputs, else the front-most platform
 * window there, as the OS stacks them (FindHoveredViewportFromPlatformWindowStack), or none. An item mouse_move goes to
 * is thus reached in its own platform window though another one is stacked over that point, as a user reaches it by
 * bringing its window forward, while a drag to a point outside that platform window (docking into a window of another
 * viewport) finds what's there.
 */
mouse_report_viewport :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if (g.io.backend_flags & imgui.ImGuiBackendFlags_HasMouseHoveredViewport) == 0 {
        return void
    }
    if ctx.mouse_viewport_id != 0 {
        match imgui.find_viewport_by_id(g, ctx.mouse_viewport_id) {
            case Some(viewport) => {
                viewport_p :: cast[ptr[mut imgui.ImGuiViewportP]](viewport)
                takes_inputs :: (viewport.flags
                    & (imgui.ImGuiViewportFlags_NoInputs | imgui.ImGuiViewportFlags_IsMinimized))
                    == 0
                inside :: imgui.rect_contains(imgui.viewport_p_get_main_rect(viewport_p), ctx.mouse_pos)
                if takes_inputs && inside && viewport_p.platform_window_created {
                    imgui.io_add_mouse_viewport_event(&g.io, viewport.id)
                    return void
                }
            }
            case None => {}
        }
    }
    match imgui.find_hovered_viewport_from_platform_window_stack(g, ctx.mouse_pos) {
        case Some(viewport) => imgui.io_add_mouse_viewport_event(&g.io, viewport.id)
        case None => imgui.io_add_mouse_viewport_event(&g.io, 0)
    }
}

/**
 * MouseSetViewport(): the viewport the mouse is to be over, a window's, where its platform window has the mouse's
 * point (mouse_report_viewport); reported from the next move.
 */
mouse_set_viewport :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {
    ctx.mouse_viewport_id = window.viewport_id
}

/**
 * MouseSetViewportID(): the viewport the mouse is to be over, by its ID; 0 for the one in front, as the OS stacks them.
 */
mouse_set_viewport_id :: fn(ctx : ptr[mut ImGuiTestContext], viewport_id : imgui.ImGuiID) {
    ctx.mouse_viewport_id = viewport_id
}

/**
 * MouseDown(): press a button where the mouse is, and run a frame. It never makes a double click with a click before.
 * With multiple viewports, the platform window the mouse is over gets the OS focus first, as an OS gives it to a window
 * clicked, unless it's one the OS doesn't focus on a click (ImGuiViewportFlags_NoFocusOnClick, a popup's).
 */
mouse_down :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    g :: ctx.ui_context
    index :: cast[usize](button)
    // As if a while had passed since an earlier click, without running the frames
    if g.time - g.io.mouse_clicked_time[index] < cast[f64](g.io.mouse_double_click_time) {
        g.io.mouse_clicked_time[index] = g.time - cast[f64](g.io.mouse_double_click_time) - 1
    }
    mouse_focus_platform_window(ctx)
    mouse_button_event(ctx, button, true)
    yield(ctx)
}

/**
 * Give the platform window the mouse is over the OS focus, as a click on it does, through Platform_SetWindowFocus: the
 * viewport the last frame found the mouse over (g.mouse_viewport). Nothing without multiple viewports, for a viewport
 * with no platform window or ImGuiViewportFlags_NoFocusOnClick, or one that has the focus.
 */
mouse_focus_platform_window :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if (g.io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) == 0 {
        return void
    }
    set_window_focus :: g.platform_io.platform_set_window_focus or_return void
    viewport :: g.mouse_viewport or_return void
    if !viewport.platform_window_created || (viewport.flags & imgui.ImGuiViewportFlags_NoFocusOnClick) != 0 {
        return void
    }
    if (viewport.flags & imgui.ImGuiViewportFlags_IsFocused) != 0 {
        return void
    }
    set_window_focus(g, cast[ptr[mut imgui.ImGuiViewport]](viewport))
}

/** MouseUp(): let go of a button, and run a frame. */
mouse_up :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    mouse_button_event(ctx, button, false)
    yield(ctx)
}

/** Queue a button's event. */
mouse_button_event :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton, down : bool) {
    g :: ctx.ui_context
    imgui.io_add_mouse_button_event(&g.io, cast[i32](button), down)
}

/** MouseClick(): press and let go of a button where the mouse is, a frame each. */
mouse_click :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    mouse_down(ctx, button)
    mouse_up(ctx, button)
    /*
     * What the click did shows a frame later: a collapse or a scroll it asked for is applied at the next Begin, and
     * the focus a closed popup had goes back at the next NewFrame
     */
    yield(ctx)
}

/** MouseClickMulti(): click count times quickly, so the clicks count as one multi-click. */
mouse_click_multi :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton, count : i32) {
    for n in 0..<count {
        if n == 0 {
            mouse_down(ctx, button)
        }
        else {
            mouse_button_event(ctx, button, true)
            yield(ctx)
        }
        mouse_up(ctx, button)
    }
}

/** MouseDoubleClick(): two clicks, quickly. */
mouse_double_click :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    mouse_click_multi(ctx, button, 2)
}

/**
 * MouseDragWithDelta(): press the left button where the mouse is, move by delta, hold it there a frame, and let go.
 * The held frame lays out what the drag's last move did (a column's new width) while the button is still down, so
 * what's done on release sees it: a table scrolls a resized column into view on release, with the scrollbar the wider
 * column brought.
 */
mouse_drag_with_delta :: fn(ctx : ptr[mut ImGuiTestContext], delta : imgui.ImVec2) {
    start :: ctx.mouse_pos
    mouse_down(ctx)
    mouse_move_to_pos(ctx, start + delta)
    yield(ctx)
    mouse_up(ctx)
}

/** MouseLiftDragThreshold(): move the mouse just past the drag threshold, so a press becomes a drag. */
mouse_lift_drag_threshold :: fn(ctx : ptr[mut ImGuiTestContext]) {
    threshold :: ctx.ui_context.io.mouse_drag_threshold
    mouse_move_to_pos(ctx, ctx.mouse_pos + f32.[threshold + 1, 0])
}

/**
 * MouseWheel(): turn the wheel by delta, in steps (X horizontal, Y vertical, positive up and left), and run a frame.
 */
mouse_wheel :: fn(ctx : ptr[mut ImGuiTestContext], delta : imgui.ImVec2) {
    imgui.io_add_mouse_wheel_event(&ctx.ui_context.io, delta.x, delta.y)
    yield(ctx)
}

/** MouseWheelX(). */
mouse_wheel_x :: fn(ctx : ptr[mut ImGuiTestContext], dx : f32) {
    mouse_wheel(ctx, f32.[dx, 0])
}

/** MouseWheelY(). */
mouse_wheel_y :: fn(ctx : ptr[mut ImGuiTestContext], dy : f32) {
    mouse_wheel(ctx, f32.[0, dy])
}

// [SECTION] The void

/** How far past a window's rectangle the mouse still counts as over it: its resize borders. */
VOID_WINDOW_MARGIN : f32 : 8

/**
 * A point of the display no visible window is over, scanning from the lower right corner; the corner itself if every
 * point is covered.
 */
find_void_pos :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    g :: ctx.ui_context
    size :: g.io.display_size
    step : f32 : 20
    y := size.y - 2
    loop {
        x := size.x - 2
        loop {
            pos :: f32.[x, y]
            if !is_over_window(g, pos) {
                return pos
            }
            x -= step
        }
        while x > 0
        y -= step
    }
    while y > 0
    report(ctx, "MouseMoveToVoid: every point of the display is over a window", ImGuiTestOpFlags_None)
    return size - f32.[2, 2]
}

/** FindExistingVoidPosOnViewport(): a point of the display no window covers, as mouse_move_to_void finds one. */
find_existing_void_pos_on_viewport :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    return find_void_pos(ctx)
}

/** Whether a point is over a visible window, or near enough to resize it. */
is_over_window :: fn(g : ptr[mut imgui.ImGuiContext], pos : imgui.ImVec2) -> bool {
    for window in g.windows {
        if !window.was_active || window.hidden {
            continue
        }
        if pos.x >= window.pos.x - VOID_WINDOW_MARGIN
            && pos.y >= window.pos.y - VOID_WINDOW_MARGIN
            && pos.x < window.pos.x + window.size.x + VOID_WINDOW_MARGIN
            && pos.y < window.pos.y + window.size.y + VOID_WINDOW_MARGIN {
            return true
        }
    }
    return false
}

/** MouseMoveToVoid(): move the mouse where no window is, and run a frame; checks no window is hovered. */
mouse_move_to_void :: fn(ctx : ptr[mut ImGuiTestContext]) {
    mouse_move_to_pos(ctx, find_void_pos(ctx))
    if ctx.ui_context.hovered_window != null {
        report(ctx, "MouseMoveToVoid: a window is hovered", ImGuiTestOpFlags_None)
    }
}

/** MouseClickOnVoid(): move the mouse where no window is and click count times there. */
mouse_click_on_void :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left, count : i32 = 1) {
    mouse_move_to_void(ctx)
    for n in 0..<count {
        mouse_click(ctx, button)
    }
}

/** GetMainMonitorWorkPos(): where the main viewport's work area starts. */
get_main_monitor_work_pos :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    return imgui.get_main_viewport(ctx.ui_context).work_pos
}

/** GetMainMonitorWorkSize(): the main viewport's work area's size. */
get_main_monitor_work_size :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    return imgui.get_main_viewport(ctx.ui_context).work_size
}

// [SECTION] Platform windows

/*
 * What the viewport tests ask of the platform: an OS moving, focusing or closing a platform window. Through the
 * platform backend's callbacks, so the mock viewports of driver_viewports.hsc see it as the OS's doing; without
 * multiple viewports (DRIVER_MOCK_VIEWPORTS) each records a failure.
 */

/**
 * End the open frame, as yield does (render, then the platform windows updated), without starting the next: what the
 * OS does to a platform window comes between frames, after UpdatePlatformWindows has cleared the viewports' request
 * flags (ClearRequestFlags) and before the NewFrame that reads them.
 */
end_frame_for_platform_event :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if ctx.frame_open {
        imgui.render(ctx.ui_context)
        viewports_mock_after_render(ctx.ui_context)
        ctx.frame_open = false
    }
}

/**
 * ViewportPlatform_SetWindowPos(): move a viewport's platform window as the OS would, through
 * Platform_SetWindowPos, and flag the move (PlatformRequestMove) for the next frame to pick up; between frames
 * (end_frame_for_platform_event), then runs a frame.
 *
 * @param viewport The viewport, with a platform window (the main viewport's too).
 * @param pos Its new top left, in desktop coordinates.
 */
viewport_platform_set_window_pos :: fn(
    ctx : ptr[mut ImGuiTestContext],
    viewport : ptr[mut imgui.ImGuiViewportP],
    pos : imgui.ImVec2
) {
    if !DRIVER_MOCK_VIEWPORTS {
        report(ctx, "ViewportPlatform_SetWindowPos: multiple viewports aren't ported", ImGuiTestOpFlags_None)
        return void
    }
    end_frame_for_platform_event(ctx)
    match ctx.ui_context.platform_io.platform_set_window_pos {
        case Some(set_window_pos) => set_window_pos(ctx.ui_context, cast[ptr[mut imgui.ImGuiViewport]](viewport), pos)
        case None => {
            report(
                ctx,
                "ViewportPlatform_SetWindowPos: the backend has no Platform_SetWindowPos",
                ImGuiTestOpFlags_None
            )
            return void
        }
    }
    viewport.platform_request_move = true
    yield(ctx)
}

/**
 * ViewportPlatform_SetWindowFocus(): focus a viewport's platform window as the OS would (a click on it, or alt-tab),
 * through Platform_SetWindowFocus, between frames; runs a frame, which sees the focus change.
 *
 * @param viewport The viewport, with a platform window; one that has focus already changes nothing.
 */
viewport_platform_set_window_focus :: fn(ctx : ptr[mut ImGuiTestContext], viewport : ptr[mut imgui.ImGuiViewportP]) {
    if !DRIVER_MOCK_VIEWPORTS {
        report(ctx, "ViewportPlatform_SetWindowFocus: multiple viewports aren't ported", ImGuiTestOpFlags_None)
        return void
    }
    end_frame_for_platform_event(ctx)
    match ctx.ui_context.platform_io.platform_set_window_focus {
        case Some(set_window_focus) => set_window_focus(ctx.ui_context, cast[ptr[mut imgui.ImGuiViewport]](viewport))
        case None => {
            report(
                ctx,
                "ViewportPlatform_SetWindowFocus: the backend has no Platform_SetWindowFocus",
                ImGuiTestOpFlags_None
            )
            return void
        }
    }
    yield(ctx)
}

/**
 * ViewportPlatform_CloseWindow(): close a viewport's platform window as the OS would (its decoration's close button),
 * flagging PlatformRequestClose between frames; runs two frames, the one that sees the request and the one the
 * windows close in.
 *
 * @param viewport The viewport, with a platform window.
 */
viewport_platform_close_window :: fn(ctx : ptr[mut ImGuiTestContext], viewport : ptr[mut imgui.ImGuiViewportP]) {
    if !DRIVER_MOCK_VIEWPORTS {
        report(ctx, "ViewportPlatform_CloseWindow: multiple viewports aren't ported", ImGuiTestOpFlags_None)
        return void
    }
    end_frame_for_platform_event(ctx)
    viewport.platform_request_close = true
    yield(ctx, 2)
}

/**
 * MouseClickOnVoid(button, viewport): click where no window is, over a viewport, its platform window given the focus
 * first through Platform_SetWindowFocus, as an OS gives it to a window clicked, and the mouse reported over it
 * (mouse_set_viewport_id). The point is found as mouse_click_on_void finds one, over the display's area.
 *
 * @param viewport The viewport to click over, with a platform window.
 */
mouse_click_on_void_viewport :: fn(
    ctx : ptr[mut ImGuiTestContext],
    button : imgui.ImGuiMouseButton,
    viewport : ptr[mut imgui.ImGuiViewportP]
) {
    match ctx.ui_context.platform_io.platform_set_window_focus {
        case Some(set_window_focus) => set_window_focus(ctx.ui_context, cast[ptr[mut imgui.ImGuiViewport]](viewport))
        case None => {}
    }
    mouse_set_viewport_id(ctx, viewport.id)
    mouse_click_on_void(ctx, button)
}

// [SECTION] Keyboard

/** KeyDown(): press a key or chord, its modifiers first, as a backend would, and run a frame. */
key_down :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord) {
    key_chord_events(ctx, key_chord, true)
    yield(ctx)
}

/**
 * KeyUp(): let go of a key or chord, its modifiers last, and run a frame; one more when a nav move was forwarded,
 * when the key just activated an item, whose keys (an InputText's shortcuts) only apply from the frame after, or when
 * navigation has an init result waiting (a menu Alt or a hover opened, a window the key focused), which the next
 * frame's NavUpdate makes the nav ID, or when the nav ID just moved (a key's action asked for the focus, as a
 * deletion focusing the next item does), which a multi-select scope applies to its selection in the next frame's
 * BeginMultiSelect.
 */
key_up :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord) {
    key_chord_events(ctx, key_chord, false)
    yield(ctx)
    nav_settle_forwarded_move(ctx)
    g :: ctx.ui_context
    if g.active_id_is_just_activated || g.nav_init_result.id != 0 || g.nav_just_moved_to_id != 0 {
        yield(ctx)
    }
}

/** KeyPress(): press and let go of a key or chord, count times, a frame for each. */
key_press :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, count : i32 = 1) {
    for repeat in 0..<count {
        key_down(ctx, key_chord)
        key_up(ctx, key_chord)
    }
}

/** KeyHold(): press a key or chord, hold it for seconds, a frame at a time, and let go. */
key_hold :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, seconds : f32) {
    key_down(ctx, key_chord)
    sleep_no_skip(ctx, seconds, ctx.frame_delta_time)
    key_up(ctx, key_chord)
}

/**
 * KeySetEx(): press or let go of a key or chord, then run frames for seconds, the first of which sees the event: no
 * frame more, so the time a key is held is as precise as the frames allow (what upstream's tests use it for). With
 * seconds 0 or less, one frame.
 */
key_set_ex :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, down : bool, seconds : f32) {
    key_chord_events(ctx, key_chord, down)
    if seconds > 0 {
        sleep_no_skip(ctx, seconds, ctx.frame_delta_time)
    }
    else {
        yield(ctx)
    }
}

/** The key of a single key, as a chord: KeyPress(ImGuiKey_Enter) is key_press(ctx, key(.Enter)). */
key :: fn(k : imgui.ImGuiKey) -> imgui.ImGuiKeyChord {
    return cast[imgui.ImGuiKeyChord](cast[u32](k))
}

/**
 * Queue a chord's events: its modifiers, as both the modifier and its left key, then its key; the reverse to let go.
 */
key_chord_events :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, down : bool) {
    io :: &ctx.ui_context.io
    k :: cast[imgui.ImGuiKey](cast[u32](key_chord & ~imgui.ImGuiMod_Mask_))
    /*
     * A modifier's own key goes with its modifier, as a backend sends both (LeftAlt is ImGuiMod_Alt too); a modifier
     * given alone goes with its left key, below
     */
    mods :: (key_chord & imgui.ImGuiMod_Mask_) | modifier_of_key(k)
    is_mod_key :: modifier_of_key(k) != 0
    if !down && k != .None && !is_mod_key {
        imgui.io_add_key_event(io, k, false)
    }
    if (mods & imgui.ImGuiMod_Ctrl) != 0 {
        imgui.io_add_key_event(io, .ReservedForModCtrl, down)
        imgui.io_add_key_event(
            io,
            if is_mod_key && modifier_of_key(k) == imgui.ImGuiMod_Ctrl { k } else { .LeftCtrl },
            down
        )
    }
    if (mods & imgui.ImGuiMod_Shift) != 0 {
        imgui.io_add_key_event(io, .ReservedForModShift, down)
        imgui.io_add_key_event(
            io,
            if is_mod_key && modifier_of_key(k) == imgui.ImGuiMod_Shift { k } else { .LeftShift },
            down
        )
    }
    if (mods & imgui.ImGuiMod_Alt) != 0 {
        imgui.io_add_key_event(io, .ReservedForModAlt, down)
        imgui.io_add_key_event(
            io,
            if is_mod_key && modifier_of_key(k) == imgui.ImGuiMod_Alt { k } else { .LeftAlt },
            down
        )
    }
    if (mods & imgui.ImGuiMod_Super) != 0 {
        imgui.io_add_key_event(io, .ReservedForModSuper, down)
        imgui.io_add_key_event(
            io,
            if is_mod_key && modifier_of_key(k) == imgui.ImGuiMod_Super { k } else { .LeftSuper },
            down
        )
    }
    if down && k != .None && !is_mod_key {
        imgui.io_add_key_event(io, k, true)
    }
}

/** The modifier a modifier key is (ImGuiMod_Alt for LeftAlt and RightAlt); 0 for any other key. */
modifier_of_key :: fn(k : imgui.ImGuiKey) -> imgui.ImGuiKeyChord {
    match k {
        case .LeftCtrl, .RightCtrl => return imgui.ImGuiMod_Ctrl
        case .LeftShift, .RightShift => return imgui.ImGuiMod_Shift
        case .LeftAlt, .RightAlt => return imgui.ImGuiMod_Alt
        case .LeftSuper, .RightSuper => return imgui.ImGuiMod_Super
        case _ => return 0
    }
}

/** SetInputMode(): act on items with the mouse, or with navigation (keyboard or gamepad). */
set_input_mode :: fn(ctx : ptr[mut ImGuiTestContext], input_mode : imgui.ImGuiInputSource) {
    g :: ctx.ui_context
    ctx.input_mode = input_mode
    if input_mode == .Mouse {
        imgui.io_add_mouse_pos_event(&g.io, ctx.mouse_pos.x, ctx.mouse_pos.y)
        g.nav_cursor_visible = false
    }
    else {
        if input_mode == .Gamepad {
            g.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableGamepad
            g.io.backend_flags |= imgui.ImGuiBackendFlags_HasGamepad
        }
        g.nav_input_source = input_mode
        g.nav_cursor_visible = true
    }
    yield(ctx)
}

// [SECTION] Typing

/** KeyChars(): type text, as a backend sends characters, and run a frame. */
key_chars :: fn(ctx : ptr[mut ImGuiTestContext], chars : string) {
    imgui.io_add_input_characters_utf8(&ctx.ui_context.io, chars)
    yield(ctx)
}

/** KeyCharsAppend(): go to the end of the text being edited, and type there. */
key_chars_append :: fn(ctx : ptr[mut ImGuiTestContext], chars : string) {
    key_press(ctx, key(.End))
    key_chars(ctx, chars)
}

/** KeyCharsAppendEnter(): append, then press Enter. */
key_chars_append_enter :: fn(ctx : ptr[mut ImGuiTestContext], chars : string) {
    key_chars_append(ctx, chars)
    key_press(ctx, key(.Enter))
}

/** KeyCharsReplace(): select all the text being edited, delete it, and type chars in its place. */
key_chars_replace :: fn(ctx : ptr[mut ImGuiTestContext], chars : string) {
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    key_press(ctx, key(.Delete))
    if chars.count > 0 {
        key_chars(ctx, chars)
    }
}

/** KeyCharsReplaceEnter(): replace, then press Enter. */
key_chars_replace_enter :: fn(ctx : ptr[mut ImGuiTestContext], chars : string) {
    key_chars_replace(ctx, chars)
    key_press(ctx, key(.Enter))
}

/**
 * ItemInput(): activate an item for text input with a Ctrl+click: a slider or a drag turns into a text field, and a
 * text field takes it as a click.
 */
item_input :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_input_id(ctx, get_id(ctx, ref), flags)
}

/** ItemInput(ImGuiID). */
item_input_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    g :: ctx.ui_context
    info :: item_info_id(ctx, id, flags)
    if info.id == 0 {
        return void
    }
    /*
     * A text field, a drag and a slider all report ImGuiItemStatusFlags_Inputable (InputTextEx, DragScalar and
     * SliderScalar do, upstream too), so the flag can't pick a plain click for the text field; a Ctrl+click is a
     * click to a text field and turns a drag or a slider into one, where a plain click wouldn't.
     */
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    item_click_id(ctx, id, .Left, flags)
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    if g.active_id != id && g.active_id == 0 {
        report(ctx, "ItemInput: the item isn't active after activating it", flags)
    }
}

/** ItemInputValue(int): activate an item for text input, type a value in place of its text, and press Enter. */
item_input_value :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, value : i32) {
    storage : u8[32]
    text := text_buffer.make(storage)
    text_buffer.append_format(&text, "%", value)
    item_input_value_str(ctx, ref, text_buffer.as_string(&text))
}

/** ItemInputValue(float). */
item_input_value_float :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, value : f32) {
    storage : u8[64]
    text := text_buffer.make(storage)
    text_buffer.append_format(&text, "%", value)
    item_input_value_str(ctx, ref, text_buffer.as_string(&text))
}

/** ItemInputValue(const char*). */
item_input_value_str :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, value : string) {
    item_input(ctx, ref)
    key_chars_replace_enter(ctx, value)
}

// [SECTION] Navigation

/** NavMoveTo(): make an item the navigation's current one, its window focused, and run a frame. */
nav_move_to :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    nav_move_to_id(ctx, get_id(ctx, ref))
}

/**
 * NavMoveTo(ImGuiID): the item brought into view as the item actions bring it (mouse_target_into_view), its window
 * focused, and the item made the navigation's current one in its layer, with its rectangle as the one the next move
 * starts from (set_focus_id takes the rectangle only from the last item submitted, which outside a frame it isn't).
 */
nav_move_to_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    g :: ctx.ui_context
    info := item_info_id(ctx, id)
    if info.window == null {
        return void
    }
    info = mouse_target_into_view(ctx, info)
    window :: info.window or_return void
    imgui.focus_window(g, window)
    imgui.set_focus_id(g, id, window)
    layer :: cast[usize](info.nav_layer)
    g.nav_layer = info.nav_layer
    window.nav_last_ids[layer] = id
    window.nav_rect_rel[layer] = imgui.window_rect_abs_to_rel(window, info.rect_full)
    /*
     * As a keyboard move there would: the cursor shows, and the item is highlighted as under it, so Space and Enter
     * act on it (NavUpdate needs the cursor visible), as nav_highlight checks
     */
    imgui.set_nav_cursor_visible_after_move(g)
    yield(ctx)
    if g.nav_id != id {
        report(ctx, "NavMoveTo: the item isn't the navigation's current one", ImGuiTestOpFlags_None)
    }
}

/** Move navigation to an item and activate it, as nav_key_activate does. */
nav_activate_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    nav_move_to_id(ctx, id)
    nav_key_activate(ctx)
}

/** ItemNavActivate(): move the navigation cursor to an item and activate it, as nav_key_activate does. */
item_nav_activate :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    nav_activate_id(ctx, get_id(ctx, ref))
}

/*
 * Navigation's own actions, NavActivate() and NavInput() on the item navigation is on, go through the IO event queue
 * as the other input methods do, with the keys Dear ImGui's navigation reads (NavUpdate): Space activates and Enter
 * asks for text input from the keyboard; the gamepad's activate button does both, held past
 * NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY for the second.
 */

/**
 * How long the gamepad's activate button is held for NavInput(), in seconds: past Dear ImGui's
 * NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY (0.20), by a frame.
 */
NAV_INPUT_GAMEPAD_HOLD : f32 : 0.20 + FRAME_DELTA_TIME

/**
 * NavActivate(): activate the item navigation is on, as pressing the activate key does: Space, or the gamepad's
 * activate button (by io.config_nav_swap_gamepad_buttons) when the input mode is the gamepad. A frame for the press
 * and one for the release.
 */
nav_key_activate :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if ctx.input_mode == .Gamepad {
        key_press(ctx, key(imgui.imgui_key_nav_gamepad_activate(ctx.ui_context)))
    }
    else {
        key_press(ctx, key(.Space))
    }
}

/**
 * NavInput(): ask the item navigation is on for text input, as navigation does (ImGuiActivateFlags_PreferInput): Enter
 * from the keyboard, or with the gamepad, the activate button held past NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY. A text
 * field turns active for editing; a button is pressed.
 */
nav_key_input :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if ctx.input_mode == .Gamepad {
        key_hold(ctx, key(imgui.imgui_key_nav_gamepad_activate(ctx.ui_context)), NAV_INPUT_GAMEPAD_HOLD)
    }
    else {
        key_press(ctx, key(.Enter))
    }
}

/**
 * Give a move request navigation forwarded to the next frame the frame it lands in: a move that found nothing in a
 * window that wraps or loops (NavMoveRequestTryWrapping, menus) is scored again from the window's other side the frame
 * after, and its result applied the frame after that, a frame later than an ordinary move. key_up calls it, so one
 * key_press moves across a wrap as it does elsewhere. No frame runs when no forwarded request is in flight.
 */
nav_settle_forwarded_move :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if g.nav_move_submitted && (g.nav_move_flags & imgui.ImGuiNavMoveFlags_Forwarded) != 0 {
        yield(ctx)
    }
}

// [SECTION] Clipboard

/*
 * The clipboard a test sees, as upstream's engine gives each test: empty at the start, in memory, never the user's.
 * make_ui_context installs these as the context's platform clipboard handlers.
 */

/** The test clipboard's text, g.clipboard_handler_data's bytes: "" until it's set, and good until it's next set. */
test_clipboard_get_text :: fn(g : ptr[mut imgui.ImGuiContext]) -> string {
    return string_of_bytes(g.clipboard_handler_data[0..<g.clipboard_handler_data.count])
}

/** Set the test clipboard's text: a copy of text, any length, kept in g.clipboard_handler_data. */
test_clipboard_set_text :: fn(g : ptr[mut imgui.ImGuiContext], text : string) {
    runtime.array_reset(&g.clipboard_handler_data)
    for c in string_bytes(text) {
        runtime.array_add(&g.clipboard_handler_data, c)
    }
}
