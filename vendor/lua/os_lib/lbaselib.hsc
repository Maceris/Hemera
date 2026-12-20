package lua_os

import lua from "vendor:lua"

/*
 * lbaselib.c's loadfile and dofile from Lua 5.5.1, translated to Hemera (vendor:lua's README.md). Under LICENSE.txt, as
 * upstream is. vendor:lua's own read no files; luaopen_fileloaders puts these in their place.
 */

/** The result of loading a chunk, as load and loadfile give it (lbaselib.c's load_aux, which is static upstream). */
load_aux :: fn(L : ptr[mut lua.lua_State], status : i32, envidx : i32) -> Result[i32, lua.Thrown] {
    if status == lua.LUA_OK {
        if envidx != 0 {
            // 'env' parameter?
            lua.lua_pushvalue(L, envidx) // environment for loaded function
            if lua.lua_setupvalue(L, -2, 1) is_none {
                // set it as 1st upvalue
                lua.lua_pop(L, 1)? // remove 'env' if not used by previous call
            }
        }
        return .Ok(1)
    }
    else {
        // error (message is on top of the stack)
        lua.luaL_pushfail(L)
        lua.lua_insert(L, -2) // put before error message
        return .Ok(2) // return fail plus error message
    }
}

/**
 * The mode argument at idx, null when absent; raises "invalid mode" for one holding 'B' before its first '\0' (where
 * upstream's C string ends, and lua_load's check of the mode stops too) (lbaselib.c's getMode).
 */
getMode :: fn(L : ptr[mut lua.lua_State], idx : i32) -> Result[string?, lua.Thrown] {
    mode := lua.luaL_optstring(L, idx, null)?
    if mode is_some && lua.cstr_chr(mode or_else "", cast[u8]('B')) >= 0 {
        // Lua code cannot use fixed buffers
        _ = lua.luaL_argerror(L, idx, "invalid mode")?
    }
    return .Ok(mode)
}

/** loadfile([filename [, mode [, env]]]): the file's chunk as a function, or fail and the message. */
// Upstream: a lua_CFunction; its type is that function type's
luaB_loadfile :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    fname := lua.luaL_optstring(L, 1, null)?
    mode := getMode(L, 2)?
    env : i32 = if !lua.lua_isnone(L, 3) { 3 } else { 0 } // 'env' index or 0 if no 'env'
    status := luaL_loadfilex(L, fname, mode)?
    return load_aux(L, status, env)
}

/** What dofile returns: everything the chunk returned, above the file's name. */
// Upstream: a lua_KFunction; its type is that function type's
dofilecont :: fn(L : ptr[mut lua.lua_State], d1 : i32, d2 : lua.lua_KContext) -> Result[i32, lua.Thrown] {
    // only to match 'lua_Kfunction' prototype
    return .Ok(lua.lua_gettop(L) - 1)
}

/** dofile([filename]): runs the file's chunk (standard input's without one) and returns what it returns. */
// Upstream: a lua_CFunction; its type is that function type's
luaB_dofile :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    fname := lua.luaL_optstring(L, 1, null)?
    lua.lua_settop(L, 1)?
    if luaL_loadfilex(L, fname, "bt")? != lua.LUA_OK {
        return lua.lua_error(L)
    }
    lua.lua_callk(L, 0, lua.LUA_MULTRET, 0, dofilecont)?
    return dofilecont(L, 0, 0)
}

/**
 * Sets the global loadfile and dofile to these, which read files, in place of vendor:lua's base library's, which
 * can't. Call it after the base library is open.
 *
 * Upstream: none; lbaselib.c's base_funcs has them.
 */
luaopen_fileloaders :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.lua_pushcfunction(L, luaB_loadfile)
    lua.lua_setglobal(L, "loadfile")?
    lua.lua_pushcfunction(L, luaB_dofile)
    lua.lua_setglobal(L, "dofile")?
    return .Ok
}
