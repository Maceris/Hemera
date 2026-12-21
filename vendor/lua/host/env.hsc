package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import lua from "vendor:lua"

/*
 * Sandboxed environments: make_env builds a fresh _ENV holding only what a caller grants, and the functions in it that
 * keep a script inside it. How each guarantee holds:
 *
 * - Nothing reaches the Vm's globals. A chunk sees only its _ENV (load_text sets it), and nothing granted gives the
 *   global table, the registry, a loader or a library that does (load, require, dofile, loadfile, io, os, debug,
 *   collectgarbage, warn and string.dump are never granted).
 * - Libraries are copies. string, table, utf8 and coroutine are new tables per env holding the Vm's library functions,
 *   so a script that changes string.rep changes its own env's copy; math is a new math library per env, with its own
 *   generator, so math.randomseed in one env doesn't move another's numbers.
 * - The string metatable is hidden and safe. open_vm gives it __metatable = false, so getmetatable("") is false,
 *   and replaces its __index with a copy of string without dump, so ("").dump is nil. Scripts read methods through
 *   it but can't reach the table to change it. This is Vm-wide: trusted code in the Vm sees the same (string.dump
 *   itself stays in the Vm's string table).
 * - Views are read-only. A view is a userdata over a table, so rawset, rawget and next refuse it (they want a table);
 *   its __newindex raises, its metatable is locked (__metatable = false), and what it gives that's a table is a view
 *   too, so nothing under it can be changed either.
 * - No finalizers. setmetatable (granted only with EnvGrants.metatables) refuses a metatable with __gc: a finalizer
 *   runs during a collection, with hooks off, so it would run outside every budget. A __gc added to a metatable after
 *   setmetatable never runs, as in C Lua.
 * - Coroutines stay in the budget. The budget is the state's, so a coroutine's instructions, library work and
 *   allocations charge it as the script's do (budget.hsc); a coroutine inherits its creator's count hook
 *   (lua_newthread), and the sandbox's resume gives one that has none the resumer's. Where the script can't yield,
 *   it runs on the budget's reserve; once that's spent, "budget exceeded" is raised before every instruction, and
 *   nothing catches it: pcall, xpcall and the sandbox's resume, wrap and close give it back raised.
 * - What a trusted script (one not run in a sandbox) can do to its budget, which a sandbox can't: debug.sethook
 *   replaces budget_hook on its thread (without a count hook its instructions aren't charged, and the budget can't
 *   yield it), and lcorolib's own coroutine.resume doesn't give a coroutine made with no hook (in a run with no
 *   budget) one, so that coroutine's instructions aren't charged either.
 * - Scripts are the host's to run. The sandbox's resume and close take only the threads a sandbox's coroutine.create
 *   made, so a script can't resume or close a script (another, or itself, which coroutine.running gives) behind the
 *   host's back.
 */

/** The registry key of the views' metatable (luaL_newmetatable's name), and the name errors give a view's type. */
VIEW_TYPE_NAME :: "lua_host.View"

/** The registry key of the views' cache: a table with weak keys, from each viewed table to its view. */
VIEW_CACHE_KEY :: "lua_host.view_cache"

/*
 * Views. Each metamethod of a view is a C closure with two upvalues: the cache (1) and the views' metatable (2).
 */

/** The cache's upvalue index in a view metamethod. */
VIEW_CACHE_UPVALUE :: 1

/** The metatable's upvalue index in a view metamethod. */
VIEW_META_UPVALUE :: 2

/**
 * Whether the value at index is a view, by its metatable: the one at upvalue 2 of the running function, a view
 * metamethod. Leaves the stack as it was.
 *
 * @return True for a view; false for anything else, a userdata with another metatable included.
 */
is_view_here :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[bool, lua.Thrown] {
    if lua.lua_type(L, index) != lua.LUA_TUSERDATA || lua.lua_getmetatable(L, index) == 0 {
        return .Ok(false)
    }
    same := lua.lua_rawequal(L, -1, lua.lua_upvalueindex(VIEW_META_UPVALUE)) != 0
    lua.lua_pop(L, 1)?
    return .Ok(same)
}

/**
 * Replaces the value at index, when it's a view, with the table it views; anything else stays. Run inside a view
 * metamethod (is_view_here).
 */
unwrap_view_here :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[void, lua.Thrown] {
    at := lua.lua_absindex(L, index)
    if is_view_here(L, at)? {
        lua.lua_getiuservalue(L, at, 1)
        lua.lua_replace(L, at)?
    }
    return .Ok
}

/**
 * Replaces the value at index, when it's a table, with its view, made once per table and kept in the cache (so a
 * table's view is the same value each time while anything holds it); anything else stays.
 *
 * @param cache The cache's index (absolute or a pseudo-index such as an upvalue's).
 * @param meta The views' metatable's index, likewise.
 * @return Raises a memory error.
 */
wrap_table :: fn(L : ptr[mut lua.lua_State], index : i32, cache : i32, meta : i32) -> Result[void, lua.Thrown] {
    if lua.lua_type(L, index) != lua.LUA_TTABLE {
        return .Ok
    }
    at := lua.lua_absindex(L, index)
    lua.luaL_checkstack(L, 4, "read-only view")?
    lua.lua_pushvalue(L, at)
    if lua.lua_rawget(L, cache) == lua.LUA_TNIL {
        lua.lua_pop(L, 1)?
        lua.lua_newuserdatauv(L, 0, 1)?
        lua.lua_pushvalue(L, at)
        lua.lua_setiuservalue(L, -2, 1)
        lua.lua_pushvalue(L, meta)
        lua.lua_setmetatable(L, -2)?
        lua.lua_pushvalue(L, at)
        lua.lua_pushvalue(L, -2)
        lua.lua_rawset(L, cache)? // cache[table] = view
    }
    lua.lua_replace(L, at)?
    return .Ok
}

/**
 * The table the view at argument 1 views, pushed; checks it's a view.
 *
 * @return Raises "bad argument #1 (lua_host.View expected, got ...)" when it isn't one.
 */
push_view_target :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.luaL_argexpected(L, is_view_here(L, 1)?, 1, VIEW_TYPE_NAME)?
    lua.lua_getiuservalue(L, 1, 1)
    return .Ok
}

/**
 * A view's __index(view, key): the viewed table's value at key, read with its own metamethods (lua_gettable); a key
 * that's a view reads at the table it views. A table comes back as its view.
 *
 * @return 1 result. Raises what the table's own __index raises.
 */
view_index :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.lua_settop(L, 2)?
    push_view_target(L)? // 3
    lua.lua_pushvalue(L, 2) // 4
    unwrap_view_here(L, 4)?
    lua.lua_gettable(L, 3)?
    wrap_table(L, -1, lua.lua_upvalueindex(VIEW_CACHE_UPVALUE), lua.lua_upvalueindex(VIEW_META_UPVALUE))?
    return .Ok(1)
}

/**
 * A view's __newindex(view, key, value): always raises.
 *
 * @return Never: raises "attempt to change a read-only view", with "(field 'name')" after it for a string key.
 */
view_newindex :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    if lua.lua_type(L, 2) == lua.LUA_TSTRING {
        name := lua.lua_tolstring(L, 2, null)? or_else ""
        return lua.luaL_error(L, "attempt to change a read-only view (field '%s')", name)
    }
    return lua.luaL_error(L, "attempt to change a read-only view")
}

/**
 * A view's __len(view): the viewed table's length, with its own __len (lua_len).
 *
 * @return 1 result. Raises what the table's __len raises.
 */
view_len :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    push_view_target(L)?
    lua.lua_len(L, -1)?
    return .Ok(1)
}

/**
 * The iterator a view's __pairs gives, next(view, key) over the viewed table: its next key and value after key (nil
 * to start), raw as next's, each that's a table given as its view; a key that's a view stands for the table it views.
 *
 * @return 2 results, or 1 (nil) at the end. Raises "invalid key to 'next'" for a key the table doesn't hold.
 */
view_next :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.lua_settop(L, 2)?
    push_view_target(L)? // 3
    lua.lua_pushvalue(L, 2) // 4
    unwrap_view_here(L, 4)?
    if lua.lua_next(L, 3)? == 0 {
        lua.lua_pushnil(L)
        return .Ok(1)
    }
    cache := lua.lua_upvalueindex(VIEW_CACHE_UPVALUE)
    meta := lua.lua_upvalueindex(VIEW_META_UPVALUE)
    wrap_table(L, -2, cache, meta)?
    wrap_table(L, -1, cache, meta)?
    return .Ok(2)
}

/**
 * A view's __pairs(view): view_next, the view and nil, so `for k, v in pairs(view)` walks the viewed table.
 *
 * @return 3 results. Raises an argument error when argument 1 isn't a view.
 */
view_pairs :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.luaL_argexpected(L, is_view_here(L, 1)?, 1, VIEW_TYPE_NAME)?
    lua.lua_pushvalue(L, lua.lua_upvalueindex(VIEW_CACHE_UPVALUE))
    lua.lua_pushvalue(L, lua.lua_upvalueindex(VIEW_META_UPVALUE))
    lua.lua_pushcclosure(L, view_next, 2)?
    lua.lua_pushvalue(L, 1)
    lua.lua_pushnil(L)
    return .Ok(3)
}

/** The views' metamethods, each a closure over the cache and the metatable. */
VIEW_METAMETHODS :: lua.luaL_Reg.[
    .{name = "__index", func = view_index},
    .{name = "__newindex", func = view_newindex},
    .{name = "__len", func = view_len},
    .{name = "__pairs", func = view_pairs}
]

/**
 * Makes the views' metatable and cache in L's registry, once per state; a second call finds them and does nothing.
 *
 * @return Raises a memory error.
 */
prepare_views :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    if lua.luaL_newmetatable(L, VIEW_TYPE_NAME)? == 0 {
        return lua.lua_pop(L, 1) // made already
    }
    meta := lua.lua_gettop(L)
    lua.lua_createtable(L, 0, 0)? // the cache
    lua.lua_createtable(L, 0, 1)?
    lua.lua_pushliteral(L, "k")?
    lua.lua_setfield(L, -2, "__mode")?
    lua.lua_setmetatable(L, -2)?
    lua.lua_pushvalue(L, -1)
    lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, VIEW_CACHE_KEY)?
    lua.lua_pushvalue(L, meta)
    lua.luaL_setfuncs(L, VIEW_METAMETHODS, 2)? // pops the cache and the metatable copy
    lua.lua_pushboolean(L, 0)
    lua.lua_setfield(L, meta, "__metatable")?
    return lua.lua_pop(L, 1)
}

/**
 * Pushes the read-only view of the table at index (prepare_views made the metatable and cache): the same view each
 * time while anything holds it.
 *
 * @return Raises a memory error.
 */
push_view :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[void, lua.Thrown] {
    at := lua.lua_absindex(L, index)
    lua.luaL_checkstack(L, 3, "read-only view")?
    lua.lua_pushvalue(L, at)
    lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, VIEW_CACHE_KEY)?
    lua.luaL_getmetatable(L, VIEW_TYPE_NAME)?
    top := lua.lua_gettop(L)
    wrap_table(L, top - 2, top - 1, top)?
    return lua.lua_pop(L, 2)
}

/*
 * The base functions' sandboxed versions.
 */

/**
 * The sandbox's print(...): each argument through luaL_tolstring (so __tostring and __name apply), tab-separated, as
 * one info message to context.logger (the context of whoever runs the script: run pushes it). The line is charged to
 * the budget before it's logged, a step per lua.LUAI_BUDGETBYTES bytes, as much again as making it was: the logger's
 * own time is the host's (a console can take far longer).
 *
 * @return 0 results. Raises what a __tostring raises, "'__tostring' must return a string", or "budget exceeded".
 */
sandbox_print :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    n := lua.lua_gettop(L)
    b : lua.luaL_Buffer = ---
    lua.luaL_buffinit(L, &b)
    for i in 1..=n {
        if i > 1 {
            lua.luaL_addlstring(&b, "\t", 1)?
        }
        lua.luaL_tolstring(L, i, null)?
        lua.luaL_addvalue(&b)?
    }
    lua.luaL_pushresult(&b)?
    line := lua.lua_tolstring(L, -1, null)? or_else ""
    lua.luai_budgetcharge(L, cast[u64](line.count / lua.LUAI_BUDGETBYTES))?
    runtime.log_info("%", line)
    return .Ok(0)
}

/**
 * The sandbox's setmetatable(table, metatable), base's but for one refusal: a metatable with a __gc field (any value
 * but nil, read raw as the collector reads it) can't be set, since a finalizer runs inside a collection, with hooks
 * off, outside every budget.
 *
 * @return 1 result, the table. Raises base's argument errors, "cannot change a protected metatable", or "bad argument
 *     #2 to 'setmetatable' (a metatable with __gc isn't allowed in a sandbox)".
 */
sandbox_setmetatable :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    t := lua.lua_type(L, 2)
    lua.luaL_checktype(L, 1, lua.LUA_TTABLE)?
    lua.luaL_argexpected(L, t == lua.LUA_TNIL || t == lua.LUA_TTABLE, 2, "nil or table")?
    if t == lua.LUA_TTABLE {
        lua.lua_pushliteral(L, "__gc")?
        has_gc := lua.lua_rawget(L, 2) != lua.LUA_TNIL
        lua.lua_pop(L, 1)?
        if has_gc {
            return lua.luaL_argerror(L, 2, "a metatable with __gc isn't allowed in a sandbox")
        }
    }
    if lua.luaL_getmetafield(L, 1, "__metatable")? != lua.LUA_TNIL {
        return lua.luaL_error(L, "cannot change a protected metatable")
    }
    lua.lua_settop(L, 2)?
    lua.lua_setmetatable(L, 1)?
    return .Ok(1)
}

/*
 * The sandbox's coroutine library: isyieldable, running, status and yield are the Vm's own; create, resume, wrap and
 * close are lcorolib's, with the hook given and only the sandbox's own coroutines resumed or closed.
 */

/**
 * The registry key of the sandbox's coroutines: a table with weak keys holding each thread a sandbox's
 * coroutine.create made (as true). The sandbox's resume and close take no other thread.
 */
SANDBOX_COROUTINES_KEY :: "lua_host.sandbox_coroutines"

/** coroutine.status's values, as lcorolib's COS_* index them. */
COROUTINE_STATUS_NAMES :: string.["running", "dead", "suspended", "normal"]

/** A coroutine's status, as lcorolib's auxstatus gives it: an index into COROUTINE_STATUS_NAMES. */
CoroutineStatus :: enum #backed_by(u8) {
    Running,
    Dead,
    Suspended,
    Normal,
}

/** co's status as seen from L, as lcorolib's auxstatus works it out, through public functions only. */
coroutine_status :: fn(L : ptr[mut lua.lua_State], co : ptr[mut lua.lua_State]) -> CoroutineStatus {
    if L == co {
        return .Running
    }
    status := lua.lua_status(co)
    if status == lua.LUA_YIELD {
        return .Suspended
    }
    if status != lua.LUA_OK {
        return .Dead // stopped by an error
    }
    ar : lua.lua_Debug
    if lua.lua_getstack(co, 0, &ar) != 0 {
        return .Normal // it has frames: it's running, having resumed another
    }
    return if lua.lua_gettop(co) == 0 { .Dead } else { .Suspended } // finished, or not started yet
}

/**
 * Whether the thread at index of L's stack is one a sandbox's coroutine.create made (SANDBOX_COROUTINES_KEY). A
 * script's own thread never is: new_script makes those, so the sandbox can't resume or close a script, another's or
 * its own, behind the host's back; nor a thread the host made.
 */
is_sandbox_coroutine :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[bool, lua.Thrown] {
    at := lua.lua_absindex(L, index)
    lua.luaL_checkstack(L, 2, "coroutine")?
    lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, SANDBOX_COROUTINES_KEY)?
    lua.lua_pushvalue(L, at)
    made := lua.lua_rawget(L, -2) != lua.LUA_TNIL
    lua.lua_pop(L, 2)?
    return .Ok(made)
}

/**
 * lcorolib's auxresume, with what the sandbox adds: co gets L's hook when it has none (a coroutine made while L had
 * none, in an earlier run without a budget), so the budget's count hook runs in every coroutine a budgeted script
 * resumes. The budget itself is the state's (lua_setbudget), which every thread charges.
 *
 * @return The number of results moved to L; or -1 with an error message on top of L's stack: "too many arguments to
 *     resume", "too many results to resume", or the error co raised (co is then dead). Raises a memory error.
 */
sandbox_auxresume :: fn(
    L : ptr[mut lua.lua_State],
    co : ptr[mut lua.lua_State],
    narg : i32
) -> Result[i32, lua.Thrown] {
    nres : i32 = 0
    if lua.lua_checkstack(co, narg)? == 0 {
        lua.lua_pushliteral(L, "too many arguments to resume")?
        return .Ok(-1)
    }
    if lua.lua_gethook(co) is_none {
        lua.lua_sethook(co, lua.lua_gethook(L), lua.lua_gethookmask(L), lua.lua_gethookcount(L))
    }
    lua.lua_xmove(L, co, narg)
    status := lua.lua_resume(co, L, narg, &nres)?
    if status == lua.LUA_OK || status == lua.LUA_YIELD {
        if lua.lua_checkstack(L, nres + 1)? == 0 {
            lua.lua_pop(co, nres)?
            lua.lua_pushliteral(L, "too many results to resume")?
            return .Ok(-1)
        }
        lua.lua_xmove(co, L, nres)
        return .Ok(nres)
    }
    lua.lua_xmove(co, L, 1) // the error
    return .Ok(-1)
}

/**
 * The sandbox's coroutine.resume(co, ...): lcorolib's, through sandbox_auxresume, refusing a thread no sandbox's
 * coroutine.create made (is_sandbox_coroutine).
 *
 * @return true and what co yielded or returned, or false and the error ("cannot resume a thread the sandbox didn't
 *     make" for a script's own and the host's). Raises an argument error when co isn't a thread, and the error itself
 *     while the budget is exhausted (lua_budgetspent).
 */
sandbox_resume :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    co := lua.lua_tothread(L, 1)
    lua.luaL_argexpected(L, co is_some, 1, "thread")?
    thread := bit_cast[ptr[mut lua.lua_State]](co)
    r : i32 = -1
    if !is_sandbox_coroutine(L, 1)? {
        lua.lua_pushliteral(L, "cannot resume a thread the sandbox didn't make")?
    }
    else {
        r = sandbox_auxresume(L, thread, lua.lua_gettop(L) - 1)?
    }
    if r < 0 && lua.lua_budgetspent(L) {
        return lua.lua_error(L) // the budget is exhausted: uncatchable, as lcorolib's resume
    }
    if r < 0 {
        lua.lua_pushboolean(L, 0)
        lua.lua_insert(L, -2)
        return .Ok(2)
    }
    lua.lua_pushboolean(L, 1)
    lua.lua_insert(L, -(r + 1))
    return .Ok(r + 1)
}

/**
 * The function the sandbox's coroutine.wrap gives: lcorolib's auxwrap over its coroutine (upvalue 1), through
 * sandbox_auxresume.
 *
 * @return What the coroutine yielded or returned. Raises its error, after closing its to-be-closed variables when the
 *     error came from inside it; a string error gets luaL_where's position (level 1) before it, unless it's a memory
 *     error.
 */
sandbox_wrapped :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    co := bit_cast[ptr[mut lua.lua_State]](lua.lua_tothread(L, lua.lua_upvalueindex(1)))
    r := sandbox_auxresume(L, co, lua.lua_gettop(L))?
    if r < 0 {
        stat := lua.lua_status(co)
        if stat != lua.LUA_OK && stat != lua.LUA_YIELD {
            // an error in the coroutine: close its to-be-closed variables
            stat = lua.lua_closethread(co, L)?
            lua.lua_xmove(co, L, 1)
        }
        if stat != lua.LUA_ERRMEM && lua.lua_type(L, -1) == lua.LUA_TSTRING {
            lua.luaL_where(L, 1)?
            lua.lua_insert(L, -2)
            lua.lua_concat(L, 2)?
        }
        return lua.lua_error(L)
    }
    return .Ok(r)
}

/**
 * The sandbox's coroutine.create(f): lcorolib's, the new thread recorded as the sandbox's (SANDBOX_COROUTINES_KEY).
 *
 * @return 1 result, the thread. Raises an argument error when f isn't a function, or a memory error.
 */
sandbox_create :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.luaL_checktype(L, 1, lua.LUA_TFUNCTION)?
    NL := lua.lua_newthread(L)?
    lua.lua_pushvalue(L, 1)
    lua.lua_xmove(L, NL, 1)
    lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, SANDBOX_COROUTINES_KEY)?
    lua.lua_pushvalue(L, -2)
    lua.lua_pushboolean(L, 1)
    lua.lua_rawset(L, -3)?
    lua.lua_pop(L, 1)?
    return .Ok(1)
}

/**
 * The sandbox's coroutine.wrap(f): a function resuming a new coroutine whose body is f (sandbox_wrapped over it), the
 * coroutine recorded as the sandbox's (SANDBOX_COROUTINES_KEY), as sandbox_create's are: coroutine.running inside it
 * gives a thread the sandbox's resume and close take.
 *
 * @return 1 result. Raises an argument error when f isn't a function, or a memory error.
 */
sandbox_wrap :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    sandbox_create(L)?
    lua.lua_pushcclosure(L, sandbox_wrapped, 1)?
    return .Ok(1)
}

/**
 * The sandbox's coroutine.close([co]): lcorolib's, refusing a thread no sandbox's coroutine.create made (a script's
 * own included, the running one too: a script can't close itself).
 *
 * @return true, or false and the error closing raised (or the error that killed co). Raises an argument error when co
 *     isn't a thread, "cannot close a thread the sandbox didn't make", "cannot close a normal coroutine", or, for the
 *     running coroutine, what its own close gives; and the error closing raised, rather than returning it, while the
 *     budget is exhausted (lua_budgetspent).
 */
sandbox_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    co := L
    if !lua.lua_isnone(L, 1) {
        given := lua.lua_tothread(L, 1)
        lua.luaL_argexpected(L, given is_some, 1, "thread")?
        co = bit_cast[ptr[mut lua.lua_State]](given)
        lua.lua_settop(L, 1)?
    }
    else {
        lua.lua_pushthread(L)
    }
    if !is_sandbox_coroutine(L, 1)? {
        return lua.luaL_error(L, "cannot close a thread the sandbox didn't make")
    }
    status := coroutine_status(L, co)
    if status == .Dead || status == .Suspended {
        closed := lua.lua_closethread(co, L)?
        if closed == lua.LUA_OK {
            lua.lua_pushboolean(L, 1)
            return .Ok(1)
        }
        lua.lua_xmove(co, L, 1)
        if lua.lua_budgetspent(L) {
            return lua.lua_error(L) // the budget is exhausted: uncatchable, as lcorolib's close
        }
        lua.lua_pushboolean(L, 0)
        lua.lua_insert(L, -2)
        return .Ok(2)
    }
    if status == .Normal {
        return lua.luaL_error(L, "cannot close a %s coroutine", COROUTINE_STATUS_NAMES[cast[int](status)])
    }
    lua.lua_closethread(co, L)? // closes itself: raises, never returns
    return .Ok(0)
}

/*
 * Building an env.
 */

/**
 * What make_env puts in a new env. Each library is a sandbox-safe one, and nothing here can grant what's never granted
 * (the file's comment). The host's own names (namespaces, views, values) are set last, so one of them replaces a
 * granted name it shares.
 */
EnvGrants :: struct #scoped {
    /**
     * base's safe functions, from the Vm's globals: assert, error, ipairs, next, pairs, pcall, rawequal, rawget,
     * rawlen, rawset, select, tonumber, tostring, type and xpcall; and _VERSION, and _G, the env itself.
     */
    base : bool = true,
    /** getmetatable, and setmetatable refusing a metatable with __gc. Off by default: the host's choice. */
    metatables : bool = false,
    /** print, to context.logger as info messages. */
    print : bool = true,
    /** A copy of the string library without dump. */
    string : bool = true,
    /** A copy of the table library. */
    table : bool = true,
    /** A new math library, with a generator of its own seeded from the Vm's. */
    math : bool = true,
    /** A copy of the utf8 library. */
    utf8 : bool = true,
    /** A copy of the coroutine library, with the sandbox's resume, wrap and close. */
    coroutine : bool = true,
    /** await (script.hsc's), which suspends the script until the host posts what it waits for. */
    await : bool = true,
    /** token (script.hsc's token_function): a fresh token for the running script, for the host to post to. */
    token : bool = true,
    /** Tables of host functions, one global each: an action namespace such as `graph` for graph.add_node. */
    namespaces : Namespace[],
    /** Read-only views of host tables, one global each (make_view's). */
    views : EnvView[],
    /** Values, one global each, as given: a Ref's value is the very table or function, not a copy or a view. */
    values : EnvValue[],
}

/** A table of host functions and actions in an env: env[name] = a new table of them, one per env. */
Namespace :: struct #scoped {
    /** The global's name, such as "graph". */
    name : string,
    functions : HostFunction[],
    /** Actions (new_action's), each a closure push_action makes; set after functions, so one replaces a function. */
    actions : NamespaceAction[],
}

/** An action in a Namespace. */
NamespaceAction :: struct #scoped {
    /** Its name in the namespace's table, such as "add_node". */
    name : string,
    /** An action of the env's Vm. */
    action : Action,
}

/** A host function in a Namespace: a C closure over its upvalues. */
HostFunction :: struct #scoped {
    /** Its name in the namespace's table, such as "add_node". */
    name : string,
    function : lua.lua_CFunction,
    /** The closure's upvalues, in order (lua_upvalueindex(1) first), pushed as push_value does; at most 255. */
    upvalues : Value[] = Value.[],
}

/** A read-only view of a host table in an env: env[name] = the view of table's value. */
EnvView :: struct #scoped {
    name : string,
    /** A table of the env's Vm; anything else fails make_env. */
    table : ptr[Ref],
}

/** A value in an env: env[name] = value. */
EnvValue :: struct #scoped {
    name : string,
    /** A Ref must be of the env's Vm. */
    value : ptr[Value],
}

/** The names of base's globals a sandbox gets with EnvGrants.base: its safe functions, and _VERSION (a string). */
SAFE_BASE_FUNCTIONS :: string.[
    "assert", "error", "ipairs", "next", "pairs", "pcall", "rawequal", "rawget", "rawlen", "rawset", "select",
    "tonumber", "tostring", "type", "xpcall", "_VERSION"
]

/** The sandbox's own coroutine functions, which replace the Vm's of the same names in an env's copy. */
SANDBOX_COROUTINE_FUNCTIONS :: lua.luaL_Reg.[
    .{name = "create", func = sandbox_create},
    .{name = "resume", func = sandbox_resume},
    .{name = "wrap", func = sandbox_wrap},
    .{name = "close", func = sandbox_close}
]

/**
 * Pushes the library the Vm opened as name (package.loaded's, the registry's _LOADED[name]).
 *
 * @return Raises "the Vm has no <name> library to grant" when it isn't there.
 */
push_loaded_library :: fn(L : ptr[mut lua.lua_State], name : string) -> Result[void, lua.Thrown] {
    lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, lua.LUA_LOADED_TABLE)?
    if lua.lua_type(L, -1) != lua.LUA_TTABLE || lua.lua_getfield(L, -1, name)? != lua.LUA_TTABLE {
        lua.luaL_error(L, "the Vm has no %s library to grant", name)? // raises
        return .Ok
    }
    lua.lua_remove(L, -2)?
    return .Ok
}

/**
 * Pushes a new table holding every field of the table at index (keys of any type, read and set raw, no metamethods),
 * without the string key skip.
 *
 * @param skip A string key to leave out; "" for none.
 * @return Raises a memory error.
 */
push_table_copy :: fn(L : ptr[mut lua.lua_State], index : i32, skip : string) -> Result[void, lua.Thrown] {
    from := lua.lua_absindex(L, index)
    count : i32 = 0
    lua.lua_pushnil(L)
    loop {
        count += 1
        lua.lua_pop(L, 1)?
    }
    while lua.lua_next(L, from)? != 0
    lua.lua_createtable(L, 0, count)?
    to := lua.lua_gettop(L)
    lua.lua_pushnil(L)
    loop {
        if skip.count > 0 && lua.lua_type(L, -2) == lua.LUA_TSTRING {
            key := lua.lua_tolstring(L, -2, null)? or_else ""
            if key == skip {
                lua.lua_pop(L, 1)?
                continue
            }
        }
        lua.lua_pushvalue(L, -2)
        lua.lua_insert(L, -2)
        lua.lua_rawset(L, to)?
    }
    while lua.lua_next(L, from)? != 0
    return .Ok
}

/**
 * Hides the string metatable and takes dump out of string methods, Vm-wide, if that's not done yet: the metatable's
 * __metatable becomes false (getmetatable("") gives false), and its __index, when it's a table holding dump, a copy
 * without it. With no string metatable (the Vm didn't open string), nothing.
 *
 * @return Raises a memory error.
 */
secure_string_metatable :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.lua_pushliteral(L, "")?
    if lua.lua_getmetatable(L, -1) == 0 {
        return lua.lua_pop(L, 1)
    }
    meta := lua.lua_gettop(L)
    lua.lua_pushboolean(L, 0)
    lua.lua_setfield(L, meta, "__metatable")?
    lua.lua_pushliteral(L, "__index")?
    if lua.lua_rawget(L, meta) == lua.LUA_TTABLE {
        lua.lua_pushliteral(L, "dump")?
        if lua.lua_rawget(L, -2) != lua.LUA_TNIL {
            lua.lua_pop(L, 1)?
            push_table_copy(L, -1, "dump")?
            lua.lua_pushliteral(L, "__index")?
            lua.lua_insert(L, -2)
            lua.lua_rawset(L, meta)?
        }
    }
    lua.lua_settop(L, meta - 2)?
    return .Ok
}

/**
 * Sets field name of the table on top to the copy of the Vm's library name without skip.
 *
 * @return Raises "the Vm has no <name> library to grant", or a memory error.
 */
grant_library_copy :: fn(L : ptr[mut lua.lua_State], name : string, skip : string) -> Result[void, lua.Thrown] {
    env := lua.lua_gettop(L)
    push_loaded_library(L, name)?
    push_table_copy(L, -1, skip)?
    lua.lua_setfield(L, env, name)?
    return lua.lua_pop(L, 1)
}

/**
 * Sets field math of the table on top to a new math library (luaopen_math's), its generator seeded with a number
 * drawn from the Vm's math.random, so each env draws its own numbers, and the same ones each run for a Vm made with
 * the same seed.
 *
 * @return Raises "the Vm has no math library to grant", or a memory error.
 */
grant_math :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    env := lua.lua_gettop(L)
    push_loaded_library(L, "math")?
    lua.lua_getfield(L, -1, "random")?
    lua.lua_pushinteger(L, 0)
    lua.lua_call(L, 1, 1)? // a random integer, all bits random
    lua.lua_pushcfunction(L, lua.luaopen_math)
    lua.lua_call(L, 0, 1)?
    lua.lua_getfield(L, -1, "randomseed")?
    lua.lua_pushvalue(L, -3)
    lua.lua_call(L, 1, 0)?
    lua.lua_setfield(L, env, "math")?
    return lua.lua_pop(L, 2)
}

/**
 * Sets field coroutine of the table on top to a copy of the Vm's coroutine library with the sandbox's resume, wrap
 * and close in place of its own.
 *
 * @return Raises "the Vm has no coroutine library to grant", or a memory error.
 */
grant_coroutine :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    env := lua.lua_gettop(L)
    push_loaded_library(L, "coroutine")?
    push_table_copy(L, -1, "")?
    lua.luaL_setfuncs(L, SANDBOX_COROUTINE_FUNCTIONS, 0)?
    lua.lua_setfield(L, env, "coroutine")?
    return lua.lua_pop(L, 1)
}

/**
 * Sets each of base's functions in SAFE_BASE_FUNCTIONS in the table on top, from the Vm's globals, and _G to the
 * table itself.
 *
 * @return Raises "the Vm has no base function <name> to grant" for one missing, or a memory error.
 */
grant_base :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    env := lua.lua_gettop(L)
    lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, lua.LUA_RIDX_GLOBALS)
    for name in SAFE_BASE_FUNCTIONS {
        if lua.lua_getfield(L, -1, name)? == lua.LUA_TNIL {
            lua.luaL_error(L, "the Vm has no base function %s to grant", name)? // raises
            return .Ok
        }
        lua.lua_setfield(L, env, name)?
    }
    lua.lua_pop(L, 1)?
    lua.lua_pushvalue(L, env)
    lua.lua_setfield(L, env, "_G")?
    return .Ok
}

/** Sets field name of the table on top to the C function f. */
set_function :: fn(L : ptr[mut lua.lua_State], name : string, f : lua.lua_CFunction) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, f)
    return lua.lua_setfield(L, -2, name)
}

/** How many globals an env with grants starts with, to presize its table: each granted name, the host's included. */
env_size :: fn(grants : ptr[EnvGrants]) -> i32 {
    count : usize = 0
    if grants.base {
        count += SAFE_BASE_FUNCTIONS.count + 1 // and _G
    }
    if grants.metatables {
        count += 2
    }
    for granted in bool.[
        grants.print,
        grants.string,
        grants.table,
        grants.math,
        grants.utf8,
        grants.coroutine,
        grants.await,
        grants.token
    ] {
        if granted {
            count += 1
        }
    }
    count += grants.namespaces.count + grants.views.count + grants.values.count
    return cast[i32](count)
}

/**
 * Pushes a new env holding what grants grants of the libraries and functions (not the host's names: make_env adds
 * those). open_env_state (prepare_env_support) must have run on the state.
 *
 * @return Raises "the Vm has no ... to grant" for something granted the Vm didn't open, or a memory error.
 */
push_env :: fn(L : ptr[mut lua.lua_State], grants : ptr[EnvGrants]) -> Result[void, lua.Thrown] {
    lua.luaL_checkstack(L, 8, "make_env")?
    lua.lua_createtable(L, 0, env_size(grants))?
    if grants.base {
        grant_base(L)?
    }
    if grants.metatables {
        lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, lua.LUA_RIDX_GLOBALS)
        if lua.lua_getfield(L, -1, "getmetatable")? == lua.LUA_TNIL {
            lua.luaL_error(L, "the Vm has no base function getmetatable to grant")? // raises
            return .Ok
        }
        lua.lua_setfield(L, -3, "getmetatable")?
        lua.lua_pop(L, 1)?
        set_function(L, "setmetatable", sandbox_setmetatable)?
    }
    if grants.print {
        set_function(L, "print", sandbox_print)?
    }
    if grants.string {
        grant_library_copy(L, "string", "dump")?
    }
    if grants.table {
        grant_library_copy(L, "table", "")?
    }
    if grants.math {
        grant_math(L)?
    }
    if grants.utf8 {
        grant_library_copy(L, "utf8", "")?
    }
    if grants.coroutine {
        grant_coroutine(L)?
    }
    if grants.await {
        set_function(L, "await", await)?
    }
    if grants.token {
        set_function(L, "token", token_function)?
    }
    return .Ok
}

/*
 * The Vm's side: its EnvState, and make_env and make_view.
 */

/** What a Vm keeps for the sandbox (HostState.env): nothing; its metatable and cache are in the registry. */
EnvState :: struct {
    unused : u8,
}

/**
 * The Vm-wide setup every env needs, once per state: the string metatable secured (secure_string_metatable), the
 * views' metatable and cache made (prepare_views), and the sandbox's coroutines' table (SANDBOX_COROUTINES_KEY). A
 * lua.Pfunc step; data is unused.
 */
prepare_env_support :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    secure_string_metatable(L)?
    prepare_views(L)?
    lua.lua_createtable(L, 0, 0)?
    lua.lua_createtable(L, 0, 1)?
    lua.lua_pushliteral(L, "k")?
    lua.lua_setfield(L, -2, "__mode")?
    lua.lua_setmetatable(L, -2)?
    return lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, SANDBOX_COROUTINES_KEY)
}

/**
 * Sets up vm's HostState.env, open_vm calling it once the libraries are open: the string metatable secured and the
 * views' metatable made (prepare_env_support).
 *
 * @return A Memory error when they don't fit.
 */
open_env_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    vm.host.env = EnvState.{}
    return protected(vm.L, prepare_env_support, null)
}

/**
 * Releases what vm's HostState.env holds (nothing); close_vm calls it after the Lua state is closed, so it never
 * touches vm.L.
 */
close_env_state :: fn(vm : ptr[mut Vm]) {
    vm.host.env = EnvState.{}
}

/**
 * Sets the host's names of grants in the env on top: namespaces, views and values, in that order.
 *
 * @return Raises "view 'name' isn't of a table", a memory error, or "too many upvalues".
 */
grant_host_names :: fn(L : ptr[mut lua.lua_State], grants : ptr[EnvGrants]) -> Result[void, lua.Thrown] {
    env := lua.lua_gettop(L)
    for &namespace in grants.namespaces {
        lua.lua_createtable(L, 0, cast[i32](namespace.functions.count + namespace.actions.count))?
        for &function in namespace.functions {
            count := cast[i32](function.upvalues.count)
            if count > 255 {
                lua.luaL_error(L, "too many upvalues for host function '%s'", function.name)?
                return .Ok
            }
            lua.luaL_checkstack(L, count + 1, "upvalues")?
            for &upvalue in function.upvalues {
                push_value(L, upvalue)?
            }
            lua.lua_pushcclosure(L, function.function, count)?
            lua.lua_setfield(L, -2, function.name)?
        }
        for &action in namespace.actions {
            push_action(L, action.action)?
            lua.lua_setfield(L, -2, action.name)?
        }
        lua.lua_setfield(L, env, namespace.name)?
    }
    for &view in grants.views {
        push_ref(L, view.table)
        if lua.lua_type(L, -1) != lua.LUA_TTABLE {
            lua.luaL_error(L, "view '%s' isn't of a table", view.name)?
            return .Ok
        }
        push_view(L, -1)?
        lua.lua_setfield(L, env, view.name)?
        lua.lua_pop(L, 1)?
    }
    for &value in grants.values {
        push_value(L, value.value)?
        lua.lua_setfield(L, env, value.name)?
    }
    return .Ok
}

/** make_env's step: the env pushed (push_env, then the host's names). data is the EnvGrants. */
make_env_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    grants := cast[ptr[EnvGrants]](data)
    push_env(L, grants)?
    return grant_host_names(L, grants)
}

/**
 * A new sandboxed _ENV for vm's scripts, holding only what grants grants (EnvGrants, and this file's first comment
 * for what each guarantee rests on): give it to load_text as env. Envs are apart: what a script does to its env, its
 * libraries' copies included, no other env sees.
 *
 * @param grants What goes in; null for the defaults (EnvGrants.{}: base's safe functions and _VERSION, print, copies
 *     of string, table, utf8 and coroutine, a math of its own, await and token; no getmetatable or setmetatable, no
 *     host names).
 * @param allocator Where an error's copies come from.
 * @return The env, a table pinned by a Ref, the caller's to release (scripts loaded with it keep it alive on their
 *     own); a Runtime error when something granted isn't in the Vm ("the Vm has no string library to grant": it must
 *     have opened the libraries granted), a view isn't of a table, or a host function has more than 255 upvalues; a
 *     Memory error when it doesn't fit.
 */
make_env :: fn(
    vm : ptr[mut Vm],
    grants : ptr[EnvGrants]? = null,
    allocator := context.allocator
) -> Result[Ref, HostError] {
    defaults := EnvGrants.{}
    request := grants or_else &defaults
    L := vm.L
    base := lua.lua_gettop(L)
    protected(L, make_env_step, cast[rawptr](request), allocator)?
    env := new_ref(L, -1, allocator)
    restore_top(L, base)
    return env
}

/** make_view's step: the view of the table on top pushed above it. */
make_view_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    if lua.lua_type(L, -1) != lua.LUA_TTABLE {
        lua.luaL_error(L, "a view is of a table, not a %s", lua.luaL_typename(L, -1))?
        return .Ok
    }
    return push_view(L, -1)
}

/**
 * The read-only view of table's value: a userdata that reads through to the table (and the host's later changes to
 * it), gives its tables as views too, and can't be changed by any means a script has (see this file's first
 * comment). The same view each time for the same table while anything holds it, so views compare equal.
 *
 * @param table A table of vm.
 * @param allocator Where an error's copies come from.
 * @return The view, pinned, the caller's to release; a Runtime error when table isn't a table, or a Memory error.
 */
make_view :: fn(vm : ptr[mut Vm], table : ptr[Ref], allocator := context.allocator) -> Result[Ref, HostError] {
    L := vm.L
    base := lua.lua_gettop(L)
    push_ref(L, table)
    protected(L, make_view_step, null, allocator, base)?
    view := new_ref(L, -1, allocator)
    restore_top(L, base)
    return view
}
