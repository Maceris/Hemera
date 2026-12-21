package lua

/*
 * lcorolib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Coroutine Library
 */

/** Whether all of lcorolib.c is ported. */
LCOROLIB_PORTED :: true

/**
 * The coroutine at argument 1.
 *
 * @return The thread. Raises "bad argument #1 to '...' (thread expected, got ...)" when argument 1 isn't one.
 */
getco :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    co := lua_tothread(L, 1)
    luaL_argexpected(L, co is_some, 1, "thread")?
    return .Ok(bit_cast[ptr[mut lua_State]](co))
}

/*
 ** Resumes a coroutine. Returns the number of results for non-error
 ** cases or -1 for errors.
 */

/**
 * Resumes co with the narg values on top of L's stack, moving them to co, then moves what it yields or returns back
 * to L.
 *
 * @return The number of results moved to L; or -1 with an error message on top of L's stack: "too many arguments to
 *     resume", "too many results to resume", or the error co raised (co is then dead). Raises a memory error.
 */
auxresume :: fn(L : ptr[mut lua_State], co : ptr[mut lua_State], narg : i32) -> Result[i32, Thrown] {
    nres : i32 = 0
    if lua_checkstack(co, narg)? == 0 {
        lua_pushliteral(L, "too many arguments to resume")?
        return .Ok(-1) // error flag
    }
    lua_xmove(L, co, narg)
    status := lua_resume(co, L, narg, &nres)?
    if status == LUA_OK || status == LUA_YIELD {
        if lua_checkstack(L, nres + 1)? == 0 {
            lua_pop(co, nres)? // remove results anyway
            lua_pushliteral(L, "too many results to resume")?
            return .Ok(-1) // error flag
        }
        lua_xmove(co, L, nres) // move yielded values
        return .Ok(nres)
    }
    else {
        lua_xmove(co, L, 1) // move error message
        return .Ok(-1) // error flag
    }
}

/**
 * coroutine.resume(co, ...): resumes co with the arguments.
 *
 * @return true and what co yielded or returned, or false and the error message. Raises an argument error when co
 *     isn't a thread, and co's error itself while the state's budget is exhausted (lua_setbudget; Upstream: an
 *     addition for lua_host).
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_coresume :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    co := getco(L)?
    r := auxresume(L, co, lua_gettop(L) - 1)?
    if r < 0 && lua_budgetspent(L) {
        return lua_error(L) // Upstream: an addition for lua_host, uncatchable while the budget is exhausted
    }
    if r < 0 {
        lua_pushboolean(L, 0)
        lua_insert(L, -2)
        return .Ok(2) // return false + error message
    }
    else {
        lua_pushboolean(L, 1)
        lua_insert(L, -(r + 1))
        return .Ok(r + 1) // return true + 'resume' returns
    }
}

/**
 * The function coroutine.wrap gives: resumes its coroutine (upvalue 1) with its arguments.
 *
 * @return What the coroutine yielded or returned. Raises its error, after closing its to-be-closed variables when the
 *     error came from inside it; a string error gets luaL_where's position (level 1) before it, unless it's a memory
 *     error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_auxwrap :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    co := bit_cast[ptr[mut lua_State]](lua_tothread(L, lua_upvalueindex(1)))
    r := auxresume(L, co, lua_gettop(L))?
    if r < 0 {
        // error?
        stat := lua_status(co)
        if stat != LUA_OK && stat != LUA_YIELD {
            // error in the coroutine?
            stat = lua_closethread(co, L)? // close its tbc variables
            lua_assert(stat != LUA_OK)
            lua_xmove(co, L, 1) // move error message to the caller
        }
        if stat != LUA_ERRMEM && lua_type(L, -1) == LUA_TSTRING {
            // not a memory error and error object is a string?
            luaL_where(L, 1)? // add extra info, if available
            lua_insert(L, -2)
            lua_concat(L, 2)?
        }
        return lua_error(L) // propagate error
    }
    return .Ok(r)
}

/**
 * coroutine.create(f): a new coroutine whose body is f.
 *
 * @return 1 result, the thread. Raises an argument error when f isn't a function, or a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_cocreate :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checktype(L, 1, LUA_TFUNCTION)?
    NL := lua_newthread(L)?
    lua_pushvalue(L, 1) // move function to top
    lua_xmove(L, NL, 1) // move function from L to NL
    return .Ok(1)
}

/**
 * coroutine.wrap(f): a function resuming a new coroutine whose body is f (luaB_auxwrap over it).
 *
 * @return 1 result. Raises an argument error when f isn't a function, or a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_cowrap :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaB_cocreate(L)?
    lua_pushcclosure(L, luaB_auxwrap, 1)?
    return .Ok(1)
}

/**
 * coroutine.yield(...): yields the arguments to the resumer.
 *
 * @return Yields (a raise of LUA_YIELD); the values the next resume passes are this call's results. Raises "attempt
 *     to yield from outside a coroutine" or "attempt to yield across a C-call boundary".
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_yield :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return lua_yield(L, lua_gettop(L))
}

COS_RUN   :: 0
COS_DEAD  :: 1
COS_YIELD :: 2
COS_NORM  :: 3

/** The names of the COS_* statuses, as coroutine.status gives them. */
statname :: string.["running", "dead", "suspended", "normal"]

/**
 * co's status as seen from L: COS_RUN when it's L, COS_YIELD when suspended (yielded, or not started yet), COS_NORM
 * when it's active but resumed another, COS_DEAD when finished or stopped by an error.
 */
auxstatus :: fn(L : ptr[mut lua_State], co : ptr[mut lua_State]) -> i32 {
    if L == co {
        return COS_RUN
    }
    else {
        // Upstream: a switch on lua_status(co), an if-chain since its cases are named constants
        status := lua_status(co)
        if status == LUA_YIELD {
            return COS_YIELD
        }
        else if status == LUA_OK {
            ar : lua_Debug
            if lua_getstack(co, 0, &ar) != 0 {
                // does it have frames?
                return COS_NORM // it is running
            }
            else if lua_gettop(co) == 0 {
                return COS_DEAD
            }
            else {
                return COS_YIELD // initial state
            }
        }
        else {
            // some error occurred
            return COS_DEAD
        }
    }
}

/**
 * coroutine.status(co): "running", "suspended", "normal" or "dead".
 *
 * @return 1 result. Raises an argument error when co isn't a thread.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_costatus :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    co := getco(L)?
    lua_pushstring(L, statname[auxstatus(L, co)])?
    return .Ok(1)
}

/**
 * The coroutine at argument 1, or L when there's no argument.
 *
 * @return The thread. Raises an argument error when argument 1 is there but isn't a thread.
 */
getoptco :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    return if lua_isnone(L, 1) { .Ok(L) } else { getco(L) }
}

/**
 * coroutine.isyieldable([co]): whether co (the running coroutine by default) can yield.
 *
 * @return 1 result. Raises an argument error when co isn't a thread.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_yieldable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    co := getoptco(L)?
    lua_pushboolean(L, lua_isyieldable(co))
    return .Ok(1)
}

/**
 * coroutine.running(): the running coroutine, and whether it's the main thread.
 *
 * @return 2 results.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_corunning :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ismain := lua_pushthread(L)
    lua_pushboolean(L, ismain)
    return .Ok(2)
}

/**
 * coroutine.close([co]): closes a dead or suspended co's to-be-closed variables and makes it dead; the running
 * coroutine (by default) closes itself and never returns: the resume that ran it returns what closing gave, true and
 * no results, or false and the error closing raised.
 *
 * @return true, or false and the error closing raised (or the error that killed co). Raises an argument error when co
 *     isn't a thread, "cannot close a normal coroutine", "cannot close main thread", "cannot close self when
 *     non-yieldable" for the running coroutine where it can't yield, or, for the running coroutine, what its own close
 *     gives (lua_closethread's status: its error, or LUA_OK, ending the resume). The error closing
 *     raised is raised rather than returned while the state's budget is exhausted (lua_setbudget; Upstream: an
 *     addition for lua_host).
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_close :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    co := getoptco(L)?
    status := auxstatus(L, co)
    // Upstream: a switch on status, an if-chain since its cases are named constants
    if status == COS_DEAD || status == COS_YIELD {
        status = lua_closethread(co, L)?
        if status == LUA_OK {
            lua_pushboolean(L, 1)
            return .Ok(1)
        }
        else {
            lua_xmove(co, L, 1) // move error message
            if lua_budgetspent(L) {
                return lua_error(L) // Upstream: an addition for lua_host, uncatchable while the budget is exhausted
            }
            lua_pushboolean(L, 0)
            lua_insert(L, -2) // Upstream: pushes false before moving the message
            return .Ok(2)
        }
    }
    else if status == COS_NORM {
        return luaL_error(L, "cannot close a %s coroutine", statname[status])
    }
    else if status == COS_RUN {
        lua_geti(L, LUA_REGISTRYINDEX, LUA_RIDX_MAINTHREAD)? // get main
        if lua_tothread(L, -1) == co {
            return luaL_error(L, "cannot close main thread")
        }
        lua_closethread(co, L)? // close itself
        // previous call does not return
    }
    // Upstream: the default, which COS_RUN falls through to
    lua_assert(false)
    return .Ok(0)
}

/** The coroutine library's functions. */
co_funcs :: luaL_Reg.[
    .{name = "create", func = luaB_cocreate},
    .{name = "resume", func = luaB_coresume},
    .{name = "running", func = luaB_corunning},
    .{name = "status", func = luaB_costatus},
    .{name = "wrap", func = luaB_cowrap},
    .{name = "yield", func = luaB_yield},
    .{name = "isyieldable", func = luaB_yieldable},
    .{name = "close", func = luaB_close}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/**
 * Opens the coroutine library: a new table of co_funcs.
 *
 * @return 1 result, the table. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_coroutine :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, co_funcs)?
    return .Ok(1)
}
