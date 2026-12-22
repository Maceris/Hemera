package ui_retained

import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"

/*
 * Actions: what a program can be told to do, registered by name with a typed struct of parameters, so everything that
 * tells it (a button now; menus, keys, markup, scripts and tests over time) calls the same function.
 */

/** No action: an index past every action's. */
NO_ACTION : u32 : 0xffff_ffff

/** Why an action failed, its message kept in the value. */
ActionError :: struct {
    /** The message's bytes, UTF-8. */
    bytes : u8[200],
    /** How many of them it has. */
    count : usize,
}

/**
 * An action's error, its message formatted (docs/format_strings.md).
 *
 * @param format The message, for people, with a % for each value; cut past 200 bytes.
 * @param values The values.
 */
action_error :: fn(format : string, values : any...) -> ActionError {
    storage : u8[200]
    text := text_buffer.make(storage)
    text_buffer.append_format(&text, format, values)
    made := ActionError.{}
    for byte, i in string_bytes(text_buffer.as_string(&text)) {
        if i >= made.bytes.count {
            break
        }
        made.bytes[i] = byte
        made.count = i + 1
    }
    return made
}

/** An error's message; good while the error is. */
error_message :: fn(error : ptr[ActionError]) -> string {
    return if error.count <= error.bytes.count { string_of_bytes(error.bytes[0..<error.count]) } else { "" }
}

/** What an action's function gets besides its parameters; good for the call. */
Call :: struct #scoped {
    /** The program's own state, as Actions.app has it. */
    app : rawptr,
    /** What the action was registered with, for its function; null if nothing. */
    data : rawptr,
    /** The action's name. */
    name : string,
    /** The UI the call came from; null for one made with call_action. */
    ui : ptr[mut Ui]?,
    /** What the user did, for a call from a UI: its node's handle is dead if an earlier event removed the node. */
    event : Event,
    /** How many actions' functions it was called from, one in another: 0 for one no other action ran. */
    depth : u32,
    /**
     * Where the action's result goes, a value of Action.result; null for a caller that doesn't want it, or an action
     * that gives none.
     */
    result : rawptr,
}

/** An action's function without its parameters' type: run_typed's shape. */
ActionRun :: alias fn(call : ptr[mut Call], params : rawptr, function : rawptr) -> ActionError?

/** An action, as the registry keeps it. */
Action :: struct {
    /** Its name, like "graph.add_node"; the registry's copy. */
    name : string,
    /** What it does, for people: describe's, the registry's copy. Empty if nobody's said. */
    about : string,
    /** Its parameters' type, a struct. */
    params : type,
    /** Its parameters' defaults, a value of params; the registry's. */
    defaults : rawptr,
    /** Runs it. */
    run : ActionRun,
    /** Its typed function, boxed; the registry's. */
    function : rawptr,
    /** Copies a value of params to the heap, not deeply, for free_params. */
    copy_params : fn(params : rawptr) -> rawptr,
    /** Frees a value of params from the heap. */
    free_params : fn(params : rawptr),
    /** Frees function. */
    free_function : fn(function : rawptr),
    /** Whether it can run now, given Actions.app; null if it always can. */
    enabled : (fn(app : rawptr) -> bool)?,
    /** Whether what it does can be undone: for the program's own use, in Actions.ran. */
    undoable : bool,
    /** Given to its function as Call.data. */
    data : rawptr,
    /** The type of what it gives back, for a script; null for nothing. */
    result : type?,
    /** Makes a result with its type's defaults on the heap; null with no result. */
    new_result : (fn() -> rawptr)?,
    /** Frees one, not deeply; null with no result. */
    free_result : (fn(result : rawptr))?,
}

/**
 * Told of each action once it's run, failed or not.
 *
 * @param user ActionListener.user.
 * @param call The call, good in this one; its result is gone.
 * @param action The action.
 * @param params Its parameters, a value of action.params, as the action left them; good in this call.
 * @param error Why it failed; null if it didn't.
 */
ActionListenFn :: alias fn(
    user : rawptr,
    call : ptr[mut Call],
    action : ptr[Action],
    params : rawptr,
    error : ptr[ActionError]?
)

/** What's told of each action, for tools: listen_to_actions adds one. */
ActionListener :: struct {
    run : ActionListenFn,
    /** Given to run, and what tells it from others. */
    user : rawptr,
}

/** A program's actions. The zero value has none. */
Actions :: struct {
    /** The actions, at their indexes, which never change: an action isn't removed. */
    list : Action[..],
    /** Given to every action as call.app. It must outlive the registry. */
    app : rawptr,
    /**
     * Called after each action, failed or not, for undo and logs: the call, the action, its parameters (a value of
     * action.params, good for the call), and why it failed. Null logs failures with runtime.log_error.
     */
    ran : (fn(call : ptr[mut Call], action : ptr[Action], params : rawptr, error : ptr[ActionError]?))?,
    /** Told of each action after ran is, in the order they were added. */
    listeners : ActionListener[..],
    /** How many actions are running now, one in another. */
    depth : u32,
}

/** Why an action wasn't registered or bound. */
ActionFault :: enum {
    /** Its name is empty. */
    NO_NAME,
    /** The name's already an action's. */
    TAKEN,
    /** No action has the name. */
    UNKNOWN,
    /** The parameters given aren't of the action's type. */
    WRONG_PARAMS,
    /** The handle's node is gone. */
    NO_NODE,
    /** The action's enabled function says it can't run now. */
    DISABLED,
    /** The action ran and failed; Actions.ran was told why. */
    FAILED,
}

/** A typed function, boxed for the registry. */
TypedFunction :: struct[P] {
    run : fn(call : ptr[mut Call], params : ptr[P]) -> ActionError?,
}

/** Run a boxed typed function. */
run_typed :: fn[P](call : ptr[mut Call], params : rawptr, function : rawptr) -> ActionError? {
    box :: cast[ptr[TypedFunction[P]]](function)
    return box.run(call, cast[ptr[P]](params))
}

/** A typed function that gives a result, boxed for the registry. */
TypedFunctionWithResult :: struct[P, R] {
    run : fn(call : ptr[mut Call], params : ptr[P], result : ptr[mut R]) -> ActionError?,
}

/** Run a boxed typed function that gives a result; run_action always gives it a place for one. */
run_typed_with_result :: fn[P, R](call : ptr[mut Call], params : rawptr, function : rawptr) -> ActionError? {
    box :: cast[ptr[TypedFunctionWithResult[P, R]]](function)
    return box.run(call, cast[ptr[P]](params), cast[ptr[mut R]](call.result))
}

/** A T's defaults on the heap, for free_typed. */
new_typed :: fn[T]() -> rawptr {
    return new(T)
}

/** A copy of a T on the heap, for free_typed. */
copy_typed :: fn[T](value : rawptr) -> rawptr {
    copied :: new(T)
    copied^ = cast[ptr[T]](value)^
    return copied
}

/** Free a T that new made. */
free_typed :: fn[T](value : rawptr) {
    free(cast[ptr[T]](value))
}

/**
 * Register an action.
 *
 * @tparam P Its parameters' type, a struct whose fields' defaults are the parameters' defaults. Strings and pointers in
 *     it are never copied deeply.
 * @param actions The registry.
 * @param name Its name, copied; by convention "area.verb".
 * @param run What it does: given the call and its parameters, which are the caller's and good for the call. Null on
 *     success.
 * @param enabled Whether it can run now, given Actions.app: asked each frame by nodes bound to it, which are disabled
 *     when it can't, so it's to be quick and change nothing. Null if it always can.
 * @param undoable Kept as Action.undoable.
 * @param data Given to run as Call.data: for a package's own actions, whose state isn't in Actions.app. It must outlive
 *     the registry.
 * @return Its index, good for the registry's life.
 * @error NO_NAME The name is empty.
 * @error TAKEN Another action has the name.
 */
register :: fn[P](
    actions : ptr[mut Actions],
    name : string,
    run : (fn(call : ptr[mut Call], params : ptr[P]) -> ActionError?),
    enabled : (fn(app : rawptr) -> bool)? = null,
    undoable : bool = false,
    data #escaping : rawptr = null
) -> Result[u32, ActionFault] {
    check_name(actions, name)?
    function :: new(TypedFunction[P])
    function.run = run
    // new gives the defaults
    defaults :: new(P)
    runtime.array_add(
        &actions.list,
        Action.{
            name = copy_text(name),
            params = P,
            defaults = defaults,
            run = run_typed[P],
            function = function,
            copy_params = copy_typed[P],
            free_params = free_typed[P],
            free_function = free_typed[TypedFunction[P]],
            enabled = enabled,
            undoable = undoable,
            data = data,
        }
    )
    return .Ok(cast[u32](actions.list.count - 1))
}

/**
 * Register an action that gives something back, which a script calling it gets: "local id = graph.add_node{}". Other
 * callers ignore it.
 *
 * @tparam P Its parameters' type, as register's.
 * @tparam R What it gives back: any type a script can be given (vendor:lua/host's convert.hsc).
 * @param actions The registry.
 * @param name Its name, as register's.
 * @param run What it does: as register's, and given the result to fill in, which starts as R's defaults. Strings and
 *     arrays in it are only read, so they're to be the program's own, and last until its next call.
 * @param enabled As register's.
 * @param undoable As register's.
 * @param data As register's.
 * @return Its index, good for the registry's life.
 * @error NO_NAME The name is empty.
 * @error TAKEN Another action has the name.
 */
register_with_result :: fn[P, R](
    actions : ptr[mut Actions],
    name : string,
    run : (fn(call : ptr[mut Call], params : ptr[P], result : ptr[mut R]) -> ActionError?),
    enabled : (fn(app : rawptr) -> bool)? = null,
    undoable : bool = false,
    data #escaping : rawptr = null
) -> Result[u32, ActionFault] {
    check_name(actions, name)?
    function :: new(TypedFunctionWithResult[P, R])
    function.run = run
    defaults :: new(P)
    runtime.array_add(
        &actions.list,
        Action.{
            name = copy_text(name),
            params = P,
            defaults = defaults,
            run = run_typed_with_result[P, R],
            function = function,
            copy_params = copy_typed[P],
            free_params = free_typed[P],
            free_function = free_typed[TypedFunctionWithResult[P, R]],
            enabled = enabled,
            undoable = undoable,
            data = data,
            result = R,
            new_result = new_typed[R],
            free_result = free_typed[R],
        }
    )
    return .Ok(cast[u32](actions.list.count - 1))
}

/** Whether an action can be registered with a name. */
check_name :: fn(actions : ptr[Actions], name : string) -> Result[void, ActionFault] {
    if name.count == 0 {
        return .Error(.NO_NAME)
    }
    return if find_action(actions, name) != NO_ACTION { .Error(.TAKEN) } else { .Ok }
}

/** Say what an action does, for people: a palette shows it. Whether there's an action of the name. */
describe :: fn(actions : ptr[mut Actions], name : string, about : string) -> bool {
    at :: cast[usize](find_action(actions, name))
    if at >= actions.list.count {
        return false
    }
    action :: &actions.list[at]
    free_text(action.about)
    action.about = copy_text(about)
    return true
}

/**
 * Have a function told of each action once it's run. One added while an action runs isn't told of that one.
 *
 * @param actions The registry.
 * @param run The function. It may run actions, which it's told of in turn.
 * @param user Given to run; it must last until stop_listening, or the registry's freed. Not one that's listening
 *     already.
 */
listen_to_actions :: fn(actions : ptr[mut Actions], run : ActionListenFn, user #escaping : rawptr) {
    runtime.array_add(&actions.listeners, ActionListener.{run = run, user = user})
}

/** Stop telling what listen_to_actions was given user for; nothing if there's none. */
stop_listening :: fn(actions : ptr[mut Actions], user : rawptr) {
    for each, i in actions.listeners {
        if each.user == user {
            runtime.array_remove(&actions.listeners, i)
            return void
        }
    }
}

/** An action's index by its name; NO_ACTION if none has it. */
find_action :: fn(actions : ptr[Actions], name : string) -> u32 {
    for &action, i in actions.list {
        if strings.equal(action.name, name) {
            return cast[u32](i)
        }
    }
    return NO_ACTION
}

/** Whether an action can run now; false for an index that's none's. */
is_enabled :: fn(actions : ptr[Actions], index : u32) -> bool {
    at :: cast[usize](index)
    if at >= actions.list.count {
        return false
    }
    enabled :: actions.list[at].enabled or_return true
    return enabled(actions.app)
}

/**
 * Run an action by its name, with no UI: as a key binding or a test does.
 *
 * @tparam P The action's parameters' type.
 * @param actions The registry.
 * @param name The action's name.
 * @param params Its parameters.
 * @return Ok if it ran and succeeded.
 * @error UNKNOWN No action has the name.
 * @error WRONG_PARAMS The action's parameters aren't a P.
 * @error DISABLED The action can't run now, so it wasn't run.
 * @error FAILED It ran and failed; Actions.ran was told why.
 */
call_action :: fn[P](actions : ptr[mut Actions], name : string, params : P) -> Result[void, ActionFault] {
    index :: find_action(actions, name)
    if index == NO_ACTION {
        return .Error(.UNKNOWN)
    }
    given := params
    if !takes(actions, index, P) {
        return .Error(.WRONG_PARAMS)
    }
    if !is_enabled(actions, index) {
        return .Error(.DISABLED)
    }
    call := Call.{app = actions.app}
    if !run_action(actions, index, &call, &given) {
        return .Error(.FAILED)
    }
    return .Ok
}

/** Whether an action's parameters are of a type. */
takes :: fn(actions : ptr[Actions], index : u32, params : type) -> bool {
    at :: cast[usize](index)
    return at < actions.list.count && actions.list[at].params == params
}

/**
 * Run an action and tell Actions.ran and Actions.listeners.
 *
 * @param actions The registry.
 * @param index The action; one that's none's isn't run.
 * @param call The call, whose name and data are set; its result is where the action's goes, or null to ignore it.
 * @param params A value of the action's parameters' type.
 * @param error Where why it failed goes, for a caller to pass on; null for none.
 * @return Whether it ran and succeeded.
 */
run_action :: fn(
    actions : ptr[mut Actions],
    index : u32,
    call : ptr[mut Call],
    params : rawptr,
    error : ptr[mut ActionError]? = null
) -> bool {
    at :: cast[usize](index)
    if at >= actions.list.count {
        return false
    }
    // A copy: an action that registers another moves the list
    action := actions.list[at]
    call.name = action.name
    call.data = action.data
    call.depth = actions.depth
    // Those added while it runs aren't told
    listening :: actions.listeners.count
    actions.depth += 1
    ignored : rawptr = null
    if call.result == null {
        match action.new_result {
            case Some(make_result) => {
                ignored = make_result()
                call.result = ignored
            }
            case None => {}
        }
    }
    failure :: action.run(call, params, action.function)
    actions.depth -= 1
    if ignored != null {
        call.result = null
        match action.free_result {
            case Some(free_result) => free_result(ignored)
            case None => {}
        }
    }
    // Where the error is read from: the handler takes a pointer
    why := failure or_else ActionError.{}
    told : ptr[ActionError]? = null
    if failure is_some {
        told = &why
        match error {
            case Some(target) => target^ = why
            case None => {}
        }
    }
    match actions.ran {
        case Some(ran) => ran(call, &action, params, told)
        case None => if failure is_some {
            runtime.log_error("action % failed: %", action.name, error_message(&why))
        }
    }
    for i in cast[usize](0)..<listening {
        // One may have stopped listening
        if i >= actions.listeners.count {
            break
        }
        listener :: actions.listeners[i]
        listener.run(listener.user, call, &action, params, told)
    }
    return failure is_none
}

/** Free a registry; no UI may be using it. */
free_actions :: fn(actions : ptr[mut Actions]) {
    for &action in actions.list {
        free_text(action.name)
        free_text(action.about)
        action.free_params(action.defaults)
        action.free_function(action.function)
    }
    runtime.array_free(&actions.list)
    runtime.array_free(&actions.listeners)
}

/** Text copied to the heap, for free_text; empty text takes no memory. */
copy_text :: fn(text : string) -> string {
    if text.count == 0 {
        return ""
    }
    return strings.clone(text) or_else ""
}

/** Free copy_text's. */
free_text :: fn(text : string) {
    if text.count > 0 {
        free_array(string_bytes(text))
    }
}
