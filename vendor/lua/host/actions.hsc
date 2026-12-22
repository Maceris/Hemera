package lua_host

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import strings from "std:strings"
import lua from "vendor:lua"

/*
 * Actions (plan.md 3.2, "Calling actions"): Hemera functions a script calls with a table of parameters, like
 * ui.ask{path = "confirm.kdl"}. One host function, call_action, serves every action: each Lua closure of it has one
 * upvalue, the index of its ActionBinding in the Vm, which holds the parameters' converter, the result's, and the run
 * function. A call converts the argument to the parameters (strictly: an unknown key is an error), runs the function,
 * and converts its result back, so binding an action takes no code of its own.
 *
 * Registering: register_action takes the types as values (ActionSpec.params, a `type`) and a run function over
 * untyped memory, for a registry that keeps its actions in a list, as the retained UI's does (its proposal, 2.3);
 * new_action and new_action_with_result are typed wrappers over it, which also record the types' defaults.
 *
 * A call's memory: the parameters, the arrays and string copies read into them, the result's memory and whatever the
 * function allocates from call.scratch live in the Vm's scratch for the call, given back when it ends (calls nest:
 * an action calling Lua that calls an action gets its own, after the outer one's). So parameters may be read by the
 * function for the whole call, Lua it calls included, but are copied if kept past it. The function finds its app
 * through call.app (VmOptions.app), not a global.
 */

/**
 * Why an action failed: raised in the script as a Lua error, with the position of the Lua code calling before its
 * message; or a raise from Lua the action called, passed on as it was (action_raised).
 */
ActionError :: struct {
    /**
     * What went wrong, for people: copied into Lua when it's raised, '\0's and all, after the function returns, so it
     * must last that long: static text, text in the parameters, or text in call.scratch (action_error formats there).
     * Unused when raised is set.
     */
    message : string,
    /** Set by action_raised: Lua raised in a call the action made, and the call passes that raise on. */
    raised : bool,
}

/**
 * The error for a raise from Lua that an action called (a lua_pcall's protected call excepted, which catches its own):
 * the action returns it at once, without calling into Lua again, and the call passes the raise on, with its error
 * object, as a host function returning the Thrown would.
 *
 * @param thrown The raise, ended here; the thread keeps its status and error object for the call to raise again.
 * @return The error, for the action function to return.
 */
action_raised :: fn(thrown : lua.Thrown) -> ActionError {
    lua.Thrown_release(thrown)
    return ActionError.{raised = true}
}

/**
 * An error with a message formatted for it (docs/format_strings.md), in the call's scratch, so it lasts until the
 * call raises it.
 *
 * @param call The call.
 * @param format The message, with a % for each value.
 * @param values The values.
 * @return The error; with the message "not enough memory" when the scratch had no room for the text.
 */
action_error :: fn(call : ptr[ActionCall], format : string, values : any...) -> ActionError {
    match strings.format(format, values, call.scratch) {
        case Ok(text) => return ActionError.{message = text}
        case Error => return ActionError.{message = "not enough memory"}
    }
}

/**
 * An action bound in a Vm: what push_action makes closures of. Plain data, the binding's index; it stays good until
 * the Vm closes.
 */
Action :: struct {
    /** The binding's index in the Vm's ConvertState.actions. */
    index : u32,
}

/** What an action function gets besides its parameters: one per call, good for the call. */
ActionCall :: struct #scoped {
    /** The Vm the call runs in. */
    vm : ptr[mut Vm],
    /**
     * The thread calling, for Lua calls the action makes (lua_pcall, new_token_here); its stack holds the call's
     * argument, which the action leaves where it is.
     */
    L : ptr[mut lua.lua_State],
    /** The host's data, VmOptions.app. */
    app : rawptr,
    /** The action's name, as registered. */
    name : string,
    /** ActionSpec.data, for register_action's functions; the typed function, for new_action's. */
    data : rawptr,
    /** Memory for the call, given back when it ends (after the result's push and the error's raise). */
    scratch : runtime.Allocator,
}

/**
 * An action's function, as register_action takes it: runs a call.
 *
 * @param call The call: its Vm, thread, app, name and data, and its scratch.
 * @param params The parameters, a value of ActionSpec.params, read from the call's argument: the call's, given back
 *     when it ends (copy what's kept past it). Values and Refs in it are released after the call; take one out with
 *     compiler.take to keep it.
 * @param result Where the result goes, a value of ActionSpec.result starting as its defaults (null when the action has
 *     none): what the function writes is pushed after it returns, then its Values and Refs released. Its arrays and
 *     strings are only read, so they must last until then: point them into params, into data that outlives the call,
 *     or into memory from call.scratch.
 * @return Null on success, or why it failed.
 */
ActionRun :: alias fn(call : ptr[mut ActionCall], params : rawptr, result : mut rawptr) -> ActionError?

/** An action, as register_action takes it. Nothing in it points into the stack (name is copied; data is kept). */
ActionSpec :: struct #unrestricted {
    /** The action's name, for messages ("bad argument #1 to 'graph.add_node' (...)"); copied. */
    name : string,
    /**
     * The parameters' type, usually a struct, read from the call's one argument; for a struct, a call with no argument,
     * or nil, gets its defaults. A type holding a struct with fields' defaults needs them recorded first
     * (prepare_type[T], which the retained UI's generic register calls).
     */
    params : type,
    /** The result's type, pushed as push_typed pushes it; null for an action that gives no values. */
    result : type? = null,
    /** Runs a call. */
    run : ActionRun,
    /** Given back as call.data, so it must outlive the Vm (or the last call); not touched by lua_host. */
    data : rawptr = null,
}

/** One action, as the Vm keeps it. */
ActionBinding :: struct {
    /** The action's name, for messages; a copy in the Vm's allocator. */
    name : string,
    /** The parameters' converter. */
    params : ptr[mut Converter],
    /** The result's converter; null for an action without a result. */
    result : ptr[mut Converter]?,
    /** The run function. */
    run : ActionRun,
    /** Given as call.data: ActionSpec.data, or the typed function's box. */
    data : rawptr,
    /** The typed function's box, in the Vm's allocator, of box_size bytes; null for register_action's. */
    box : rawptr,
    /** The box's size in bytes. */
    box_size : usize,
}

/**
 * Bind an action: from then on push_action makes Lua functions of it.
 *
 * @param vm The Vm.
 * @param spec The action.
 * @return The action, for push_action.
 * @error UNCONVERTIBLE The parameters' or result's type can't be converted.
 * @error NEEDS_DEFAULTS The parameters or result hold a struct with fields' defaults that weren't recorded: call
 *     prepare_type[T] for the type first.
 * @error OUT_OF_MEMORY No memory for the binding.
 */
register_action :: fn(vm : ptr[mut Vm], spec : ActionSpec) -> Result[Action, ConvertError] {
    return add_action_binding(&vm.host.convert, spec, null, 0)
}

/** A typed action function without a result, boxed for its binding. */
ActionFunction :: struct[P] {
    /** The function: given the call and the parameters, gives null, or why it failed. */
    run : fn(call : ptr[mut ActionCall], params : ptr[P]) -> ActionError?,
}

/** A typed action function with a result, boxed for its binding. */
ActionFunctionWithResult :: struct[P, R] {
    /** The function: given the call, the parameters and the result to fill in, gives null, or why it failed. */
    run : fn(call : ptr[mut ActionCall], params : ptr[P], result : ptr[mut R]) -> ActionError?,
}

/**
 * Bind an action without a result, typed: a call gives no values. Records P's defaults (prepare_type).
 *
 * @tparam P The parameters' type, as ActionSpec.params.
 * @param vm The Vm.
 * @param name The action's name; copied.
 * @param run The function, given the call and the parameters (as ActionRun's params: the call's).
 * @return The action, for push_action.
 * @error UNCONVERTIBLE, OUT_OF_MEMORY As register_action.
 */
new_action :: fn[P](
    vm : ptr[mut Vm],
    name #escaping : string,
    run : (fn(call : ptr[mut ActionCall], params : ptr[P]) -> ActionError?)
) -> Result[Action, ConvertError] {
    _ = prepare_type[P](vm)?
    box :: ActionFunction[P].{run = run}
    spec :: ActionSpec.{name = name, params = P, run = run_typed_action[P]}
    return add_action_binding(&vm.host.convert, spec, cast[rawptr](&box), size_of(ActionFunction[P]))
}

/**
 * Bind an action with a result, typed: a call gives one value, the result converted. Records P's and R's defaults.
 *
 * @tparam P The parameters' type, as ActionSpec.params.
 * @tparam R The result's type: what the function gives is pushed, then its Values and Refs released; its arrays and
 *     strings must last until the function returns (ActionRun's result).
 * @param vm The Vm.
 * @param name The action's name; copied.
 * @param run The function, given the call, the parameters and the result, which starts as R's defaults, to fill in
 *     (as ActionRun's result: its arrays and strings must last until the function returns, its Values and Refs are
 *     released after the push).
 * @return The action, for push_action.
 * @error UNCONVERTIBLE, OUT_OF_MEMORY As register_action.
 */
new_action_with_result :: fn[P, R](
    vm : ptr[mut Vm],
    name #escaping : string,
    run : (fn(call : ptr[mut ActionCall], params : ptr[P], result : ptr[mut R]) -> ActionError?)
) -> Result[Action, ConvertError] {
    _ = prepare_type[P](vm)?
    _ = prepare_type[R](vm)?
    box :: ActionFunctionWithResult[P, R].{run = run}
    spec :: ActionSpec.{name = name, params = P, result = R, run = run_typed_action_with_result[P, R]}
    return add_action_binding(&vm.host.convert, spec, cast[rawptr](&box), size_of(ActionFunctionWithResult[P, R]))
}

/** new_action's run function: calls the typed function in call.data. */
run_typed_action :: fn[P](call : ptr[mut ActionCall], params : rawptr, result : mut rawptr) -> ActionError? {
    box :: cast[ptr[ActionFunction[P]]](call.data)
    return box.run(call, cast[ptr[P]](params))
}

/** new_action_with_result's run function: calls the typed function in call.data. */
run_typed_action_with_result :: fn[P, R](
    call : ptr[mut ActionCall],
    params : rawptr,
    result : mut rawptr
) -> ActionError? {
    box :: cast[ptr[ActionFunctionWithResult[P, R]]](call.data)
    return box.run(call, cast[ptr[P]](params), cast[ptr[mut R]](result))
}

/**
 * Keep a new action's binding in the Vm.
 *
 * @param state The Vm's state.
 * @param spec The action.
 * @param box The typed function's box, copied; null for none.
 * @param box_size The box's size.
 * @return The action.
 * @error UNCONVERTIBLE, NEEDS_DEFAULTS, OUT_OF_MEMORY As register_action.
 */
add_action_binding :: fn(
    state : ptr[mut ConvertState],
    spec : ActionSpec,
    box : rawptr,
    box_size : usize
) -> Result[Action, ConvertError] {
    path := Path.{root = spec.name}
    params_converter :: converter_for(state, type_info_of(spec.params))?
    result_converter : ptr[mut Converter]? = null
    match spec.result {
        case Some(type) => result_converter = converter_for(state, type_info_of(type))?
        case None => {}
    }
    if lacks_defaults(params_converter)
        || (result_converter is_some && lacks_defaults(result_converter or_else params_converter)) {
        return .Error(
            error_of(
                &path,
                path_error(
                    .NEEDS_DEFAULTS,
                    &path,
                    "the defaults of a struct its types hold aren't known: call prepare_type[T] for them first"
                )
            )
        )
    }
    failed := false
    index :: state.actions.count
    push_context convert_context (allocator = state.allocator) {
        binding, binding_error :: runtime.new_aligned(ActionBinding, align_of(ActionBinding))
        box_copy :: if box != null { allocate_block(box_size, 16) } else { null }
        name_copy, name_error :: runtime.new_array(u8, spec.name.count)
        if binding_error != null || (box != null && box_copy == null) || name_error != null || index > 0xFFFF_FFFF {
            if binding_error == null {
                runtime.free(binding)
            }
            free_block(box_copy, box_size, 16)
            runtime.free_array(name_copy)
            failed = true
        }
        else {
            if box_copy != null {
                intrinsics.mem_copy(box_copy, box, box_size)
            }
            for byte, at in string_bytes(spec.name) {
                if at < name_copy.count {
                    name_copy[at] = byte
                }
            }
            binding^ = ActionBinding.{
                name = string_of_bytes(name_copy),
                params = params_converter,
                result = result_converter,
                run = spec.run,
                data = if box_copy != null { cast[rawptr](box_copy) } else { spec.data },
                box = cast[rawptr](box_copy),
                box_size = box_size,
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
 * Tell whether a type's values can't all be read because a struct it holds has fields' defaults that weren't
 * recorded (prepare_type).
 *
 * @param converter The type's converter.
 * @return True if a read could fail with NEEDS_DEFAULTS.
 */
lacks_defaults :: fn(converter #escaping : ptr[Converter]) -> bool {
    if converter.prepared {
        return false
    }
    seen : ptr[Converter][..]
    defer runtime.array_free(&seen)
    return lacks_defaults_in(converter, &seen)
}

/** lacks_defaults' walk, each converter once. */
lacks_defaults_in :: fn(converter #escaping : ptr[Converter], seen : ptr[mut ptr[Converter][..]]) -> bool {
    for visited in seen^ {
        if visited == converter {
            return false
        }
    }
    array_add(seen, converter)
    if converter.kind == .STRUCT {
        if converter.needs_defaults && (converter.defaults or_else null) == null {
            return true
        }
        for &field in converter.fields {
            if lacks_defaults_in(field.converter, seen) {
                return true
            }
        }
    }
    else if converter.kind == .ARRAY || converter.kind == .OPTIONAL {
        element :: converter.element or_return false
        return lacks_defaults_in(element, seen)
    }
    else if converter.kind == .UNION {
        for &variant in converter.variants {
            for &value in variant.values {
                if lacks_defaults_in(value.converter, seen) {
                    return true
                }
            }
        }
    }
    return false
}

/**
 * Free an action's binding, with context.allocator, the Vm's.
 *
 * @param binding The binding; freed.
 */
free_action_binding :: fn(binding : ptr[mut ActionBinding]) {
    runtime.free_array(string_bytes(binding.name))
    free_block(binding.box, binding.box_size, 16)
    runtime.free(binding)
}

/**
 * Push an action as a Lua function: a closure of call_action with the action's index as its upvalue. Push it as often
 * as needed, into as many envs: each closure calls the same action. For a host function, or a step run protected.
 *
 * @param L The thread; one function is pushed on success.
 * @param action The action, from register_action, new_action or new_action_with_result in this Vm.
 * @return Ok once it's pushed.
 * @error Thrown Lua ran out of memory.
 */
push_action :: fn(L : ptr[mut lua.lua_State], action : Action) -> Result[void, lua.Thrown] {
    lua.lua_pushinteger(L, cast[i64](action.index))
    return lua.lua_pushcclosure(L, call_action, 1)
}

/**
 * The host function behind every action: finds the binding its upvalue names and runs the call.
 *
 * @param L The thread, with the call's arguments: one, the parameters, or none.
 * @return How many results the action gives: 0 without a result, 1 with.
 * @error Thrown A bad argument, as luaL_argerror words it with the action's name ("bad argument #1 to 'graph.add'
 *     (TestAddParams.x: expected integer, got string)"); the action's own error, after the position of the Lua code
 *     calling; a raise the action passed on; a result that doesn't convert; or Lua ran out of memory.
 */
call_action :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    host :: host_of(L)
    state :: &host.convert
    index :: lua.lua_tointegerx(L, lua.lua_upvalueindex(1), null)
    if index < 0 || cast[u64](index) >= cast[u64](state.actions.count) {
        return raise_text(L, "not an action of this Vm")
    }
    binding :: state.actions[cast[usize](index)]
    count :: lua.lua_gettop(L)
    if count > 1 {
        push_text(L, "bad argument #2 to '", binding.name, "' (one table of parameters expected, got more arguments)")?
        return lua.lua_error(L)
    }
    scratch :: &state.scratch
    mark :: scratch_mark(scratch)
    allocator :: scratch_allocator(scratch)
    params_converter :: binding.params
    params :: scratch_allocate(scratch, params_converter.size, params_converter.alignment)
    result_converter :: binding.result or_else params_converter
    has_result :: binding.result is_some
    result :: if has_result {
        scratch_allocate(scratch, result_converter.size, result_converter.alignment)
    }
    else {
        null
    }
    if (params == null && params_converter.size > 0) || (has_result && result == null && result_converter.size > 0) {
        scratch_restore(scratch, mark)
        return raise_text(L, "not enough memory")
    }
    // The parameters, from their defaults
    read : Result[void, ConvertError] = .Ok
    path := Path.{root_type = params_converter.named}
    match start_value(params_converter, params, &path) {
        case Ok => {}
        case Error(fault) => read = .Error(error_of(&path, fault))
    }
    if read is_ok && !(params_converter.kind == .STRUCT && lua.lua_isnoneornil(L, 1)) {
        push_context action_reading (allocator = allocator) {
            read = read_with(L, params_converter, 1, params, ReadOptions.{copy_strings = true})
        }
    }
    match read {
        case Ok => {}
        case Error(error) => {
            held := error
            scratch_restore(scratch, mark)
            push_text(L, "bad argument #1 to '", binding.name, "' (", convert_error_message(&held))?
            _ = lua.lua_pushlstring(L, ")", 1)?
            lua.lua_concat(L, 2)?
            return lua.lua_error(L)
        }
    }
    if has_result {
        match start_value(result_converter, result, &path) {
            case Ok => {}
            case Error => {
                // Unreachable: add_action_binding refused a result whose defaults aren't known
                free_converted(params_converter, params, FreeWhat.OWNED)
                scratch_restore(scratch, mark)
                return raise_text(L, "the result's defaults aren't known")
            }
        }
    }
    call := ActionCall.{
        vm = &host.vm,
        L = L,
        app = host.app,
        name = binding.name,
        data = binding.data,
        scratch = allocator,
    }
    failure :: binding.run(&call, params, result)
    free_converted(params_converter, params, FreeWhat.OWNED)
    match failure {
        case Some(error) => {
            if has_result {
                free_converted(result_converter, result, FreeWhat.OWNED)
            }
            if error.raised {
                scratch_restore(scratch, mark)
                return .Error(raised_again())
            }
            // The message may be in the scratch: it's copied into Lua before the scratch goes
            pushed := push_text(L, error.message)
            scratch_restore(scratch, mark)
            compiler.take(&pushed)?
            return lua.lua_error(L)
        }
        case None => {}
    }
    if !has_result {
        scratch_restore(scratch, mark)
        return .Ok(0)
    }
    pushed := push_with(L, result_converter, result)
    free_converted(result_converter, result, FreeWhat.OWNED)
    scratch_restore(scratch, mark)
    compiler.take(&pushed)?
    return .Ok(1)
}

/** One block of a Scratch. */
ScratchChunk :: struct {
    /** Its bytes, 16-aligned, from the scratch's backing allocator. */
    data : mut rawptr,
    /** How many bytes it has. */
    size : usize,
    /** How many of them, from the start, are in use. */
    used : usize,
}

/** The smallest chunk a Scratch takes from its backing allocator, in bytes. */
SCRATCH_CHUNK_BYTES :: 4096
/** The most chunks a Scratch has: each is at least twice the last, so they'd hold more than any memory. */
SCRATCH_CHUNKS :: 48

/**
 * Memory given out from the end and taken back to a mark, as nested calls use it: an action call's (ConvertState's).
 * Its chunks are kept once made, for the next calls, until free_scratch.
 */
Scratch :: struct {
    /** Where its chunks come from. */
    backing : runtime.Allocator,
    /**
     * Its chunks, in the order they're used; those after current are empty. Not a dynamic array: this is an
     * allocator, and one that stores a count may be storing any (docs/types.md, What a Call Keeps).
     */
    chunks : ScratchChunk[SCRATCH_CHUNKS],
    /** How many of chunks it has. */
    count : usize,
    /** The chunk in use. */
    current : usize,
}

/** Where a Scratch's end was, to take what's given after back (scratch_restore). */
ScratchMark :: struct {
    chunk : usize,
    used : usize,
}

/** Where scratch's end is now. */
scratch_mark :: fn(scratch : ptr[Scratch]) -> ScratchMark {
    current :: scratch.current
    if current >= scratch.count || current >= scratch.chunks.count {
        return ScratchMark.{}
    }
    return ScratchMark.{chunk = current, used = scratch.chunks[current].used}
}

/** Take back everything scratch gave since mark, which must be later than any mark still to be restored. */
scratch_restore :: fn(scratch : ptr[mut Scratch], mark : ScratchMark) {
    if mark.chunk < scratch.count && mark.chunk < scratch.chunks.count {
        scratch.current = mark.chunk
        scratch.chunks[mark.chunk].used = mark.used
    }
}

/**
 * Give zeroed memory from scratch's end.
 *
 * @param scratch The scratch.
 * @param size How many bytes; 0 gives null.
 * @param alignment Its alignment, a power of two up to 16.
 * @return The memory, good until a mark before it is restored; null when the backing allocator has none, or the
 *     alignment is past 16.
 */
scratch_allocate :: fn(scratch : ptr[mut Scratch], size : usize, alignment : usize) -> mut rawptr {
    if size == 0 || alignment > 16 {
        return null
    }
    loop {
        if scratch.current < scratch.count && scratch.current < scratch.chunks.count {
            chunk :: &scratch.chunks[scratch.current]
            start :: (chunk.used + alignment - 1) & ~(alignment - 1)
            if start <= chunk.size && size <= chunk.size - start {
                chunk.used = start + size
                memory :: chunk.data + start
                /*
                 * As bytes, so that what calls an allocator writes no count (docs/types.md, What a Call Keeps): through
                 * a pointer to nothing known, it'd be any
                 */
                bytes :: view_of(cast[ptr[mut u8]](memory), size)
                intrinsics.mem_zero(cast[mut rawptr](bytes.data), size)
                return memory
            }
            next :: scratch.current + 1
            if next < scratch.count && next < scratch.chunks.count {
                scratch.current = next
                scratch.chunks[next].used = 0
                continue
            }
        }
        // A new chunk, at least twice the last
        at :: scratch.count
        if at >= scratch.chunks.count {
            return null
        }
        last :: if at > 0 { scratch.chunks[at - 1].size } else { 0 }
        wanted :: max(max(SCRATCH_CHUNK_BYTES, last * 2), size + 16)
        memory, error :: scratch.backing.function(scratch.backing.data, wanted, 16, null, 0)
        if error != null || memory.count < wanted {
            return null
        }
        scratch.chunks[at] = ScratchChunk.{data = cast[mut rawptr](memory.data), size = wanted}
        scratch.count = at + 1
        // Every chunk before the new one is the current one or full: the new one is used from here
        scratch.current = at
    }
}

/** Give back every chunk scratch holds; it's empty after. */
free_scratch :: fn(scratch : ptr[mut Scratch]) {
    for &chunk, i in scratch.chunks {
        if i < scratch.count {
            scratch.backing.function(scratch.backing.data, 0, 16, chunk.data, chunk.size)
        }
    }
    scratch.count = 0
    scratch.current = 0
}

/** scratch as an Allocator: allocations from its end, frees ignored (a restore takes them back), resizes copied. */
scratch_allocator :: fn(scratch #escaping : ptr[mut Scratch]) -> runtime.Allocator {
    return runtime.Allocator.{scratch_function, cast[rawptr](scratch)}
}

/** scratch_allocator's function. */
scratch_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    scratch :: cast[ptr[mut Scratch]](allocator_data)
    empty : mut u8[]
    if size == 0 {
        return empty, null
    }
    memory :: scratch_allocate(scratch, size, max(alignment, 1))
    if memory == null {
        return empty, .OutOfMemory
    }
    given :: view_of(cast[ptr[mut u8]](memory), size)
    if old_memory != null && old_size > 0 {
        intrinsics.mem_copy(cast[mut rawptr](given.data), old_memory, min(old_size, size))
    }
    return given, null
}
