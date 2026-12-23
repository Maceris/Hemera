package ui_retained

import runtime from "base:runtime"

/*
 * Actions of the package's own, for what a component needs that no program should have to write: a menu's button opens
 * its menu, a dialog's closes the dialog.
 */

/** surface.open's, surface.close's and surface.toggle's parameters. */
SurfaceParams :: struct {
    /**
     * Which surface. Empty is by the node the action's from: to open or toggle, those attached to it, but tooltips; to
     * close, the one it's in. Otherwise a name, looked for first among the surfaces markup has in the node, or in what
     * the node's in, from the inside out ("menu" is "shop.bar.file.menu" to what's in "shop/bar/file"); then a
     * selector.
     */
    surface : string,
}

/** dock.reset's parameters. */
DockParams :: struct {
    /** The DockSpace's selector; empty for the UI's only one. */
    node : string,
}

/** node.pick_up's parameters. */
PickUpParams :: struct {
    /** The node's selector; empty for the node the action's from. */
    node : string,
}

/** node.put_back's parameters: none. */
PutBackParams :: struct {}

/** node.animate's parameters: animate's, that is a Pose's, a time and an ease. */
AnimateParams :: struct {
    /** The node's selector; empty for the node the action's from. */
    node   : string,
    move_x : f32,
    move_y : f32,
    zoom   : f32 = 1,
    /** In degrees. */
    turn : f32,
    opacity : f32 = 1,
    /** In seconds. */
    time : f32 = 0.25,
    ease : Ease,
}

/** action.run's parameters. */
RunParams :: struct {
    /** The action's name, for one that's in a program's data. It's run with its parameters' defaults. */
    name : string,
}

/**
 * Register the package's own actions:
 *
 * - surface.open(surface: ""), surface.close(surface: "") and surface.toggle(surface: ""): show or hide a surface. One
 *   that's hidden by them has a Closed event, as if it closed by itself, so what it's bound to runs, the next frame.
 *   They fail if there's no such surface. Opening a window brings it to the front, or opens its tab, open or not.
 * - dock.reset(node: ""): put the windows of a dock space, by its selector, back where they start.
 * - node.animate(node: "", move_x: 0, move_y: 0, zoom: 1, turn: 0, opacity: 1, time: 0.25, ease: 'Out'): draw a node
 *   moved, scaled, turned or faded, and have it go back to how it is over a time (animate).
 * - node.pick_up(node: ""): pick up a node that can be dragged, to be dropped by the next click or key (pick_up).
 * - node.put_back(): put back what's being dragged, if anything is.
 * - action.run(name: ""): run another action, as a menu made from data does. It fails if there's none of the name, or
 *   it can't run now, or it fails.
 *
 * @param actions The registry.
 * @return Ok once all are registered.
 * @error TAKEN Another action has one of the names; those before it are registered.
 * @error NO_NAME Never.
 */
register_surface_actions :: fn(actions : ptr[mut Actions]) -> Result[void, ActionFault] {
    _ = register(actions, "surface.open", open_surface)?
    _ = register(actions, "surface.close", close_surface)?
    _ = register(actions, "surface.toggle", toggle_surface)?
    _ = register(actions, "dock.reset", reset_dock_named)?
    _ = register(actions, "node.animate", animate_named)?
    _ = register(actions, "node.pick_up", pick_up_named)?
    _ = register(actions, "node.put_back", put_back_dragged)?
    _ = register(actions, "action.run", run_named)?
    return .Ok
}

open_surface :: fn(call : ptr[mut Call], params : ptr[SurfaceParams]) -> ActionError? {
    return change_surfaces(call, params.surface, true, false)
}

close_surface :: fn(call : ptr[mut Call], params : ptr[SurfaceParams]) -> ActionError? {
    return change_surfaces(call, params.surface, false, true)
}

toggle_surface :: fn(call : ptr[mut Call], params : ptr[SurfaceParams]) -> ActionError? {
    return change_surfaces(call, params.surface, true, true)
}

reset_dock_named :: fn(call : ptr[mut Call], params : ptr[DockParams]) -> ActionError? {
    ui :: call.ui or_return action_error("it's to be run by a UI")
    found :: find(ui, if params.node.count > 0 { params.node } else { "//kind=dock-space" })
    if found.count != 1 || !reset_dock(ui, found.node) {
        return action_error(
            "% isn't one dock space",
            if params.node.count > 0 { params.node } else { "//kind=dock-space" }
        )
    }
    return null
}

pick_up_named :: fn(call : ptr[mut Call], params : ptr[PickUpParams]) -> ActionError? {
    ui :: call.ui or_return action_error("it's to be run by a UI")
    node := call.event.node
    if params.node.count > 0 {
        node = one_node(ui, params.node) or_return action_error("% names no node, or several", params.node)
    }
    return if pick_up(ui, node) { null } else { action_error("it's from no node that can be dragged") }
}

put_back_dragged :: fn(call : ptr[mut Call], params : ptr[PutBackParams]) -> ActionError? {
    ui :: call.ui or_return action_error("it's to be run by a UI")
    put_back(ui)
    return null
}

/** The one node a selector names; null for none, or several. */
one_node :: fn(ui : ptr[mut Ui], selector : string) -> Handle? {
    found :: find(ui, selector)
    return if found.count == 1 { found.node } else { null }
}

animate_named :: fn(call : ptr[mut Call], params : ptr[AnimateParams]) -> ActionError? {
    ui :: call.ui or_return action_error("it's to be run by a UI")
    from :: Pose.{
        move_x = params.move_x,
        move_y = params.move_y,
        zoom = params.zoom,
        turn = params.turn,
        opacity = params.opacity,
    }
    node := call.event.node
    if params.node.count > 0 {
        node = one_node(ui, params.node) or_return action_error("% names no node, or several", params.node)
    }
    return if animate(ui, node, from, params.time, params.ease) { null } else { action_error("it's from no node") }
}

run_named :: fn(call : ptr[mut Call], params : ptr[RunParams]) -> ActionError? {
    ui :: call.ui or_return action_error("it's to be run by a UI")
    actions :: ui.actions or_return action_error("the UI has no actions")
    index :: find_action(actions, params.name)
    at :: cast[usize](index)
    if at >= actions.list.count {
        return action_error("there's no action called %", params.name)
    }
    // A copy: an action that registers another moves the list
    action := actions.list[at]
    if !is_enabled(actions, index) {
        return action_error("% can't run now", params.name)
    }
    if action.params == RunParams {
        return action_error("% can't run itself", params.name)
    }
    given :: action.copy_params(action.defaults)
    defer action.free_params(given)
    inner := Call.{app = call.app, ui = ui, event = call.event}
    why := ActionError.{}
    return if run_action(actions, index, &inner, given, &why) { null } else { why }
}

/** Show a surface that's hidden, or hide one that isn't, with a Closed event. Whether it's a surface. */
change_surface :: fn(ui : ptr[mut Ui], index : u32, opens : bool, closes : bool) -> bool {
    if index == NO_NODE || node_at(ui, index).parent != NO_NODE {
        return false
    }
    hidden :: node_at(ui, index).hidden
    if opens && (hidden || !closes) {
        _ = set_hidden(ui, handle_of(ui, index), false)
        // It may be behind others, or a tab that isn't open
        _ = raise_window(ui, handle_of(ui, index))
    }
    else if closes && !hidden {
        close(ui, index)
    }
    return true
}

/** Open or close what SurfaceParams.surface says. */
change_surfaces :: fn(call : ptr[mut Call], name : string, opens : bool, closes : bool) -> ActionError? {
    ui :: call.ui or_return action_error("it's to be run by a UI")
    from :: index_of(ui, call.event.node)
    if name.count > 0 {
        index :: surface_named(ui, from, name)
        return if change_surface(ui, index, opens, closes) { null } else { action_error("there's no surface %", name) }
    }
    if from == NO_NODE {
        return action_error("it needs a surface's name, as it's from no node")
    }
    if !opens {
        _ = change_surface(ui, surface_of(ui, from), opens, closes)
        return null
    }
    found := false
    for i in cast[usize](0)..<ui.surfaces.count {
        index :: surface_at(ui, i)
        made :: node_at(ui, index)
        if index_of(ui, made.placement.attached) == from && !is_tooltip(made) {
            found = change_surface(ui, index, opens, closes) || found
        }
    }
    return if found { null } else { action_error("nothing's attached to %", node_at(ui, from).id) }
}

/** The surface a name is of, as SurfaceParams.surface says; NO_NODE if there's none. */
surface_named :: fn(ui : ptr[mut Ui], from : u32, name : string) -> u32 {
    path : u8[..]
    defer runtime.array_free(&path)
    at := from
    // Up through what it's in, and what that's attached to
    for step in cast[usize](0)..=ui.nodes.count {
        if at == NO_NODE {
            break
        }
        runtime.array_reset(&path)
        append_path(ui, handle_of(ui, at), &path)
        for &byte in path {
            if byte^ == '/' {
                byte^ = '.'
            }
        }
        runtime.array_add(&path, '.')
        for byte in string_bytes(name) {
            runtime.array_add(&path, byte)
        }
        found :: child_named(ui, NO_NODE, string_of_bytes(path))
        if found != NO_NODE {
            return found
        }
        above :: node_at(ui, at).parent
        at = if above != NO_NODE { above } else { attached_to(ui, at) }
    }
    return index_of(ui, find(ui, name).node)
}
