package ui_retained

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * Drag and drop: nodes that can be dragged (set_drag), and nodes they can be dropped on (set_drop), which have a
 * Dropped event as one is.
 *
 * By the mouse it's ImGui's own drag and drop, so a program's ImGui code can take what's dragged as well: its payload's
 * type is DRAG_PAYLOAD, and its data a Handle. By the keyboard or a gamepad, activating a node picks it up; then only
 * what takes it can be moved to, activating one of those drops it there, and Escape, a pad's cancel, or activating it
 * again puts it back. A Button whose click does something is clicked instead: pick_up is for its action to call.
 *
 * What's dragged stays where it is, in the state States_Dragged, and a copy of what it drew is at the pointer, or by
 * what it would be dropped on: a theme that gives that state an opacity of 0 has it leave its place. Dropping moves
 * nothing by itself: that's for the program to do, on Dropped.
 */

/** The type of the ImGui payload of a node dragged by the mouse, whose data is its Handle. */
DRAG_PAYLOAD :: "ui_retained"

/** What a node's being dragged by. */
DraggedBy :: enum #backed_by(u8) {
    /** None is. */
    Nothing,
    /** The mouse, its button down. */
    Mouse,
    /** The keyboard, a gamepad, or pick_up. */
    Keys,
}

/** A UI's drag. */
Drag :: struct {
    /** What's dragged; none's while by is Nothing. */
    node : Handle,
    by : DraggedBy,
    /** What it'd be dropped on now, as last submitted; none's for nothing. */
    target : Handle,
    /** The same, as it's submitted. */
    next_target : Handle,
    /** Where the mouse took hold of it, from its corner, in pixels. */
    grip : imgui.ImVec2,
    /** Where its copy was last drawn, from its place, in pixels. */
    offset : imgui.ImVec2,
    /** Whether it's been dropped in this frame. */
    dropped : bool,
    /** Whether pick_up has just been called, so what to move to is still to be found. */
    begun : bool,
    /** Whether the mouse's was put back, so ImGui's is to end too. */
    ended : bool,
    /** What to give the navigation cursor to as it's submitted; none's for nothing. */
    focus : Handle,
    /** In which of the UI's frames that was asked. */
    focus_frame : u64,
}

/**
 * Have a node be one that can be dragged, or not.
 *
 * @param ui The UI.
 * @param handle The node: a Box, Label, Image, Button or Checkbox that isn't a surface. All but the last two become
 *     something the keyboard and gamepads can move to.
 * @param kind What it is to what it's dropped on, like "card": one word, copied; empty for not to be dragged.
 * @param value What it says of itself to the program, like which card, copied; drag_value gives it.
 * @return False if it's gone, or can't be dragged.
 */
set_drag :: fn(ui : ptr[mut Ui], handle : Handle, kind : string, value : string = "") -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE || (kind.count > 0 && !can_be_dragged(node_at(ui, index))) {
        return false
    }
    made :: node_at(ui, index)
    replace_text(&made.drag, kind)
    replace_text(&made.drag_value, value)
    return true
}

/**
 * Have a node take what's dropped on it, or not. The smallest that takes it does, of those it's over.
 *
 * @param ui The UI.
 * @param handle The node, of any kind, a surface too; but only the mouse can drop on a TextInput, an Immediate or a
 *     DockSpace.
 * @param kinds The kinds of what it takes, spaces between, copied; empty for none. What's right just now may be less
 *     than what's right ever: change it as the program's data does.
 * @return False if it's gone.
 */
set_drop :: fn(ui : ptr[mut Ui], handle : Handle, kinds : string) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    replace_text(&node_at(ui, index).drop, kinds)
    return true
}

/**
 * What set_drag was told a node says of itself; if that's empty, its id. Empty if it's gone. Good until it's changed.
 */
drag_value :: fn(ui : ptr[Ui], handle : Handle) -> string {
    made :: get(ui, handle) or_return ""
    return if made.drag_value.count > 0 { made.drag_value } else { made.id }
}

/** The node being dragged; none's if none is. */
dragged :: fn(ui : ptr[Ui]) -> Handle {
    return ui.drag.node
}

/**
 * Whether a node can be dropped on another now: it's of a kind that takes, which isn't it or in it, and whose action
 * for Dropped, if it has one, can run.
 */
takes_drop :: fn(ui : ptr[mut Ui], onto : Handle, node : Handle) -> bool {
    index :: index_of(ui, onto)
    from :: index_of(ui, node)
    if index == NO_NODE || from == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    if made.drop.count == 0 || !has_word(made.drop, node_at(ui, from).drag) {
        return false
    }
    at := index
    loop {
        if at == NO_NODE {
            break
        }
        if at == from {
            return false
        }
        at = node_at(ui, at).parent
    }
    actions :: ui.actions or_return true
    action :: made.bindings[kind_index(.Dropped)].action
    return action == NO_ACTION || is_enabled(actions, action)
}

/**
 * Pick a node up, as activating it by the keyboard does, in the place of one that's being dragged: for a draggable
 * Button's action, or for playing by clicks alone, as the mouse can click what it's to be dropped on. A click elsewhere
 * puts it back.
 *
 * @return False if it's gone, isn't shown, or can't be dragged.
 */
pick_up :: fn(ui : ptr[mut Ui], handle : Handle) -> bool {
    made :: get(ui, handle) or_return false
    if made.drag.count == 0 || !made.shown || made.hidden {
        return false
    }
    ui.drag = Drag.{node = handle, by = .Keys, begun = true}
    return true
}

/** Put back what's being dragged, dropping it on nothing; nothing if none is. */
put_back :: fn(ui : ptr[mut Ui]) {
    ended := ui.drag.ended
    if ui.drag.by == .Keys {
        focus_on(ui, ui.drag.node)
    }
    else if ui.drag.by == .Mouse {
        // From where it was let go of, over its look's time
        made :: node_at(ui, ui.drag.node.index)
        by :: ui.drag.offset / ui.scale
        _ = animate(ui, ui.drag.node, Pose.{move_x = by.x, move_y = by.y}, made.look.time, made.look.ease)
        ended = true
    }
    end_drag(ui)
    ui.drag.ended = ended
}

// ---- Its own

/** Copy a text over another, which is freed. */
replace_text :: fn(text : ptr[mut string], new_text : string) {
    if strings.equal(text^, new_text) {
        return void
    }
    copied :: copy_text(new_text)
    free_text(text^)
    text^ = copied
}

/** Whether a word's one of those in a text, spaces between; an empty one never is. */
has_word :: fn(words : string, word : string) -> bool {
    bytes :: string_bytes(words)
    start := cast[usize](0)
    for i in cast[usize](0)..=bytes.count {
        if i < bytes.count && bytes[i] != ' ' {
            continue
        }
        if start < i && i <= bytes.count && strings.equal(string_of_bytes(bytes[start..<i]), word) {
            return true
        }
        start = i + 1
    }
    return false
}

/** Whether set_drag can be told of a node. */
can_be_dragged :: fn(made : ptr[Node]) -> bool {
    if made.parent == NO_NODE {
        return false
    }
    match made.spec.kind {
        case .Box, .Label, .Image, .Button, .Checkbox => return true
        case _ => return false
    }
}

/** Forget the drag, but what's to have the navigation cursor. */
end_drag :: fn(ui : ptr[mut Ui]) {
    ui.drag = Drag.{focus = ui.drag.focus, focus_frame = ui.drag.focus_frame}
}

/** Give a node the navigation cursor when it's next submitted, if that's soon. */
focus_on :: fn(ui : ptr[mut Ui], node : Handle) {
    ui.drag.focus = node
    ui.drag.focus_frame = ui.frames
}

/** Whether a node takes what's being dragged, and can be used; false if nothing is. */
takes_dragged :: fn(ui : ptr[mut Ui], index : u32, disabled : bool) -> bool {
    return ui.drag.by != .Nothing && !disabled && ui.inert == 0 && takes_drop(ui, handle_of(ui, index), ui.drag.node)
}

/** Before a frame's submitted: end a drag that can't go on, or that Escape or a pad's cancel puts back. */
continue_drag :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    drag :: &ui.drag
    if drag.ended {
        // With the button still down, it'd be dragged again
        drag.ended = false
        if g.drag_drop_active {
            if g.active_id == g.drag_drop_payload.source_id {
                imgui.clear_active_id(g)
            }
            imgui.clear_drag_drop(g)
        }
    }
    if drag.by == .Nothing {
        return void
    }
    cancel :: imgui.imgui_key_nav_gamepad_cancel(g)
    by_escape :: imgui.is_key_pressed(g, .Escape, false)
    stopped :: by_escape || (drag.by == .Keys && imgui.is_key_pressed(g, cancel, false))
    there :: match get(ui, drag.node) {
        case Some(made) => made.shown && !made.hidden && made.drag.count > 0
        case None => false
    }
    if drag.by == .Mouse && !g.drag_drop_active {
        // Something else has ended ImGui's
        end_drag(ui)
        return void
    }
    if stopped || !there {
        if stopped {
            // Taken, or it'd close a menu too
            lock :: imgui.ImGuiInputFlags_LockThisFrame
            imgui.set_key_owner(g, if by_escape { .Escape } else { cancel }, imgui.im_hash_str(DRAG_PAYLOAD, 0), lock)
        }
        if drag.by == .Mouse {
            imgui.clear_drag_drop(g)
            imgui.clear_active_id(g)
        }
        if there {
            put_back(ui)
        }
        else {
            end_drag(ui)
        }
        return void
    }
    if drag.by != .Keys {
        return void
    }
    // ImGui's navigation would leave a scroll area, or drop its cursor, for these
    owner :: imgui.im_hash_str(DRAG_PAYLOAD, 0)
    imgui.set_key_owner(g, .Escape, owner)
    imgui.set_key_owner(g, cancel, owner)
    if !drag.begun {
        return void
    }
    drag.begun = false
    if !g.nav_cursor_visible {
        return void
    }
    // The arrow keys don't leave a window: with nothing in this one to move to, start from what's in another
    home :: surface_of(ui, drag.node.index)
    other := NO_NODE
    for i in cast[u32](0)..<cast[u32](ui.nodes.count) {
        made :: node_at(ui, i)
        if !made.shown || made.drop.count == 0 || (made.states & States_Disabled) != 0 {
            continue
        }
        surface :: surface_of(ui, i)
        if !takes_drop(ui, handle_of(ui, i), drag.node) || group_of(ui, surface) != ui.modals {
            continue
        }
        if surface == home {
            return void
        }
        if other == NO_NODE {
            other = i
        }
    }
    if other != NO_NODE {
        focus_on(ui, handle_of(ui, other))
    }
}

/** Once a frame's submitted: end a drag that's been let go of. */
finish_drag :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    drag :: &ui.drag
    if drag.focus.generation != 0 && ui.frames > drag.focus_frame + 2 {
        drag.focus = Handle.{}
    }
    if drag.by == .Nothing {
        return void
    }
    drag.target = drag.next_target
    drag.next_target = Handle.{}
    if drag.dropped {
        if drag.by == .Keys && g.nav_cursor_visible {
            // Wherever it goes
            focus_on(ui, drag.node)
        }
        end_drag(ui)
        return void
    }
    let_go :: if drag.by == .Mouse {
        !imgui.drag_drop_mouse_down(g, g.drag_drop_mouse_button)
    }
    else {
        g.io.mouse_released[0]
    }
    if let_go {
        put_back(ui)
    }
}

/** Drop what's being dragged on a node: its event, once everything's submitted. */
drop_on :: fn(ui : ptr[mut Ui], index : u32) {
    runtime.array_add(&ui.events, Event.{node = handle_of(ui, index), kind = .Dropped, dragged = ui.drag.node})
    ui.drag.dropped = true
}

/** The ImGui ID a node is dropped on by: its own, but for those that are windows, whose that is. */
drop_id :: fn(made : ptr[Node]) -> imgui.ImGuiID {
    window :: made.parent == NO_NODE || made.spec.kind == .Scroll
    return if window { imgui.im_hash_str("drop area", made.imgui_id) } else { made.imgui_id }
}

/**
 * Begin dragging the item just submitted, a node's, if the mouse is.
 *
 * @param index The node, which can be dragged.
 */
drag_item :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32) {
    flags :: imgui.ImGuiDragDropFlags_SourceNoPreviewTooltip
    if !imgui.begin_drag_drop_source(g, flags) {
        return void
    }
    node := handle_of(ui, index)
    _ = imgui.set_drag_drop_payload(g, DRAG_PAYLOAD, &node, size_of(Handle))
    imgui.end_drag_drop_source(g)
    if ui.drag.by == .Mouse {
        return void
    }
    button :: min(cast[usize](max(g.drag_drop_mouse_button, 0)), imgui.ImGuiMouseButton_COUNT - 1)
    ui.drag = Drag.{node = node, by = .Mouse, grip = g.io.mouse_clicked_pos[button] - node_at(ui, index).rect.min}
}

/**
 * What a node is to the drag, as States: what's dragged, one that takes it, and by the mouse, whether it'd be dropped
 * there. It's dropped there if the mouse lets it go.
 */
drag_states :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, disabled : bool) -> States {
    drag :: &ui.drag
    if drag.by == .Nothing {
        return States_None
    }
    node :: handle_of(ui, index)
    if node.index == drag.node.index && node.generation == drag.node.generation {
        return States_Dragged
    }
    if !takes_dragged(ui, index, disabled) {
        return States_None
    }
    states := States_Accepting
    made :: node_at(ui, index)
    if drag.by == .Mouse && imgui.begin_drag_drop_target_custom(g, made.rect, drop_id(made)) {
        flags :: imgui.ImGuiDragDropFlags_AcceptBeforeDelivery | imgui.ImGuiDragDropFlags_AcceptNoDrawDefaultRect
        match imgui.accept_drag_drop_payload(g, DRAG_PAYLOAD, flags) {
            case Some(payload) => {
                if payload.preview {
                    states |= States_Targeted
                    drag.next_target = node
                }
                if payload.delivery {
                    drop_on(ui, index)
                }
            }
            case None => {}
        }
        imgui.end_drag_drop_target(g)
    }
    return states
}

/**
 * What a node that's an item is as keys carry something: whether that can be dropped on it, by the keyboard or a click.
 *
 * @param pressed Whether it's activated.
 * @param on Whether it has the navigation cursor, or the mouse over it.
 * @return States_Targeted if it'd be dropped here.
 */
carry_over :: fn(ui : ptr[mut Ui], index : u32, disabled : bool, pressed : bool, on : bool) -> States {
    if ui.drag.by != .Keys || !takes_dragged(ui, index, disabled) {
        return States_None
    }
    if pressed {
        drop_on(ui, index)
    }
    if on {
        ui.drag.next_target = handle_of(ui, index)
        return States_Targeted
    }
    return States_None
}

/** The flags of a node's item: while keys carry something, they move only to what takes it, and to it. */
item_flags :: fn(ui : ptr[mut Ui], index : u32, disabled : bool) -> imgui.ImGuiItemFlags {
    aside :: ui.drag.by == .Keys && index != ui.drag.node.index && !takes_dragged(ui, index, disabled)
    return if aside { imgui.ImGuiItemFlags_NoNav } else { imgui.ImGuiItemFlags_None }
}

/** Give the item just submitted, a node's, the navigation cursor, if that's been asked. */
take_focus :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, id : imgui.ImGuiID) {
    asked :: ui.drag.focus
    if asked.generation == 0 || index_of(ui, asked) != index {
        return void
    }
    ui.drag.focus = Handle.{}
    imgui.set_focus_id(g, id, imgui.get_current_window(g))
    imgui.set_nav_cursor_visible(g, true)
}

/**
 * Submit the item of a node that isn't a control, if it can be dragged, or keys carry something it takes: under what's
 * in it, whose own items have the mouse first. Before anything of it's drawn.
 *
 * @return Its states: focused, hovered, held, and carry_over's.
 */
submit_handle :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, disabled : bool) -> States {
    made :: node_at(ui, index)
    draggable :: made.drag.count > 0
    if !draggable && !(ui.drag.by == .Keys && takes_dragged(ui, index, disabled)) {
        return States_None
    }
    id :: drop_id(made)
    imgui.begin_disabled(g, disabled || ui.inert > 0)
    imgui.set_next_item_allow_overlap(g)
    hovered := false
    held := false
    pressed := false
    if imgui.item_add(g, made.rect, id, null, item_flags(ui, index, disabled)) {
        pressed = imgui.button_behavior(g, made.rect, id, &hovered, &held)
        take_focus(ui, g, index, id)
        if draggable && !disabled {
            drag_item(ui, g, index)
        }
    }
    imgui.end_disabled(g)
    imgui.imgui_test_engine_item_info(g, id, made.id, g.last_item_data.status_flags)
    if disabled {
        return States_None
    }
    focused :: g.nav_id == id && g.nav_cursor_visible
    states := carry_over(ui, index, disabled, pressed, focused || hovered)
    if pressed && !ui.drag.dropped && draggable {
        activate_draggable(ui, g, index, id)
    }
    if focused {
        states |= States_Focused
    }
    if hovered {
        states |= States_Hovered
    }
    if held {
        states |= States_Held
    }
    return states
}

/** Whether a key that activates a Button picks it up, not clicks it: if it's draggable, and a click does nothing. */
picks_up :: fn(g : ptr[imgui.ImGuiContext], made : ptr[Node]) -> bool {
    return made.drag.count > 0
        && g.nav_activate_id == made.imgui_id
        && made.bindings[kind_index(.Clicked)].action == NO_ACTION
}

/** Pick up a draggable node that's activated, by a key and not a click, or put it back if it's picked up already. */
activate_draggable :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, id : imgui.ImGuiID) {
    if g.nav_activate_id != id {
        return void
    }
    if ui.drag.by == .Keys && ui.drag.node.index == index {
        put_back(ui)
    }
    else {
        _ = pick_up(ui, handle_of(ui, index))
    }
}

/**
 * Draw a copy of what a node that's dragged has just drawn, over everything: where the mouse holds it, or carried by
 * keys, on what it'd be dropped on. What a scroll area in it drew isn't in it.
 *
 * @param before What there was before it drew.
 */
draw_dragged :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], made : ptr[Node], before : ptr[Drawn]) {
    drag :: &ui.drag
    size :: made.rect.max - made.rect.min
    corner := made.rect.min
    if drag.by == .Mouse {
        corner = g.io.mouse_pos - drag.grip
    }
    else if !g.nav_cursor_visible && imgui.is_mouse_pos_valid(g, &g.io.mouse_pos) {
        corner = g.io.mouse_pos - size * 0.5
    }
    else {
        match get(ui, drag.target) {
            case Some(target) => corner = (target.rect.min + target.rect.max - size) * 0.5
            case None => {}
        }
        // Lifted off what's under it
        lift :: 6 * ui.scale
        corner = f32.[corner.x + lift, corner.y - lift]
    }
    drag.offset = corner - made.rect.min
    list :: before.list
    front :: imgui.get_foreground_draw_list(g)
    whole :: list.cmd_header.clip_rect
    for i in max(before.commands, 1) - 1..<list.cmd_buffer.count {
        if i >= list.cmd_buffer.count {
            break
        }
        command :: list.cmd_buffer[i]
        first :: max(cast[usize](command.idx_offset), before.indices)
        end :: cast[usize](command.idx_offset) + cast[usize](command.elem_count)
        if command.user_callback is_some || first >= end {
            continue
        }
        clip :: command.clip_rect
        if clip.x == whole.x && clip.y == whole.y && clip.z == whole.z && clip.w == whole.w {
            imgui.draw_list_push_clip_rect_full_screen(front)
        }
        else {
            low :: f32.[clip.x, clip.y] + drag.offset
            imgui.draw_list_push_clip_rect(front, low, f32.[clip.z, clip.w] + drag.offset)
        }
        imgui.draw_list_push_texture(front, command.tex_ref)
        copy_triangles(list, front, first, end, command.vtx_offset, drag.offset)
        imgui.draw_list_pop_texture(front)
        imgui.draw_list_pop_clip_rect(front)
    }
}

/** How many indexes copy_triangles copies at once: under what 16 bits count, and whole triangles. */
COPIED_AT_ONCE :: 30_000

/** Copy the triangles of some of a draw list's indexes to another's, moved; each with vertices of its own. */
copy_triangles :: fn(
    from : ptr[imgui.ImDrawList],
    to : ptr[mut imgui.ImDrawList],
    first : usize,
    end : usize,
    vertices : u32,
    offset : imgui.ImVec2
) {
    at := first
    loop {
        if at >= end {
            break
        }
        count :: min(end - at, COPIED_AT_ONCE)
        imgui.draw_list_prim_reserve(to, cast[i32](count), cast[i32](count))
        for i in at..<at + count {
            index :: if i < from.idx_buffer.count { cast[usize](from.idx_buffer[i]) } else { cast[usize](0) }
            place :: index + cast[usize](vertices)
            vertex :: if place < from.vtx_buffer.count { from.vtx_buffer[place] } else { imgui.ImDrawVert.{} }
            if (i - at) % 3 == 0 {
                next :: to.vtx_current_idx
                imgui.im_append_tri(to, next, next + 1, next + 2)
            }
            imgui.im_append_vtx(to, vertex.pos.x + offset.x, vertex.pos.y + offset.y, vertex.uv, vertex.col)
        }
        at += count
    }
}
