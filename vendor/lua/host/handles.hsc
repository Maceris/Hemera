package lua_host

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import maps from "std:maps"
import reflection from "std:reflection"
import lua from "vendor:lua"

/*
 * Userdata handles (plan.md 3.5): a host type, like Handle{index, generation}, given to Lua as a full userdata holding
 * the value by its bytes, never a pointer, with a metatable of its type's own. The metatable has the type's methods as
 * __index, its name as __name for error messages, __metatable false so scripts can neither see nor swap it, __eq
 * comparing the values, and __gc only when the type has a release function. A handle that's gone stale (its
 * generation no longer matches) is the host's to notice when it's used: Lua only carries it.
 *
 * Identity: while a handle's userdata is alive, pushing an equal handle again gives that same userdata (each type
 * keeps its live userdata in a cache whose values are weak), so handles work as table keys (t[h]) and rawequal.
 */

/** The most bytes a handle type may have. */
MAX_HANDLE_BYTES :: 64

/**
 * What a handle type's __gc needs: kept in a full userdata of its own, the __gc closure's upvalue 1 (its upvalue 2 is
 * the type's metatable), so Lua frees it with the closure, after the last handle's __gc has run (lua_close included).
 *
 * @tparam T The handle type.
 */
HandleRecord :: struct[T] {
    /** Releases a handle whose userdata Lua collected; given the Vm's app (VmOptions.app). */
    release : fn(app : rawptr, handle : T),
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
    /** Set by the step: the cache's registry reference. */
    cache : i32,
}

/**
 * Make T a handle type in a Vm: from then on T converts as its userdata (push_handle, check_handle, and push_typed
 * and read_typed, as a field of a struct too).
 *
 * Register it before anything converts a type holding T, which would have converted T as a plain struct.
 *
 * @tparam T The handle type: plain data of at most MAX_HANDLE_BYTES bytes, made of integers, booleans, enums, floats
 *     and structs and static arrays of them (no strings, pointers, views or unions); each userdata holds its bytes,
 *     with any padding zeroed.
 * @param vm The Vm, not inside a script's run of its own main thread; its stack is as it was after.
 * @param T The type, given as a value: register_handle_type(&vm, NodeHandle, methods, null).
 * @param methods The functions a handle's methods are looked up in (h:name()), each called with the handle first;
 *     copied into the metatable's __index table, so the view needn't outlive the call. May be empty.
 * @param release Called with the Vm's app (VmOptions.app) and a handle's value when Lua collects its userdata (__gc),
 *     whenever a collection step runs (in a script's run, a call, or the host's own collect_garbage), and for every
 *     handle left when the Vm closes; null for a type that needs nothing released, which gets no __gc. It runs once
 *     per userdata: with the cache there's one userdata per handle value at a time, but a value pushed again after its
 *     userdata became garbage, before that one's __gc ran, gets a new userdata, so a release can follow a push of the
 *     same value: count pushes (or keep the object until a release finds no userdata left) rather than freeing at
 *     each release. It may not raise or call into Lua.
 * @return Ok once T is a handle type.
 * @error ALREADY_CONVERTED T was registered already, or a converter was built for it as a plain type.
 * @error UNCONVERTIBLE T isn't plain data as above.
 * @error OUT_OF_MEMORY The Vm's memory cap or allocator refused the metatable or the converter; the message says which.
 */
register_handle_type :: fn[T](
    vm : ptr[mut Vm],
    T : type,
    methods : lua.luaL_Reg[],
    release : (fn(app : rawptr, handle : T))?
) -> Result[void, ConvertError] {
    state :: &vm.host.convert
    info :: type_info_of(T)
    key :: cast[uintptr](info)
    name :: type_name(info)
    path := Path.{root_type = info}
    if maps.map_has(&state.converters, key) {
        return .Error(
            error_of(&path, path_error(.ALREADY_CONVERTED, &path, "converted already: register handle types first"))
        )
    }
    if info.size > MAX_HANDLE_BYTES || !is_plain_data(info) {
        return .Error(
            error_of(
                &path,
                path_error(
                    .UNCONVERTIBLE,
                    &path,
                    "a handle type is plain data of at most 64 bytes: numbers, booleans, enums, and structs and static",
                    " arrays of them"
                )
            )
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
        case Error(fault) => {
            // The references go with the type, which isn't one
            unref(vm.L, request.reference)
            unref(vm.L, request.cache)
            return .Error(error_of(&path, fault))
        }
    }
    converter.kind = .HANDLE
    converter.named = info
    converter.metatable = request.reference
    converter.cache = request.cache
    converter.built = true
    return .Ok
}

/** Free a registry reference made on L's Vm's main thread (luaL_unref), which raises nothing. */
unref :: fn(L : ptr[mut lua.lua_State], reference : i32) {
    match lua.luaL_unref(L, lua.LUA_REGISTRYINDEX, reference) {
        case Ok => {}
        case Error(thrown) => {
            // Unreachable: luaL_unref only writes keys the registry already has, which allocates nothing
            lua.Thrown_release(thrown)
        }
    }
}

/**
 * Tell whether a type is plain data a handle may be: integers, booleans, enums, floats, chars, and structs (not
 * #union) and static arrays of them, at any depth.
 *
 * @param info Any type's description.
 * @return True if it is.
 */
is_plain_data :: fn(info : ptr[compiler.TypeInfo]) -> bool {
    base :: reflection.unaliased(info)
    variant :: base.variant
    if variant == .INTEGER || variant == .BOOLEAN || variant == .ENUM || variant == .FLOAT || variant == .CHAR {
        return true
    }
    if variant == .STRUCT {
        struct_info :: cast[ptr[compiler.TypeInfoStruct]](base)
        if struct_info.is_union {
            return false
        }
        for &member in struct_info.members {
            if !is_plain_data(member.member_type) {
                return false
            }
        }
        return true
    }
    if variant == .ARRAY {
        array_info :: cast[ptr[compiler.TypeInfoArray]](base)
        for &shape in array_info.dimensions {
            if shape.type != .STATIC {
                return false
            }
        }
        return is_plain_data(array_info.base_type)
    }
    return false
}

/**
 * Copy a handle's bytes without its padding: each member's bytes in place, at any depth, into a target zeroed
 * beforehand, so equal handles give equal bytes.
 *
 * @param info The handle type's description, plain data (is_plain_data).
 * @param source Where the handle is.
 * @param target Where its bytes go, info.size of them, zeroed.
 */
canonical_handle :: fn(info : ptr[compiler.TypeInfo], source : rawptr, target : mut rawptr) {
    base :: reflection.unaliased(info)
    if base.variant == .STRUCT {
        for &member in cast[ptr[compiler.TypeInfoStruct]](base).members {
            canonical_handle(member.member_type, source + member.offset, target + member.offset)
        }
        return void
    }
    if base.variant == .ARRAY {
        // Static arrays only: every dimension's elements are the base type's, one after another
        element :: cast[ptr[compiler.TypeInfoArray]](base).base_type
        step :: element.size
        if step > 0 {
            for at in 0..<(base.size / step) {
                canonical_handle(element, source + at * step, target + at * step)
            }
        }
        return void
    }
    intrinsics.mem_copy(target, source, base.size)
}

/**
 * Make a handle type's metatable and its cache, and keep both in the registry: register_handle_type's protected step.
 *
 * @param L The Vm's main thread; its stack is as it was after.
 * @param data The HandleRequest, whose reference and cache are set.
 * @return Ok once both are in the registry.
 * @error Thrown Lua ran out of memory.
 */
make_handle_metatable_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request :: cast[ptr[mut HandleRequest]](data)
    lua.luaL_checkstack(L, 5, null)?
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
            lua.lua_pushvalue(L, -2) // the metatable, which handle_gc checks its argument's against
            lua.lua_pushcclosure(L, function, 2)?
            lua.lua_setfield(L, -2, "__gc")?
        }
        case None => {}
    }
    // The cache: the live userdata by their bytes, its values weak so it keeps none alive
    lua.lua_createtable(L, 0, 0)?
    lua.lua_createtable(L, 0, 1)?
    _ = lua.lua_pushlstring(L, "v", 1)?
    lua.lua_setfield(L, -2, "__mode")?
    _ = lua.lua_setmetatable(L, -2)?
    reference :: lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)?
    request.cache = reference
    made := lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)
    if made is_error {
        unref(L, reference)
    }
    request.reference = compiler.take(&made)?
    return .Ok
}

/**
 * A handle type's __eq: two handles are equal when they're of the same type and their values are, member by member
 * (their bytes, which have no padding: canonical_handle). With the cache, two userdata of equal handles are alive at
 * once only briefly (a value pushed again before its old userdata's __gc ran).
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
 * A handle type's __gc: release the handle a collected userdata held, with the Vm's app, once. Only a userdata whose
 * metatable is the type's (upvalue 2) is released, and its metatable is then taken away, so a second call (a script
 * that reached the __gc, as a binary chunk can) releases nothing, and the userdata no longer reads as a handle.
 *
 * @tparam T The handle type.
 * @param L The thread, with the userdata at 1, the type's HandleRecord as upvalue 1 and its metatable as upvalue 2.
 * @return No results. Raises nothing.
 */
handle_gc :: fn[T](L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    record :: lua.lua_touserdata(L, lua.lua_upvalueindex(1))
    if record == null || lua.lua_type(L, 1) != lua.LUA_TUSERDATA || lua.lua_getmetatable(L, 1) == 0 {
        return .Ok(0)
    }
    same :: lua.lua_rawequal(L, -1, lua.lua_upvalueindex(2)) != 0
    block :: lua.lua_touserdata(L, 1)
    if !same || block == null || lua.lua_rawlen(L, 1) < cast[u64](size_of(T)) {
        return .Ok(0)
    }
    handle :: cast[ptr[T]](block)^
    // Mark it released first: a release may not raise, nor call into Lua, so nothing runs between the two
    lua.lua_pushnil(L)
    _ = lua.lua_setmetatable(L, 1)? // Raises nothing: a nil metatable sets no __gc to check
    cast[ptr[HandleRecord[T]]](record).release(host_of(L).app, handle)
    return .Ok(0)
}

/**
 * Push a handle as its userdata: the one alive for an equal handle, or a new one. For a host function, or a step run
 * protected: it raises.
 *
 * @tparam T A handle type registered with register_handle_type.
 * @param L The thread; one value is pushed on success.
 * @param handle The handle, copied into the userdata (padding zeroed).
 * @return Ok once it's pushed.
 * @error Thrown Lua ran out of memory; or T isn't a registered handle type, raised as a Lua error.
 */
push_handle :: fn[T](L : ptr[mut lua.lua_State], handle : T) -> Result[void, lua.Thrown] {
    state :: convert_state_of(L)
    converter :: handle_converter(state, type_info_of(T))
    if converter == null {
        _ = raise_text(L, type_name(type_info_of(T)), ": not a registered handle type")?
        return .Ok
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
        _ = raise_text(L, type_name(type_info_of(T)), " isn't a registered handle type")?
        return .Error(raised_again())
    }
    found :: bit_cast[ptr[Converter]](converter)
    if !is_handle_of(L, found, index) {
        _ = lua.luaL_typeerror(L, index, found.name)?
        return .Error(raised_again())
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
