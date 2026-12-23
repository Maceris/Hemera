package ui_retained

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Events: what a user did to a node, queued while the frame's submitted, and dispatched once it's all submitted to the
 * action bound to it. They're kept until the next frame, for a program that would rather read them itself.
 */

/** What happened. */
EventKind :: enum #backed_by(u8) {
    /** A Button was pressed and let go over, or activated by the keyboard or a gamepad. */
    Clicked = 0,
    /** A Checkbox was toggled, or a TextInput's text edited: Node.checked and text_of have the new value. */
    Changed = 1,
    /** Enter was pressed in a TextInput. */
    Submitted = 2,
    /** A surface that closes by itself did (Placement.closes): it's hidden now. Not for one hidden by set_hidden. */
    Closed = 3,
    /** A node was dropped on this one, which takes it (set_drop): Event.dragged is which. */
    Dropped = 4,
}

/** How many kinds of event there are. */
EVENT_KINDS :: 5

/** An event. */
Event :: struct {
    /** The node it happened to. */
    node : Handle,
    /** What happened. */
    kind : EventKind = .Clicked,
    /** For Dropped, the node that was; it may be gone by the time an action runs. None's for the rest. */
    dragged : Handle,
}

/**
 * Bind an event of a node's to an action: it runs with these parameters, after the frame it happens in. A node with a
 * bound action is disabled while the action is.
 *
 * @tparam P The action's parameters' type.
 * @param ui The UI, whose actions are set.
 * @param node The node.
 * @param kind The event; what it was bound to before is forgotten.
 * @param action The action's name.
 * @param params The parameters, copied, though not deeply: what they point to must outlive the binding.
 * @return Ok if it's bound.
 * @error UNKNOWN No action has the name, or the UI has no actions.
 * @error WRONG_PARAMS The action's parameters aren't a P.
 * @error NO_NODE The node is gone.
 */
bind :: fn[P](
    ui : ptr[mut Ui],
    node : Handle,
    kind : EventKind,
    action : string,
    params #escaping : P
) -> Result[void, ActionFault] {
    actions :: ui.actions or_return .Error(.UNKNOWN)
    index :: find_action(actions, action)
    if index == NO_ACTION {
        return .Error(.UNKNOWN)
    }
    if !takes(actions, index, P) {
        return .Error(.WRONG_PARAMS)
    }
    at :: index_of(ui, node)
    if at == NO_NODE {
        return .Error(.NO_NODE)
    }
    kept :: new(P)
    kept^ = params
    binding :: &node_at(ui, at).bindings[kind_index(kind)]
    free_binding(binding)
    binding.action = index
    binding.fill = null
    binding.params = kept
    binding.free_params = free_typed[P]
    return .Ok
}

/**
 * Works out an action's parameters as its event is dispatched: for parameters that depend on what the program's data
 * is then, as markup's do.
 *
 * @param user What bind_filled was given.
 * @param ui The UI.
 * @param event The event, whose node is there.
 * @param action The action, which params is a value of the parameters' type of.
 * @param params A copy of the action's defaults, to change; what's put in it must last until the action has run.
 * @return Whether to run the action; false once why not has been reported.
 */
ParamsFill :: alias fn(user : rawptr, ui : ptr[mut Ui], event : Event, action : ptr[Action], params : rawptr) -> bool

/**
 * Bind an event of a node's to an action whose parameters a function works out each time.
 *
 * @param ui The UI, whose actions are set.
 * @param node The node.
 * @param kind The event; what it was bound to before is forgotten.
 * @param action The action's name.
 * @param fill Works out the parameters.
 * @param user Given to fill; it must outlive the binding.
 * @return Ok if it's bound.
 * @error UNKNOWN No action has the name, or the UI has no actions.
 * @error NO_NODE The node is gone.
 */
bind_filled :: fn(
    ui : ptr[mut Ui],
    node : Handle,
    kind : EventKind,
    action : string,
    fill : ParamsFill,
    user #escaping : rawptr
) -> Result[void, ActionFault] {
    actions :: ui.actions or_return .Error(.UNKNOWN)
    index :: find_action(actions, action)
    if index == NO_ACTION {
        return .Error(.UNKNOWN)
    }
    if index_of(ui, node) == NO_NODE {
        return .Error(.NO_NODE)
    }
    unbind(ui, node, kind)
    binding :: &node_at(ui, node.index).bindings[kind_index(kind)]
    binding.action = index
    binding.fill = fill
    binding.fill_user = user
    return .Ok
}

/** Forget what a node's event is bound to, if anything; nothing if the node's gone. */
unbind :: fn(ui : ptr[mut Ui], node : Handle, kind : EventKind) {
    at :: index_of(ui, node)
    if at == NO_NODE {
        return void
    }
    binding :: &node_at(ui, at).bindings[kind_index(kind)]
    free_binding(binding)
    binding^ = Binding.{}
}

/** Free a binding's parameters, if it has any. */
free_binding :: fn(binding : ptr[mut Binding]) {
    if binding.params == null {
        return void
    }
    match binding.free_params {
        case Some(free_params) => free_params(binding.params)
        case None => {}
    }
    binding.params = null
}

/** An event kind's place in Node.bindings. */
kind_index :: fn(kind : EventKind) -> usize {
    return min(cast[usize](cast[u8](kind)), EVENT_KINDS - 1)
}

/**
 * Queue an event, as if it happened to the node: for an Immediate node's function, whose events run their actions once
 * the frame's submitted. One emitted outside a frame, or by an action, runs its action in the next.
 */
emit :: fn(ui : ptr[mut Ui], node : Handle, kind : EventKind) {
    runtime.array_add(&ui.events, Event.{node = node, kind = kind})
}

/** Whether a node's event happened in the last frame, or was emitted since. */
happened :: fn(ui : ptr[Ui], node : Handle, kind : EventKind) -> bool {
    for event in ui.events {
        if event.kind == kind && event.node.index == node.index && event.node.generation == node.generation {
            return true
        }
    }
    return false
}

/**
 * Told of an event as it's dispatched, before its action runs, so its node is there: for what waits for events, like
 * scripts. It may change nodes, but not remove any.
 */
WatchFn :: alias fn(user : rawptr, ui : ptr[mut Ui], event : Event)

/** What's told of each event: watch_events adds one. */
Watcher :: struct {
    run : WatchFn,
    /** Given to run, and what tells it from others. */
    user : rawptr,
}

/**
 * Asked before an event of a node's runs the action it's bound to, and before anything's told of it: true to hold it,
 * which drops it as if it hadn't happened. Emitting it again (emit) lets it happen later. For a debugger's breakpoints.
 *
 * @param user Ui.hold_user.
 * @param ui The UI. It may change nodes, but not remove any.
 * @param event The event, whose node is there.
 * @param action The action, which can run.
 */
HoldFn :: alias fn(user : rawptr, ui : ptr[mut Ui], event : Event, action : ptr[Action]) -> bool

/**
 * Asked before a script runs an action, by what runs scripts (vendor:ui_retained/scripts): true to have the script stop
 * there, until it's let go on, when the action runs without asking again.
 *
 * @param user Ui.hold_user.
 * @param ui The UI. It may change nodes, but not remove any.
 * @param action The action, which may turn out not to be able to run.
 * @param by What the script was started as; good for the call.
 */
HoldCallFn :: alias fn(user : rawptr, ui : ptr[mut Ui], action : ptr[Action], by : string) -> bool

/**
 * Says which keys an input has, for people, like "Ctrl+S".
 *
 * @param user Ui.keys_user.
 * @param id The input's id; empty to look for one by its call.
 * @param call The call, as vendor:ui_retained/markup's append_call writes it; the first input that runs it, and has
 *     keys, is the one.
 * @return The keys, good until they're changed or loaded again; empty for an input that has none now, and null if
 *     there's no such input.
 */
KeysFn :: alias fn(user : rawptr, id : string, call : string) -> string?

/** The keys an input has, by its id, or if that's empty, by what it runs: Ui.keys'. Null for no such input. */
keys_of :: fn(ui : ptr[Ui], id : string, call : string = "") -> string? {
    keys :: ui.keys or_return null
    return keys(ui.keys_user, id, call)
}

/**
 * Have a function told of each event as it's dispatched, after those added before it.
 *
 * @param ui The UI.
 * @param run The function.
 * @param user Given to run; it must last until stop_watching, or the UI's freed. Not one that's watching already.
 */
watch_events :: fn(ui : ptr[mut Ui], run : WatchFn, user #escaping : rawptr) {
    runtime.array_add(&ui.watchers, Watcher.{run = run, user = user})
}

/** Stop telling what watch_events was given user for; nothing if there's none. */
stop_watching :: fn(ui : ptr[mut Ui], user : rawptr) {
    for each, i in ui.watchers {
        if each.user == user {
            runtime.array_remove(&ui.watchers, i)
            return void
        }
    }
}

/** The action a node's event is bound to, whose index it is in the UI's actions; NO_ACTION if it's none. */
bound_action :: fn(ui : ptr[mut Ui], node : Handle, kind : EventKind) -> u32 {
    at :: index_of(ui, node)
    return if at == NO_NODE { NO_ACTION } else { node_at(ui, at).bindings[kind_index(kind)].action }
}

/** Whether Ui.hold holds an event. */
is_held :: fn(ui : ptr[mut Ui], event : Event) -> bool {
    hold :: ui.hold or_return false
    actions :: ui.actions or_return false
    index :: bound_action(ui, event.node, event.kind)
    at :: cast[usize](index)
    if at >= actions.list.count || !is_enabled(actions, index) {
        return false
    }
    // Is_enabled may have registered another, which moves the list
    if at >= actions.list.count {
        return false
    }
    action := actions.list[at]
    return hold(ui.hold_user, ui, event, &action)
}

/** Run the actions bound to the frame's events, in order. One whose node an earlier one removed isn't run. */
dispatch :: fn(ui : ptr[mut Ui]) {
    // What an action emits waits for the next frame: two that emit each other would never end
    count :: ui.events.count
    ui.dispatched = count
    for i in cast[usize](0)..<count {
        if i >= ui.events.count {
            break
        }
        event :: ui.events[i]
        index :: index_of(ui, event.node)
        if index == NO_NODE {
            continue
        }
        if is_held(ui, event) {
            continue
        }
        for each in cast[usize](0)..<ui.watchers.count {
            // One may have stopped watching
            if each >= ui.watchers.count {
                break
            }
            watcher :: ui.watchers[each]
            watcher.run(watcher.user, ui, event)
        }
        actions :: ui.actions or_continue
        binding :: &node_at(ui, index).bindings[kind_index(event.kind)]
        action :: binding.action
        if action == NO_ACTION || !is_enabled(actions, action) {
            continue
        }
        match binding.fill {
            case Some(fill) => {
                dispatch_filled(ui, actions, event, action, fill, binding.fill_user)
                continue
            }
            case None => {}
        }
        /*
         * The parameters are the call's while it runs, not the node's: the action may remove the node, or bind it to
         * something else
         */
        held := binding^
        binding.params = null
        call := Call.{app = actions.app, ui = ui, event = event}
        _ = run_action(actions, action, &call, held.params)
        after :: index_of(ui, event.node)
        if after != NO_NODE {
            back :: &node_at(ui, after).bindings[kind_index(event.kind)]
            if back.params == null && back.action == action {
                back.params = held.params
                continue
            }
        }
        free_binding(&held)
    }
}

/** Run an action with the parameters fill works out, unless it says not to. */
dispatch_filled :: fn(
    ui : ptr[mut Ui],
    actions : ptr[mut Actions],
    event : Event,
    index : u32,
    fill : ParamsFill,
    user : rawptr
) {
    at :: cast[usize](index)
    if at >= actions.list.count {
        return void
    }
    // A copy: an action that registers another moves the list
    action := actions.list[at]
    params :: action.copy_params(action.defaults)
    if fill(user, ui, event, &action, params) {
        call := Call.{app = actions.app, ui = ui, event = event}
        _ = run_action(actions, index, &call, params)
    }
    action.free_params(params)
}
