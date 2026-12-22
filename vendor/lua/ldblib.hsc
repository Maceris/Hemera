package lua

import intrinsics from "base:intrinsics"

/*
 * ldblib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Interface from Lua to its debug API
 */

/** Whether all of ldblib.c is ported. */
LDBLIB_PORTED :: true

/*
 ** The hook table at registry[HOOKKEY] maps threads to their current
 ** hook function.
 */
HOOKKEY :: "_HOOKKEY"

/*
 ** If L1 != L, L1 can be in any state, and therefore there are no
 ** guarantees about its stack space; any push in L1 must be
 ** checked.
 */
/** Makes room for n more values on L1's stack when it isn't L's; raises "stack overflow" in L when there's none. */
checkstack :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    if intrinsics.unlikely(L != L1 && lua_checkstack(L1, n)? == 0) {
        luaL_error(L, "stack overflow")?
    }
    return .Ok
}

/*
 ** Push thread L1 on L's stack. L1 must be the result of 'getthread'.
 */
/**
 * Pushes L1, the thread getthread gave, onto L's stack: from argument 1, or from the table getthread put there in its
 * place (which keeps it under L1's address as a light userdata key).
 */
// Upstream: from upstream 8bbc486334 (after 5.5.1)
pushthread :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State]) {
    if L1 == L {
        lua_pushthread(L)
    }
    else if lua_isthread(L, 1) {
        lua_pushvalue(L, 1)
    }
    else {
        // thread was replaced by a table; get it there
        _ = lua_rawgetp(L, 1, cast[rawptr](onheap(L1)))
    }
}

/** debug.getregistry(): the registry. */
// Upstream: a lua_CFunction; its type is that function type's
db_getregistry :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushvalue(L, LUA_REGISTRYINDEX)
    return .Ok(1)
}

/** debug.getmetatable(value): value's metatable, ignoring __metatable; nil when it has none. */
// Upstream: a lua_CFunction; its type is that function type's
db_getmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    if lua_getmetatable(L, 1) == 0 {
        lua_pushnil(L) // no metatable
    }
    return .Ok(1)
}

/**
 * debug.setmetatable(value, table): sets value's metatable (its type's, for a value that isn't a table or full
 * userdata), ignoring __metatable.
 *
 * @return value. Raises an argument error when argument 2 is neither nil nor a table.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_setmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := lua_type(L, 2)
    luaL_argexpected(L, t == LUA_TNIL || t == LUA_TTABLE, 2, "nil or table")?
    lua_settop(L, 2)?
    lua_setmetatable(L, 1)?
    return .Ok(1) // return 1st argument
}

/**
 * debug.getuservalue(u [, n]): full userdata u's n-th user value (n 1 by default) and true.
 *
 * @return The value and true; fail alone when u isn't a full userdata, nil alone when it has no n-th value.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_getuservalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := cast[i32](luaL_optinteger(L, 2, 1)?)
    if lua_type(L, 1) != LUA_TUSERDATA {
        luaL_pushfail(L)
    }
    else if lua_getiuservalue(L, 1, n) != LUA_TNONE {
        lua_pushboolean(L, 1)
        return .Ok(2)
    }
    return .Ok(1)
}

/**
 * debug.setuservalue(u, value [, n]): sets full userdata u's n-th user value (n 1 by default).
 *
 * @return u; fail when it has no n-th value. Raises an argument error when u isn't a full userdata.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_setuservalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := cast[i32](luaL_optinteger(L, 3, 1)?)
    luaL_checktype(L, 1, LUA_TUSERDATA)?
    luaL_checkany(L, 2)?
    lua_settop(L, 2)?
    if lua_setiuservalue(L, 1, n) == 0 {
        luaL_pushfail(L)
    }
    return .Ok(1)
}

/** The lua_CFunction a getthread table's __close is: restarts the collector. */
// Upstream: from upstream 8bbc486334 (after 5.5.1); a lua_CFunction, its type that function type's
restartGC :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_gc(L, LUA_GCRESTART)?
    return .Ok(0)
}

/*
 ** Get an optional thread as function's first argument. When operating
 ** on a different thread, a finalizer can change that thread while it is
 ** being inspected and, with that, invalidate some data.  (For instance,
 ** the finalizer can close the thread and remove from its stack a
 ** function being inspected.) To avoid this, this function stops the
 ** collector when getting a different thread, and creates an object
 ** that, when closed, restarts the collector.
 */
/**
 * The thread at argument 1, setting arg^ to 1; or L, setting arg^ to 0, when argument 1 isn't a thread. For a thread
 * other than L, with the collector running, the collector is stopped until the calling C function returns or raises:
 * argument 1 becomes a to-be-closed table, its own metatable, whose __close restarts the collector and which keeps
 * the thread (read it back with pushthread).
 *
 * @return The thread. Raises a memory error (the collector then still runs).
 */
// Upstream: from upstream 8bbc486334 (after 5.5.1): no GC while another thread is inspected
getthread :: fn(L : ptr[mut lua_State], arg : ptr[mut i32]) -> Result[ptr[mut lua_State], Thrown] {
    L1 := lua_tothread(L, 1) or_else {
        arg^ = 0 // no thread argument
        return .Ok(L) // function will operate over current thread
    }
    if L1 == L {
        // thread argument is running thread?
        arg^ = 1 // to skip thread argument
        return .Ok(L) // function will operate over current thread
    }
    else {
        if lua_gc(L, LUA_GCISRUNNING)? != 0 {
            lua_createtable(L, 0, 2)? // when closed, will restart the collector
            lua_pushcfunction(L, restartGC)
            lua_setfield(L, -2, "__close")?
            lua_pushvalue(L, 1) // thread L1
            lua_rawsetp(L, -2, cast[rawptr](onheap(L1)))? // anchor thread in the table (arbitrary key)
            lua_copy(L, -1, 1) // table goes into thread's slot
            lua_setmetatable(L, 1)? // make table its own metatable
            lua_toclose(L, 1)? // mark it to be closed
            lua_gc(L, LUA_GCSTOP)? // stops the collector
        }
        arg^ = 1 // skip this one when checking other parameters
        return .Ok(L1)
    }
}

/*
 ** Variations of 'lua_settable', used by 'db_getinfo' to put results
 ** from 'lua_getinfo' into result table. Key is always a string;
 ** value can be a string, an int, or a boolean.
 */
/** Sets field k of the table at the top to v; nil for null v. Raises a memory error. */
settabss :: fn(L : ptr[mut lua_State], k : string, v : string?) -> Result[void, Thrown] {
    lua_pushstring(L, v)?
    lua_setfield(L, -2, k)?
    return .Ok
}

/** Sets field k of the table at the top to the integer v. Raises a memory error. */
settabsi :: fn(L : ptr[mut lua_State], k : string, v : i32) -> Result[void, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](v))
    lua_setfield(L, -2, k)?
    return .Ok
}

/** Sets field k of the table at the top to the boolean v (true for not 0). Raises a memory error. */
settabsb :: fn(L : ptr[mut lua_State], k : string, v : i32) -> Result[void, Thrown] {
    lua_pushboolean(L, v)
    lua_setfield(L, -2, k)?
    return .Ok
}

/*
 ** In function 'db_getinfo', the call to 'lua_getinfo' may push
 ** results on the stack; later it creates the result table to put
 ** these objects. Function 'treatstackoption' puts the result from
 ** 'lua_getinfo' on top of the result table so that it can call
 ** 'lua_setfield'.
 */
/**
 * Sets field fname of the result table (at L's top) to what lua_getinfo pushed: just below the table when L1 is L,
 * else on L1's top, which is moved over.
 */
treatstackoption :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], fname : string) -> Result[void, Thrown] {
    if L == L1 {
        lua_rotate(L, -2, 1) // exchange object and table
    }
    else {
        lua_xmove(L1, L, 1) // move object to the "main" stack
    }
    lua_setfield(L, -2, fname)? // put object into table
    return .Ok
}

/*
 ** Calls 'lua_getinfo' and collects all results in a new table.
 ** L1 needs stack space for an optional input (function) plus
 ** two optional outputs (function and line table) from function
 ** 'lua_getinfo'.
 */
/**
 * debug.getinfo([thread,] f [, what]): a table of what lua_getinfo says about function f, or about the function at
 * stack level f of the thread; what's options ("flnSrtuL"; all but 'L' by default) choose the fields.
 *
 * @return The table; fail when the level is past the stack's. Raises an argument error for an option '>' or one
 *     lua_getinfo doesn't know.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_getinfo :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ar : lua_Debug
    arg : i32 = 0
    L1 := getthread(L, &arg)?
    options := luaL_optstring(L, arg + 2, "flnSrtu")? or_else ""
    checkstack(L, L1, 3)?
    luaL_argcheck(L, cstr_at(options, 0) != cast[i32]('>'), arg + 2, "invalid option '>'")?
    if lua_isfunction(L, arg + 1) {
        // info about a function?
        options = lua_pushfstring(L, ">%s", options)? // add '>' to 'options'
        lua_pushvalue(L, arg + 1) // move function to 'L1' stack
        lua_xmove(L, L1, 1)
    }
    else {
        // stack level
        if lua_getstack(L1, cast[i32](luaL_checkinteger(L, arg + 1)?), &ar) == 0 {
            luaL_pushfail(L) // level out of range
            return .Ok(1)
        }
    }
    if lua_getinfo(L1, options, &ar)? == 0 {
        return luaL_argerror(L, arg + 2, "invalid option")
    }
    lua_newtable(L)? // table to collect results
    if cstr_chr(options, 'S') != -1 {
        lua_pushlstring(L, ar.source, ar.srclen)?
        lua_setfield(L, -2, "source")?
        settabss(L, "short_src", cstr_string(ar.short_src[..]))?
        settabsi(L, "linedefined", ar.linedefined)?
        settabsi(L, "lastlinedefined", ar.lastlinedefined)?
        settabss(L, "what", ar.what)?
    }
    if cstr_chr(options, 'l') != -1 {
        settabsi(L, "currentline", ar.currentline)?
    }
    if cstr_chr(options, 'u') != -1 {
        settabsi(L, "nups", cast[i32](ar.nups))?
        settabsi(L, "nparams", cast[i32](ar.nparams))?
        settabsb(L, "isvararg", cast[i32](ar.isvararg))?
    }
    if cstr_chr(options, 'n') != -1 {
        settabss(L, "name", ar.name)?
        settabss(L, "namewhat", ar.namewhat)?
    }
    if cstr_chr(options, 'r') != -1 {
        settabsi(L, "ftransfer", ar.ftransfer)?
        settabsi(L, "ntransfer", ar.ntransfer)?
    }
    if cstr_chr(options, 't') != -1 {
        settabsb(L, "istailcall", cast[i32](ar.istailcall))?
        settabsi(L, "extraargs", cast[i32](ar.extraargs))?
    }
    if cstr_chr(options, 'L') != -1 {
        treatstackoption(L, L1, "activelines")?
    }
    if cstr_chr(options, 'f') != -1 {
        treatstackoption(L, L1, "func")?
    }
    return .Ok(1) // return table
}

/**
 * debug.getlocal([thread,] f, n): the name and value of local n of the function at stack level f; for a function f,
 * the name of its n-th parameter alone. Negative n reaches a vararg function's extra arguments. A C function's slots
 * ("(C temporary)") are read only from its own call or return hook, the values it transfers (lua_getlocal, an addition
 * to upstream: a C function keeps private state there).
 *
 * @return The name and value; the name alone for a function; fail when there's no such local or level is a C
 *     function's. Raises "bad argument #1 to 'getlocal' (level out of range)".
 */
// Upstream: a lua_CFunction; its type is that function type's
db_getlocal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    arg : i32 = 0
    L1 := getthread(L, &arg)?
    nvar := cast[i32](luaL_checkinteger(L, arg + 2)?) // local-variable index
    if lua_isfunction(L, arg + 1) {
        // function argument?
        lua_pushvalue(L, arg + 1) // push function
        lua_pushstring(L, lua_getlocal(L, null, nvar))? // push local name
        return .Ok(1) // return only name (there is no value)
    }
    else {
        // stack-level argument
        ar : lua_Debug
        level := cast[i32](luaL_checkinteger(L, arg + 1)?)
        if intrinsics.unlikely(lua_getstack(L1, level, &ar) == 0) {
            // out of range?
            return luaL_argerror(L, arg + 1, "level out of range")
        }
        checkstack(L, L1, 1)?
        name := lua_getlocal(L1, &ar, nvar)
        if name is_some {
            lua_xmove(L1, L, 1) // move local value
            lua_pushstring(L, name)? // push name
            lua_rotate(L, -2, 1) // re-order
            return .Ok(2)
        }
        else {
            luaL_pushfail(L) // no name (nor value)
            return .Ok(1)
        }
    }
}

/**
 * debug.setlocal([thread,] level, n, value): sets local n of the function at stack level level to value. A Lua
 * function's named locals, "(temporary)" slots and varargs (negative n) are set; a C function's slots ("(C temporary)")
 * are never set (lua_setlocal, an addition to upstream: a C function holds pointers into them).
 *
 * @return The local's name; nil when there's no such local or level is a C function's, and then nothing is set. Raises
 *     "bad argument #1 to 'setlocal' (level out of range)", or an argument error for a missing value.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_setlocal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    arg : i32 = 0
    L1 := getthread(L, &arg)?
    ar : lua_Debug
    level := cast[i32](luaL_checkinteger(L, arg + 1)?)
    nvar := cast[i32](luaL_checkinteger(L, arg + 2)?)
    if intrinsics.unlikely(lua_getstack(L1, level, &ar) == 0) {
        // out of range?
        return luaL_argerror(L, arg + 1, "level out of range")
    }
    luaL_checkany(L, arg + 3)?
    lua_settop(L, arg + 3)?
    checkstack(L, L1, 1)?
    lua_xmove(L, L1, 1)
    name := lua_setlocal(L1, &ar, nvar)
    if name is_none {
        lua_pop(L1, 1)? // pop value (if not popped by 'lua_setlocal')
    }
    lua_pushstring(L, name)?
    return .Ok(1)
}

/*
 ** get (if 'get' is true) or set an upvalue from a closure
 */
/**
 * Gets (get 1: pushes its name and value) or sets (get 0: to the value at the top, pushing its name) upvalue n
 * (argument 2) of the function at argument 1.
 *
 * @return How many results: 2 or 1; 0 when there's no such upvalue. Raises an argument error.
 */
auxupvalue :: fn(L : ptr[mut lua_State], get : i32) -> Result[i32, Thrown] {
    n := cast[i32](luaL_checkinteger(L, 2)?) // upvalue index
    luaL_checktype(L, 1, LUA_TFUNCTION)? // closure
    name := if get != 0 { lua_getupvalue(L, 1, n) } else { lua_setupvalue(L, 1, n) }
    if name is_none {
        return .Ok(0)
    }
    lua_pushstring(L, name)?
    lua_insert(L, -(get + 1)) // no-op if get is false
    return .Ok(get + 1)
}

/** debug.getupvalue(f, n): the name and value of f's upvalue n ("" names a C function's); nothing for none. */
// Upstream: a lua_CFunction; its type is that function type's
db_getupvalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return auxupvalue(L, 1)
}

/**
 * debug.setupvalue(f, n, value): sets f's upvalue n to value, giving its name; nothing for none, and for a C function's
 * upvalues, which are never set (lua_setupvalue, an addition to upstream: a C function trusts what it keeps there).
 */
// Upstream: a lua_CFunction; its type is that function type's
db_setupvalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 3)?
    return auxupvalue(L, 0)
}

/*
 ** Check whether a given upvalue from a given closure exists and
 ** returns its index
 */
/**
 * The identity (lua_upvalueid) of upvalue argnup of the function at argf.
 *
 * @param pnup Null: no upvalue gives null. Else set to the upvalue's index, and no upvalue raises "invalid upvalue
 *     index".
 * @return The identity; null for none. Raises an argument error.
 */
checkupval :: fn(L : ptr[mut lua_State], argf : i32, argnup : i32, pnup : ptr[mut i32]?) -> Result[rawptr, Thrown] {
    nup := cast[i32](luaL_checkinteger(L, argnup)?) // upvalue index
    luaL_checktype(L, argf, LUA_TFUNCTION)? // closure
    id := lua_upvalueid(L, argf, nup)
    if pnup is_some {
        luaL_argcheck(L, id != null, argnup, "invalid upvalue index")?
        bit_cast[ptr[mut i32]](pnup)^ = nup
    }
    return .Ok(id)
}

/** debug.upvalueid(f, n): a light userdata identifying f's upvalue n, shared ones alike; fail for none. */
// Upstream: a lua_CFunction; its type is that function type's
db_upvalueid :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    id := checkupval(L, 1, 2, null)?
    if id != null {
        lua_pushlightuserdata(L, id)
    }
    else {
        luaL_pushfail(L)
    }
    return .Ok(1)
}

/**
 * debug.upvaluejoin(f1, n1, f2, n2): makes Lua function f1's upvalue n1 refer to f2's upvalue n2.
 *
 * @return Nothing. Raises "invalid upvalue index" or "Lua function expected" as argument errors.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_upvaluejoin :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n1 : i32 = 0
    n2 : i32 = 0
    checkupval(L, 1, 2, &n1)?
    checkupval(L, 3, 4, &n2)?
    luaL_argcheck(L, lua_iscfunction(L, 1) == 0, 1, "Lua function expected")?
    luaL_argcheck(L, lua_iscfunction(L, 3) == 0, 3, "Lua function expected")?
    lua_upvaluejoin(L, 1, n1, 3, n2)
    return .Ok(0)
}

/** hookf's event names, by lua_Debug.event (LUA_HOOKCALL to LUA_HOOKTAILCALL). */
hooknames :: string.["call", "return", "line", "count", "tail call"]

/*
 ** Call hook function registered at hook table for the current
 ** thread (if there is one)
 */
/**
 * The lua_Hook debug.sethook sets: calls the Lua function the hook table has for L with the event's name and, for
 * line events and others with a line, the current line (else nil).
 *
 * @return Raises what the Lua hook raises.
 */
// Upstream: a lua_Hook; its type is that function type's
hookf :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    lua_getfield(L, LUA_REGISTRYINDEX, HOOKKEY)?
    lua_pushthread(L)
    if lua_rawget(L, -2) == LUA_TFUNCTION {
        // is there a hook function?
        event := cast[usize](ar.event)
        // Bounds: luaD_hook's events are LUA_HOOKCALL to LUA_HOOKTAILCALL, hooknames' indexes
        if event >= hooknames.count {
            abort_state("hookf: an unknown hook event")
        }
        lua_pushstring(L, hooknames[event])? // push event name
        if ar.currentline >= 0 {
            lua_pushinteger(L, cast[lua_Integer](ar.currentline)) // push current line
        }
        else {
            lua_pushnil(L)
        }
        if LUAI_ASSERT {
            // Upstream: lua_assert(lua_getinfo(L, "lS", ar)); the call is made only where asserts are
            lua_assert(lua_getinfo(L, "lS", ar)? != 0)
        }
        lua_call(L, 2, 0)? // call hook function
    }
    return .Ok
}

/*
 ** Convert a string mask (for 'sethook') into a bit mask
 */
/** The hook mask of smask's 'c', 'r' and 'l', and LUA_MASKCOUNT when count is above 0. */
makemask :: fn(smask : string, count : i32) -> i32 {
    mask : i32 = 0
    if cstr_chr(smask, 'c') != -1 {
        mask |= LUA_MASKCALL
    }
    if cstr_chr(smask, 'r') != -1 {
        mask |= LUA_MASKRET
    }
    if cstr_chr(smask, 'l') != -1 {
        mask |= LUA_MASKLINE
    }
    if count > 0 {
        mask |= LUA_MASKCOUNT
    }
    return mask
}

/*
 ** Convert a bit mask (for 'gethook') into a string mask
 */
/**
 * Writes mask's events as 'c', 'r' and 'l' into smask.
 *
 * @param smask At least 3 bytes.
 * @return The text written, a view of smask's start ("" for none of them). Upstream: ends it with a '\0'.
 */
unmakemask :: fn(mask : i32, smask : mut u8[]) -> string {
    i : usize = 0
    if (mask & LUA_MASKCALL) != 0 && i < smask.count {
        smask[i] = 'c'
        i += 1
    }
    if (mask & LUA_MASKRET) != 0 && i < smask.count {
        smask[i] = 'r'
        i += 1
    }
    if (mask & LUA_MASKLINE) != 0 && i < smask.count {
        smask[i] = 'l'
        i += 1
    }
    return bytes_string(smask[..<i])
}

/*
 ** Get/create table in the registry that keeps function hooks for
 ** different threads.
 */
/**
 * Pushes the registry's hook table, made first when there's none: weak-keyed, its own metatable. Made complete before
 * it's stored, so a memory error leaves no table half made.
 *
 * @return Raises a memory error.
 */
// Upstream: from upstream 3fb640072f (after 5.5.1): luaL_getsubtable stored the table before its __mode was set
gethooktable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    if lua_getfield(L, LUA_REGISTRYINDEX, HOOKKEY)? == LUA_TNIL {
        lua_createtable(L, 0, 2)? // 1 field for '__mode' and 1 for the thread
        lua_pushliteral(L, "k")?
        lua_setfield(L, -2, "__mode")? // * hooktable.__mode = "k"
        lua_pushvalue(L, -1)
        lua_setmetatable(L, -2)? // metatable(hooktable) = hooktable
        lua_pushvalue(L, -1) // to store it and leave a copy on the stack
        lua_setfield(L, LUA_REGISTRYINDEX, HOOKKEY)? // store it in the registry
    }
    // else table already on the stack
    return .Ok
}

/**
 * debug.sethook([thread,] hook, mask [, count]): sets the thread's hook to Lua function hook on mask's events ('c'
 * calls, 'r' returns, 'l' lines) and every count instructions; with no hook, turns hooks off. The hook is kept in
 * the registry's weak-keyed hook table, by thread.
 *
 * @return Nothing. Raises an argument error.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_sethook :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    arg : i32 = 0
    mask : i32 = 0
    count : i32 = 0
    func : lua_Hook? = null
    L1 := getthread(L, &arg)?
    if lua_isnoneornil(L, arg + 1) {
        // no hook?
        lua_settop(L, arg + 1)?
        func = null // turn off hooks
        mask = 0
        count = 0
    }
    else {
        smask := luaL_checkstring(L, arg + 2)?
        luaL_checktype(L, arg + 1, LUA_TFUNCTION)?
        count = cast[i32](luaL_optinteger(L, arg + 3, 0)?)
        func = hookf
        mask = makemask(smask, count)
    }
    gethooktable(L)? // Upstream: from upstream 3fb640072f (after 5.5.1)
    pushthread(L, L1) // key (thread); Upstream: from upstream 8bbc486334 (after 5.5.1)
    lua_pushvalue(L, arg + 1) // value (hook function)
    lua_rawset(L, -3)? // hooktable[L1] = new Lua hook
    lua_sethook(L1, func, mask, count)
    return .Ok(0)
}

/**
 * debug.gethook([thread]): the thread's hook, its mask as sethook takes it, and its count.
 *
 * @return The Lua hook (or "external hook" for one a host set), the mask and the count; fail alone with no hook.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_gethook :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    arg : i32 = 0
    L1 := getthread(L, &arg)?
    buff : u8[5]
    mask := lua_gethookmask(L1)
    hook : lua_Hook = hookf
    match lua_gethook(L1) {
        case Some(set) => hook = set
        case None => {
            // no hook?
            luaL_pushfail(L)
            return .Ok(1)
        }
    }
    if hook != hookf {
        // external hook?
        lua_pushliteral(L, "external hook")?
    }
    else {
        // hook table must exist
        lua_getfield(L, LUA_REGISTRYINDEX, HOOKKEY)?
        pushthread(L, L1) // Upstream: from upstream 8bbc486334 (after 5.5.1)
        lua_rawget(L, -2) // 1st result = hooktable[L1]
        lua_remove(L, -2)? // remove hook table
    }
    lua_pushstring(L, unmakemask(mask, buff[..]))? // 2nd result = mask
    lua_pushinteger(L, cast[lua_Integer](lua_gethookcount(L1))) // 3rd result = count
    return .Ok(3)
}

/** The bytes db_debug's buffer holds, '\0' included: a line longer than 248 bytes and its '\n' come in pieces. */
DB_DEBUG_BUFFER :: 250

/**
 * debug.debug(): reads lines from the host's input (lua_setreadf; upstream's stdin) and runs each as a chunk named
 * "=(debug command)", writing "lua_debug> " before each and any error after it to the error output, until a line
 * "cont" or the input's end.
 *
 * @return Nothing. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_debug :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    loop {
        buffer : u8[DB_DEBUG_BUFFER]
        lua_writestringerror(L, "lua_debug> ")
        // Upstream: fgets(buffer, sizeof(buffer), stdin), which leaves room for the '\0'
        g := G(L)
        readf := g.readf or_return .Ok(0) // Upstream: none; no input reads as its end
        n := readf(g.ud_read, buffer[..<DB_DEBUG_BUFFER - 1])
        if n == 0 || n > DB_DEBUG_BUFFER - 1 {
            return .Ok(0)
        }
        line := cstr_string(buffer[..<n]) // Upstream: strlen(buffer)
        if line == "cont\n" {
            return .Ok(0)
        }
        /*
         * Upstream: loads buffer itself; here a copy on the stack, which settop removes, as the chunk's text must
         * outlive the frame
         */
        text := lua_pushlstring(L, line, line.count)?
        if luaL_loadbufferx(L, text, text.count, "=(debug command)", "t")? != LUA_OK
            || lua_pcall(L, 0, 0, 0)? != LUA_OK {
            lua_writestringerror(L, luaL_tolstring(L, -1, null)?)
            lua_writestringerror(L, "\n")
        }
        lua_settop(L, 0)? // remove eventual returns
    }
}

/**
 * debug.traceback([thread,] [message [, level]]): message (if any) and the thread's traceback from level on (1, the
 * caller, for the running thread; 0 for another).
 *
 * @return The text; message itself, untouched, when it's neither a string, a number nor nil.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_traceback :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    arg : i32 = 0
    L1 := getthread(L, &arg)?
    msg := lua_tostring(L, arg + 1)?
    if msg is_none && !lua_isnoneornil(L, arg + 1) {
        // non-string 'msg'?
        lua_pushvalue(L, arg + 1) // return it untouched
    }
    else {
        level := cast[i32](luaL_optinteger(L, arg + 2, if L == L1 { 1 } else { 0 })?)
        luaL_traceback(L, L1, msg, level)?
    }
    return .Ok(1)
}

/** The debug library's functions. */
dblib :: luaL_Reg.[
    .{name = "debug", func = db_debug},
    .{name = "getuservalue", func = db_getuservalue},
    .{name = "gethook", func = db_gethook},
    .{name = "getinfo", func = db_getinfo},
    .{name = "getlocal", func = db_getlocal},
    .{name = "getregistry", func = db_getregistry},
    .{name = "getmetatable", func = db_getmetatable},
    .{name = "getupvalue", func = db_getupvalue},
    .{name = "upvaluejoin", func = db_upvaluejoin},
    .{name = "upvalueid", func = db_upvalueid},
    .{name = "setuservalue", func = db_setuservalue},
    .{name = "sethook", func = db_sethook},
    .{name = "setlocal", func = db_setlocal},
    .{name = "setmetatable", func = db_setmetatable},
    .{name = "setupvalue", func = db_setupvalue},
    .{name = "traceback", func = db_traceback}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/** Opens debug: pushes its table. Raises a memory error. */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_debug :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, dblib)?
    return .Ok(1)
}
