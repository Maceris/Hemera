package lua_host

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import lua from "vendor:lua"

/*
 * Actions (plan.md 3.2, "Calling actions"): Hemera functions a script calls with a table of parameters, like
 * ui.ask{path = "confirm.kdl"}. One host function, call_action, serves every action: each Lua closure of it has one
 * upvalue, the index of its ActionBinding in the Vm, which holds the parameter struct's converter, the result's, and
 * the Hemera function behind a typed trampoline (an instance of invoke_action or invoke_action_with_result). A call
 * converts the argument to the parameters (strictly: an unknown key is an error), runs the function, and converts its
 * result back, so binding an action takes no code of its own. The function runs inside the script's run, with its
 * context, so it finds the app through the ScriptContext extension rather than any global.
 */

/** Why an action failed, raised in the script as a Lua error with the script's position before it. */
ActionError :: struct {
    /**
     * What went wrong, for people; copied into Lua when it's raised, so it only has to last until the action returns.
     */
    message : string,
}

/**
 * An action bound in a Vm: what push_action makes closures of. Plain data, the binding's index; it stays good until
 * the Vm closes.
 */
Action :: struct {
    /** The binding's index in the Vm's ConvertState.actions. */
    index : u32,
}

/**
 * What runs an action's call, an instance of invoke_action or invoke_action_with_result for its types: reads the
 * parameters from argument 1, runs the function, and pushes its result.
 *
 * @param L The thread the call runs on, with the call's arguments.
 * @param binding The action's binding.
 * @return How many results it pushed, or the raise.
 */
ActionInvoker :: alias fn(L : ptr[mut lua.lua_State], binding : ptr[ActionBinding]) -> Result[i32, lua.Thrown]

/** One action, as the Vm keeps it. */
ActionBinding :: struct {
    /** The action's name, for messages; a copy in the Vm's allocator. */
    name : string,
    /** The parameters' converter. */
    params : ptr[mut Converter],
    /** The result's converter; null for an action without a result. */
    result : ptr[mut Converter]?,
    /** The typed trampoline that runs a call. */
    invoke : ActionInvoker,
    /** The Hemera function, in an ActionFunction or ActionFunctionWithResult of its types, in the Vm's allocator. */
    function : rawptr,
    /** The function box's size in bytes, to free it with. */
    function_size : usize,
}

/**
 * An action function without a result, boxed for its binding.
 *
 * @tparam P The parameters' type.
 */
ActionFunction :: struct[P] {
    /** The function: given the parameters, gives null, or why it failed. */
    run : fn(params : P) -> ActionError?,
}

/**
 * An action function with a result, boxed for its binding.
 *
 * @tparam P The parameters' type.
 * @tparam R The result's type.
 */
ActionFunctionWithResult :: struct[P, R] {
    /** The function: given the parameters, gives the result, or why it failed. */
    run : fn(params : P) -> Result[R, ActionError],
}

/**
 * Bind an action without a result: a call gives no values.
 *
 * @tparam P The parameters' type, usually a struct, read from the call's one argument (strings in it are views, good
 *     during the call). For a struct, a call with no argument, or nil, gets its defaults.
 * @param L Any thread of the Vm.
 * @param name The action's name, for messages; copied.
 * @param run The function; it runs inside the call, with the script's context.
 * @return The action, for push_action.
 * @error UNCONVERTIBLE P can't be converted.
 * @error OUT_OF_MEMORY No memory for the binding.
 */
new_action :: fn[P : compiler.Copyable](
    L : ptr[mut lua.lua_State],
    name : string,
    run : (fn(params : P) -> ActionError?)
) -> Result[Action, ConvertError] {
    _ = prepare_type[P](L)?
    box :: ActionFunction[P].{run = run}
    return add_action_binding(
        convert_state_of(L),
        name,
        type_info_of(P),
        null,
        invoke_action[P],
        cast[rawptr](&box),
        size_of(ActionFunction[P])
    )
}

/**
 * Bind an action with a result: a call gives one value, the result converted.
 *
 * @tparam P The parameters' type, as new_action's.
 * @tparam R The result's type, converted as push_typed converts it.
 * @param L Any thread of the Vm.
 * @param name The action's name, for messages; copied.
 * @param run The function; it runs inside the call, with the script's context.
 * @return The action, for push_action.
 * @error UNCONVERTIBLE P or R can't be converted.
 * @error OUT_OF_MEMORY No memory for the binding.
 */
new_action_with_result :: fn[P : compiler.Copyable, R : compiler.Copyable](
    L : ptr[mut lua.lua_State],
    name : string,
    run : (fn(params : P) -> Result[R, ActionError])
) -> Result[Action, ConvertError] {
    _ = prepare_type[P](L)?
    _ = prepare_type[R](L)?
    box :: ActionFunctionWithResult[P, R].{run = run}
    return add_action_binding(
        convert_state_of(L),
        name,
        type_info_of(P),
        type_info_of(R),
        invoke_action_with_result[P, R],
        cast[rawptr](&box),
        size_of(ActionFunctionWithResult[P, R])
    )
}

/**
 * Keep a new action's binding in the Vm.
 *
 * @param state The Vm's state.
 * @param name The action's name, copied.
 * @param params The parameters' type, whose converter is built already.
 * @param result The result's type, whose converter is built already; null for none.
 * @param invoke The typed trampoline.
 * @param function The function's box, copied.
 * @param function_size The box's size.
 * @return The action.
 * @error OUT_OF_MEMORY No memory.
 */
add_action_binding :: fn(
    state : ptr[mut ConvertState],
    name : string,
    params #escaping : ptr[compiler.TypeInfo],
    result #escaping : ptr[compiler.TypeInfo]?,
    invoke : ActionInvoker,
    function : rawptr,
    function_size : usize
) -> Result[Action, ConvertError] {
    path := Path.{root = name}
    params_converter :: converter_for(state, params)?
    result_converter : ptr[mut Converter]? = null
    match result {
        case Some(info) => result_converter = converter_for(state, info)?
        case None => {}
    }
    failed := false
    index :: state.actions.count
    push_context convert_context (allocator = state.allocator) {
        binding, binding_error :: runtime.new_aligned(ActionBinding, align_of(ActionBinding))
        box :: allocate_block(function_size, 16)
        name_copy, name_error :: runtime.new_array(u8, name.count)
        if binding_error != null || box == null || name_error != null || index > 0xFFFF_FFFF {
            if binding_error == null {
                runtime.free(binding)
            }
            free_block(box, function_size, 16)
            runtime.free_array(name_copy)
            failed = true
        }
        else {
            intrinsics.mem_copy(box, function, function_size)
            for byte, at in string_bytes(name) {
                if at < name_copy.count {
                    name_copy[at] = byte
                }
            }
            binding^ = ActionBinding.{
                name = string_of_bytes(name_copy),
                params = params_converter,
                result = result_converter,
                invoke = invoke,
                function = cast[rawptr](box),
                function_size = function_size,
            }
            array_add(&state.actions, binding)
        }
    }
    if failed {
        return .Error(error_of(&path, path_error(.OUT_OF_MEMORY, &path, "no memory for the action's binding")))
    }
    return .Ok(Action.{index = cast[u32](index)})
}

/**
 * Free an action's binding, with context.allocator, the Vm's.
 *
 * @param binding The binding; freed.
 */
free_action_binding :: fn(binding : ptr[mut ActionBinding]) {
    runtime.free_array(string_bytes(binding.name))
    free_block(binding.function, binding.function_size, 16)
    runtime.free(binding)
}

/**
 * Push an action as a Lua function: a closure of call_action with the action's index as its upvalue. Push it as often
 * as needed, into as many envs: each closure calls the same action.
 *
 * @param L The thread; one function is pushed on success.
 * @param action The action, from new_action or new_action_with_result in this Vm.
 * @return Ok once it's pushed.
 * @error Thrown Lua ran out of memory.
 */
push_action :: fn(L : ptr[mut lua.lua_State], action : Action) -> Result[void, lua.Thrown] {
    lua.lua_pushinteger(L, cast[i64](action.index))
    return lua.lua_pushcclosure(L, call_action, 1)
}

/**
 * The host function behind every action: finds the binding its upvalue names and runs the call through it.
 *
 * @param L The thread, with the call's arguments: one, the parameters, or none.
 * @return How many results the action gives: 0 without a result, 1 with.
 * @error Thrown A bad argument (with the path to what's wrong in it), or the action's own error, with the script's
 *     position; or Lua ran out of memory.
 */
call_action :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    state :: convert_state_of(L)
    index :: lua.lua_tointegerx(L, lua.lua_upvalueindex(1), null)
    if index < 0 || cast[u64](index) >= cast[u64](state.actions.count) {
        return lua.luaL_error(L, "not an action of this Vm")
    }
    binding :: state.actions[cast[usize](index)]
    return binding.invoke(L, binding)
}

/**
 * Read an action's parameters from its call's argument, or raise.
 *
 * @tparam P The parameters' type.
 * @param L The thread, with the call's arguments.
 * @param binding The action's binding.
 * @param params Where the parameters go, starting as P's defaults.
 * @return Ok once they're read; the stack is as it was.
 * @error Thrown More than one argument, or one that doesn't read as P.
 */
read_action_params :: fn[P](
    L : ptr[mut lua.lua_State],
    binding : ptr[ActionBinding],
    params : ptr[mut P]
) -> Result[void, lua.Thrown] {
    count :: lua.lua_gettop(L)
    if count > 1 {
        _ = lua.luaL_error(L, "%s takes one argument, a table of its parameters; got %d", binding.name, count)?
    }
    if binding.params.kind == .STRUCT && lua.lua_isnoneornil(L, 1) {
        return .Ok
    }
    match read_with(L, binding.params, 1, cast[mut rawptr](params), ReadOptions.{}) {
        case Ok => return .Ok
        case Error(error) => return .Error(raise_convert_error(L, error))
    }
}

/**
 * Run a call of an action without a result: invoke for new_action.
 *
 * @tparam P The parameters' type.
 * @param L The thread, with the call's arguments.
 * @param binding The action's binding.
 * @return No results.
 */
invoke_action :: fn[P](L : ptr[mut lua.lua_State], binding : ptr[ActionBinding]) -> Result[i32, lua.Thrown] {
    params : P
    read_action_params(L, binding, &params)?
    box :: cast[ptr[ActionFunction[P]]](binding.function)
    failure :: box.run(params)
    free_converted(binding.params, cast[mut rawptr](&params), false)
    match failure {
        case Some(error) => return lua.luaL_error(L, "%s", error.message)
        case None => return .Ok(0)
    }
}

/**
 * Run a call of an action with a result: invoke for new_action_with_result.
 *
 * @tparam P The parameters' type.
 * @tparam R The result's type.
 * @param L The thread, with the call's arguments.
 * @param binding The action's binding.
 * @return One result.
 */
invoke_action_with_result :: fn[P, R](
    L : ptr[mut lua.lua_State],
    binding : ptr[ActionBinding]
) -> Result[i32, lua.Thrown] {
    params : P
    read_action_params(L, binding, &params)?
    box :: cast[ptr[ActionFunctionWithResult[P, R]]](binding.function)
    outcome :: box.run(params)
    free_converted(binding.params, cast[mut rawptr](&params), false)
    match outcome {
        case Ok(result) => {
            converter :: binding.result or_else binding.params
            value := result
            match push_with(L, converter, cast[rawptr](&value)) {
                case Ok => return .Ok(1)
                case Error(error) => return .Error(raise_convert_error(L, error))
            }
        }
        case Error(error) => return lua.luaL_error(L, "%s", error.message)
    }
}
