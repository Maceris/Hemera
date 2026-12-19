package imgui_test_suite

import runtime from "base:runtime"
import math from "std:math"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * The driver's ImGuiTestContext methods that act on windows and items: finding them, clicking, dragging, opening and
 * checking them, menus, combos and popups, reading a widget's value, scrolling, and stand-ins for docking. An item
 * action given a reference as a string first makes the item reachable (item_ref_id): it opens the closed tree nodes on
 * the item's path, and scrolls the item into view, before acting.
 */

// [SECTION] Windows

/**
 * GetWindowByRef(): the window a reference names, a child window's path as window_info takes it; null if there's none
 * (no failure is recorded). "" is the current reference.
 */
get_window_by_ref :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiWindow]? {
    return window_info(ctx, ref, ImGuiTestOpFlags_NoError).window
}

/** GetWindowByRef(ImGuiID): the window an ID names, as window_info_id finds it; null if there's none. */
get_window_by_ref_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> ptr[mut imgui.ImGuiWindow]? {
    return window_info_id(ctx, id, ImGuiTestOpFlags_NoError).window
}

/**
 * WindowInfo(): a window by reference, a child window as well: "Parent/Child" names the child window Parent's
 * BeginChild("Child") makes (or BeginChild(GetID("Child"))), whose own ID isn't the path's, and "Parent/Child/Sub" the
 * one Child's BeginChild("Sub") makes. A segment may be an ID pushed between them ("Parent/Folder/Child"), and a
 * trailing "/" changes nothing.
 *
 * @param ref The window's reference; "" for the current reference's window.
 * @param flags NoError: don't record a failure when there's no such window.
 * @return The window as an item (window_item_info); all zeros, its id 0 and window null, if there's none.
 */
window_info :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    return window_info_id(ctx, get_id_seed(ctx, ref, ctx.ref_id, flags, true), flags)
}

/**
 * WindowInfo(ImGuiID): a window by its ID, or a child window by the ID BeginChild gave it in its parent.
 *
 * @param flags NoError: don't record a failure when there's no such window.
 * @return As window_info's; an ID that's an item's, not a window's, finds none.
 */
window_info_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    g :: ctx.ui_context
    found := imgui.find_window_by_id(g, id)
    if found == null {
        found = find_child_window(g, id)
    }
    match found {
        case Some(window) => return window_item_info(window)
        case None => {
            report(ctx, "no window has that reference", flags)
            return ImGuiTestItemInfo.{}
        }
    }
}

/** A window as an item: its ID, and its rectangle, in screen pixels, clipped to nothing. */
window_item_info :: fn(window : ptr[mut imgui.ImGuiWindow]) -> ImGuiTestItemInfo {
    rect :: imgui.ImRect.{min = window.pos, max = window.pos + window.size}
    return ImGuiTestItemInfo.{id = window.id, window = window, rect_full = rect, rect_clipped = rect}
}

/** The window a reference names, recording a failure if there's none (null then). */
require_window :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiWindow]? {
    return window_info(ctx, ref).window
}

/** GetWindowTitlebarPoint(): a point on a window's title bar, past its collapse button; (0, 0) if there's none. */
get_window_titlebar_point :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> imgui.ImVec2 {
    window :: require_window(ctx, ref) or_return f32.[0, 0]
    return window_titlebar_point(window)
}

/** GetWindowTitlebarPoint(ImGuiID). */
get_window_titlebar_point_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> imgui.ImVec2 {
    window :: window_info_id(ctx, id).window or_return f32.[0, 0]
    return window_titlebar_point(window)
}

/** A point on a window's title bar, in screen pixels: past its collapse button, and on it however narrow it is. */
window_titlebar_point :: fn(window : ptr[mut imgui.ImGuiWindow]) -> imgui.ImVec2 {
    height :: window.title_bar_height
    x :: min(height * 2, max(window.size.x * 0.5, window.size.x - height * 0.5))
    return window.pos + f32.[x, height * 0.5]
}

/** WindowFocus(): focus a window, as clicking it would, and run a frame. */
window_focus :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: require_window(ctx, ref) or_return void
    window_focus_window(ctx, window)
}

/** WindowFocus(ImGuiID). */
window_focus_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    window :: window_info_id(ctx, id).window or_return void
    window_focus_window(ctx, window)
}

/** WindowFocus(ImGuiWindow*). */
window_focus_window :: fn(ctx : ptr[mut ImGuiTestContext], window #escaping : ptr[mut imgui.ImGuiWindow]) {
    imgui.focus_window(ctx.ui_context, window)
    yield(ctx)
}

/**
 * WindowCollapse(): collapse or uncollapse a window with its title bar's button, checking it took. "" with no
 * reference set names no window, and does nothing, recording no failure, as upstream's tests expect (window_pos_pivot).
 */
window_collapse :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, collapsed : bool) {
    if ref.count == 0 && ctx.ref_id == 0 {
        return void
    }
    window :: require_window(ctx, ref) or_return void
    window_collapse_window(ctx, window, collapsed)
}

/** WindowCollapse(ImGuiID). */
window_collapse_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, collapsed : bool) {
    window :: window_info_id(ctx, id).window or_return void
    window_collapse_window(ctx, window, collapsed)
}

/** WindowCollapse(ImGuiWindow*). */
window_collapse_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow], collapsed : bool) {
    if window.collapsed == collapsed {
        return void
    }
    flags :: ctx.op_flags
    ctx.op_flags |= ImGuiTestOpFlags_NoAutoUncollapse
    item_click_id(ctx, imgui.im_hash_str("#COLLAPSE", window.id))
    ctx.op_flags = flags
    _ = testing.expect_eq(&ctx.t, window.collapsed, collapsed, "WindowCollapse: the window is collapsed as asked")
}

/** WindowClose(): click a window's close button. */
window_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: require_window(ctx, ref) or_return void
    item_click_id(ctx, imgui.im_hash_str("#CLOSE", window.id))
}

/**
 * WindowResize(): resize a window as a user would, with its resize grips and borders.
 *
 * @param ref The window; a child window's path as window_info takes it.
 * @param size The size wanted, in pixels. Each axis: above 0, that size, dragged to (a size below the window's least,
 *     or past its constraints, is clamped by them, as a user's drag is); 0, the size it has; below 0 (-1), fitted to
 *     the contents, by double-clicking the border of that axis, or the lower right grip for both. (0, 0) fits both, as
 *     (-1, -1) does. The lower right grip is used if the window has one, its right and bottom borders otherwise; a
 *     failure is recorded if it has neither.
 */
window_resize :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, size : imgui.ImVec2) {
    window :: require_window(ctx, ref) or_return void
    window_resize_window(ctx, window, size)
}

/** WindowResize(ImGuiID). */
window_resize_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, size : imgui.ImVec2) {
    window :: window_info_id(ctx, id).window or_return void
    window_resize_window(ctx, window, size)
}

/** The resize handles' numbers, as get_window_resize_handle_id takes them: borders 0 to 3, corners 4 to 7. */
RESIZE_BORDER_RIGHT :: 1
RESIZE_BORDER_DOWN :: 3
RESIZE_CORNER_BOTTOM_RIGHT :: 7

/** WindowResize(ImGuiWindow*): window_resize, on a window. */
window_resize_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow], size : imgui.ImVec2) {
    fit_both :: size.x == 0 && size.y == 0
    fit_x :: fit_both || size.x < 0
    fit_y :: fit_both || size.y < 0
    grip :: imgui.get_window_resize_handle_id(window, RESIZE_CORNER_BOTTOM_RIGHT)
    border_x :: imgui.get_window_resize_handle_id(window, RESIZE_BORDER_RIGHT)
    border_y :: imgui.get_window_resize_handle_id(window, RESIZE_BORDER_DOWN)
    // The window's handles are items, submitted by its Begin: wait for it to have been
    has_grip :: item_info_id(ctx, grip, ImGuiTestOpFlags_NoError).id != 0
    has_border_x :: item_exists_id(ctx, border_x)
    has_border_y :: item_exists_id(ctx, border_y)
    if !has_grip && !has_border_x && !has_border_y {
        report(ctx, "WindowResize: the window has no resize grip or border", ImGuiTestOpFlags_None)
        return void
    }

    // Fitting, by double-clicking
    if fit_x && fit_y && has_grip {
        item_double_click_id(ctx, grip)
    }
    else {
        if fit_x && has_border_x {
            item_double_click_id(ctx, border_x)
        }
        if fit_y && has_border_y {
            item_double_click_id(ctx, border_y)
        }
    }

    // Sizing, by dragging
    target := window.size
    if !fit_x && size.x > 0 {
        target.x = size.x
    }
    if !fit_y && size.y > 0 {
        target.y = size.y
    }
    if target == window.size {
        return void
    }
    if has_grip {
        window_resize_drag(ctx, grip, target - window.size)
        return void
    }
    if target.x != window.size.x && has_border_x {
        window_resize_drag(ctx, border_x, f32.[target.x - window.size.x, 0])
    }
    if target.y != window.size.y && has_border_y {
        window_resize_drag(ctx, border_y, f32.[0, target.y - window.size.y])
    }
}

/**
 * Drag a resize handle by delta, in pixels: to it (its window focused first if needed), press, move, let go. A handle
 * whose middle is off the main viewport (on any side) can't be hovered, and a click there would land on no window and
 * take the focus away: its window is given the size at once instead, as a teleport, keeping its focus and position.
 */
window_resize_drag :: fn(ctx : ptr[mut ImGuiTestContext], handle_id : imgui.ImGuiID, delta : imgui.ImVec2) {
    g :: ctx.ui_context
    handle :: item_info_id(ctx, handle_id, ImGuiTestOpFlags_NoError)
    match handle.window {
        case Some(window) => {
            viewport :: imgui.get_main_viewport(g) or_return void
            middle :: (handle.rect_full.min + handle.rect_full.max) * 0.5
            viewport_rect :: imgui.ImRect.{min = viewport.pos, max = viewport.pos + viewport.size}
            if !imgui.rect_contains(viewport_rect, middle) {
                imgui.set_window_size_window(g, window, window.size + delta, .None)
                yield(ctx)
                return void
            }
        }
        case None => {}
    }
    if !mouse_move_item(ctx, handle_id) {
        return void
    }
    mouse_down(ctx)
    mouse_move_to_pos(ctx, ctx.mouse_pos + delta)
    mouse_up(ctx)
}

/**
 * WindowMove(): move a window by dragging it, so that its point at pivot (0 to 1 on each axis, of its size) lands on
 * pos, in screen pixels; checks it got there, unless a modal popup blocks it (is_blocked_by_modal), as the suite
 * expects. A window with a title bar is dragged by it, one without by its padding.
 */
window_move :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    pos : imgui.ImVec2,
    pivot : imgui.ImVec2 = f32.[0, 0],
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    window :: window_info(ctx, ref, flags).window or_return void
    window_move_window(ctx, window, pos, pivot, flags)
}

/** WindowMove(ImGuiID). */
window_move_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    pos : imgui.ImVec2,
    pivot : imgui.ImVec2 = f32.[0, 0],
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    window :: window_info_id(ctx, id, flags).window or_return void
    window_move_window(ctx, window, pos, pivot, flags)
}

/** WindowMove(ImGuiWindow*): window_move, on a window. */
window_move_window :: fn(
    ctx : ptr[mut ImGuiTestContext],
    window #escaping : ptr[mut imgui.ImGuiWindow],
    pos : imgui.ImVec2,
    pivot : imgui.ImVec2,
    flags : ImGuiTestOpFlags
) {
    g :: ctx.ui_context
    target :: imgui.im_trunc_vec2(pos - window.size * pivot)
    if window.pos == target {
        return void
    }
    if ((flags | ctx.op_flags) & ImGuiTestOpFlags_NoFocusWindow) == 0 {
        window_focus_window(ctx, window)
    }
    grab := window.pos + imgui.get_style(g).window_padding * 0.5
    if (window.flags & imgui.ImGuiWindowFlags_NoTitleBar) == 0 {
        grab = window_titlebar_point(window)
    }
    /*
     * Moving a window isn't docking it: Shift is held through the drag (unless io.config_docking_with_shift has Shift
     * dock), so a title bar let go over another window's doesn't dock into it
     */
    hold_shift :: !g.io.config_docking_with_shift
    if hold_shift {
        key_down(ctx, imgui.ImGuiMod_Shift)
    }
    mouse_move_to_pos(ctx, grab)
    mouse_down(ctx)
    mouse_move_to_pos(ctx, grab + target - window.pos)
    mouse_up(ctx)
    if hold_shift {
        key_up(ctx, imgui.ImGuiMod_Shift)
    }
    // A modal over the window keeps it from being dragged, as it would a user's drag: that isn't the driver failing
    if window.pos != target && !is_blocked_by_modal(g, window) {
        report(ctx, "WindowMove: the window isn't where it was moved to", flags)
    }
}

/**
 * Whether a modal popup that's open and visible keeps a window from being interacted with: the window isn't in the
 * modal's begin stack (the modal itself, or a window begun inside it).
 */
is_blocked_by_modal :: fn(g : ptr[mut imgui.ImGuiContext], window : ptr[mut imgui.ImGuiWindow]) -> bool {
    modal :: imgui.get_top_most_and_visible_popup_modal(g) or_return false
    return !imgui.is_window_within_begin_stack_of(window, modal)
}

// [SECTION] Items

/**
 * ItemInfo(): what the hooks recorded about an item, waiting up to ITEM_WAIT_FRAMES frames for it to be submitted. It
 * doesn't open the tree nodes on the item's path, as the item actions do: item_info_open_full_path does.
 *
 * @param flags NoError: don't record a failure when there's no such item.
 * @return The item; all zeros, its id 0, if there's none.
 */
item_info :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    return item_info_id(ctx, get_id(ctx, ref, flags), flags)
}

/** ItemInfo(ImGuiID). */
item_info_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    if id != 0 {
        for attempt in 0..=ITEM_WAIT_FRAMES {
            match current_item(ctx, id) {
                case Some(info) => return info
                case None => {}
            }
            if attempt < ITEM_WAIT_FRAMES {
                yield(ctx)
            }
        }
    }
    report(ctx, "ItemInfo: no item has that reference", flags)
    return ImGuiTestItemInfo.{}
}

/** The item with an ID, if it was submitted this frame or the last; null otherwise, without waiting. */
current_item :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> ImGuiTestItemInfo? {
    info :: engine_find_item(ctx.engine, id) or_return null
    if info.timestamp_main >= 0 && info.timestamp_main >= ctx.ui_context.frame_count - 1 {
        return info^
    }
    return null
}

/**
 * ItemInfoOpenFullPath(): open each closed openable item a path goes through ("A/B/C" opens A and A/B), then
 * ItemInfo.
 */
item_info_open_full_path :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    _ = open_path_items(ctx, ref)
    return item_info(ctx, ref, flags)
}

/**
 * Open the closed openable items (tree nodes, collapsing headers) a reference's path goes through, outermost first,
 * each by clicking it: "A/B/C" opens A, then A/B. A prefix with a wildcard is resolved as get_id resolves one; a prefix
 * that ends in the wildcard, or names no item, is passed over. Records no failure.
 *
 * @return Whether it opened any.
 */
open_path_items :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    bytes :: string_bytes(ref)
    // Each "/" that isn't escaped as "\/", and isn't one of a leading "//"
    first : usize = if strings.starts_with(ref, "//") { 2 } else { 0 }
    opened := false
    for i in first..<bytes.count {
        if bytes[i] != 0x2F || (i > 0 && bytes[i - 1] == 0x5C) {
            continue
        }
        prefix :: strings.slice(ref, 0, i)
        if strings.ends_with(prefix, "**") || strings.ends_with(prefix, "$FOCUSED") {
            continue
        }
        id :: get_id(ctx, prefix, ImGuiTestOpFlags_NoError)
        match current_item(ctx, id) {
            case Some(info) => {
                if (info.status_flags & imgui.ImGuiItemStatusFlags_Openable) != 0
                    && (info.status_flags & imgui.ImGuiItemStatusFlags_Opened) == 0 {
                    item_set_opened_id(ctx, id, true, ImGuiTestOpFlags_NoError)
                    opened = true
                }
            }
            case None => {}
        }
    }
    return opened
}

/**
 * The ID of the item an item action's reference names, made reachable as upstream's item actions make it: if no item
 * with it was submitted lately, the closed tree nodes on its path are opened (open_path_items) and it's resolved again.
 *
 * @param flags NoError: don't record a failure when a wildcard in it matches nothing.
 * @return The ID; 0 for a wildcard that matches nothing. The item may still not exist: the action's item_info_id
 *     waits for it, and reports it.
 */
item_ref_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> imgui.ImGuiID {
    id := get_id(ctx, ref, ImGuiTestOpFlags_NoError)
    if id != 0 && item_exists_id(ctx, id) {
        return id
    }
    if open_path_items(ctx, ref) || id == 0 {
        id = get_id(ctx, ref, flags)
    }
    return id
}

/** ItemExists(): whether an item was submitted this frame or the last, without waiting for it or opening its path. */
item_exists :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    return item_exists_id(ctx, get_id(ctx, ref, ImGuiTestOpFlags_NoError))
}

/** ItemExists(ImGuiID). */
item_exists_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> bool {
    return current_item(ctx, id) != null
}

/** ItemClick(): move the mouse to an item (mouse_move) and click a button, a press and a release. */
item_click :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    button : imgui.ImGuiMouseButton = .Left,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_click_id(ctx, item_ref_id(ctx, ref, flags), button, flags)
}

/** ItemClick(ImGuiID). */
item_click_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    button : imgui.ImGuiMouseButton = .Left,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    if !mouse_move_item(ctx, id, flags) {
        return void
    }
    mouse_click(ctx, button)
}

/** ItemDoubleClick(): move the mouse to an item and double-click the left button. */
item_double_click :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_double_click_id(ctx, item_ref_id(ctx, ref, flags), flags)
}

/** ItemDoubleClick(ImGuiID). */
item_double_click_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    if !mouse_move_item(ctx, id, flags) {
        return void
    }
    mouse_double_click(ctx)
}

/** ItemHold(): press an item with the left button and hold it for seconds, then let go. */
item_hold :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, seconds : f32) {
    if !mouse_move_item(ctx, item_ref_id(ctx, ref)) {
        return void
    }
    mouse_down(ctx)
    sleep(ctx, seconds)
    mouse_up(ctx)
}

/**
 * ItemHoldForFrames(): press an item with the left button, hold it for a number of frames, then let go.
 *
 * @param ref The item's reference, made reachable as item_click makes it.
 * @param frames How many frames the button is held past the one that sees the press; 0 or less holds it for that one.
 */
item_hold_for_frames :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, frames : i32) {
    if !mouse_move_item(ctx, item_ref_id(ctx, ref)) {
        return void
    }
    mouse_down(ctx)
    if frames > 0 {
        yield(ctx, frames)
    }
    mouse_up(ctx)
}

/** ItemDragWithDelta(): press an item with the left button, drag it by delta, in pixels, and let go. */
item_drag_with_delta :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, delta : imgui.ImVec2) {
    item_drag_with_delta_id(ctx, item_ref_id(ctx, ref), delta)
}

/** ItemDragWithDelta(ImGuiID). */
item_drag_with_delta_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, delta : imgui.ImVec2) {
    if !mouse_move_item(ctx, id) {
        return void
    }
    mouse_drag_with_delta(ctx, delta)
}

/**
 * ItemDragAndDrop(): press one item with a button, drag it past the drag threshold and over another, and let go
 * there. The target's window isn't focused, and the target isn't checked to be hovered, as a drag covers it.
 */
item_drag_and_drop :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref_src : string,
    ref_dst : string,
    button : imgui.ImGuiMouseButton = .Left
) {
    src_id :: item_ref_id(ctx, ref_src)
    item_drag_and_drop_id(ctx, src_id, item_ref_id(ctx, ref_dst), button)
}

/** ItemDragAndDrop(ImGuiID, ImGuiID). */
item_drag_and_drop_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src_id : imgui.ImGuiID,
    dst_id : imgui.ImGuiID,
    button : imgui.ImGuiMouseButton = .Left
) {
    if !item_drag_onto(ctx, src_id, dst_id, button) {
        return void
    }
    mouse_up(ctx, button)
}

/**
 * How long item_drag_over_and_hold holds the mouse over its target, in seconds: past upstream's
 * DRAGDROP_HOLD_TO_OPEN_TIMER (0.70), so a tree node or tab under it opens.
 */
DRAG_HOLD_SECONDS : f32 : 1.0

/** ItemDragOverAndHold(): drag one item over another, and hold it there DRAG_HOLD_SECONDS before letting go. */
item_drag_over_and_hold :: fn(ctx : ptr[mut ImGuiTestContext], ref_src : string, ref_dst : string) {
    src_id :: item_ref_id(ctx, ref_src)
    if !item_drag_onto(ctx, src_id, item_ref_id(ctx, ref_dst), .Left) {
        return void
    }
    sleep_no_skip(ctx, DRAG_HOLD_SECONDS, ctx.frame_delta_time)
    mouse_up(ctx, .Left)
}

/**
 * Press a button over one item, drag past the threshold and move over another, the button still down.
 *
 * @return Whether both were there; if the target isn't, the button is let go.
 */
item_drag_onto :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src_id : imgui.ImGuiID,
    dst_id : imgui.ImGuiID,
    button : imgui.ImGuiMouseButton
) -> bool {
    if !mouse_move_item(ctx, src_id) {
        return false
    }
    mouse_down(ctx, button)
    mouse_lift_drag_threshold(ctx)
    // While something is dragged, the target isn't the hovered item, and its window mustn't be brought to the front
    flags :: ImGuiTestOpFlags_NoCheckHoveredId | ImGuiTestOpFlags_NoFocusWindow
    if !mouse_move_item(ctx, dst_id, flags) {
        mouse_up(ctx, button)
        return false
    }
    return true
}

/** ItemOpen(): open a tree node, collapsing header or menu by clicking it, if it isn't open; checks it took. */
item_open :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_opened_id(ctx, item_ref_id(ctx, ref, flags), true, flags)
}

/** ItemOpen(ImGuiID). */
item_open_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_set_opened_id(ctx, id, true, flags)
}

/** ItemClose(): close one, if it's open. */
item_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_opened_id(ctx, item_ref_id(ctx, ref, flags), false, flags)
}

/** ItemClose(ImGuiID). */
item_close_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_set_opened_id(ctx, id, false, flags)
}

/**
 * Open or close an openable item by clicking it, if it isn't already, and check it took (a failure recorded unless
 * flags has NoError).
 */
item_set_opened_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, opened : bool, flags : ImGuiTestOpFlags) {
    info :: item_info_id(ctx, id, flags)
    if info.id == 0 {
        return void
    }
    if ((info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0) == opened {
        return void
    }
    item_click_id(ctx, info.id, .Left, flags)
    after :: item_info_id(ctx, info.id, flags)
    if ((after.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0) != opened {
        report(ctx, "ItemOpen/ItemClose: the item isn't as asked after clicking it", flags)
    }
}

/** ItemIsOpened(): whether a tree node, collapsing header or menu is open; false if there's no such item. */
item_is_opened :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    info :: item_info(ctx, ref)
    return (info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0
}

/** ItemCheck(): check a checkable item (a checkbox, a menu item with a check) by clicking it, if it isn't checked. */
item_check :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_checked_id(ctx, item_ref_id(ctx, ref, flags), true, flags)
}

/** ItemUncheck(): uncheck one, if it's checked. */
item_uncheck :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_checked_id(ctx, item_ref_id(ctx, ref, flags), false, flags)
}

/** ItemIsChecked(): whether a checkable item is checked; records a failure if it isn't checkable. */
item_is_checked :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    info :: item_info(ctx, ref)
    if (info.status_flags & imgui.ImGuiItemStatusFlags_Checkable) == 0 {
        report(ctx, "ItemIsChecked: the item isn't checkable", ImGuiTestOpFlags_None)
    }
    return (info.status_flags & imgui.ImGuiItemStatusFlags_Checked) != 0
}

/**
 * Check or uncheck a checkable item by clicking it, if it isn't already, and check it took (a failure recorded unless
 * flags has NoError). A menu item that closes its menu when clicked leaves nothing to check: an item not submitted in
 * the frame after the click isn't checked.
 */
item_set_checked_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    checked : bool,
    flags : ImGuiTestOpFlags
) {
    info :: item_info_id(ctx, id, flags)
    if info.id == 0 {
        return void
    }
    if (info.status_flags & imgui.ImGuiItemStatusFlags_Checkable) == 0 {
        report(ctx, "ItemCheck/ItemUncheck: the item isn't checkable", flags)
        return void
    }
    if ((info.status_flags & imgui.ImGuiItemStatusFlags_Checked) != 0) == checked {
        return void
    }
    item_click_id(ctx, id, .Left, flags)
    /*
     * Only an item submitted in this frame says how it is now: a menu item whose click closed its menu was last
     * submitted in the click's frame, with the state it had before
     */
    after :: current_item(ctx, id) or_return void
    if after.timestamp_main != ctx.ui_context.frame_count {
        return void
    }
    if ((after.status_flags & imgui.ImGuiItemStatusFlags_Checked) != 0) != checked {
        report(ctx, "ItemCheck/ItemUncheck: the item isn't as asked after clicking it", flags)
    }
}

// [SECTION] Acting on all items

/** ImGuiTestAction: what item_action_all does to each item. */
ImGuiTestAction :: enum #backed_by(u32) {
    Unknown,
    /** Move the mouse over it. */
    Hover,
    Click,
    DoubleClick,
    /** Check a checkable item, if it isn't checked. */
    Check,
    /** Uncheck a checkable item, if it's checked. */
    Uncheck,
    /** Open an openable item (a tree node, a collapsing header, a menu), if it's closed. */
    Open,
    /** Close an openable item, if it's open. */
    Close,
    /** Activate it for text input. */
    Input,
    /** Activate it with navigation. */
    NavActivate,
}

/** ImGuiTestActionFilter: which items item_action_all acts on. */
ImGuiTestActionFilter :: struct {
    /** The deepest level below the parent it goes, 1 for the parent's own items; -1 for no limit. */
    max_depth : i32 = -1,
    /** How many times it gathers and acts again, for items acting reveals; -1 for until nothing's left to do. */
    max_passes : i32 = -1,
    /** At each depth (index 0 for depth 1), how many items it acts on at most; empty for no limit. */
    max_item_count_per_depth : i32[],
    /** Status flags an item must all have, ImGuiItemStatusFlags_None for none. */
    require_all_status_flags : imgui.ImGuiItemStatusFlags,
}

/** What gather_items looks for, which its hook reaches through io.user_data while it runs. */
GatherTask :: struct {
    parent_id : imgui.ImGuiID,
    /** The deepest level below the parent to take, 1 for the parent's own items; -1 for no limit. */
    depth : i32,
    /** What it found, copied to gather_items' out once it's done. */
    found : ImGuiTestItemInfo[..],
    previous_user_data : rawptr,
}

/**
 * GatherItems(): every item below a parent (a window, or an ID pushed in one) that's submitted over a frame, depth
 * levels down at most (-1 for no limit; a child window counts as a level), appended to out once each.
 */
gather_items :: fn(
    ctx : ptr[mut ImGuiTestContext],
    out : ptr[mut ImGuiTestItemInfo[..]],
    parent : string,
    depth : i32 = -1
) {
    gather_items_id(ctx, out, get_id(ctx, parent), depth)
}

/** GatherItems(ImGuiID). */
gather_items_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    out : ptr[mut ImGuiTestItemInfo[..]],
    parent_id : imgui.ImGuiID,
    depth : i32 = -1
) {
    g :: ctx.ui_context
    task :: new(GatherTask)
    task^ = GatherTask.{parent_id = parent_id, depth = depth, previous_user_data = g.io.user_data}
    /*
     * The hook gets only the context: the task goes through io.user_data, which the suite's tests leave alone, for
     * the frame it takes.
     */
    g.io.user_data = task
    g.test_engine_hooks.item_add = hook_gather_item_add
    // The frame open now has its items submitted already: gather over the next whole one
    yield(ctx)
    g.test_engine_hooks.item_add = hook_item_add
    g.io.user_data = task.previous_user_data
    for item in task.found {
        runtime.array_add(out, item)
    }
    runtime.array_free(&task.found)
    free(task)
}

/** The item hook while gathering: hook_item_add's record, and the item kept if it's below the task's parent. */
hook_gather_item_add :: fn(
    g : ptr[mut imgui.ImGuiContext],
    id : imgui.ImGuiID,
    bb : imgui.ImRect,
    item_data : ptr[imgui.ImGuiLastItemData]?
) {
    hook_item_add(g, id, bb, item_data)
    task :: cast[ptr[mut GatherTask]](g.io.user_data)
    window :: g.current_window or_return void
    level :: gather_depth(window, task.parent_id)
    if level <= 0 || (task.depth >= 0 && level > task.depth) {
        return void
    }
    for item in task.found {
        if item.id == id {
            return void
        }
    }
    info :: engine_find_item(engine_of(g), id) or_return void
    runtime.array_add(&task.found, info^)
}

/**
 * How many levels below parent_id an item added now in window is: 1 if parent_id is the top of the window's ID stack,
 * one more for each ID pushed since, and one more for each child window between; 0 if it isn't below it.
 */
gather_depth :: fn(window : ptr[mut imgui.ImGuiWindow], parent_id : imgui.ImGuiID) -> i32 {
    count :: window.id_stack.count
    for i in 0..<count {
        // From the top of the stack down
        at :: count - 1 - i
        if window.id_stack[at] == parent_id {
            return cast[i32](i) + 1
        }
    }
    if window.id == parent_id {
        return 1
    }
    if (window.flags & imgui.ImGuiWindowFlags_ChildWindow) != 0 {
        parent_window :: window.parent_window or_return 0
        above :: gather_depth_root(parent_window, parent_id)
        if above > 0 {
            return above + cast[i32](count)
        }
    }
    return 0
}

/** gather_depth for an item at the root of a window's ID stack, its window's own ID. */
gather_depth_root :: fn(window : ptr[mut imgui.ImGuiWindow], parent_id : imgui.ImGuiID) -> i32 {
    if window.id == parent_id {
        return 1
    }
    if (window.flags & imgui.ImGuiWindowFlags_ChildWindow) != 0 {
        parent_window :: window.parent_window or_return 0
        above :: gather_depth_root(parent_window, parent_id)
        if above > 0 {
            return above + 1
        }
    }
    return 0
}

/** LogItemList(): each item of a list, at debug level. */
log_item_list :: fn(ctx : ptr[mut ImGuiTestContext], items : ptr[ImGuiTestItemInfo[..]]) {
    for item in items^ {
        info := item
        log_debug(ctx, "- 0x%{08X} '%'", info.id, test_item_info_debug_label(&info))
    }
}

/** ItemOpenAll(): open every openable item below a parent, passes times (-1: until none is left closed). */
item_open_all :: fn(ctx : ptr[mut ImGuiTestContext], ref_parent : string, depth : i32 = -1, passes : i32 = -1) {
    filter := ImGuiTestActionFilter.{max_depth = depth, max_passes = passes}
    item_action_all(ctx, .Open, ref_parent, &filter)
}

/** ItemCloseAll(): close every open item below a parent. */
item_close_all :: fn(ctx : ptr[mut ImGuiTestContext], ref_parent : string, depth : i32 = -1, passes : i32 = -1) {
    filter := ImGuiTestActionFilter.{max_depth = depth, max_passes = passes}
    item_action_all(ctx, .Close, ref_parent, &filter)
}

/** ItemOpenAll(ImGuiID). */
item_open_all_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    parent_id : imgui.ImGuiID,
    depth : i32 = -1,
    passes : i32 = -1
) {
    filter := ImGuiTestActionFilter.{max_depth = depth, max_passes = passes}
    item_action_all_id(ctx, .Open, parent_id, &filter)
}

/** ItemCloseAll(ImGuiID). */
item_close_all_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    parent_id : imgui.ImGuiID,
    depth : i32 = -1,
    passes : i32 = -1
) {
    filter := ImGuiTestActionFilter.{max_depth = depth, max_passes = passes}
    item_action_all_id(ctx, .Close, parent_id, &filter)
}

/**
 * ItemActionAll(): do an action to every item below a parent the filter lets through, gathering them again after
 * each pass, for what acting revealed, until a pass does nothing or max_passes is reached.
 *
 * @return How many actions it did.
 */
item_action_all :: fn(
    ctx : ptr[mut ImGuiTestContext],
    action : ImGuiTestAction,
    ref_parent : string,
    filter : ptr[ImGuiTestActionFilter]? = null
) -> i32 {
    return item_action_all_id(ctx, action, get_id(ctx, ref_parent), filter)
}

/** ItemActionAll(ImGuiID). */
item_action_all_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    action : ImGuiTestAction,
    parent_id : imgui.ImGuiID,
    filter_in : ptr[ImGuiTestActionFilter]? = null
) -> i32 {
    filter := ImGuiTestActionFilter.{}
    match filter_in {
        case Some(f) => filter = f^
        case None => {}
    }
    actioned : i32 = 0
    pass : i32 = 0
    loop {
        items : ImGuiTestItemInfo[..]
        gather_items_id(ctx, &items, parent_id, filter.max_depth)
        done_in_pass : i32 = 0
        for item in items {
            if (item.status_flags & filter.require_all_status_flags) != filter.require_all_status_flags {
                continue
            }
            if item_act(ctx, action, item) {
                done_in_pass += 1
            }
        }
        runtime.array_free(&items)
        actioned += done_in_pass
        pass += 1
        if done_in_pass == 0 || (filter.max_passes >= 0 && pass >= filter.max_passes) {
            break
        }
    }
    while true
    return actioned
}

/**
 * ItemAction(): do an action to one item, as item_action_all does to each it gathers: move the mouse over it (Hover,
 * which mouse_move does with the flags given), click it, open or close it, check or uncheck it, activate it for text
 * input or with navigation. An action that doesn't apply (opening an item that's open) does nothing.
 *
 * @param ctx The test's context.
 * @param action What to do.
 * @param ref The item.
 * @param flags The options of the actions it goes through (NoFocusWindow keeps a popup over the item open).
 */
item_action :: fn(
    ctx : ptr[mut ImGuiTestContext],
    action : ImGuiTestAction,
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    id :: item_ref_id(ctx, ref, flags)
    match action {
        case .Hover => mouse_move_id(ctx, id, flags)
        case .Click => item_click_id(ctx, id, .Left, flags)
        case _ => {
            info :: item_info_id(ctx, id, flags)
            if info.id != 0 {
                _ = item_act(ctx, action, info)
            }
        }
    }
}

/** Do an action to one item, if it applies to it: whether it did. */
item_act :: fn(ctx : ptr[mut ImGuiTestContext], action : ImGuiTestAction, item : ImGuiTestItemInfo) -> bool {
    flags :: item.status_flags
    openable :: (flags & imgui.ImGuiItemStatusFlags_Openable) != 0
    opened :: (flags & imgui.ImGuiItemStatusFlags_Opened) != 0
    checkable :: (flags & imgui.ImGuiItemStatusFlags_Checkable) != 0
    checked :: (flags & imgui.ImGuiItemStatusFlags_Checked) != 0
    match action {
        case .Hover => mouse_move_id(ctx, item.id)
        case .Click => item_click_id(ctx, item.id)
        case .DoubleClick => item_double_click_id(ctx, item.id)
        case .Open => {
            if !openable || opened {
                return false
            }
            item_click_id(ctx, item.id)
        }
        case .Close => {
            if !openable || !opened {
                return false
            }
            item_click_id(ctx, item.id)
        }
        case .Check => {
            if !checkable || checked {
                return false
            }
            item_set_checked_id(ctx, item.id, true, ImGuiTestOpFlags_None)
        }
        case .Uncheck => {
            if !checkable || !checked {
                return false
            }
            item_set_checked_id(ctx, item.id, false, ImGuiTestOpFlags_None)
        }
        case .Input => item_input_id(ctx, item.id)
        case .NavActivate => nav_activate_id(ctx, item.id)
        case .Unknown => return false
    }
    return true
}

// [SECTION] Menus, combos, popups and tabs

/** MenuClick(): click each menu of a path in turn, "Menu/Submenu/Item", the last the item clicked. */
menu_click :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    menu_action(ctx, .Click, ref)
}

/** MenuCheck(): open each menu of a path in turn, "Menu/Item", and check its last item. */
menu_check :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    menu_action(ctx, .Check, ref)
}

/** MenuUncheck(): open each menu of a path in turn and uncheck its last item. */
menu_uncheck :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    menu_action(ctx, .Uncheck, ref)
}

/**
 * MenuAction(): open each menu of a path in turn, "Menu/Submenu/Item", and do action to the last item: click, check
 * or uncheck it, hover it, or open it.
 *
 * The path's first menu is found from the reference as any item is, or from nothing ("//") or the focused window
 * ("//$FOCUSED/"). Leading segments that name a window ("##MainMenuBar/Menu") only take the lookup into that window.
 * In a window with a menu bar, a first menu that isn't the window's own item is looked up in the bar, under the
 * "##MenuBar" ID BeginMenuBar pushes, so "Menu/Item" is written for a window's menu bar. Each later item is in the
 * popup window its menu opened (BeginPopupMenuEx's "###Menu_00" and on, by depth), found through the open popup stack,
 * whichever window is focused: a sub-menu opened by hovering takes the focus, and clicking a menu gives it back to the
 * window the menu is in.
 *
 * A menu on the path that's open already is entered by hovering it, as clicking it again would close it; once a popup
 * of the path is open, nothing is focused on the way (focusing the window under an open menu closes the menu).
 */
menu_action :: fn(ctx : ptr[mut ImGuiTestContext], action : ImGuiTestAction, ref : string) {
    g :: ctx.ui_context
    path := ref
    base_id := ctx.ref_id
    if strings.starts_with(path, "//$FOCUSED/") {
        path = strings.slice(path, 11, path.count)
        base_id = 0
        match g.nav_window {
            case Some(window) => base_id = window.id
            case None => report(ctx, "//$FOCUSED with no window focused", ImGuiTestOpFlags_None)
        }
    }
    else if strings.starts_with(path, "//") {
        path = strings.slice(path, 2, path.count)
        base_id = 0
    }
    // The popup window the last menu opened, which the next item is in; null before the first menu
    popup : ptr[mut imgui.ImGuiWindow]? = null
    start : usize = 0
    loop {
        end :: strings.find(path, "/", start) or_else path.count
        segment :: strings.slice(path, start, end)
        start = end + 1
        last :: start > path.count
        id : imgui.ImGuiID = 0
        flags := ImGuiTestOpFlags_None
        match popup {
            case Some(menu_window) => {
                id = hash_path(segment, menu_window.id)
                flags = ImGuiTestOpFlags_NoFocusWindow
            }
            case None => {
                // A window on the way to the first menu: look in it from here on
                window_id :: hash_path(segment, base_id)
                if !last && imgui.find_window_by_id(g, window_id) != null {
                    base_id = window_id
                    continue
                }
                id = menu_first_item_id(ctx, base_id, segment)
            }
        }
        info :: item_info_id(ctx, id)
        if info.id == 0 {
            return void
        }
        opened :: (info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0
        if opened {
            flags |= ImGuiTestOpFlags_NoFocusWindow
        }
        if last {
            match action {
                case .Check => item_set_checked_id(ctx, info.id, true, flags)
                case .Uncheck => item_set_checked_id(ctx, info.id, false, flags)
                case .Hover => mouse_move_id(ctx, info.id, flags)
                case .Open => {
                    if !opened {
                        item_click_id(ctx, info.id, .Left, flags)
                    }
                }
                case _ => item_click_id(ctx, info.id, .Left, flags)
            }
            return void
        }
        /*
         * An open menu is entered by hovering; clicking it again would close it. A sub-menu in a menu opens on hover
         * too, as it does for a user holding the mouse button down from the menu bar; clicked if it didn't.
         */
        if opened || popup != null {
            mouse_move_id(ctx, info.id, flags)
        }
        if !opened && !imgui.is_popup_open_id(g, info.id, imgui.ImGuiPopupFlags_AnyPopupLevel) && !g.io.mouse_down[0] {
            item_click_id(ctx, info.id, .Left, flags)
        }
        popup = menu_popup_window(ctx, info.id)
        if popup == null {
            report(ctx, "MenuAction: the menu didn't open", ImGuiTestOpFlags_None)
            return void
        }
    }
    while start <= path.count
}

/**
 * The ID of a menu path's first item, a segment from where the path starts (base_id): the item it names there, or if
 * that's a window with a menu bar, the item it names in the bar (under the "##MenuBar" ID BeginMenuBar pushes),
 * whichever of the two is submitted first, waiting up to ITEM_WAIT_FRAMES frames; the one in the bar if neither is.
 */
menu_first_item_id :: fn(ctx : ptr[mut ImGuiTestContext], base_id : imgui.ImGuiID, segment : string) -> imgui.ImGuiID {
    direct :: hash_path(segment, base_id)
    window :: imgui.find_window_by_id(ctx.ui_context, base_id) or_return direct
    if (window.flags & imgui.ImGuiWindowFlags_MenuBar) == 0 {
        return direct
    }
    in_bar :: hash_path(segment, imgui.im_hash_str("##MenuBar", window.id))
    for attempt in 0..=ITEM_WAIT_FRAMES {
        if item_exists_id(ctx, direct) {
            return direct
        }
        if item_exists_id(ctx, in_bar) {
            return in_bar
        }
        if attempt < ITEM_WAIT_FRAMES {
            yield(ctx)
        }
    }
    return in_bar
}

/**
 * The popup window a menu (or another popup, by its popup ID) opened: its entry in the open popup stack, once its
 * Begin has run; waits up to ITEM_WAIT_FRAMES frames for it. Null if it isn't open.
 */
menu_popup_window :: fn(ctx : ptr[mut ImGuiTestContext], menu_id : imgui.ImGuiID) -> ptr[mut imgui.ImGuiWindow]? {
    g :: ctx.ui_context
    for attempt in 0..=ITEM_WAIT_FRAMES {
        for data in g.open_popup_stack {
            if data.popup_id == menu_id && data.window != null {
                return data.window
            }
        }
        if attempt < ITEM_WAIT_FRAMES {
            yield(ctx)
        }
    }
    return null
}

/** MenuCheckAll(): open a menu, and check each checkable item in it, reopening it after each. */
menu_check_all :: fn(ctx : ptr[mut ImGuiTestContext], ref_parent : string) {
    menu_set_all_checked(ctx, ref_parent, true)
}

/** MenuUncheckAll(): open a menu, and uncheck each checkable item in it. */
menu_uncheck_all :: fn(ctx : ptr[mut ImGuiTestContext], ref_parent : string) {
    menu_set_all_checked(ctx, ref_parent, false)
}

/** Check or uncheck every checkable item of a menu, opening it again for each, as clicking one closes it. */
menu_set_all_checked :: fn(ctx : ptr[mut ImGuiTestContext], ref_parent : string, checked : bool) {
    g :: ctx.ui_context
    menu_click(ctx, ref_parent)
    menu_window :: g.nav_window or_return void
    items : ImGuiTestItemInfo[..]
    defer runtime.array_free(&items)
    gather_items_id(ctx, &items, menu_window.id, 1)
    for item in items {
        if (item.status_flags & imgui.ImGuiItemStatusFlags_Checkable) == 0 {
            continue
        }
        if !item_exists_id(ctx, item.id) {
            menu_click(ctx, ref_parent)
        }
        item_set_checked_id(ctx, item.id, checked, ImGuiTestOpFlags_None)
    }
    popup_close_all(ctx)
}

/**
 * ComboClick(): open a combo, "Combo/Item", unless it's open already (clicking an open combo closes it), and click an
 * item of its popup, looked up in the popup's window at any depth of its ID stack, as Combo() pushes each item's
 * index.
 */
combo_click :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    at :: strings.find_last(ref, "/") or_else ref.count
    if at >= ref.count {
        report(ctx, "ComboClick: the reference names no item after the combo", ImGuiTestOpFlags_None)
        return void
    }
    popup :: combo_open(ctx, item_ref_id(ctx, strings.slice(ref, 0, at))) or_return void
    item_path :: strings.slice(ref, at + 1, ref.count)
    id := hash_path(item_path, popup.id)
    if !item_exists_id(ctx, id) {
        id = get_id_wildcard(ctx, "", item_path, popup.id)
    }
    item_click_id(ctx, id)
}

/**
 * Open a combo by clicking it, unless its popup is open already, and give the popup's window (BeginCombo's popup ID is
 * "##ComboPopup" hashed from the combo's); null, with a failure recorded, if it didn't open.
 */
combo_open :: fn(ctx : ptr[mut ImGuiTestContext], combo_id : imgui.ImGuiID) -> ptr[mut imgui.ImGuiWindow]? {
    g :: ctx.ui_context
    popup_id :: imgui.im_hash_str("##ComboPopup", combo_id)
    if !imgui.is_popup_open_id(g, popup_id, imgui.ImGuiPopupFlags_AnyPopupLevel) {
        item_click_id(ctx, combo_id)
    }
    popup :: menu_popup_window(ctx, popup_id)
    if popup == null {
        report(ctx, "ComboClick: the combo's popup didn't open", ImGuiTestOpFlags_None)
    }
    return popup
}

/**
 * ComboClickAll(): open a combo and click each item of its popup in turn, opening it again whenever clicking closed
 * it; closes it at the end.
 */
combo_click_all :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    g :: ctx.ui_context
    combo_id :: item_ref_id(ctx, ref)
    popup :: combo_open(ctx, combo_id) or_return void
    items : ImGuiTestItemInfo[..]
    defer runtime.array_free(&items)
    gather_items_id(ctx, &items, popup.id, 1)
    if items.count == 0 {
        report(ctx, "ComboClickAll: the popup has no items", ImGuiTestOpFlags_None)
    }
    popup_id :: popup.popup_id
    for info in items {
        /*
         * Whether the popup is still open: a click closes it on its frame, while its items were submitted on that
         * frame, so they'd still pass for current
         */
        if !imgui.is_popup_open_id(g, popup_id, imgui.ImGuiPopupFlags_AnyPopupLevel) {
            item_click_id(ctx, combo_id)
        }
        item_click_id(ctx, info.id)
    }
    popup_close_all(ctx)
}

/**
 * PopupGetWindowID(): the ID of the window a popup's Begin makes, "##Popup_xxxxxxxx" of the popup's ID, which isn't
 * the popup's own ID.
 */
popup_get_window_id :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> imgui.ImGuiID {
    return popup_get_window_id_id(ctx, get_id(ctx, ref))
}

/** PopupGetWindowID(ImGuiID). */
popup_get_window_id_id :: fn(ctx : ptr[mut ImGuiTestContext], popup_id : imgui.ImGuiID) -> imgui.ImGuiID {
    storage : u8[32]
    name := text_buffer.make(storage)
    text_buffer.append_format(&name, "##Popup_%{08x}", popup_id)
    return imgui.im_hash_str(text_buffer.as_string(&name), 0)
}

/** PopupCloseOne(): close the top popup, and run a frame. */
popup_close_one :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if g.open_popup_stack.count > 0 {
        imgui.close_popup_to_level(g, cast[i32](g.open_popup_stack.count) - 1, true)
    }
    yield(ctx)
}

/** PopupCloseAll(): close every popup, and run a frame. */
popup_close_all :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if g.open_popup_stack.count > 0 {
        imgui.close_popup_to_level(g, 0, true)
    }
    yield(ctx)
}

/** TabClose(): close a tab with its close button, hovering the tab first, as an unselected tab shows it only then. */
tab_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    tab_id :: item_ref_id(ctx, ref)
    mouse_move_id(ctx, tab_id)
    item_click_id(ctx, imgui.im_hash_str("#CLOSE", tab_id))
}

// [SECTION] Reading values

/**
 * ItemReadAsString(): the text a widget edits, its value as it shows it for text input: activates it for text input,
 * reads the text, and cancels with Escape. Copies it into out, cut to fit; null if the item can't be edited as text.
 */
item_read_as_string :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, out : mut u8[]) -> string? {
    count :: item_read_as_string_buf(ctx, ref, out)
    if count == 0 || out.count == 0 {
        return null
    }
    // Bounds: out has the text and its terminating 0, cut to fit, so the text is at most out.count - 1
    return string_of_bytes(out[0..<min(count - 1, out.count - 1)])
}

/**
 * ItemReadAsString(ref, buf, buf_size): the text, cut to fit out with its terminating 0 (nothing written if out is
 * empty).
 *
 * @return The text's size with its terminating 0, whatever out holds of it; 0 if the item can't be edited as text.
 */
item_read_as_string_buf :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, out : mut u8[]) -> usize {
    g :: ctx.ui_context
    id :: get_id(ctx, ref)
    item_input_id(ctx, id)
    if g.active_id == 0 || g.input_text_state.id != g.active_id {
        report(ctx, "ItemReadAsString: the item isn't edited as text", ImGuiTestOpFlags_None)
        return 0
    }
    state :: &g.input_text_state
    length :: min(cast[usize](max(state.text_len, 0)), state.text_a.count)
    if out.count > 0 {
        copied :: min(length, out.count - 1)
        for i in 0..<copied {
            out[i] = state.text_a[i]
        }
        out[copied] = 0
    }
    key_press(ctx, key(.Escape))
    return length + 1
}

/** ItemReadAsInt(): a widget's value, read as text and parsed as an integer; 0 if it isn't one. */
item_read_as_int :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> i32 {
    storage : u8[64]
    text :: item_read_as_string(ctx, ref, storage[0..<storage.count]) or_return 0
    match strings.parse_signed(strings.trim(text)) {
        case Some(value) => return cast[i32](value)
        case None => {
            report(ctx, "ItemReadAsInt: the item's value isn't an integer", ImGuiTestOpFlags_None)
            return 0
        }
    }
}

/** ItemReadAsFloat(): a widget's value, read as text and parsed as a float; 0 if it isn't one. */
item_read_as_float :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> f32 {
    storage : u8[64]
    text :: item_read_as_string(ctx, ref, storage[0..<storage.count]) or_return 0
    match math.parse[f32](strings.trim(text)) {
        case Some(value) => return value
        case None => {
            report(ctx, "ItemReadAsFloat: the item's value isn't a number", ImGuiTestOpFlags_None)
            return 0
        }
    }
}

// [SECTION] Scrolling

/**
 * ScrollTo(): set a window's scroll on an axis, in pixels, as a program would (no scrollbar is dragged, so a button
 * held stays held), and run a frame for it to take.
 */
scroll_to :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    axis : imgui.ImGuiAxis,
    scroll_v : f32,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    scroll_to_id(ctx, get_id(ctx, ref), axis, scroll_v, flags)
}

/** ScrollTo(ImGuiID). */
scroll_to_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    axis : imgui.ImGuiAxis,
    scroll_v : f32,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    window :: window_info_id(ctx, id, flags).window or_return void
    if axis == .X {
        imgui.set_scroll_x_window(window, scroll_v)
    }
    else {
        imgui.set_scroll_y_window(window, scroll_v)
    }
    yield(ctx)
}

/** ScrollToX(). */
scroll_to_x :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, scroll_x : f32) {
    scroll_to(ctx, ref, .X, scroll_x)
}

/** ScrollToX(ImGuiID). */
scroll_to_x_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, scroll_x : f32) {
    scroll_to_id(ctx, id, .X, scroll_x)
}

/** ScrollToY(). */
scroll_to_y :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, scroll_y : f32) {
    scroll_to(ctx, ref, .Y, scroll_y)
}

/** ScrollToY(ImGuiID). */
scroll_to_y_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, scroll_y : f32) {
    scroll_to_id(ctx, id, .Y, scroll_y)
}

/** ScrollToTop(): a window scrolled all the way up. */
scroll_to_top :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    scroll_to(ctx, ref, .Y, 0)
}

/** ScrollToBottom(): a window scrolled all the way down. */
scroll_to_bottom :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: window_info(ctx, ref).window or_return void
    scroll_to_id(ctx, window.id, .Y, window.scroll_max.y)
}

/** ScrollToTop(ImGuiID): a window, given by its ID (or a child window's, as window_info_id takes it), scrolled up. */
scroll_to_top_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    scroll_to_id(ctx, id, .Y, 0)
}

/** ScrollToBottom(ImGuiID): a window, given by its ID, scrolled all the way down. */
scroll_to_bottom_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    window :: window_info_id(ctx, id).window or_return void
    scroll_to_id(ctx, window.id, .Y, window.scroll_max.y)
}

/** ScrollToItemY(): scroll an item's window so the item's middle is at the window's middle, vertically. */
scroll_to_item_y :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    info :: item_info(ctx, ref)
    window :: info.window or_return void
    item_y :: (info.rect_full.min.y + info.rect_full.max.y) * 0.5
    window_y :: window.pos.y + window.size.y * 0.5
    imgui.set_scroll_y_window(window, window.scroll.y + item_y - window_y)
    yield(ctx)
}

/**
 * _ScrollVerifyScrollMax(): scroll a window to its bottom and check it got all the way there, its scroll at its
 * scroll_max, with the scroll_max steady over a frame; then back to the top.
 */
scroll_verify_scroll_max :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: window_info(ctx, ref).window or_return void
    scroll_to_id(ctx, window.id, .Y, window.scroll_max.y)
    scroll_max :: window.scroll_max.y
    yield(ctx)
    if window.scroll_max.y != scroll_max || window.scroll.y != window.scroll_max.y {
        report(ctx, "_ScrollVerifyScrollMax: the window's scroll isn't at its steady maximum", ImGuiTestOpFlags_None)
    }
    scroll_to_id(ctx, window.id, .Y, 0)
}

// [SECTION] Docking

/**
 * Whether the driver's docking actions are ported: dock_into below is a stand-in that records a failure, so a test
 * that docks is gated on this, as it was on docking itself until the library's docking was ported.
 */
DRIVER_DOCKING_PORTED :: false

/**
 * DockInto(): dock one window into another. A stand-in until the driver's docking is ported: it records a failure
 * (unless NoError), so a test reaching it is gated on DRIVER_DOCKING_PORTED.
 */
dock_into :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src : string,
    dst : string,
    split_dir : imgui.ImGuiDir = .None,
    is_outer : bool = false,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    report(ctx, "DockInto: docking isn't ported", flags)
}

/** DockClear(): undock the windows named. With docking unported, none is docked, so there's nothing to do. */
dock_clear :: fn(ctx : ptr[mut ImGuiTestContext], window_names : string...) {}

/** WindowIsUndockedOrStandalone(): whether a window is on its own, not docked with others. */
window_is_undocked_or_standalone :: fn(window : ptr[mut imgui.ImGuiWindow]) -> bool {
    return window.dock_node == null
}
