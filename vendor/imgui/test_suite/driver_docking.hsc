package imgui_test_suite

import testing from "std:testing"
import imgui from ".."

/*
 * The driver's ImGuiTestContext methods for docking: docking a window or a dock node into another by dragging it onto
 * a drop target as a user would, undocking, the window menu's "Hide tab bar", and the checks the docking tests share.
 * Written from what the suite's tests ask of them and from the library's own drop target geometry
 * (DockNodeCalcDropRectsAndTestMousePos), not from the test engine. For folding into context_items.hsc: it replaces
 * the docking stand-ins that were there.
 */

// [SECTION] Docking

/**
 * Whether docking (imgui.cpp's DOCKING section) is ported, which every action here goes through: a test that docks,
 * or only submits a window with docking enabled (the driver's contexts have ImGuiConfigFlags_DockingEnable, as
 * upstream's suite app has), needs it.
 */
DRIVER_DOCKING_PORTED :: imgui.IMGUI_DOCKING_PORTED

/*
 * What the driver doesn't do yet as upstream's engine does, which some docking and viewport tests rely on; each is
 * false until the driver does it, and the tests that need it skip.
 */

/**
 * Whether the driver's mouse actions take as many frames as the engine's: mouse_move_to_pos teleports in one frame
 * where upstream's MouseMoveToPos moves the mouse over several, and an item click returns a frame sooner. Checks that
 * rely on it: the moving window refocused by the NewFrame after an undock (docking_undock_focus_retention), a popup
 * opened by a click having its sized frame (viewport_platform_focus_3), a window that stops being submitted while
 * dragged not reaching the drag's end (viewport_basic_1).
 */
DRIVER_MOUSE_FRAMES_AS_ENGINE :: false

/**
 * Whether window_resize resizes a window that's alone in a dock node of its own (io.ConfigDockingAlwaysTabBar) by
 * its node's host window's handles: it aims at the window's own, which another item hovers (docking_basic_1).
 */
DRIVER_RESIZES_DOCKED_WINDOWS :: false

/**
 * Whether a mouse click gives the platform window under the mouse the OS focus, as the engine's mouse actions do
 * (viewport_platform_focus: "Verify that TestEngine mouse actions are propagated to focus").
 */
DRIVER_CLICK_FOCUSES_PLATFORM_WINDOW :: false

/**
 * Whether the driver's mouse reaches items in a platform window of its own as a user's does: mouse_set_viewport is a
 * no-op, and an item in a window moved out of the main viewport isn't hovered (viewport_platform_close_2), and docking
 * between windows in viewports of their own doesn't take (viewport_owner_change_2); the cause isn't pinned down yet.
 */
DRIVER_MOUSE_IN_PLATFORM_WINDOWS :: false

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

/** Upstream's GetID(ref, seed): a reference's ID from an ID, not the current reference. */
get_id_from :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, seed : imgui.ImGuiID) -> imgui.ImGuiID {
    return get_id_seed(ctx, ref, seed)
}

// [SECTION] Viewports

/*
 * What the viewport tests ask of the platform: an OS moving, focusing or closing a platform window. Through the
 * platform backend's callbacks, so the mock viewports of driver_viewports.hsc see it as the OS's doing; until the
 * driver runs tests over them (DRIVER_MOCK_VIEWPORTS) each records a failure. For folding into context_input.hsc
 * beside mouse_set_viewport, once that tracks the viewport the mouse is over.
 */

/**
 * Whether a test with ImGuiTestFlags_RequireViewports runs over the mock viewports: multiple viewports ported, and
 * the driver calling driver_viewports.hsc's hooks.
 */
DRIVER_MOCK_VIEWPORTS :: imgui.IMGUI_VIEWPORTS_PORTED && DRIVER_VIEWPORTS_HOOKED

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
 * first through Platform_SetWindowFocus, as an OS gives it to a window clicked. The mouse is moved to the void as
 * mouse_click_on_void moves it, which looks in the main viewport only until mouse_set_viewport tracks viewports.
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
