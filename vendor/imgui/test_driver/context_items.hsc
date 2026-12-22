package imgui_test_driver

import runtime from "base:runtime"
import math from "std:math"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * The driver's ImGuiTestContext methods that act on windows and items: finding them, clicking, dragging, opening and
 * checking them, menus, combos and popups, reading a widget's value, tables, docking, and scrolling. An item action
 * given a reference as a string first makes the item reachable (item_ref_id): it opens the closed tree nodes on the
 * item's path, selects the docked window it's in if another tab hides it, and scrolls the item into view, before
 * acting.
 *
 * A table given by reference is found by its ID, as begin_table hashes its name in its window ("Test Window/table1",
 * or "table1" from the reference set_ref set); a column by its index, or by the name table_setup_column gave it.
 * Docking goes through the drop targets the library hit-tests (DockNodeCalcDropRectsAndTestMousePos), dragged to as a
 * user would.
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
        case Some(window) => {
            window_wait_appeared(ctx, window)
            return window_item_info(window)
        }
        case None => {
            report(ctx, "no window has that reference", flags)
            return ImGuiTestItemInfo.{}
        }
    }
}

/**
 * Wait for a window that has just appeared hidden, as an auto-fitting window or popup does on its first frame to be
 * measured, to be shown at its size: its place, size and viewport are only its own from then. Up to ITEM_WAIT_FRAMES
 * frames; a window that isn't appearing is left as it is. A GUI function doesn't wait (a frame from inside one would
 * run it again): it sees the window as it is.
 */
window_wait_appeared :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {
    if ctx.in_gui_func {
        return void
    }
    for attempt in 0..<ITEM_WAIT_FRAMES {
        if !window.appearing
            || (window.hidden_frames_cannot_skip_items <= 0 && window.hidden_frames_can_skip_items <= 0) {
            return void
        }
        yield(ctx)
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

/**
 * WindowClose(): click a window's close button. A docked window's is on its tab, with the same ID (TabItemEx seeds it
 * with the window's), and a tab that isn't selected shows it only while hovered: the tab is hovered first, as tab_close
 * does.
 */
window_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: require_window(ctx, ref) or_return void
    if window.dock_is_active && window.tab_id != 0 {
        mouse_move_id(ctx, window.tab_id)
    }
    item_click_id(ctx, imgui.im_hash_str("#CLOSE", window.id))
}

/**
 * WindowResize(): resize a window as a user would, with its resize grips and borders. A docked window is resized with
 * its dock node's host window's (the root node's), which a window alone in a node with a tab bar has from the frame its
 * dock becomes active, waited for.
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
    /*
     * A docked window has no handles of its own: its dock tree's host window has them, and the window is sized with
     * its node, so a window alone in a floating node (io.ConfigDockingAlwaysTabBar) is sized by its host's. A window
     * just given a node (undocked with ConfigDockingAlwaysTabBar) shows its own for a frame before its node's take
     * over: wait for the node.
     */
    for attempt in 0..<ITEM_WAIT_FRAMES {
        if window.dock_node == null || window.dock_is_active {
            break
        }
        yield(ctx)
    }
    handles_window :: if window.dock_is_active { dock_tree_root_of(window) } else { window }
    grip :: imgui.get_window_resize_handle_id(handles_window, RESIZE_CORNER_BOTTOM_RIGHT)
    border_x :: imgui.get_window_resize_handle_id(handles_window, RESIZE_BORDER_RIGHT)
    border_y :: imgui.get_window_resize_handle_id(handles_window, RESIZE_BORDER_DOWN)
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
            viewport :: imgui.get_main_viewport(g)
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
    mouse_set_viewport(ctx, window)
    mouse_move_to_pos(ctx, grab)
    mouse_down(ctx)
    mouse_move_to_pos(ctx, grab + target - window.pos)
    mouse_up(ctx)
    if hold_shift {
        key_up(ctx, imgui.ImGuiMod_Shift)
    }
    /*
     * A modal over the window keeps it from being dragged, as it would a user's drag, and a window that stopped being
     * submitted while dragged stops where it was (viewport_basic_1): neither is the driver failing
     */
    if window.pos != target && !is_blocked_by_modal(g, window) && window.active {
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
    if dock_select_hidden_tab(ctx, ref_path_window_id(ctx, ref)) && item_exists_id(ctx, id) {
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

/** ItemDragToPos(): press an item with the left button, drag it to a point, in screen pixels, and let go there. */
item_drag_to_pos :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, pos : imgui.ImVec2) {
    item_drag_to_pos_id(ctx, item_ref_id(ctx, ref), pos)
}

/** ItemDragToPos(ImGuiID). */
item_drag_to_pos_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, pos : imgui.ImVec2) {
    if !mouse_move_item(ctx, id) {
        return void
    }
    mouse_down(ctx)
    mouse_move_to_pos(ctx, pos)
    mouse_up(ctx)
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
        /*
         * The record as the frame left it: the copy taken when the item was added lacks the status its widget reported
         * through ItemInfo after that (Openable, Opened, Checkable, Checked)
         */
        info := item
        match engine_find_item(engine_of(g), item.id) {
            case Some(now) => {
                info = now^
                info.depth = item.depth
            }
            case None => {}
        }
        runtime.array_add(out, info)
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
    level :: gather_depth(window, task.parent_id, id)
    if level <= 0 || (task.depth >= 0 && level > task.depth) {
        return void
    }
    for item in task.found {
        if item.id == id {
            return void
        }
    }
    info :: engine_find_item(engine_of(g), id) or_return void
    found := info^
    found.depth = level
    runtime.array_add(&task.found, found)
}

/**
 * How many levels below parent_id an item added now in window is: 1 if parent_id is the top of the window's ID stack,
 * one more for each ID pushed since, and one more for each child window between; 0 if it isn't below it. The item's
 * own ID on top of the stack isn't a level: MenuItem pushes its label and adds its Selectable with "", whose ID is the
 * pushed one, so a menu's items are its own (menu_check_all gathers them at depth 1).
 */
gather_depth :: fn(window : ptr[mut imgui.ImGuiWindow], parent_id : imgui.ImGuiID, id : imgui.ImGuiID) -> i32 {
    count := window.id_stack.count
    if count > 0 && window.id_stack[count - 1] == id {
        count -= 1
    }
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
 * Each item is acted on once in a call at most. Opening the whole demo (demo_cov_auto_open, perf_demo_all) is expected
 * to end without a pass limit, yet some items don't stay as an action leaves them: a menu (the demo's "Menu",
 * "Examples", "Tools") closes again when the next item is clicked, and a tree node that opens only on its arrow
 * ("Selectable Node") is clicked on its label for nothing, so acting on each item that's still closed would loop for
 * ever. An item gathered in a pass is passed over if it's gone by its turn (submitted in the frame open now, its status
 * read again then): closing a parent takes the items below it away, and they're left as they were, open or not, as a
 * user closing the parent leaves them (demo_cov_auto_close).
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
    // The items acted on so far, each acted on once in a call
    acted : imgui.ImGuiID[..]
    defer runtime.array_free(&acted)
    // How many of a pass's items the filter let through at each depth, index 0 for depth 1
    seen_per_depth : i32[..]
    defer runtime.array_free(&seen_per_depth)
    loop {
        items : ImGuiTestItemInfo[..]
        gather_items_id(ctx, &items, parent_id, filter.max_depth)
        runtime.array_resize(&seen_per_depth, 0)
        // The items the filter lets through, in the order they were submitted
        chosen : ImGuiTestItemInfo[..]
        for gathered in items {
            if (gathered.status_flags & filter.require_all_status_flags) != filter.require_all_status_flags {
                continue
            }
            if count_at_depth(&filter, &seen_per_depth, gathered.depth)
                && runtime.array_find(acted[..], gathered.id) == null {
                runtime.array_add(&chosen, gathered)
            }
        }
        runtime.array_free(&items)
        done_in_pass : i32 = 0
        for gathered in chosen {
            /*
             * As it is now, acting on the items before it having changed it: an item gone with a parent an earlier one
             * closed, or one no longer submitted, is passed over
             */
            item := ImGuiTestItemInfo.{}
            match current_item_this_frame(ctx, gathered.id) {
                case Some(now) => item = now
                case None => continue
            }
            item.depth = gathered.depth
            if item_act(ctx, action, item) {
                runtime.array_add(&acted, item.id)
                done_in_pass += 1
            }
        }
        runtime.array_free(&chosen)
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
 * Count an item of a pass at its depth (1 for the parent's own items), and whether the filter's
 * max_item_count_per_depth lets it through: the first that many items of each depth in a pass, in the order they're
 * submitted, are, so what acting on them adds later at that depth (a draw list the metrics window shows only while
 * another is hovered, in demo_cov_metrics) isn't. Always true for a depth the list doesn't reach, or 0 or less.
 */
count_at_depth :: fn(filter : ptr[ImGuiTestActionFilter], seen_per_depth : ptr[mut i32[..]], depth : i32) -> bool {
    if depth <= 0 {
        return true
    }
    at :: cast[usize](depth - 1)
    if at >= filter.max_item_count_per_depth.count {
        return true
    }
    limit :: filter.max_item_count_per_depth[at]
    loop {
        runtime.array_add(seen_per_depth, 0)
    }
    while seen_per_depth.count <= at
    // Bounds: the loop made it longer than at
    if at >= seen_per_depth.count {
        return true
    }
    seen_per_depth^[at] += 1
    return seen_per_depth^[at] <= limit
}

/**
 * The item with an ID if it was submitted in the frame open now, whose GUI ran in the last yield; null otherwise,
 * without waiting. Stricter than current_item: an item whose parent was just closed was still submitted the frame
 * before.
 */
current_item_this_frame :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> ImGuiTestItemInfo? {
    info :: engine_find_item(ctx.engine, id) or_return null
    if info.timestamp_main != ctx.ui_context.frame_count {
        return null
    }
    return info^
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
 * The next "/" in a path from start on that isn't escaped as "\/" (a menu's "Metrics\/Debugger" is one segment).
 *
 * @param start A byte index, at most path.count.
 * @return The "/"'s byte index; null if there's none from start on.
 */
find_unescaped_slash :: fn(path : string, start : usize) -> usize? {
    bytes :: string_bytes(path)
    for i in start..<bytes.count {
        if bytes[i] == 0x2F && (i == 0 || bytes[i - 1] != 0x5C) {
            return i
        }
    }
    return null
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
        end :: find_unescaped_slash(path, start) or_else path.count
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
        // Clicking the item before closed the menu: its items were still submitted in the click's frame
        if current_item_this_frame(ctx, item.id) == null {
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

// [SECTION] Tables

/**
 * A column's index, by the name table_setup_column gave it: the first of that name. Not found, a failure is recorded
 * (unless flags has NoError) and -1 given.
 */
table_find_column_by_name :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    label : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None,
    location := #caller_location
) -> i32 {
    for column_n in 0..<table.columns_count {
        if strings.equal(imgui.table_get_column_name_table(table, column_n), label) {
            return column_n
        }
    }
    report(ctx, "the table has no column of that name", flags, location)
    return -1
}

/** A table, by its reference; null (and a failure recorded) if there's no such table. */
table_by_ref :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    location := #caller_location
) -> ptr[mut imgui.ImGuiTable]? {
    return table_by_id(ctx, get_id(ctx, ref), location)
}

/** A table, by its ID; null (and a failure recorded) if there's no such table. */
table_by_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    location := #caller_location
) -> ptr[mut imgui.ImGuiTable]? {
    table :: imgui.table_find_by_id(ctx.ui_context, table_id)
    if table == null {
        report(ctx, "no table of that reference", ImGuiTestOpFlags_None, location)
    }
    return table
}

/**
 * TableOpenContextMenu(): open a table's context menu by right-clicking a column's header, which the table's headers
 * row has to have submitted. The menu is the focused window after ("//$FOCUSED").
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param column_n Whose header: -1 for the first column shown (by display order), whose menu has what every column's
 *     has (Size All, Reset, the columns to show).
 */
table_open_context_menu :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, column_n : i32 = -1) {
    table :: table_by_ref(ctx, ref) or_return void
    table_open_context_menu_table(ctx, table, column_n)
}

/** TableOpenContextMenu(ImGuiID). */
table_open_context_menu_id :: fn(ctx : ptr[mut ImGuiTestContext], table_id : imgui.ImGuiID, column_n : i32 = -1) {
    table :: table_by_id(ctx, table_id) or_return void
    table_open_context_menu_table(ctx, table, column_n)
}

/** TableOpenContextMenu, on a table. */
table_open_context_menu_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32
) {
    target := column_n
    if target < 0 {
        for order_n in 0..<table.columns_count {
            candidate :: table_display_order_to_index(ctx, table, order_n)
            if candidate >= 0 && table_column(ctx, table, candidate).is_enabled {
                target = candidate
                break
            }
        }
    }
    if target < 0 {
        report(ctx, "TableOpenContextMenu: the table shows no column", ImGuiTestOpFlags_None)
        return void
    }
    item_click_id(ctx, table_get_header_id_int(ctx, table, target), .Right)
}

/**
 * TableClickHeader(): click a column's header with the left button, modifiers held (Shift to sort by more than one
 * column), and give the column's sort direction after.
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param label The column's name.
 * @param key_mods ImGuiMod_ flags held through the click; 0 for none.
 * @return The column's sort direction; None when it isn't sorted.
 */
table_click_header :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    label : string,
    key_mods : imgui.ImGuiKeyChord = 0
) -> imgui.ImGuiSortDirection {
    table :: table_by_ref(ctx, ref) or_return .None
    return table_click_header_table(ctx, table, label, key_mods)
}

/** TableClickHeader(ImGuiID). */
table_click_header_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    label : string,
    key_mods : imgui.ImGuiKeyChord = 0
) -> imgui.ImGuiSortDirection {
    table :: table_by_id(ctx, table_id) or_return .None
    return table_click_header_table(ctx, table, label, key_mods)
}

/** TableClickHeader, on a table. */
table_click_header_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    label : string,
    key_mods : imgui.ImGuiKeyChord
) -> imgui.ImGuiSortDirection {
    column_n :: table_find_column_by_name(ctx, table, label)
    if column_n < 0 {
        return .None
    }
    header_id :: table_get_header_id_int(ctx, table, column_n)
    if key_mods != 0 {
        key_down(ctx, key_mods)
    }
    item_click_id(ctx, header_id, .Left)
    if key_mods != 0 {
        key_up(ctx, key_mods)
    }
    return table_column_sort_direction(table_column(ctx, table, column_n))
}

/** A column's sort direction, None when it isn't sorted (its sort_order is -1). */
table_column_sort_direction :: fn(column : ptr[imgui.ImGuiTableColumn]) -> imgui.ImGuiSortDirection {
    if column.sort_order == -1 {
        return .None
    }
    return cast[imgui.ImGuiSortDirection](column.sort_direction)
}

/**
 * TableGetSortSpecs(): a table's sort specs, built if they changed, as table_get_sort_specs gives them inside the
 * table; null if the table isn't sortable (or there's no such table, a failure recorded).
 *
 * @return The specs, the table's own: good while it is, until its sort changes.
 */
table_get_sort_specs :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiTableSortSpecs]? {
    table :: table_by_ref(ctx, ref) or_return null
    return table_get_sort_specs_table(table)
}

/** TableGetSortSpecs(ImGuiID). */
table_get_sort_specs_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID
) -> ptr[mut imgui.ImGuiTableSortSpecs]? {
    table :: table_by_id(ctx, table_id) or_return null
    return table_get_sort_specs_table(table)
}

/**
 * TableGetSortSpecs, on a table. Out of its frame, the table's layout isn't updated first as table_get_sort_specs
 * would: the table was laid out in the frame its GUI ran.
 */
table_get_sort_specs_table :: fn(table : ptr[mut imgui.ImGuiTable]) -> ptr[mut imgui.ImGuiTableSortSpecs]? {
    if (table.flags & imgui.ImGuiTableFlags_Sortable) == 0 {
        return null
    }
    imgui.table_sort_specs_build(table)
    return &table.sort_specs
}

/**
 * TableResizeColumn(): drag a column's right border until the column is width wide, its resize handle (table_get_
 * column_resize_id) dragged by the difference from its width now. The table has to be resizable and the border shown.
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param column_n The column's index.
 * @param width The width wanted, in pixels, without the cell's padding (its width_request after).
 */
table_resize_column :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, column_n : i32, width : f32) {
    table :: table_by_ref(ctx, ref) or_return void
    table_resize_column_table(ctx, table, column_n, width)
}

/** TableResizeColumn(ImGuiID, int). */
table_resize_column_id :: fn(ctx : ptr[mut ImGuiTestContext], table_id : imgui.ImGuiID, column_n : i32, width : f32) {
    table :: table_by_id(ctx, table_id) or_return void
    table_resize_column_table(ctx, table, column_n, width)
}

/** TableResizeColumn(ImGuiID, const char*): the column by its name. */
table_resize_column_id_str :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    label : string,
    width : f32
) {
    table :: table_by_id(ctx, table_id) or_return void
    column_n :: table_find_column_by_name(ctx, table, label)
    if column_n < 0 {
        return void
    }
    table_resize_column_table(ctx, table, column_n, width)
}

/** TableResizeColumn, on a table. */
table_resize_column_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    width : f32
) {
    column :: table_column(ctx, table, column_n)
    resize_id :: imgui.table_get_column_resize_id(table, column_n, 0)
    item_drag_with_delta_id(ctx, resize_id, f32.[width - column.width_given, 0.0])
    if column.width_request != width {
        log_debug(ctx, "TableResizeColumn: column % is % wide, not %", column_n, column.width_request, width)
    }
}

/**
 * TableSetColumnEnabled(): show or hide a column through the table's context menu (the table has to be
 * ImGuiTableFlags_Hideable, with a headers row): its name's item there is clicked if the column isn't already as
 * wanted, then the menu closed, the change in effect from the frame after. The reference set_ref set is kept.
 *
 * @param ctx The test's context.
 * @param ref The table's reference.
 * @param label The column's name.
 * @param enabled Whether to show it.
 */
table_set_column_enabled :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, label : string, enabled : bool) {
    table :: table_by_ref(ctx, ref) or_return void
    table_set_column_enabled_table(ctx, table, label, enabled)
}

/** TableSetColumnEnabled(ImGuiID). */
table_set_column_enabled_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table_id : imgui.ImGuiID,
    label : string,
    enabled : bool
) {
    table :: table_by_id(ctx, table_id) or_return void
    table_set_column_enabled_table(ctx, table, label, enabled)
}

/** TableSetColumnEnabled, on a table. */
table_set_column_enabled_table :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    label : string,
    enabled : bool
) {
    column_n :: table_find_column_by_name(ctx, table, label)
    if column_n < 0 {
        return void
    }
    if table_column(ctx, table, column_n).is_user_enabled == enabled {
        return void
    }
    saved_ref_id :: ctx.ref_id
    saved_ref_window_id :: ctx.ref_window_id
    table_open_context_menu_table(ctx, table, -1)
    set_ref(ctx, "//$FOCUSED")
    // The column's item, MenuItemForColumnReorder's, has the column's name as its ID in the menu
    item_click(ctx, label)
    popup_close_all(ctx)
    ctx.ref_id = saved_ref_id
    ctx.ref_window_id = saved_ref_window_id
    yield(ctx)
}

// [SECTION] Docking

/** How many frames a drag waits, at most, for a tab it pulled to come undocked and start moving. */
UNDOCK_WAIT_FRAMES :: 8

/**
 * DockInto(): dock one window, or one dock node and its windows, into another window or dock node, by dragging it as
 * a user would onto the drop target asked for (dock_into_id says how).
 *
 * @param src The window or dock node to dock, as a reference (a window's name; a dock node's ID through "$$" or
 *     dock_into_id).
 * @param dst The window or dock node (a dockspace's ID, say) to dock it into.
 * @param split_dir None to dock it as a tab of dst; a direction to split dst there.
 * @param is_outer Whether to split dst's root node, at its edge (the outer drop targets), not dst's own node.
 * @param flags NoError: don't record a failure if either isn't there or the docking didn't happen.
 */
dock_into :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src : string,
    dst : string,
    split_dir : imgui.ImGuiDir = .None,
    is_outer : bool = false,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    dock_into_id(ctx, get_id(ctx, src, flags), get_id(ctx, dst, flags), split_dir, is_outer, flags)
}

/**
 * DockInto(ImGuiID, ImGuiID): dock_into by IDs, each a window's or a dock node's.
 *
 * The source is grabbed by its tab if it's a docked window, by its title bar if it's a floating window, and by its
 * window menu button (or, with its tab bar hidden, the small triangle that unhides it) if it's a dock node, which
 * undocks it from its tree or moves its whole floating tree. It's pulled far enough to come undocked, then moved to
 * the drop target dst shows for split_dir while a window is dragged over it, held a frame for the preview, and let
 * go. A floating window's targets are in its middle, a dock node's in its leaf node's (the central node, or the first
 * leaf, for a dockspace with several), and the outer ones at its root node's edges; a split of a lone dockspace's
 * central node can only be an outer one, as the library allows. The target's window is brought to the front first if
 * another covers the target.
 */
dock_into_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src_id : imgui.ImGuiID,
    dst_id : imgui.ImGuiID,
    split_dir : imgui.ImGuiDir = .None,
    is_outer : bool = false,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    g :: ctx.ui_context
    src_window :: imgui.find_window_by_id(g, src_id)
    src_node :: if src_window == null { imgui.dock_context_find_node_by_id(g, src_id) } else { null }
    if src_window == null && src_node == null {
        report(ctx, "DockInto: no window or dock node is the source", flags)
        return void
    }
    if dock_target(ctx, dst_id) == null {
        report(ctx, "DockInto: no window or dock node is the destination", flags)
        return void
    }
    shift_needed :: g.io.config_docking_with_shift
    if shift_needed {
        key_down(ctx, imgui.ImGuiMod_Shift)
    }

    // Bring the destination to the front if something covers its drop target, before grabbing the source over it
    match dock_target(ctx, dst_id) {
        case Some(target) => {
            pos :: dock_target_drop_pos(ctx, target, split_dir, is_outer)
            if is_covered_by_another_window(g, target.window, pos, src_window) {
                window_focus_window(ctx, dock_tree_root_of(target.window))
            }
        }
        case None => {}
    }

    if !dock_drag_start(ctx, src_window, src_node, flags) {
        if shift_needed {
            key_up(ctx, imgui.ImGuiMod_Shift)
        }
        return void
    }

    // The source is moving now: aim at the destination as it is with the source out of it
    match dock_target(ctx, dst_id) {
        case Some(target) => {
            mouse_move_to_pos(ctx, dock_target_drop_pos(ctx, target, split_dir, is_outer))
            // A frame for the drop target to see the payload (the preview), then the drop
            yield(ctx)
        }
        case None => report(ctx, "DockInto: the destination went away", flags)
    }
    mouse_up(ctx)
    if shift_needed {
        key_up(ctx, imgui.ImGuiMod_Shift)
    }
    // The docking request is processed by the next NewFrame, and the windows are laid out in the frame after
    yield(ctx, 2)

    if !dock_into_happened(ctx, src_id, dst_id) {
        report(ctx, "DockInto: the source wasn't docked into the destination", flags)
    }
}

/** A drop target: the window whose Begin takes the drop, and the dock node of it the drop goes into, if any. */
DockTarget :: struct {
    /** The window: a floating window, or the host window of the dock node's tree. */
    window : ptr[mut imgui.ImGuiWindow],
    /** The leaf node a drop at its targets goes into; null for a floating window. */
    node : ptr[mut imgui.ImGuiDockNode]?,
}

/**
 * The drop target an ID names, as BeginDockableDragDropTarget would pick it under the mouse: a docked window's node,
 * a floating window, or a dock node (a dockspace's root goes to its central node, or its first leaf, as the library
 * falls back to). Null if there's none, or its tree has no host window yet.
 */
dock_target :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> DockTarget? {
    g :: ctx.ui_context
    match imgui.find_window_by_id(g, id) {
        case Some(window) => {
            if !window.dock_is_active {
                return DockTarget.{window = window}
            }
            node :: window.dock_node or_return DockTarget.{window = window}
            host :: dock_node_host_window(node) or_return null
            return DockTarget.{window = host, node = node}
        }
        case None => {}
    }
    found := imgui.dock_context_find_node_by_id(g, id) or_return null
    if !imgui.dock_node_is_leaf_node(found) {
        if imgui.dock_node_is_dock_space(found) && imgui.dock_node_is_root_node(found) && found.central_node != null {
            found = found.central_node or_else found
        }
        else {
            found = imgui.dock_node_tree_find_fallback_leaf_node(found) or_else found
        }
    }
    host :: dock_node_host_window(found) or_return null
    return DockTarget.{window = host, node = found}
}

/** The host window of a dock node's tree: its own, or its root node's; null if it has none yet. */
dock_node_host_window :: fn(node : ptr[mut imgui.ImGuiDockNode]) -> ptr[mut imgui.ImGuiWindow]? {
    match node.host_window {
        case Some(host) => return host
        case None => return imgui.dock_node_get_root_node(node).host_window
    }
}

/** MouseSetViewport() to a dock node's host window's viewport, for a move to a point of the node; none if no host. */
dock_node_set_mouse_viewport :: fn(ctx : ptr[mut ImGuiTestContext], node : ptr[mut imgui.ImGuiDockNode]) {
    match dock_node_host_window(node) {
        case Some(host) => mouse_set_viewport(ctx, host)
        case None => {}
    }
}

/**
 * Where to let go of a dragged window for a split direction, in screen pixels: the middle of the drop rectangle the
 * library hit-tests for it (DockNodeCalcDropRectsAndTestMousePos), over the node it computes it on (the visible node,
 * or its root for the outer targets and for a node that isn't visible), or the floating window.
 */
dock_target_drop_pos :: fn(
    ctx : ptr[mut ImGuiTestContext],
    target : DockTarget,
    split_dir : imgui.ImGuiDir,
    is_outer : bool
) -> imgui.ImVec2 {
    g :: ctx.ui_context
    parent := imgui.window_rect(target.window)
    outer := false
    match target.node {
        case Some(node) => {
            root :: imgui.dock_node_get_root_node(node)
            // A lone central node has no inner side targets: only its root's outer ones split it
            sides_inner :: !(node.parent_node == null && imgui.dock_node_is_central_node(node))
            can_outer :: node.parent_node != null
                || imgui.dock_node_is_central_node(node)
                || !imgui.dock_node_is_leaf_node(node)
            outer = split_dir != .None && can_outer && (is_outer || !sides_inner)
            ref_node :: if outer || !node.is_visible { root } else { node }
            parent = imgui.dock_node_rect(ref_node)
        }
        case None => {}
    }
    drop_rect := imgui.ImRect.{}
    // Hit-tested against a point far from everything: only the rectangle is wanted
    far : imgui.ImVec2 = f32.[-100000, -100000]
    _ = imgui.dock_node_calc_drop_rects_and_test_mouse_pos(g, parent, split_dir, &drop_rect, outer, &far)
    return imgui.im_floor_vec2((drop_rect.min + drop_rect.max) * 0.5)
}

/**
 * Whether a visible window in front of a target's window (later in the display order), of another tree than it and
 * than the dragged source's, is over a point: within its rect, or the hover padding around it, where its resize
 * borders are hovered (g.WindowsBorderHoverPadding), which takes the hover from what's behind as well.
 */
is_covered_by_another_window :: fn(
    g : ptr[mut imgui.ImGuiContext],
    window : ptr[mut imgui.ImGuiWindow],
    pos : imgui.ImVec2,
    src_window : ptr[mut imgui.ImGuiWindow]?
) -> bool {
    target_root :: dock_tree_root_of(window)
    src_root : ptr[mut imgui.ImGuiWindow]? = null
    match src_window {
        case Some(src) => src_root = dock_tree_root_of(src)
        case None => {}
    }
    seen_target := false
    for other in g.windows {
        if other == target_root {
            seen_target = true
            continue
        }
        if !seen_target || !other.was_active || other.hidden || dock_tree_root_of(other) != other {
            continue
        }
        match src_root {
            case Some(src) => {
                if other == src {
                    continue
                }
            }
            case None => {}
        }
        hover_rect := imgui.window_rect(other)
        imgui.rect_expand(&hover_rect, g.windows_border_hover_padding)
        if imgui.rect_contains(hover_rect, pos) {
            return true
        }
    }
    return false
}

/** A window's root window across dock nodes (RootWindowDockTree): a docked window's host's root; itself if a root. */
dock_tree_root_of :: fn(window : ptr[mut imgui.ImGuiWindow]) -> ptr[mut imgui.ImGuiWindow] {
    return window.root_window_dock_tree or_else window
}

/**
 * Grab the source of a dock_into and start dragging it, as dock_into_id says: on return the source is the moving
 * window (g.moving_window), the button still down.
 *
 * @return Whether it got there; if not, a failure is recorded (unless NoError) and the button let go.
 */
dock_drag_start :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src_window : ptr[mut imgui.ImGuiWindow]?,
    src_node : ptr[mut imgui.ImGuiDockNode]?,
    flags : ImGuiTestOpFlags
) -> bool {
    g :: ctx.ui_context
    pull := f32.[0, imgui.get_font_size(g) * 4]
    match src_window {
        case Some(window) => {
            if window.dock_is_active {
                // A docked window: by its tab, pulled down out of the tab bar, which undocks it
                if !mouse_move_item(ctx, window.tab_id, ImGuiTestOpFlags_NoCheckHoveredId) {
                    return false
                }
            }
            else {
                // A floating window: by its title bar, past the drag threshold
                if (window.flags & imgui.ImGuiWindowFlags_NoTitleBar) != 0 {
                    report(ctx, "DockInto: the source window has no title bar to drag it by", flags)
                    return false
                }
                if is_covered_by_another_window(g, window, window_titlebar_point(window), null) {
                    window_focus_id(ctx, window.id)
                }
                mouse_set_viewport(ctx, window)
                mouse_move_to_pos(ctx, window_titlebar_point(window))
            }
        }
        case None => {
            node :: src_node or_return false
            if !dock_node_grab(ctx, node, flags) {
                return false
            }
        }
    }
    mouse_down(ctx)
    mouse_move_to_pos(ctx, ctx.mouse_pos + pull)
    for frame in 0..<UNDOCK_WAIT_FRAMES {
        if g.moving_window != null && g.drag_drop_active {
            break
        }
        yield(ctx)
    }
    if g.moving_window == null {
        report(ctx, "DockInto: the source didn't start moving", flags)
        mouse_up(ctx)
        return false
    }
    return true
}

/**
 * Move the mouse over what moves a dock node as a whole: its window menu button, or the triangle that unhides its tab
 * bar (which drags the same way) when it's hidden.
 *
 * @return Whether the node has either; if not, a failure is recorded (unless NoError).
 */
dock_node_grab :: fn(
    ctx : ptr[mut ImGuiTestContext],
    node : ptr[mut imgui.ImGuiDockNode],
    flags : ImGuiTestOpFlags
) -> bool {
    if imgui.dock_node_is_hidden_tab_bar(node) && !imgui.dock_node_is_no_tab_bar(node) {
        dock_node_set_mouse_viewport(ctx, node)
        mouse_move_to_pos(ctx, dock_node_unhide_button_pos(ctx, node))
        return true
    }
    if node.tab_bar == null {
        report(ctx, "DockInto: the source dock node has no tab bar to drag it by", flags)
        return false
    }
    return mouse_move_item(ctx, imgui.dock_node_get_window_menu_button_id(node), ImGuiTestOpFlags_NoCheckHoveredId)
}

/**
 * A point on the triangle in a dock node's corner that unhides its hidden tab bar (DockNodeUpdate's "#UNHIDE", which
 * isn't an item the hooks see): its hit square is trunc(FontSize * 0.55) at the node's top left corner, and the
 * point is the pixel in its bottom right corner, away from the splitter or border before the node, whose hover
 * reaches a few pixels into it.
 */
dock_node_unhide_button_pos :: fn(
    ctx : ptr[mut ImGuiTestContext],
    node : ptr[mut imgui.ImGuiDockNode]
) -> imgui.ImVec2 {
    size :: imgui.im_trunc(imgui.get_font_size(ctx.ui_context) * 0.55)
    return imgui.im_floor_vec2(node.pos + f32.[size - 1, size - 1])
}

/**
 * Whether dock_into put its source where it was asked: the source window, or every window of the source node, docked
 * in the same tree as the destination window or node.
 */
dock_into_happened :: fn(ctx : ptr[mut ImGuiTestContext], src_id : imgui.ImGuiID, dst_id : imgui.ImGuiID) -> bool {
    g :: ctx.ui_context
    dst_root := dock_root_of_id(g, dst_id) or_return false
    match imgui.find_window_by_id(g, src_id) {
        case Some(window) => {
            node :: window.dock_node or_return false
            return imgui.dock_node_get_root_node(node) == dst_root
        }
        case None => {}
    }
    // A source node may have been merged away: its windows, wherever they went, say where it is
    match imgui.dock_context_find_node_by_id(g, src_id) {
        case Some(node) => {
            for window in node.windows {
                window_node :: window.dock_node or_return false
                if imgui.dock_node_get_root_node(window_node) != dst_root {
                    return false
                }
            }
        }
        case None => {}
    }
    return true
}

/** The root dock node of a window's tree or of a dock node's; null for a window that isn't docked. */
dock_root_of_id :: fn(g : ptr[mut imgui.ImGuiContext], id : imgui.ImGuiID) -> ptr[mut imgui.ImGuiDockNode]? {
    match imgui.find_window_by_id(g, id) {
        case Some(window) => {
            node :: window.dock_node or_return null
            return imgui.dock_node_get_root_node(node)
        }
        case None => {}
    }
    node :: imgui.dock_context_find_node_by_id(g, id) or_return null
    return imgui.dock_node_get_root_node(node)
}

/**
 * DockClear(): undock the windows named (by their names, as upstream's take them), as DockBuilderDockWindow(name, 0)
 * does: each leaves its node, and its next Begin shows it floating. Then a frame, unless it's called from a GUI
 * function, which can't run one.
 */
dock_clear :: fn(ctx : ptr[mut ImGuiTestContext], window_names : string...) {
    g :: ctx.ui_context
    if !DRIVER_DOCKING_PORTED {
        return void
    }
    for name in window_names {
        imgui.dock_builder_dock_window(g, name, 0)
    }
    if !ctx.in_gui_func {
        yield(ctx)
    }
}

/**
 * UndockWindow(): undock a docked window by dragging its tab away, with docking held off (Shift, unless
 * io.ConfigDockingWithShift asks for it to dock) so it isn't docked elsewhere; checks it's floating after.
 */
undock_window :: fn(ctx : ptr[mut ImGuiTestContext], window_name : string) {
    g :: ctx.ui_context
    found :: imgui.find_window_by_name(g, window_name)
    if found == null {
        report(ctx, "UndockWindow: no window has that name", ImGuiTestOpFlags_None)
        return void
    }
    window :: found or_return void
    if !window.dock_is_active {
        report(ctx, "UndockWindow: the window isn't docked", ImGuiTestOpFlags_None)
        return void
    }
    h :: window.title_bar_height
    docking_off_begin(ctx)
    item_drag_with_delta_id(ctx, window.tab_id, f32.[h, h] * -2)
    docking_off_end(ctx)
    if !window_is_undocked_or_standalone(window) {
        report(ctx, "UndockWindow: the window is still docked", ImGuiTestOpFlags_None)
    }
}

/**
 * UndockNode(): undock a dock node with its windows by dragging its window menu button (or the triangle of its hidden
 * tab bar) away, docking held off as undock_window holds it; checks it's a floating root node after.
 */
undock_node :: fn(ctx : ptr[mut ImGuiTestContext], dock_id : imgui.ImGuiID) {
    g :: ctx.ui_context
    found :: imgui.dock_context_find_node_by_id(g, dock_id)
    if found == null {
        report(ctx, "UndockNode: no dock node has that ID", ImGuiTestOpFlags_None)
        return void
    }
    node :: found or_return void
    // The node may be replaced by a copy (a dockspace's central node is): its first window tells where it went
    window : ptr[mut imgui.ImGuiWindow]? = null
    if node.windows.count > 0 {
        window = node.windows[0]
    }
    h :: imgui.get_frame_height(g)
    if !dock_node_grab(ctx, node, ImGuiTestOpFlags_None) {
        return void
    }
    docking_off_begin(ctx)
    mouse_drag_with_delta(ctx, f32.[h, h] * -2)
    docking_off_end(ctx)
    yield(ctx)
    match window {
        case Some(it) => {
            match it.dock_node {
                case Some(moved) => {
                    if moved.parent_node != null {
                        report(ctx, "UndockNode: the node is still part of a tree", ImGuiTestOpFlags_None)
                    }
                }
                case None => report(ctx, "UndockNode: its windows were undocked one by one", ImGuiTestOpFlags_None)
            }
        }
        case None => {}
    }
}

/** Hold off docking for a drag: press Shift, unless io.ConfigDockingWithShift has Shift dock. */
docking_off_begin :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if !ctx.ui_context.io.config_docking_with_shift {
        key_down(ctx, imgui.ImGuiMod_Shift)
    }
}

/** Let go of the Shift docking_off_begin pressed. */
docking_off_end :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if !ctx.ui_context.io.config_docking_with_shift {
        key_up(ctx, imgui.ImGuiMod_Shift)
    }
}

/**
 * DockNodeHideTabBar(): hide a dock node's tab bar with its window menu's "Hide tab bar" (a node of one window has
 * it), or show it again with the triangle in its corner; checks it took.
 */
dock_node_hide_tab_bar :: fn(ctx : ptr[mut ImGuiTestContext], node : ptr[mut imgui.ImGuiDockNode], hidden : bool) {
    if imgui.dock_node_is_hidden_tab_bar(node) == hidden {
        return void
    }
    if hidden {
        item_click_id(ctx, imgui.dock_node_get_window_menu_button_id(node))
        item_click(ctx, "//$FOCUSED/###HideTabBar")
    }
    else {
        dock_node_set_mouse_viewport(ctx, node)
        mouse_move_to_pos(ctx, dock_node_unhide_button_pos(ctx, node))
        mouse_click(ctx)
    }
    if imgui.dock_node_is_hidden_tab_bar(node) != hidden {
        report(ctx, "DockNodeHideTabBar: the tab bar isn't as asked", ImGuiTestOpFlags_None)
    }
}

/**
 * WindowIsUndockedOrStandalone(): whether a window is on its own: not docked, or alone in a floating node of its own
 * (as io.ConfigDockingAlwaysTabBar gives every window).
 */
window_is_undocked_or_standalone :: fn(window : ptr[mut imgui.ImGuiWindow]) -> bool {
    match window.dock_node {
        case Some(node) => return dock_node_is_standalone(node)
        case None => return true
    }
}

/** DockIdIsUndockedOrStandalone(): whether a dock ID is 0, or names a floating node of one window, or none. */
dock_id_is_undocked_or_standalone :: fn(ctx : ptr[mut ImGuiTestContext], dock_id : imgui.ImGuiID) -> bool {
    if dock_id == 0 {
        return true
    }
    node :: imgui.dock_context_find_node_by_id(ctx.ui_context, dock_id) or_return true
    return dock_node_is_standalone(node)
}

/** Whether a dock node is a floating root of one window, no dockspace's. */
dock_node_is_standalone :: fn(node : ptr[mut imgui.ImGuiDockNode]) -> bool {
    return imgui.dock_node_is_root_node(node) && !imgui.dock_node_is_dock_space(node) && node.windows.count <= 1
}

/**
 * TabBarCompareOrder(): whether a tab bar's tabs are, in order, the ones named (by their windows' names for a dock
 * node's, their labels otherwise); a mismatch is logged.
 */
tab_bar_compare_order :: fn(
    ctx : ptr[mut ImGuiTestContext],
    tab_bar : ptr[mut imgui.ImGuiTabBar]?,
    tab_names : string...
) -> bool {
    if tab_bar == null {
        log_info(ctx, "TabBarCompareOrder: no tab bar")
        return false
    }
    bar :: tab_bar or_return false
    same := bar.tabs.count == tab_names.count
    for i in 0..<min(bar.tabs.count, tab_names.count) {
        if imgui.tab_bar_get_tab_name(bar, &bar.tabs[i]) != tab_names[i] {
            same = false
        }
    }
    if !same {
        for i in 0..<bar.tabs.count {
            if i >= bar.tabs.count {
                break
            }
            name :: imgui.tab_bar_get_tab_name(bar, &bar.tabs[i])
            log_info(ctx, "TabBarCompareOrder: tab % is '%'", i, name)
        }
    }
    return same
}

/**
 * Make a docked window that's behind another tab of its node the selected one, by focusing it, and run a frame, so
 * the items it submits can be found: an item action's path auto-opens the docked window it's in, as it opens the
 * tree nodes on the way.
 *
 * @param window_id The window, 0 or one that isn't a docked window hidden behind another tab for nothing done.
 * @return Whether a tab was selected.
 */
dock_select_hidden_tab :: fn(ctx : ptr[mut ImGuiTestContext], window_id : imgui.ImGuiID) -> bool {
    if window_id == 0 {
        return false
    }
    window :: imgui.find_window_by_id(ctx.ui_context, window_id) or_return false
    if !window.dock_is_active || !window.hidden {
        return false
    }
    window_focus_window(ctx, window)
    return true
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
