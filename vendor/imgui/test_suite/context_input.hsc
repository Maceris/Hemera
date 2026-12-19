package imgui_test_suite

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
    if !is_window && (all_flags & ImGuiTestOpFlags_NoScroll) == 0 && info.nav_layer == .Main {
        info = mouse_target_into_view(ctx, info)
    }
    pos := mouse_target_pos(info, all_flags)
    mouse_move_to_pos(ctx, pos)
    // Covered by another window: bring the target's to the front, and move again, as it may have moved
    if (all_flags & ImGuiTestOpFlags_NoFocusWindow) == 0 && !is_hovering_window(g, root_window_of(window)) {
        window_focus_window(ctx, root_window_of(window))
        info = mouse_target_refresh(ctx, info, is_window)
        pos = mouse_target_pos(info, all_flags)
        mouse_move_to_pos(ctx, pos)
    }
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
 * window big enough (window_resize) when it can be resized.
 *
 * @return The item as it is after.
 */
mouse_target_into_view :: fn(ctx : ptr[mut ImGuiTestContext], info_in : ImGuiTestItemInfo) -> ImGuiTestItemInfo {
    g :: ctx.ui_context
    info := info_in
    window :: info.window or_return info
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
    if !rect_is_empty(info.rect_clipped) {
        return info
    }
    /*
     * Scrolled as far as it goes, but past the main viewport's bottom or right, as in a window taller than the space
     * under it: teleport its root window up or left so the item is in view, its title bar kept on screen
     */
    match imgui.get_main_viewport(g) {
        case Some(viewport) => {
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
        }
        case None => {}
    }
    // Nothing of it shows, and scrolling can't help: grow the window, if it's resizable, to show it
    if (window.flags & (imgui.ImGuiWindowFlags_NoResize | imgui.ImGuiWindowFlags_ChildWindow)) != 0 {
        return info
    }
    padding :: imgui.get_style(g).window_padding
    grow : imgui.ImVec2 = f32.[0, 0]
    grow.x = max(cast[f32](0), info.rect_full.max.x + padding.x - window.inner_clip_rect.max.x)
    grow.y = max(cast[f32](0), info.rect_full.max.y + padding.y - window.inner_clip_rect.max.y)
    if grow.x == 0 && grow.y == 0 {
        return info
    }
    window_resize_window(ctx, window, window.size + grow)
    yield(ctx)
    return current_item(ctx, info.id) or_else info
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

/** MouseMoveToPos(): move the mouse to a point, in screen pixels, and run a frame. */
mouse_move_to_pos :: fn(ctx : ptr[mut ImGuiTestContext], pos : imgui.ImVec2) {
    mouse_teleport_to_pos(ctx, pos)
}

/** MouseTeleportToPos(): move the mouse to a point at once, and run a frame unless NoYield. */
mouse_teleport_to_pos :: fn(
    ctx : ptr[mut ImGuiTestContext],
    pos : imgui.ImVec2,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    ctx.mouse_pos = pos
    imgui.io_add_mouse_pos_event(&ctx.ui_context.io, pos.x, pos.y)
    if ((flags | ctx.op_flags) & ImGuiTestOpFlags_NoYield) == 0 {
        yield(ctx)
    }
}

/** MouseSetViewport(): the viewport the mouse is over. There's one viewport until viewports are ported. */
mouse_set_viewport :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {}

/** MouseSetViewportID(): the viewport the mouse is over. There's one viewport until viewports are ported. */
mouse_set_viewport_id :: fn(ctx : ptr[mut ImGuiTestContext], viewport_id : imgui.ImGuiID) {}

/**
 * MouseDown(): press a button where the mouse is, and run a frame. It never makes a double click with a click before.
 */
mouse_down :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    g :: ctx.ui_context
    index :: cast[usize](button)
    // As if a while had passed since an earlier click, without running the frames
    if g.time - g.io.mouse_clicked_time[index] < cast[f64](g.io.mouse_double_click_time) {
        g.io.mouse_clicked_time[index] = g.time - cast[f64](g.io.mouse_double_click_time) - 1
    }
    mouse_button_event(ctx, button, true)
    yield(ctx)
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

/** MouseDragWithDelta(): press the left button where the mouse is, move by delta, and let go. */
mouse_drag_with_delta :: fn(ctx : ptr[mut ImGuiTestContext], delta : imgui.ImVec2) {
    start :: ctx.mouse_pos
    mouse_down(ctx)
    mouse_move_to_pos(ctx, start + delta)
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
    match imgui.get_main_viewport(ctx.ui_context) {
        case Some(viewport) => return viewport.work_pos
        case None => return f32.[0, 0]
    }
}

/** GetMainMonitorWorkSize(): the main viewport's work area's size. */
get_main_monitor_work_size :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    match imgui.get_main_viewport(ctx.ui_context) {
        case Some(viewport) => return viewport.work_size
        case None => return ctx.ui_context.io.display_size
    }
}

// [SECTION] Keyboard

/** KeyDown(): press a key or chord, its modifiers first, as a backend would, and run a frame. */
key_down :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord) {
    key_chord_events(ctx, key_chord, true)
    yield(ctx)
}

/**
 * KeyUp(): let go of a key or chord, its modifiers last, and run a frame; one more when a nav move was forwarded, or
 * when the key just activated an item, whose keys (an InputText's shortcuts) only apply from the frame after.
 */
key_up :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord) {
    key_chord_events(ctx, key_chord, false)
    yield(ctx)
    nav_settle_forwarded_move(ctx)
    if ctx.ui_context.active_id_is_just_activated {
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
    mods :: key_chord & imgui.ImGuiMod_Mask_
    k :: cast[imgui.ImGuiKey](cast[u32](key_chord & ~imgui.ImGuiMod_Mask_))
    if !down && k != .None {
        imgui.io_add_key_event(io, k, false)
    }
    if (mods & imgui.ImGuiMod_Ctrl) != 0 {
        imgui.io_add_key_event(io, .ReservedForModCtrl, down)
        imgui.io_add_key_event(io, .LeftCtrl, down)
    }
    if (mods & imgui.ImGuiMod_Shift) != 0 {
        imgui.io_add_key_event(io, .ReservedForModShift, down)
        imgui.io_add_key_event(io, .LeftShift, down)
    }
    if (mods & imgui.ImGuiMod_Alt) != 0 {
        imgui.io_add_key_event(io, .ReservedForModAlt, down)
        imgui.io_add_key_event(io, .LeftAlt, down)
    }
    if (mods & imgui.ImGuiMod_Super) != 0 {
        imgui.io_add_key_event(io, .ReservedForModSuper, down)
        imgui.io_add_key_event(io, .LeftSuper, down)
    }
    if down && k != .None {
        imgui.io_add_key_event(io, k, true)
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
     * Hemera: a text field, a drag and a slider all report ImGuiItemStatusFlags_Inputable, so the flag can't pick a
     * plain click for the text field: a plain click on a drag or a slider doesn't make it a text field.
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

/** NavMoveTo(ImGuiID). */
nav_move_to_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    info :: item_info_id(ctx, id)
    window :: info.window or_return void
    imgui.focus_window(ctx.ui_context, window)
    imgui.set_focus_id(ctx.ui_context, id, window)
    // As a keyboard move there would: the cursor shows, so Space and Enter act on the item (NavUpdate needs it)
    imgui.set_nav_cursor_visible_after_move(ctx.ui_context)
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

/** ItemNavActivate(): move the navigation cursor to an item and activate it with Space. Needs navigation. */
item_nav_activate :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    nav_activate_id(ctx, get_id(ctx, ref))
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
