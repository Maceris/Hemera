package lua_host

import compiler from "base:compiler"
import maps from "std:maps"
import reflection from "std:reflection"
import lua from "vendor:lua"

/*
 * Userdata handles (plan.md 3.5): a host type, like Handle{index, generation}, given to Lua as a full userdata holding
 * the value by its bytes, never a pointer, with a metatable of its type's own. The metatable has the type's methods as
 * __index, its name as __name for error messages, __metatable false so scripts can neither see nor swap it, __eq
 * comparing the values' bytes, and __gc only when the type has a release function. A handle that's gone stale (its
 * generation no longer matches) is the host's to notice when it's used: Lua only carries it.
 */

/**
 * What a handle type's __gc needs: kept in a full userdata of its own, the __gc closure's upvalue, so Lua frees it
 * with the closure, after the last handle's __gc has run (lua_close included).
 *
 * @tparam T The handle type.
 */
HandleRecord :: struct[T] {
    /** Releases a handle whose userdata Lua collected. */
    release : fn(handle : T),
}

/** What make_handle_metatable_step makes the metatable of, and what it gives back. */
HandleRequest :: struct #scoped {
    /** The type's name, for __name. */
    name : string,
    /** The functions for __index's table. */
    methods : lua.luaL_Reg[],
    /** The __gc function, handle_gc[T]; null for none. */
    gc : lua.lua_CFunction?,
    /** The bytes of the type's HandleRecord, copied into the __gc closure's userdata; empty when there's no __gc. */
    record : u8[],
    /** Set by the step: the metatable's registry reference. */
    reference : i32,
}

/**
 * Make T a handle type in a Vm: from then on T converts as its userdata (push_handle, check_handle, and push_typed
 * and read_typed, as a field of a struct too).
 *
 * Register it before anything converts a type holding T, which would have converted T as a plain struct.
 *
 * @tparam T The handle type: plain data, copied by its bytes; size_of(T) bytes go in each userdata.
 * @param vm The Vm, not inside a script's run of its own main thread; its stack is as it was after.
 * @param T The type, given as a value: register_handle_type(&vm, NodeHandle, methods, null).
 * @param methods The functions a handle's methods are looked up in (h:name()), each called with the handle first;
 *     copied into the metatable's __index table, so the view needn't outlive the call. May be empty.
 * @param release Called with a handle's value when Lua collects its userdata (__gc), and for every handle left when
 *     the Vm closes; null for a type that needs nothing released, which gets no __gc.
 * @return Ok once T is a handle type.
 * @error ALREADY_CONVERTED T was registered already, or a converter was built for it as a plain type.
 * @error OUT_OF_MEMORY The Vm's memory cap or allocator refused the metatable or the converter; the message says which.
 */
register_handle_type :: fn[T](
    vm : ptr[mut Vm],
    T : type,
    methods : lua.luaL_Reg[],
    release : (fn(handle : T))?
) -> Result[void, ConvertError] {
    state :: convert_state_of(vm.L)
    info :: type_info_of(T)
    key :: cast[uintptr](info)
    name :: type_name(info)
    path := Path.{root = name}
    if maps.map_has(&state.converters, key) {
        return .Error(
            error_of(&path, path_error(.ALREADY_CONVERTED, &path, "converted already: register handle types first"))
        )
    }
    record : HandleRecord[T]
    request := HandleRequest.{name = name, methods = methods}
    match release {
        case Some(function) => {
            record.release = function
            request.gc = handle_gc[T]
            request.record = view_of(cast[ptr[u8]](cast[rawptr](&record)), size_of(HandleRecord[T]))
        }
        case None => {}
    }
    match protected(vm.L, make_handle_metatable_step, cast[rawptr](&request)) {
        case Ok => {}
        case Error(error) => {
            failure :: error_of(&path, path_error(.OUT_OF_MEMORY, &path, "the metatable: ", error.message))
            compiler.release(error)
            return .Error(failure)
        }
    }
    made : Result[ptr[mut Converter], ConvertFault]
    push_context convert_context (allocator = state.allocator) {
        made = new_converter(state, key, reflection.unaliased(info), name, &path)
    }
    converter :: match made {
        case Ok(converter) => converter
        case Error(fault) => return .Error(error_of(&path, fault))
    }
    converter.kind = .HANDLE
    converter.metatable = request.reference
    return .Ok
}

/**
 * Make a handle type's metatable and keep it in the registry: register_handle_type's protected step.
 *
 * @param L The Vm's main thread; its stack is as it was after.
 * @param data The HandleRequest, whose reference is set.
 * @return Ok once the metatable is in the registry.
 * @error Thrown Lua ran out of memory.
 */
make_handle_metatable_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request :: cast[ptr[mut HandleRequest]](data)
    lua.luaL_checkstack(L, 4, null)?
    lua.lua_createtable(L, 0, 5)?
    _ = lua.lua_pushlstring(L, request.name, request.name.count)?
    lua.lua_setfield(L, -2, "__name")?
    lua.lua_createtable(L, 0, cast[i32](request.methods.count))?
    lua.luaL_setfuncs(L, request.methods, 0)?
    lua.lua_setfield(L, -2, "__index")?
    lua.lua_pushboolean(L, 0)
    lua.lua_setfield(L, -2, "__metatable")?
    lua.lua_pushcfunction(L, handle_eq)
    lua.lua_setfield(L, -2, "__eq")?
    match request.gc {
        case Some(function) => {
            block :: lua.lua_newuserdatauv(L, request.record.count, 0)?
            for byte, at in request.record {
                if at < block.count {
                    block[at] = byte
                }
            }
            lua.lua_pushcclosure(L, function, 1)?
            lua.lua_setfield(L, -2, "__gc")?
        }
        case None => {}
    }
    request.reference = lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)?
    return .Ok
}

/**
 * A handle type's __eq: two handles are equal when they're of the same type and their bytes are.
 *
 * @param L The thread, with the two operands at 1 and 2.
 * @return One result, the boolean.
 */
handle_eq :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    equal := false
    if lua.lua_type(L, 1) == lua.LUA_TUSERDATA && lua.lua_type(L, 2) == lua.LUA_TUSERDATA {
        if lua.lua_getmetatable(L, 1) != 0 && lua.lua_getmetatable(L, 2) != 0 {
            size :: lua.lua_rawlen(L, 1)
            equal = lua.lua_rawequal(L, -1, -2) != 0 && size == lua.lua_rawlen(L, 2)
            if equal {
                equal = reflection.bytes_equal(lua.lua_touserdata(L, 1), lua.lua_touserdata(L, 2), cast[usize](size))
            }
        }
    }
    lua.lua_pushboolean(L, if equal { 1 } else { 0 })
    return .Ok(1)
}

/**
 * A handle type's __gc: release the handle a collected userdata held.
 *
 * @tparam T The handle type.
 * @param L The thread, with the userdata at 1 and the type's HandleRecord as upvalue 1.
 * @return No results.
 */
handle_gc :: fn[T](L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    record :: lua.lua_touserdata(L, lua.lua_upvalueindex(1))
    block :: lua.lua_touserdata(L, 1)
    if record != null && block != null && lua.lua_rawlen(L, 1) >= cast[u64](size_of(T)) {
        handle :: cast[ptr[T]](block)^
        cast[ptr[HandleRecord[T]]](record).release(handle)
    }
    return .Ok(0)
}

/**
 * Push a handle as its userdata.
 *
 * @tparam T A handle type registered with register_handle_type.
 * @param L The thread; one value is pushed on success.
 * @param handle The handle, copied into the userdata.
 * @return Ok once it's pushed.
 * @error UNCONVERTIBLE T isn't a registered handle type.
 * @error RAISED Lua ran out of memory: the error object is on top.
 */
push_handle :: fn[T](L : ptr[mut lua.lua_State], handle : T) -> Result[void, ConvertError] {
    state :: convert_state_of(L)
    converter :: handle_converter(state, type_info_of(T))
    path := Path.{root = type_name(type_info_of(T))}
    if converter == null {
        return .Error(error_of(&path, path_error(.UNCONVERTIBLE, &path, "not a registered handle type")))
    }
    value := handle
    return push_with(L, bit_cast[ptr[Converter]](converter), cast[rawptr](&value))
}

/**
 * Check that an argument is a handle of T, and give its value, for a host function.
 *
 * @tparam T A handle type registered with register_handle_type.
 * @param L The thread the host function runs on.
 * @param index The argument's index.
 * @return The handle's value, copied out of the userdata.
 * @error Thrown The argument isn't a T: raised with luaL_typeerror's message ("bad argument #1 to 'f' (NodeHandle
 *     expected, got number)"); or T isn't a registered handle type.
 */
check_handle :: fn[T](L : ptr[mut lua.lua_State], index : i32) -> Result[T, lua.Thrown] {
    state :: convert_state_of(L)
    converter :: handle_converter(state, type_info_of(T))
    if converter == null {
        _ = lua.luaL_error(L, "%s isn't a registered handle type", type_name(type_info_of(T)))?
        return .Error(lua.Thrown.{})
    }
    found :: bit_cast[ptr[Converter]](converter)
    if !is_handle_of(L, found, index) {
        _ = lua.luaL_typeerror(L, index, found.name)?
        return .Error(lua.Thrown.{})
    }
    return .Ok(cast[ptr[T]](lua.lua_touserdata(L, index))^)
}

/**
 * Find a type's converter if it's a registered handle type.
 *
 * @param state The Vm's state.
 * @param info The type's description.
 * @return Its HANDLE converter; null if it isn't one.
 */
handle_converter :: fn(state : ptr[mut ConvertState], info : ptr[compiler.TypeInfo]) -> ptr[mut Converter]? {
    converter :: maps.map_get(&state.converters, cast[uintptr](info)) or_return null
    if converter.kind != .HANDLE {
        return null
    }
    return converter
}
