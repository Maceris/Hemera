package imgui_test_suite

import runtime from "base:runtime"
import math from "std:math"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * The driver's ImGuiTestContext methods imgui_tests_core's tests call that context.hsc doesn't have yet: popups, the
 * void, window moves and closes, the mouse wheel, checkable items and menus, gathering items and acting on all of them,
 * typing, scrolling, and stand-ins for docking. They're the port's own, as context.hsc's are, written from what the
 * suite's tests ask of them.
 */

// [SECTION] Actions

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

// [SECTION] Popups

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

// [SECTION] Windows

/** GetWindowByRef(ImGuiID): the window an ID names. */
get_window_by_ref_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> ptr[mut imgui.ImGuiWindow]? {
    return imgui.find_window_by_id(ctx.ui_context, id)
}

/** WindowClose(): click a window's close button. */
window_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: require_window(ctx, ref) or_return void
    item_click_id(ctx, imgui.im_hash_str("#CLOSE", window.id))
}

/**
 * WindowMove(): move a window by dragging it, so that its point at pivot (0 to 1 on each axis, of its size) lands on
 * pos; checks it got there. A window with a title bar is dragged by it, one without by its padding.
 */
window_move :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    pos : imgui.ImVec2,
    pivot : imgui.ImVec2 = f32.[0, 0],
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    window_move_id(ctx, get_id(ctx, ref), pos, pivot, flags)
}

/** WindowMove(ImGuiID). */
window_move_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    pos : imgui.ImVec2,
    pivot : imgui.ImVec2 = f32.[0, 0],
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    g :: ctx.ui_context
    window :: window_info_id(ctx, id, flags).window or_return void
    target :: imgui.im_trunc_vec2(pos - window.size * pivot)
    if window.pos == target {
        return void
    }
    if ((flags | ctx.op_flags) & ImGuiTestOpFlags_NoFocusWindow) == 0 {
        window_focus_window(ctx, window)
    }
    grab := window.pos + imgui.get_style(g).window_padding * 0.5
    if (window.flags & imgui.ImGuiWindowFlags_NoTitleBar) == 0 {
        height :: window.title_bar_height
        grab = window.pos + f32.[min(height * 2, max(window.size.x * 0.5, window.size.x - height * 0.5)), height * 0.5]
    }
    mouse_move_to_pos(ctx, grab)
    mouse_down(ctx)
    mouse_move_to_pos(ctx, grab + target - window.pos)
    mouse_up(ctx)
    if window.pos != target {
        report(ctx, "WindowMove: the window isn't where it was moved to", flags)
    }
}

// [SECTION] Mouse wheel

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

// [SECTION] Checkable items

/** ItemCheck(): check a checkable item (a checkbox, a menu item with a check) by clicking it, if it isn't checked. */
item_check :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_checked_id(ctx, get_id(ctx, ref), true, flags)
}

/** ItemUncheck(): uncheck one, if it's checked. */
item_uncheck :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_checked_id(ctx, get_id(ctx, ref), false, flags)
}

/** ItemIsChecked(): whether a checkable item is checked; records a failure if it isn't checkable. */
item_is_checked :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    info :: item_info(ctx, ref)
    if (info.status_flags & imgui.ImGuiItemStatusFlags_Checkable) == 0 {
        report(ctx, "ItemIsChecked: the item isn't checkable", ImGuiTestOpFlags_None)
    }
    return (info.status_flags & imgui.ImGuiItemStatusFlags_Checked) != 0
}

/** Check or uncheck a checkable item by clicking it, if it isn't already, checking it took. */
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
    // A menu item closes its menu when clicked: then there's nothing left to check
    after :: item_info_id(ctx, id, flags | ImGuiTestOpFlags_NoError)
    if after.id != 0 && ((after.status_flags & imgui.ImGuiItemStatusFlags_Checked) != 0) != checked {
        report(ctx, "ItemCheck/ItemUncheck: the item isn't as asked after clicking it", flags)
    }
}

// [SECTION] Menus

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
 * or uncheck it.
 */
menu_action :: fn(ctx : ptr[mut ImGuiTestContext], action : ImGuiTestAction, ref : string) {
    path := ref
    prefix := ""
    if strings.starts_with(path, "//$FOCUSED/") {
        path = strings.slice(path, 11, path.count)
        prefix = "//$FOCUSED/"
    }
    else if strings.starts_with(path, "//") {
        path = strings.slice(path, 2, path.count)
        prefix = "//"
    }
    storage : u8[512]
    first := true
    start : usize = 0
    loop {
        end :: strings.find(path, "/", start) or_else path.count
        segment :: strings.slice(path, start, end)
        start = end + 1
        last :: start > path.count
        item := text_buffer.make(storage)
        text_buffer.append(&item, if first { prefix } else { "//$FOCUSED/" })
        text_buffer.append(&item, segment)
        item_ref :: text_buffer.as_string(&item)
        info :: item_info(ctx, item_ref)
        if info.id == 0 {
            return void
        }
        if last && action == .Check {
            item_set_checked_id(ctx, info.id, true, ImGuiTestOpFlags_None)
        }
        else if last && action == .Uncheck {
            item_set_checked_id(ctx, info.id, false, ImGuiTestOpFlags_None)
        }
        else if (info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0 && !last {
            // An open menu is entered by hovering; clicking it again would close it
            mouse_move_id(ctx, info.id)
        }
        else {
            item_click_id(ctx, info.id)
        }
        first = false
    }
    while start <= path.count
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

// [SECTION] Gathering items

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

// [SECTION] Acting on all items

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

/** ItemInfoOpenFullPath(): open each openable item a path goes through, "A/B/C" opening A and A/B, then ItemInfo. */
item_info_open_full_path :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    bytes :: string_bytes(ref)
    // Each "/" that isn't escaped as "\/", and isn't one of a leading "//"
    first : usize = if strings.starts_with(ref, "//") { 2 } else { 0 }
    for i in first..<bytes.count {
        if bytes[i] != 0x2F || (i > 0 && bytes[i - 1] == 0x5C) {
            continue
        }
        prefix :: strings.slice(ref, 0, i)
        info :: item_info(ctx, prefix, ImGuiTestOpFlags_NoError)
        if info.id != 0 && (info.status_flags & imgui.ImGuiItemStatusFlags_Openable) != 0 {
            item_open(ctx, prefix, ImGuiTestOpFlags_NoError)
        }
    }
    return item_info(ctx, ref, flags)
}

/** ItemHold(): press an item and hold it for seconds, then let go. */
item_hold :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, seconds : f32) {
    if !mouse_move_item(ctx, get_id(ctx, ref)) {
        return void
    }
    mouse_down(ctx)
    sleep(ctx, seconds)
    mouse_up(ctx)
}

/** ItemDragAndDrop(): press one item, drag it over another, and let go there. */
item_drag_and_drop :: fn(ctx : ptr[mut ImGuiTestContext], ref_src : string, ref_dst : string) {
    if !mouse_move_item(ctx, get_id(ctx, ref_src)) {
        return void
    }
    mouse_down(ctx)
    // Past the drag threshold first, so the source starts dragging before it's over the target
    mouse_move_to_pos(ctx, ctx.mouse_pos + f32.[ctx.ui_context.io.mouse_drag_threshold + 1, 0])
    dst :: item_info(ctx, ref_dst)
    if dst.id != 0 {
        mouse_move_to_pos(ctx, (dst.rect_clipped.min + dst.rect_clipped.max) * 0.5)
    }
    mouse_up(ctx)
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
 * ItemInput(): activate an item for text input: a click for a text field, a Ctrl+click for a slider or a drag (which
 * turn into one).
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
    if (info.status_flags & imgui.ImGuiItemStatusFlags_Inputable) != 0 {
        item_click_id(ctx, id, .Left, flags)
    }
    else {
        key_down(ctx, imgui.ImGuiMod_Ctrl)
        item_click_id(ctx, id, .Left, flags)
        key_up(ctx, imgui.ImGuiMod_Ctrl)
    }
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

/** NavMoveTo(ImGuiID). */
nav_move_to_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    info :: item_info_id(ctx, id)
    window :: info.window or_return void
    imgui.focus_window(ctx.ui_context, window)
    imgui.set_focus_id(ctx.ui_context, id, window)
    yield(ctx)
    if ctx.ui_context.nav_id != id {
        report(ctx, "NavMoveTo: the item isn't the navigation's current one", ImGuiTestOpFlags_None)
    }
}

/** NavActivate(): move navigation to an item and activate it with the keyboard's Space. */
nav_activate_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    nav_move_to_id(ctx, id)
    key_press(ctx, key(.Space))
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

/** ScrollToItemY(): scroll an item's window so the item's middle is at the window's middle, vertically. */
scroll_to_item_y :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    info :: item_info(ctx, ref)
    window :: info.window or_return void
    item_y :: (info.rect_full.min.y + info.rect_full.max.y) * 0.5
    window_y :: window.pos.y + window.size.y * 0.5
    imgui.set_scroll_y_window(window, window.scroll.y + item_y - window_y)
    yield(ctx)
}

// [SECTION] Docking

/**
 * DockInto(): dock one window into another. Docking isn't ported: it records a failure (unless NoError), so a test
 * reaching it is gated on docking.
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

// [SECTION] Misc

/** SleepStandard(): the pause between a test's steps, there for a watching user; here, a frame. */
sleep_standard :: fn(ctx : ptr[mut ImGuiTestContext]) {
    yield(ctx)
}

/** IsError(): whether a check of the test has failed (is_error is Hemera's). */
test_is_error :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.t.failure_count > 0
}

// [SECTION] Text buffers

/**
 * A zero-terminated text buffer as a string, as upstream's char[] is read: the bytes before the first zero, or all of
 * them if there's none. Good while the buffer is.
 */
c_string :: fn(buffer : u8[]) -> string {
    for c, i in buffer {
        if c == 0 {
            return string_of_bytes(buffer[0..<i])
        }
    }
    return string_of_bytes(buffer)
}

/**
 * BeginPopupModal(name, NULL, flags): a modal without a close button. The port's p_open isn't optional yet, so it's
 * given one that stays true, which adds the button; it changes nothing the callers check. Pass null once it is.
 */
begin_popup_modal_no_close :: fn(
    g : ptr[mut imgui.ImGuiContext],
    name : string,
    flags : imgui.ImGuiWindowFlags = imgui.ImGuiWindowFlags_None
) -> bool {
    open := true
    return imgui.begin_popup_modal(g, name, &open, flags)
}

/** IM_CHECK_FLOAT_EQ(): two floats equal but for rounding, within 1e-5 of the larger one's magnitude (at least 1). */
im_check_float_eq :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : f32,
    expected : f32,
    location := #caller_location
) -> testing.Outcome {
    tolerance :: 1e-5 * max(1.0, max(abs(actual), abs(expected)))
    if abs(actual - expected) <= tolerance {
        return .Ok
    }
    return testing.require_eq(&ctx.t, actual, expected, "IM_CHECK_FLOAT_EQ", location)
}

/**
 * WindowResize(ImGuiID): resize a window, by ID, by dragging its lower right grip, as window_resize does; a size of 0
 * on both axes double-clicks the grip.
 */
window_resize_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, size : imgui.ImVec2) {
    window :: window_info_id(ctx, id).window or_return void
    grip :: imgui.get_window_resize_handle_id(window, 7)
    if size.x == 0 && size.y == 0 {
        item_double_click_id(ctx, grip)
        return void
    }
    if !mouse_move_item(ctx, grip) {
        report(ctx, "WindowResize: the window has no resize grip", ImGuiTestOpFlags_None)
        return void
    }
    mouse_down(ctx)
    mouse_move_to_pos(ctx, ctx.mouse_pos + size - window.size)
    mouse_up(ctx)
}

/*
 * Driver additions for the window, layout and drawlist tests of imgui_tests_core: a renderer's part of a frame, which
 * upstream's suite gets from its app's backend.
 */

// [SECTION] Rendering

/**
 * Yield(), with the open frame's draw callbacks run as a renderer backend runs them while drawing it: render the open
 * frame, call every command's user callback in order, then start the next frame as yield does. While a callback runs,
 * draw_callback_test_context gives it the test's context.
 */
yield_with_draw_callbacks :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if ctx.frame_open {
        imgui.render(g)
        ctx.frame_open = false
        match imgui.get_draw_data(g) {
            case Some(draw_data) => {
                // The callbacks reach the context through io.user_data, which the suite's tests leave alone
                previous_user_data :: g.io.user_data
                g.io.user_data = ctx.heap_self
                for list in draw_data.cmd_lists {
                    for i in 0..<list.cmd_buffer.count {
                        // A callback may change the list: check each index anew
                        if i >= list.cmd_buffer.count {
                            break
                        }
                        cmd :: &list.cmd_buffer[i]
                        match cmd.user_callback {
                            case Some(callback) => callback(list, cmd)
                            case None => {}
                        }
                    }
                }
                g.io.user_data = previous_user_data
            }
            case None => {}
        }
    }
    yield(ctx)
}

/**
 * The test's context, for a draw callback yield_with_draw_callbacks runs, from the draw list it's in; null if the list
 * has no Dear ImGui context or none is running callbacks.
 */
draw_callback_test_context :: fn(parent_list : ptr[imgui.ImDrawList]) -> ptr[mut ImGuiTestContext]? {
    data :: parent_list.data or_return null
    g :: data.context_ or_return null
    if g.io.user_data == null {
        return null
    }
    return cast[ptr[mut ImGuiTestContext]](g.io.user_data)
}

/*
 * More of the driver for imgui_tests_core's drawlist, font and misc tests: a check context.hsc lacks, the tables gate,
 * and what the VtxOffset tests ask of the backend.
 */

/** Whether every section of the tables (imgui_tables.cpp) is ported, for a test that draws a table. */
TABLES_PORTED :: imgui.TABLES_MAIN_PORTED
    && imgui.TABLES_ACCESSORS_PORTED
    && imgui.TABLES_COLUMN_CHANGES_PORTED
    && imgui.TABLES_COLUMN_WIDTHS_PORTED
    && imgui.TABLES_CONTEXT_MENU_PORTED
    && imgui.TABLES_DRAWING_PORTED
    && imgui.TABLES_GARBAGE_COLLECTION_PORTED
    && imgui.TABLES_HEADERS_PORTED
    && imgui.TABLES_ROWS_PORTED
    && imgui.TABLES_SETTINGS_PORTED
    && imgui.TABLES_SORTING_PORTED

/** IM_CHECK_GE_NO_RET(). */
im_check_ge_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_ge(&ctx.t, actual, bound, "IM_CHECK_GE_NO_RET", location)
}

/**
 * CanTestVtxOffset(): whether the backend renders draw commands with a vertex offset (ImGuiBackendFlags_
 * RendererHasVtxOffset), so a draw list past 64K vertices starts a command at an offset, and indices are 16 bits.
 * Upstream's suite app's renderer has it; the driver has no renderer, so this sets the flag the first time, which
 * new_frame passes to the draw lists the frame after: it's false on that first frame.
 */
can_test_vtx_offset :: fn(ctx : ptr[mut ImGuiTestContext]) -> bool {
    io :: &ctx.ui_context.io
    if (io.backend_flags & imgui.ImGuiBackendFlags_RendererHasVtxOffset) == 0 {
        io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasVtxOffset
        log_info(ctx, "Skipping this frame: the backend's RendererHasVtxOffset is set from the next")
        return false
    }
    if size_of(imgui.ImDrawIdx) != 2 {
        log_info(ctx, "sizeof(ImDrawIdx) != 2")
        return false
    }
    return true
}

/*
 * More of the driver's ImGuiTestContext methods imgui_tests_core's misc and demo tests call: the test clipboard, string
 * and no-return checks, items opened by ID, and a scroll check. The port's own, as context.hsc's are.
 */

// [SECTION] Clipboard

/**
 * The clipboard a test sees, as upstream's engine gives each test: empty at the start, in memory, never the user's.
 * Installs the context's platform clipboard handlers, keeping the text in g.clipboard_handler_data, which the context
 * frees with itself. A test that reads or writes the clipboard calls it first, until make_ui_context does.
 */
test_clipboard_init :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    runtime.array_reset(&g.clipboard_handler_data)
    g.platform_io.platform_get_clipboard_text_fn = test_clipboard_get_text
    g.platform_io.platform_set_clipboard_text_fn = test_clipboard_set_text
}

/** The test clipboard's text: good until it's next set. */
test_clipboard_get_text :: fn(g : ptr[mut imgui.ImGuiContext]) -> string {
    return string_of_bytes(g.clipboard_handler_data[0..<g.clipboard_handler_data.count])
}

/** Set the test clipboard's text, a copy of text. */
test_clipboard_set_text :: fn(g : ptr[mut imgui.ImGuiContext], text : string) {
    runtime.array_reset(&g.clipboard_handler_data)
    for c in string_bytes(text) {
        runtime.array_add(&g.clipboard_handler_data, c)
    }
}

// [SECTION] Checks

/** IM_CHECK_STR_EQ(): two strings equal, byte for byte. */
im_check_str_eq :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : string,
    expected : string,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_eq(&ctx.t, actual, expected, "IM_CHECK_STR_EQ", location)
}

/** IM_CHECK_LE_NO_RET(). */
im_check_le_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_le(&ctx.t, actual, bound, "IM_CHECK_LE_NO_RET", location)
}

/** IM_CHECK_NE_NO_RET(). */
im_check_ne_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, unexpected : V, location := #caller_location) {
    _ = testing.expect_ne(&ctx.t, actual, unexpected, "IM_CHECK_NE_NO_RET", location)
}

// [SECTION] Items by ID

/** ItemOpen(ImGuiID): open a tree node, collapsing header or menu, if it isn't open. */
item_open_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_set_opened_id(ctx, id, true, flags)
}

/** ItemClose(ImGuiID): close one, if it's open. */
item_close_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_set_opened_id(ctx, id, false, flags)
}

/** Open or close an openable item by clicking it, if it isn't already, checking it took: item_set_opened by ID. */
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

// [SECTION] Scrolling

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

// [SECTION] Combos

/*
 * More of the driver's ImGuiTestContext methods, for the suite's testengine_ tests: decorated path hashing, combos,
 * and reading a widget's value.
 */

// [SECTION] Hashing

/**
 * ImHashDecoratedPath(): a reference's ID as the driver hashes it, from seed: a leading "//" starts from nothing, then
 * each "/"-separated segment is hashed onto the last ("\/" a slash in a name, "$$n" the integer n).
 */
im_hash_decorated_path :: fn(path : string, seed : imgui.ImGuiID = 0) -> imgui.ImGuiID {
    if strings.starts_with(path, "//") {
        return hash_path(strings.slice(path, 2, path.count), 0)
    }
    return hash_path(path, seed)
}

// [SECTION] Combos

/** ComboClick(): open a combo, "Combo/Item", and click an item of its popup. */
combo_click :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    at :: strings.find_last(ref, "/") or_else ref.count
    if at >= ref.count {
        report(ctx, "ComboClick: the reference names no item after the combo", ImGuiTestOpFlags_None)
        return void
    }
    item_click(ctx, strings.slice(ref, 0, at))
    storage : u8[256]
    item := text_buffer.make(storage)
    text_buffer.append(&item, "//$FOCUSED/")
    text_buffer.append(&item, strings.slice(ref, at + 1, ref.count))
    item_click(ctx, text_buffer.as_string(&item))
}

/**
 * ComboClickAll(): open a combo and click each item of its popup in turn, opening it again whenever clicking closed
 * it; closes it at the end.
 */
combo_click_all :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    g :: ctx.ui_context
    combo_id :: get_id(ctx, ref)
    item_click_id(ctx, combo_id)
    popup :: g.nav_window or_return void
    items : ImGuiTestItemInfo[..]
    defer runtime.array_free(&items)
    gather_items_id(ctx, &items, popup.id, 1)
    if items.count == 0 {
        report(ctx, "ComboClickAll: the popup has no items", ImGuiTestOpFlags_None)
    }
    for info in items {
        if !item_exists_id(ctx, info.id) {
            item_click_id(ctx, combo_id)
        }
        item_click_id(ctx, info.id)
    }
    popup_close_all(ctx)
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
