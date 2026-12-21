package lua_host

import compiler from "base:compiler"
import lua from "vendor:lua"

/*
 * Loading chunks: text always, binary only through load_binary, the explicit choice to trust a chunk.
 */

/** load_text's and load_binary's request, through the protected step. */
LoadRequest :: struct #scoped {
    source : string,
    name : string,
    /** Whether the chunk is binary (mode "b") rather than text ("t"). */
    binary : bool,
    env : ptr[Ref]?,
    /** The loaded function's reference, set on success. */
    id : i32,
    /** luaL_loadbufferx's status: LUA_OK, or why the chunk didn't load. */
    status : i32,
}

/**
 * The main thread's slots load_step uses at most, which load_chunk makes room for: the chunk name, the source, the
 * function (or the error), the env, and two more for luaL_ref above the function.
 */
LOAD_ROOM : i32 : 6

/**
 * The load step on the main thread: the chunk name ("=" and the name), the chunk compiled, its _ENV set, and the
 * function pinned. A chunk that doesn't load isn't raised: its status goes in the request, and its message stays on
 * top, above the chunk name, for load_chunk to read. Pushes at most LOAD_ROOM values.
 */
load_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[mut LoadRequest]](data)
    chunkname := lua.lua_pushfstring(L, "=%s", request.name)?
    /*
     * Upstream: none. The source is copied into a Lua string to be read from: luaL_loadbufferx's buff is #escaping
     * (for a fixed buffer, mode "B"), and the caller's source may be anywhere; the copy is garbage once loaded.
     */
    source := lua.lua_pushlstring(L, request.source, request.source.count)?
    mode := if request.binary { "b" } else { "t" }
    request.status = lua.luaL_loadbufferx(L, source, source.count, chunkname, mode)?
    if request.status != lua.LUA_OK {
        return .Ok
    }
    if request.env is_some {
        push_ref(L, bit_cast[ptr[Ref]](request.env))
        if lua.lua_setupvalue(L, -2, 1) is_none {
            lua.lua_pop(L, 1)? // a function with no upvalue (impossible for a main chunk): the env isn't needed
        }
    }
    request.id = lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)?
    lua.lua_pop(L, 2)? // the chunk name and the source
    return .Ok
}

/** load_text's and load_binary's work. */
load_chunk :: fn(
    vm : ptr[mut Vm],
    source : string,
    name : string,
    binary : bool,
    env : ptr[Ref]?,
    allocator := context.allocator
) -> Result[Ref, HostError] {
    if env is_some {
        assert(bit_cast[ptr[Ref]](env).host == vm.host, "an env from another Vm")
    }
    L := vm.L
    if !has_room(L, LOAD_ROOM) {
        return .Error(no_room_error("no room to load a chunk", allocator))
    }
    base := lua.lua_gettop(L)
    request := LoadRequest.{
        source = source,
        name = name,
        binary = binary,
        env = env,
        id = lua.LUA_NOREF,
        status = lua.LUA_OK,
    }
    protected(L, load_step, cast[rawptr](&request), allocator)?
    if request.status != lua.LUA_OK {
        error := error_at(L, -1, request.status, allocator)
        restore_top(L, base)
        return .Error(compiler.take(&error)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
    }
    vm.host.live_refs += 1
    return .Ok(Ref.{host = vm.host, id = request.id})
}

/**
 * Compiles source as a text chunk (mode "t": a binary chunk is refused) into a function, not run.
 *
 * @param source The chunk's text; not kept.
 * @param name The chunk's name in messages and tracebacks, as given ("=" is put before it): an error on line 3 reads
 *     "name:3: ...".
 * @param env The chunk's _ENV (its first upvalue), such as make_env's; null for the global table.
 * @param allocator Where an error's copies come from.
 * @return The function, pinned; a Syntax error with Lua's message ("name:line: ... near ..."), or a Memory error.
 */
load_text :: fn(
    vm : ptr[mut Vm],
    source : string,
    name : string,
    env : ptr[Ref]? = null,
    allocator := context.allocator
) -> Result[Ref, HostError] {
    return load_chunk(vm, source, name, false, env, allocator)
}

/**
 * Loads a binary chunk (string.dump's, or luac's for the same 64-bit configuration) into a function, not run: the
 * explicit choice to trust it (plan 4.2's trusted). It is verified as it loads (lverify), so a malformed chunk is
 * refused or raises when run rather than breaking memory safety; trust is about what the code does, as for any code
 * given full access. Never for a sandbox's scripts, which load text only (load_text).
 *
 * @param chunk The chunk's bytes; copied while loading, not kept.
 * @param name The chunk's name in messages, as load_text's.
 * @param env The chunk's _ENV, as load_text's; null for the global table.
 * @param allocator Where an error's copies come from.
 * @return The function, pinned; a Syntax error for a malformed chunk or text ("attempt to load a text chunk"), or a
 *     Memory error.
 */
load_binary :: fn(
    vm : ptr[mut Vm],
    chunk : string,
    name : string,
    env : ptr[Ref]? = null,
    allocator := context.allocator
) -> Result[Ref, HostError] {
    return load_chunk(vm, chunk, name, true, env, allocator)
}
