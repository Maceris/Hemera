package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import lua from "vendor:lua"

/*
 * Refs, which pin Lua values from Hemera, and Values, which carry nil, booleans, numbers, copied strings and Refs
 * between Hemera and Lua; and calling a Lua function from the host.
 */

/**
 * A Lua value pinned from Hemera: a registry reference (luaL_ref), so the collector keeps the value alive while the
 * Ref is. Owned: release_ref unpins it, on every path, which the compiler checks. A Ref belongs to one Vm, and must be
 * released before that Vm closes (close_vm asserts it). Tables, functions, threads and userdata cross as Refs.
 */
Ref :: struct #owned(release_ref) #unrestricted {
    /** The Vm's HostState: where the reference is released. */
    host : ptr[mut HostState],
    /** The reference in the registry, from luaL_ref; lua.LUA_REFNIL for nil, which is pinned by nothing. */
    id : i32,
}

/**
 * Unpins ref's value (luaL_unref on the main thread): the collector may free it once nothing else holds it. Needs one
 * slot of the main thread's stack, which it makes room for; in the one case it can't (the stack can't grow, no
 * memory), the value stays pinned until close_vm, and the Ref counts as released all the same.
 */
release_ref :: fn(ref : Ref) {
    host := ref.host
    id := ref.id
    compiler.forget(ref)
    unpin(host, id)
}

/** release_ref's work: frees reference id of host's Vm, and counts the Ref gone. */
unpin :: fn(host : ptr[mut HostState], id : i32) {
    if id >= 0 && has_room(host.vm.L, 1) {
        match lua.luaL_unref(host.vm.L, lua.LUA_REGISTRYINDEX, id) {
            case Ok => {}
            case Error(thrown) => {
                // Unreachable: luaL_unref only writes keys the registry already has, which allocates nothing
                lua.Thrown_release(thrown)
            }
        }
    }
    host.live_refs -= 1
}

/**
 * new_ref's step on the main thread: pops the value on top into the registry, its reference into data (an i32).
 * luaL_ref uses two slots above the value, which new_ref made room for (PIN_ROOM).
 */
pin_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    cast[ptr[mut i32]](data)^ = lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)?
    return .Ok
}

/** The main thread's slots new_ref needs: the value, and two more for luaL_ref. */
PIN_ROOM : i32 : 3

/**
 * Pins the value at index of L's stack. L may be any thread of the Vm, a suspended or finished script's included: the
 * value is copied to the main thread to be pinned there. It makes the room it needs on both (one slot on L, three on
 * the main thread), so it works however full their frames are: after a call that took every result, or inside a host
 * function that has used all of its own. The main thread must be able to run (it is, unless the host is inside
 * lua_close).
 *
 * @param index A valid stack index of L (absolute or relative to the top; not a pseudo-index other than the
 *     registry's own LUA_REGISTRYINDEX).
 * @param allocator Where an error's copies come from.
 * @return The Ref, the caller's to release; a Memory error when the registry can't grow (the cap, or the allocator:
 *     "not enough memory"), or a stack can't ("stack overflow (no room to pin a value)"). Nothing is left pushed
 *     either way.
 */
new_ref :: fn(L : ptr[mut lua.lua_State], index : i32, allocator := context.allocator) -> Result[Ref, HostError] {
    host := host_of(L)
    main := host.vm.L
    if !has_room(L, 1) || !has_room(main, PIN_ROOM) {
        return .Error(no_room_error("no room to pin a value", allocator))
    }
    lua.lua_pushvalue(L, index)
    if L != main {
        lua.lua_xmove(L, main, 1)
    }
    id : i32 = lua.LUA_NOREF
    // after a failure, the value pushed goes too
    protected(main, pin_step, cast[rawptr](&id), allocator, lua.lua_gettop(main) - 1)?
    host.live_refs += 1
    return .Ok(Ref.{host = host, id = id})
}

/**
 * Pushes ref's value onto L's stack (lua_rawgeti from the registry), allocating nothing. L needs one free slot, and
 * must be a thread of ref's Vm (asserted).
 */
push_ref :: fn(L : ptr[mut lua.lua_State], ref : ptr[Ref]) {
    assert(host_of(L) == ref.host, "a Ref pushed into another Vm")
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](ref.id))
}

/**
 * A second Ref to ref's value, released on its own.
 *
 * @return The Ref; a Memory error when the registry can't grow.
 */
copy_ref :: fn(ref : ptr[Ref], allocator := context.allocator) -> Result[Ref, HostError] {
    return copy_pinned(ref.host, ref.id, allocator)
}

/** copy_ref's work, for reference id of host's Vm. */
copy_pinned :: fn(host : ptr[mut HostState], id : i32, allocator : runtime.Allocator) -> Result[Ref, HostError] {
    main := host.vm.L
    if !has_room(main, 1) {
        return .Error(no_room_error("no room to pin a value", allocator))
    }
    _ = lua.lua_rawgeti(main, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](id))
    result := new_ref(main, -1, allocator)
    restore_top(main, -2)
    return result
}

/**
 * The Lua type of ref's value: lua.LUA_TNIL, LUA_TTABLE, LUA_TFUNCTION and the rest; lua.LUA_TNONE only when the main
 * thread's stack has no room for one more value and can't grow (no memory).
 */
ref_type :: fn(ref : ptr[Ref]) -> i32 {
    return pinned_type(ref.host, ref.id)
}

/** ref_type's work, for reference id of host's Vm. */
pinned_type :: fn(host : ptr[mut HostState], id : i32) -> i32 {
    main := host.vm.L
    if !has_room(main, 1) {
        return lua.LUA_TNONE
    }
    kind := lua.lua_rawgeti(main, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](id))
    restore_top(main, -2)
    return kind
}

/** A copy of a Lua string, owned: release_string_copy gives its bytes back to allocator. */
StringCopy :: struct #owned(release_string_copy) #unrestricted {
    /** The bytes, '\0's included; "" allocates nothing. */
    text : string,
    /** Where text came from. */
    allocator : runtime.Allocator,
}

/** Gives copy's bytes back. */
release_string_copy :: fn(copy : StringCopy) {
    strings.free_string(copy.text, copy.allocator)
    compiler.forget(copy)
}

/**
 * A Lua value as Hemera holds it: nil, a boolean, an integer, a float, a copy of a string, or a Ref to anything else
 * (a table, function, thread or userdata, light userdata included). It holds something to give back when it's a
 * String or a Ref; but to the compiler every Value is an owner, whichever case it holds (a union can't name its own
 * release function), so a local one is ended with release_value, which does nothing for nil, booleans and numbers:
 *
 *     turn := Value.Int(7)
 *     defer release_value(turn)
 *     reached := post_tag(vm, "game.turn", &turn)
 */
Value :: union {
    Nil,
    Bool(bool),
    Int(lua.lua_Integer),
    Float(lua.lua_Number),
    String(StringCopy),
    Ref(Ref),
}

/** Releases what value holds: a string's bytes, or a Ref. */
release_value :: fn(value : Value) {
    match value {
        case String(copy) => strings.free_string(copy.text, copy.allocator)
        case Ref(ref) => unpin(ref.host, ref.id)
        case _ => {}
    }
    compiler.forget(value)
}

/** The Lua type of value: lua.LUA_TNIL, LUA_TBOOLEAN, LUA_TNUMBER, LUA_TSTRING, or a Ref's value's type. */
value_type :: fn(value : ptr[Value]) -> i32 {
    match value^ {
        case Nil => return lua.LUA_TNIL
        case Bool(_) => return lua.LUA_TBOOLEAN
        case Int(_) => return lua.LUA_TNUMBER
        case Float(_) => return lua.LUA_TNUMBER
        case String(_) => return lua.LUA_TSTRING
        case Ref(ref) => return pinned_type(ref.host, ref.id)
    }
}

/**
 * A copy of value, released on its own: a string's bytes copied again, a Ref copied (copy_ref).
 *
 * @param allocator Where a string's copy, a Ref's error and an error's copies come from.
 * @return The copy; a Memory error when there's no memory for it.
 */
copy_value :: fn(value : ptr[Value], allocator := context.allocator) -> Result[Value, HostError] {
    match value^ {
        case Nil => return .Ok(.Nil)
        case Bool(b) => return .Ok(.Bool(b))
        case Int(i) => return .Ok(.Int(i))
        case Float(f) => return .Ok(.Float(f))
        case String(copy) => return string_value(copy.text, allocator)
        case Ref(ref) => {
            copied := copy_pinned(ref.host, ref.id, allocator)?
            return .Ok(.Ref(compiler.take(&copied))) // Hemera: a Result literal doesn't move an owner (hemera_issues)
        }
    }
}

/**
 * A new Ref to the value a Ref Value holds, released on its own.
 *
 * @return The Ref; a Runtime error "not a Ref" when value isn't one, a Memory error when the registry can't grow.
 */
ref_of_value :: fn(value : ptr[Value], allocator := context.allocator) -> Result[Ref, HostError] {
    match value^ {
        case Ref(ref) => return copy_pinned(ref.host, ref.id, allocator)
        case _ => return .Error(make_host_error(.Runtime, "not a Ref", "", allocator))
    }
}

/** Releases each of values, and frees the array. */
release_values :: fn(values #escaping : Value[..]) {
    runtime.array_release(values, release_value)
}

/**
 * A string Value: a copy of text.
 *
 * @param allocator Where the copy comes from, and goes back to at release_value.
 * @return The value; a Memory error when the allocator has no memory for the copy.
 */
string_value :: fn(text : string, allocator := context.allocator) -> Result[Value, HostError] {
    match strings.clone(text, allocator) {
        case Ok(copy) => return .Ok(.String(StringCopy.{text = copy, allocator = allocator}))
        case Error(_) => return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
}

/**
 * The value at index of L's stack, as a Value: nil (none too), booleans, integers and floats as themselves, a string
 * copied, anything else pinned by a new Ref (new_ref: L may be any thread of the Vm, with one free slot). Nothing is
 * converted: a number stays a number, a string a string.
 *
 * @param allocator Where a string's copy and an error's come from.
 * @return The value, the caller's to release; a Memory error when a copy or a Ref has no memory.
 */
read_value :: fn(L : ptr[mut lua.lua_State], index : i32, allocator := context.allocator) -> Result[Value, HostError] {
    kind := lua.lua_type(L, index)
    if kind == lua.LUA_TNIL || kind == lua.LUA_TNONE {
        return .Ok(.Nil)
    }
    if kind == lua.LUA_TBOOLEAN {
        return .Ok(.Bool(lua.lua_toboolean(L, index) != 0))
    }
    if kind == lua.LUA_TNUMBER {
        if lua.lua_isinteger(L, index) != 0 {
            return .Ok(.Int(lua.lua_tointeger(L, index)))
        }
        return .Ok(.Float(lua.lua_tonumber(L, index)))
    }
    if kind == lua.LUA_TSTRING {
        return string_value(lua_string_at(L, index), allocator)
    }
    ref := new_ref(L, index, allocator)?
    return .Ok(.Ref(compiler.take(&ref))) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/**
 * Pushes value onto L's stack: a string is interned (copied into Lua), a Ref's value pushed. Raises: for a host
 * function, or a step run protected; elsewhere use push_values. L needs one free slot; a Ref must be of L's Vm.
 */
push_value :: fn(L : ptr[mut lua.lua_State], value : ptr[Value]) -> Result[void, lua.Thrown] {
    match value^ {
        case Nil => lua.lua_pushnil(L)
        case Bool(b) => lua.lua_pushboolean(L, if b { 1 } else { 0 })
        case Int(i) => lua.lua_pushinteger(L, i)
        case Float(f) => lua.lua_pushnumber(L, f)
        case String(copy) => {
            _ = lua.lua_pushlstring(L, copy.text, copy.text.count)?
        }
        case Ref(ref) => {
            assert(host_of(L) == ref.host, "a Ref pushed into another Vm")
            _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](ref.id))
        }
    }
    return .Ok
}

/** push_values' request, through the protected step. */
PushRequest :: struct #scoped {
    values : Value[],
}

/** push_values' step on the main thread: each value pushed, in the room push_values made. */
push_values_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[PushRequest]](data)
    for &value in request.values {
        push_value(L, value)?
    }
    return .Ok
}

/**
 * Pushes values onto to's stack, in order, protected: from the host at any time, onto any thread of vm (a suspended
 * script's, for lua_resume, included). They're pushed on the main thread and moved over (lua_xmove); room is made on
 * both, however full their frames are.
 *
 * @param values At most MAX_VALUES.
 * @return An error, with nothing pushed, when there's no memory for the strings, or a Memory error "stack overflow
 *     (too many values)" when a stack can't grow to hold them.
 */
push_values :: fn(
    vm : ptr[mut Vm],
    to : ptr[mut lua.lua_State],
    values : Value[],
    allocator := context.allocator
) -> Result[void, HostError] {
    main := vm.L
    if values.count > cast[usize](MAX_VALUES) {
        return .Error(no_room_error("too many values", allocator))
    }
    count := cast[i32](values.count)
    if !has_room(main, count) || (to != main && !has_room(to, count)) {
        return .Error(no_room_error("too many values", allocator))
    }
    request := PushRequest.{values = values}
    protected(main, push_values_step, cast[rawptr](&request), allocator)?
    if to != main {
        lua.lua_xmove(main, to, count)
    }
    return .Ok
}

/**
 * Reads the values from index first up to L's top as Values (read_value), in order.
 *
 * @param allocator Where the array, the strings' copies and an error's come from.
 * @return The values, the caller's to release (release_values); an error, with none kept, when one has no memory.
 */
read_values :: fn(
    L : ptr[mut lua.lua_State],
    first : i32,
    allocator := context.allocator
) -> Result[Value[..], HostError] {
    values : Value[..]
    match read_into(L, first, &values, allocator) {
        case Ok => {}
        case Error(error) => {
            release_values(values)
            return failed[Value[..]](error)
        }
    }
    return .Ok(compiler.take(&values)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/** read_values' work: the values added to values, its memory from allocator. */
read_into :: fn(
    L : ptr[mut lua.lua_State],
    first : i32,
    values : ptr[mut Value[..]],
    allocator : runtime.Allocator
) -> Result[void, HostError] {
    top := lua.lua_gettop(L)
    if top < first {
        return .Ok
    }
    reserved : runtime.AllocatorError? = null
    push_context reading (allocator = allocator) {
        reserved = runtime.array_try_reserve(values, cast[usize](top - first + 1))
    }
    if reserved != null {
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    index := first
    loop {
        if index > top {
            break
        }
        value := read_value(L, index, allocator)?
        runtime.array_add(values, compiler.take(&value)) // within the capacity reserved: no allocation
        index += 1
    }
    return .Ok
}

/** call's request, through the protected step. */
CallRequest :: struct #scoped {
    function : ptr[Ref],
    arguments : Value[],
}

/**
 * The most values push_values pushes, or call passes, at once: a Lua stack's limit (LUAI_MAXSTACK). Past it they're
 * refused as a stack overflow.
 */
MAX_VALUES : i32 : lua.LUAI_MAXSTACK

/**
 * call's step on the main thread: the message handler, the function and the arguments pushed, in the room call made.
 */
call_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[CallRequest]](data)
    lua.lua_pushcfunction(L, traceback_handler)
    push_ref(L, request.function)
    for &value in request.arguments {
        push_value(L, value)?
    }
    return .Ok
}

/**
 * Calls function's value with arguments on vm's main thread, protected, to completion: trusted code, with no budget
 * (scripts run under one: run). It may not yield (a yield outside a coroutine is an error, "attempt to yield from
 * outside a coroutine").
 *
 * The call runs inside the Vm's ScriptContext (vm, app VmOptions.app; thread and script null, since the code running
 * isn't a script's), so actions and release functions it reaches find the app.
 *
 * It may be called from a host function running in vm, a script's included. Inside a budgeted run it still runs
 * unbudgeted and unhooked, to its end however long that takes: the state's budget is put aside for the call (no
 * library check raises "budget exceeded" in it, and none of its work is charged to the script) and given back after,
 * as it was. A host function that calls it lets a script start as much work as the call does, so it is for work the
 * host bounds itself.
 *
 * @param function A function, or a value with __call.
 * @param arguments At most MAX_VALUES - 2; more is a Memory error "stack overflow (too many arguments)".
 * @param allocator Where the results, their copies and an error's come from.
 * @return Every result (any number: the stack makes room for them), the caller's to release (release_values); or the
 *     error, with a traceback for a runtime error. The main thread's stack is as it was either way.
 */
call :: fn(
    vm : ptr[mut Vm],
    function : ptr[Ref],
    arguments : Value[],
    allocator := context.allocator
) -> Result[Value[..], HostError] {
    L := vm.L
    if arguments.count > cast[usize](MAX_VALUES - 2) || !has_room(L, cast[i32](arguments.count) + 2) {
        return .Error(no_room_error("too many arguments", allocator))
    }
    saved := pause_budget(vm)
    result : Result[Value[..], HostError]
    node := runtime.extension_node(&vm.host.context)
    push_context calling (extensions = &node) {
        result = call_unbudgeted(vm, function, arguments, allocator)
    }
    restore_budget(vm, saved)
    return result
}

/** call's work, with the budget put aside and the context pushed. */
call_unbudgeted :: fn(
    vm : ptr[mut Vm],
    function : ptr[Ref],
    arguments : Value[],
    allocator : runtime.Allocator
) -> Result[Value[..], HostError] {
    L := vm.L
    base := lua.lua_gettop(L)
    request := CallRequest.{function = function, arguments = arguments}
    protected(L, call_step, cast[rawptr](&request), allocator)?
    status : i32 = lua.LUA_OK
    match lua.lua_pcall(L, cast[i32](arguments.count), lua.LUA_MULTRET, base + 1) {
        case Ok(result) => status = result
        case Error(thrown) => {
            /*
             * Unreachable: lua_pcall with no continuation raises nothing (its function runs non-yieldable, so not even
             * a coroutine closing itself gets a raise past it)
             */
            lua.Thrown_release(thrown)
            restore_top(L, base)
            return .Error(make_host_error(.Runtime, "lua_pcall raised", "", allocator))
        }
    }
    if status != lua.LUA_OK {
        error := error_at(L, -1, status, allocator)
        restore_top(L, base)
        return .Error(compiler.take(&error)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
    }
    results := read_values(L, base + 2, allocator)
    restore_top(L, base)
    return results
}
