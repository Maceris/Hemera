package ui_retained

import runtime from "base:runtime"
import text_buffer from "std:text_buffer"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"

/*
 * Which surfaces are over which, and who has the input: layers, modals and what's behind them, tooltips shown by
 * hovering, and surfaces that close themselves.
 *
 * A shown modal starts a group of its own, over everything shown before it; a surface attached to a node in a modal,
 * directly or through others, is in its group. Only the top group has the mouse and the keyboard.
 */

/** The backdrop's window, unless Ui.backdrop says otherwise: no surface's, as no id has a space. */
BACKDROP :: "ui_retained backdrop"

/** How many places a group has in a window's rank: see rank_of. */
GROUP_RANKS : u32 : 40
/** How many of those a layer has: one for each surface attached to another, as deep as they're told apart. */
LAYER_RANKS : u32 : 8

/** A window ui_retained submitted, and its rank among them. */
RankedWindow :: struct {
    /** Its ImGui ID. */
    id : imgui.ImGuiID,
    /** Its rank: those of higher ones are drawn over it. */
    rank : u32,
}

/** Whether a surface is modal: attached ones never are. */
is_modal :: fn(made : ptr[Node]) -> bool {
    return made.placement.modal && made.placement.attached.generation == 0 && !made.placement.window
}

/** Whether a surface shows only while the node it's attached to is hovered. */
is_tooltip :: fn(made : ptr[Node]) -> bool {
    return made.placement.show == .Hovered && made.placement.attached.generation != 0
}

/** The surface a node's in: itself, for a surface. */
surface_of :: fn(ui : ptr[mut Ui], index : u32) -> u32 {
    at := index
    loop {
        parent :: node_at(ui, at).parent
        if parent == NO_NODE {
            return at
        }
        at = parent
    }
}

/** The surface with the node another's attached to, or for a window, with its dock space; or NO_NODE. */
attached_to :: fn(ui : ptr[mut Ui], index : u32) -> u32 {
    placement :: &node_at(ui, index).placement
    target :: index_of(ui, if placement.window { placement.dock } else { placement.attached })
    return if target == NO_NODE { NO_NODE } else { surface_of(ui, target) }
}

/** Whether a surface is another, or attached to a node in it, directly or through others. Neither NO_NODE's in any. */
belongs_to :: fn(ui : ptr[mut Ui], index : u32, other : u32) -> bool {
    at := index
    for step in cast[usize](0)..=ui.surfaces.count {
        if at == NO_NODE {
            return false
        }
        if at == other {
            return true
        }
        at = attached_to(ui, at)
    }
    return false
}

/** Which modal's group a surface is in, from 1 for the first shown; 0 for none's. */
group_of :: fn(ui : ptr[mut Ui], index : u32) -> u32 {
    at := index
    for step in cast[usize](0)..=ui.surfaces.count {
        if at == NO_NODE {
            return 0
        }
        if is_modal(node_at(ui, at)) {
            return node_at(ui, at).modal
        }
        at = attached_to(ui, at)
    }
    return 0
}

/**
 * A surface's rank: its group's, over which its layer's; a tooltip's is over every layer. In a layer, an attached one
 * is over what it's attached to, whose layer it's in if that's higher. 0 in a group is its backdrop's.
 */
rank_of :: fn(ui : ptr[mut Ui], index : u32) -> u32 {
    layer : u32 = 0
    depth : u32 = 0
    at := index
    for step in cast[usize](0)..=ui.surfaces.count {
        if at == NO_NODE {
            break
        }
        made :: node_at(ui, at)
        own : u32 = match made.placement.layer {
            case .Background => 1
            case .Normal => 2
            case .Front => 3
        }
        layer = max(layer, own)
        at = attached_to(ui, at)
        if at != NO_NODE {
            depth += 1
        }
    }
    if is_tooltip(node_at(ui, index)) {
        layer = 4
    }
    return group_of(ui, index) * GROUP_RANKS + layer * LAYER_RANKS + min(depth, LAYER_RANKS - 1)
}

/** The shown surface whose window has an ID, or NO_NODE. */
surface_of_window :: fn(ui : ptr[mut Ui], id : imgui.ImGuiID) -> u32 {
    for index in ui.shown_surfaces {
        if node_at(ui, index).imgui_id == id {
            return index
        }
    }
    return NO_NODE
}

/** The surface under the mouse, its scroll areas' windows counted as it; NO_NODE for another window, or none. */
surface_under_mouse :: fn(ui : ptr[mut Ui], g : ptr[imgui.ImGuiContext]) -> u32 {
    window :: g.hovered_window or_return NO_NODE
    root :: window.root_window or_else window
    return surface_of_window(ui, root.id)
}

/** Whether the mouse is over a node, and nothing of another surface or scrolled over it. */
mouse_over :: fn(ui : ptr[mut Ui], g : ptr[imgui.ImGuiContext], index : u32) -> bool {
    if index == NO_NODE || surface_under_mouse(ui, g) != surface_of(ui, index) {
        return false
    }
    mouse :: g.io.mouse_pos
    at := index
    loop {
        made :: node_at(ui, at)
        // The node itself, and the scroll areas it's in, which hide what's outside them
        if at == index || made.spec.kind == .Scroll {
            rect :: made.rect
            if mouse.x < rect.min.x || mouse.x >= rect.max.x || mouse.y < rect.min.y || mouse.y >= rect.max.y {
                return false
            }
        }
        if made.parent == NO_NODE {
            return true
        }
        at = made.parent
    }
}

// ---- Laid out

/** Before a layout: remove the tooltips of nodes that are gone. */
drop_tooltips :: fn(ui : ptr[mut Ui]) {
    i := cast[usize](0)
    loop {
        if i >= ui.surfaces.count {
            break
        }
        index :: surface_at(ui, i)
        made :: node_at(ui, index)
        if is_tooltip(made) && get(ui, made.placement.attached) is_none {
            unlink(ui, index)
            free_tree_from(ui, index)
            // Its own may be before it
            i = 0
        }
        else {
            i += 1
        }
    }
}

/** After a layout: number what's newly shown and the modals, and close what closes with the node it's attached to. */
note_shown :: fn(ui : ptr[mut Ui]) {
    ui.modals = 0
    for i in cast[usize](0)..<ui.surfaces.count {
        index :: surface_at(ui, i)
        made :: node_at(ui, index)
        if !made.shown || made.hidden {
            made.opened = 0
            if made.placement.closes && !made.hidden && made.placement.attached.generation != 0 && !is_tooltip(made) {
                // Laid out already without it, so there's nothing to do again
                made.hidden = true
                emit(ui, handle_of(ui, index), .Closed)
            }
        }
        else if made.opened == 0 {
            ui.openings += 1
            made.opened = ui.openings
        }
    }
    for index in ui.shown_surfaces {
        made :: node_at(ui, index)
        // One that's leaving stays over what it was over, but has nothing's input
        if is_modal(made) && !made.hidden {
            ui.modals += 1
            made.modal = 0
            for other in ui.shown_surfaces {
                also :: node_at(ui, other)
                if is_modal(also) && !also.hidden && also.opened <= made.opened {
                    made.modal += 1
                }
            }
        }
    }
}

// ---- Closing

/** Hide a surface that closes itself, saying so. */
close :: fn(ui : ptr[mut Ui], index : u32) {
    hide(ui, index)
    emit(ui, handle_of(ui, index), .Closed)
}

/** Whether a surface on the display now closes by itself, and has the input. */
can_close :: fn(ui : ptr[mut Ui], index : u32) -> bool {
    made :: node_at(ui, index)
    return made.placement.closes
        && !made.placement.window
        && made.shown
        && !made.hidden
        && made.rect.max.x > made.rect.min.x
        && !is_tooltip(made)
        && group_of(ui, index) == ui.modals
}

/**
 * Close what Escape, or a press of the mouse outside it, closes: before the frame's laid out, by where things were in
 * the last. Escape closes one, the last opened; a press, every one it's outside of.
 */
close_surfaces :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    last := NO_NODE
    for index in ui.shown_surfaces {
        if can_close(ui, index) && (last == NO_NODE || node_at(ui, index).opened > node_at(ui, last).opened) {
            last = index
        }
    }
    if last == NO_NODE {
        return void
    }
    // ImGui's own popups come first: Escape has closed one if one was open. With a tool focused, it's the tool's
    focused :: match g.nav_window {
        case Some(window) => is_tools(ui, window)
        case None => false
    }
    if !ui.popup_open && !focused && imgui.is_key_pressed(g, .Escape, false) && !edits_text_in(ui, g, last) {
        // Taken, or a TextInput being edited elsewhere would undo what's typed too
        imgui.set_key_owner(g, .Escape, node_at(ui, last).imgui_id, imgui.ImGuiInputFlags_LockThisFrame)
        close(ui, last)
        return void
    }
    pressed := false
    for clicked, i in g.io.mouse_clicked {
        // One that's locked is no click for anyone: a key binding's being picked
        key :: cast[imgui.ImGuiKey](cast[i32](imgui.ImGuiKey.MouseLeft) + cast[i32](i))
        if clicked && imgui.test_key_owner(g, key, imgui.ImGuiKeyOwner_Any) {
            pressed = true
        }
    }
    if !pressed {
        return void
    }
    match g.hovered_window {
        case Some(window) => {
            root :: window.root_window or_else window
            // A press on a tool leaves the program's as it was, to be looked at
            if (root.flags & imgui.ImGuiWindowFlags_Popup) != 0 || is_tools(ui, window) {
                return void
            }
        }
        case None => {}
    }
    under :: surface_under_mouse(ui, g)
    // Which stay is found before any's closed: closing one mustn't change what another belongs to
    for i in cast[usize](0)..<ui.shown_surfaces.count {
        index :: if i < ui.shown_surfaces.count { ui.shown_surfaces[i] } else { NO_NODE }
        /*
         * A press on the node it's attached to is that node's to handle: closed here, a menu's button would open it
         * again
         */
        target :: index_of(ui, node_at(ui, index).placement.attached)
        if can_close(ui, index) && !belongs_to(ui, under, index) && !mouse_over(ui, g, target) {
            close(ui, index)
        }
    }
}

/** Whether a surface that isn't a tooltip is attached to a node, shown or not. */
opens_surface :: fn(ui : ptr[mut Ui], node : Handle) -> bool {
    for index in ui.surfaces {
        made :: node_at(ui, index)
        attached :: made.placement.attached
        if attached.generation == node.generation && attached.index == node.index && !is_tooltip(made) {
            return true
        }
    }
    return false
}

/**
 * Close the surfaces a click in them closes, for the frame's clicks, before their actions run: an action may remove
 * what was clicked, or open something else.
 */
close_clicked :: fn(ui : ptr[mut Ui]) {
    // Closing adds events after these
    for i in cast[usize](0)..<ui.events.count {
        event :: if i < ui.events.count { ui.events[i] } else { Event.{} }
        index :: index_of(ui, event.node)
        if event.kind != .Clicked || index == NO_NODE || opens_surface(ui, event.node) {
            continue
        }
        at := surface_of(ui, index)
        for step in cast[usize](0)..=ui.surfaces.count {
            if at == NO_NODE || !node_at(ui, at).placement.closes_clicked {
                break
            }
            if !node_at(ui, at).hidden {
                close(ui, at)
            }
            at = attached_to(ui, at)
        }
    }
}

/** Whether text's being edited in a surface, or in one attached to it: Escape's the editing's then. */
edits_text_in :: fn(ui : ptr[mut Ui], g : ptr[imgui.ImGuiContext], index : u32) -> bool {
    if g.active_id == 0 || g.input_text_state.id != g.active_id {
        return false
    }
    window :: g.active_id_window or_return false
    root :: window.root_window or_else window
    return belongs_to(ui, surface_of_window(ui, root.id), index)
}

// ---- Submitted

/** Count how long a tooltip's node has been hovered, or under the navigation cursor; whether it's been long enough. */
tooltip_due :: fn(ui : ptr[mut Ui], g : ptr[imgui.ImGuiContext], made : ptr[mut Node]) -> bool {
    target :: index_of(ui, made.placement.attached)
    states :: node_at(ui, target).states
    kind :: node_at(ui, target).spec.kind
    // A TextInput's focused for as long as it's typed in, which a tooltip would be in the way of
    focused :: (states & States_Focused) != 0 && kind != .TextInput
    if g.active_id != 0 || !(focused || mouse_over(ui, g, target)) {
        made.hovered_for = 0
        return false
    }
    made.hovered_for += g.io.delta_time
    return made.hovered_for >= made.placement.delay
}

/** Submit the backdrop, under the top modal and over the rest: it takes the mouse from what's under it, and dims it. */
submit_backdrop :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    // As much of it's seen as of the modal, or once there's none, of the last to leave
    seen := cast[f32](0)
    for index in ui.shown_surfaces {
        made :: node_at(ui, index)
        if is_modal(made) && (made.modal == ui.modals && !made.hidden || ui.modals == 0) {
            seen = made.pose.opacity
        }
    }
    if ui.modals == 0 && seen == 0 {
        return void
    }
    flags := imgui.ImGuiWindowFlags_NoDecoration
        | imgui.ImGuiWindowFlags_NoMove
        | imgui.ImGuiWindowFlags_NoSavedSettings
        | imgui.ImGuiWindowFlags_NoDocking
        | imgui.ImGuiWindowFlags_NoBackground
        | imgui.ImGuiWindowFlags_NoScrollWithMouse
        | imgui.ImGuiWindowFlags_NoFocusOnAppearing
        | imgui.ImGuiWindowFlags_NoBringToFrontOnFocus
        | imgui.ImGuiWindowFlags_NoNav
    if ui.modals == 0 {
        flags |= imgui.ImGuiWindowFlags_NoInputs
    }
    imgui.set_next_window_pos(g, f32.[0, 0])
    imgui.set_next_window_size(g, ui.display)
    imgui.push_style_var_float(g, .WindowBorderSize, 0)
    open :: imgui.begin(g, ui.backdrop, null, flags)
    imgui.pop_style_var(g)
    if open {
        look :: look_of(&ui.theme, .Box, "backdrop", States_None)
        imgui.draw_list_add_rect_filled(
            imgui.get_window_draw_list(g),
            f32.[0, 0],
            ui.display,
            faded(look.background, seen)
        )
    }
    imgui.end(g)
}

/**
 * Put the windows back in the order of their ranks, if a click or one appearing has changed it. Only those that must
 * are moved, and ImGui's open popups stay over them all.
 */
order_windows :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    runtime.array_reset(&ui.ranked)
    backdrop :: imgui.im_hash_str(ui.backdrop, 0)
    highest : u32 = 0
    // The lowest rank that's over a higher
    wrong : u32 = 0xffff_ffff
    // Whether a window that isn't the UI's is over one that is
    under := false
    for window in g.windows {
        if window.dock_is_active && (window.flags & imgui.ImGuiWindowFlags_ChildWindow) != 0 {
            // Docked: it goes with what it's docked in
            continue
        }
        index := surface_of_window(ui, window.id)
        if index == NO_NODE && (window.flags & imgui.ImGuiWindowFlags_DockNodeHost) != 0 {
            index = window_docked_in(ui, g, window.id)
        }
        if index == NO_NODE && (window.id != backdrop || ui.modals == 0) {
            under = under || (ui.ranked.count > 0 && window.active && is_over(window))
            continue
        }
        rank :: if index == NO_NODE { ui.modals * GROUP_RANKS } else { rank_of(ui, index) }
        runtime.array_add(&ui.ranked, RankedWindow.{id = window.id, rank = rank})
        if rank < highest {
            wrong = min(wrong, rank)
        }
        highest = max(highest, rank)
    }
    if ui.on_top && under {
        wrong = 0
    }
    if wrong == 0xffff_ffff {
        return void
    }
    // Those over it brought to the front, rank by rank, each rank's own in the order they were
    for rank in wrong + 1..=highest {
        for each in ui.ranked {
            if each.rank == rank {
                match imgui.find_window_by_id(g, each.id) {
                    case Some(window) => imgui.bring_window_to_display_front(g, window)
                    case None => {}
                }
            }
        }
    }
    for i in cast[usize](0)..<g.open_popup_stack.count {
        popup :: if i < g.open_popup_stack.count { g.open_popup_stack[i].window } else { null }
        match popup {
            case Some(window) => imgui.bring_window_to_display_front(g, window)
            case None => {}
        }
    }
}

/** Whether a window's one a tool's would have to be brought over: not a child, a popup or a tooltip. */
is_over :: fn(window : ptr[imgui.ImGuiWindow]) -> bool {
    aside :: imgui.ImGuiWindowFlags_ChildWindow | imgui.ImGuiWindowFlags_Popup | imgui.ImGuiWindowFlags_Tooltip
    return (window.flags & aside) == 0
}

/**
 * Have a tool's UI, drawn over another's, keep the keyboard while that has a modal up, which would take it back, and
 * what's done to the tool, a press or Escape, close none of the other's surfaces.
 *
 * @param ui The program's UI.
 * @param tool The tool's; it must last until remove_tool, or ui's freed.
 */
add_tool :: fn(ui : ptr[mut Ui], tool #escaping : ptr[mut Ui]) {
    runtime.array_add(&ui.tools, tool)
}

/** Whether a window's a tool's (add_tool), its backdrop too. */
is_tools :: fn(ui : ptr[mut Ui], window : ptr[mut imgui.ImGuiWindow]) -> bool {
    root :: window.root_window or_else window
    for tool in ui.tools {
        backdrop :: tool.modals != 0 && root.id == imgui.im_hash_str(tool.backdrop, 0)
        if backdrop || surface_of_window(tool, root.id) != NO_NODE {
            return true
        }
    }
    return false
}

/** Undo add_tool; nothing if it wasn't called. */
remove_tool :: fn(ui : ptr[mut Ui], tool : ptr[mut Ui]) {
    for each, i in ui.tools {
        if each == tool {
            runtime.array_remove(&ui.tools, i)
            return void
        }
    }
}

/** A surface that's docked in the window ImGui makes to hold several that float together; NO_NODE for none. */
window_docked_in :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], host : imgui.ImGuiID) -> u32 {
    for index in ui.shown_surfaces {
        made :: node_at(ui, index)
        if !made.placement.window {
            continue
        }
        window :: imgui.find_window_by_id(g, made.imgui_id) or_continue
        root :: window.root_window_dock_tree or_continue
        if window.active && root.id == host {
            return index
        }
    }
    return NO_NODE
}

/** Give the keyboard back to the top modal, if anything but its group or a popup of ImGui's has it. */
hold_focus :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    if ui.modals == 0 {
        return void
    }
    match g.nav_window {
        case Some(window) => {
            root :: window.root_window or_else window
            index :: surface_of_window(ui, root.id)
            if (root.flags & imgui.ImGuiWindowFlags_Popup) != 0
                || (index != NO_NODE && group_of(ui, index) == ui.modals) {
                return void
            }
            if is_tools(ui, window) {
                return void
            }
        }
        case None => {}
    }
    for index in ui.shown_surfaces {
        made :: node_at(ui, index)
        if is_modal(made) && !made.hidden && made.modal == ui.modals {
            match imgui.find_window_by_id(g, made.imgui_id) {
                case Some(window) => imgui.focus_window(g, window)
                case None => {}
            }
            return void
        }
    }
}

// ---- Tooltips

/** The widest a tooltip of set_tooltip's gets before its text wraps, in pixels. */
TOOLTIP_WIDTH :: 320

/**
 * Give a node a tooltip: text shown under it once it's been hovered for Placement.delay's half a second, disabled or
 * not. It's removed with the node. For more than text, attach a surface whose Placement.show is Hovered.
 *
 * @param ui The UI.
 * @param node The node.
 * @param text The text, copied; it replaces what it had. Empty for no tooltip.
 * @return Ok once it's as asked.
 * @error NO_NODE The node is gone.
 * @error SUBMITTING An Immediate node's function is running.
 * @error BAD_ID Never.
 * @error DUPLICATE_ID Never.
 * @error NOT_A_BOX Never.
 * @error TOO_DEEP Never.
 */
set_tooltip :: fn(ui : ptr[mut Ui], node : Handle, text : string) -> Result[void, TreeError] {
    index :: index_of(ui, node)
    if index == NO_NODE {
        return .Error(.NO_NODE)
    }
    if ui.submitting {
        return .Error(.SUBMITTING)
    }
    // Found again by its node: a tooltip of set_tooltip's is the one with this id
    storage : u8[64]
    name := text_buffer.make(storage[..])
    text_buffer.append_format(&name, "tooltip-%", node_at(ui, index).imgui_id)
    id :: text_buffer.as_string(&name)
    existing :: child_named(ui, NO_NODE, id)
    if existing != NO_NODE {
        if text.count == 0 {
            return remove(ui, handle_of(ui, existing))
        }
        _ = set_text(ui, handle_of(ui, node_at(ui, existing).first), text)
        return .Ok
    }
    if text.count == 0 {
        return .Ok
    }
    tip :: add_surface(
        ui,
        id,
        Placement.{attached = node, show = .Hovered, float = layout.Float.{shift_y = 4}},
        Spec.{class = "tooltip", width = layout.fit(0, TOOLTIP_WIDTH)}
    )?
    label :: add(ui, tip, "text", Spec.{kind = .Label})?
    _ = set_text(ui, label, text)
    return .Ok
}
