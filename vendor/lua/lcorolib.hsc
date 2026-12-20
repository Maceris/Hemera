package lua

/*
 * lcorolib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Coroutine Library
 */

/** Whether all of lcorolib.c is ported. */
LCOROLIB_PORTED :: false

/*
 * Upstream's statname, to port as a constant (README, Writing the Code):
 *
 * static const char *const statname[] =
 *   {"running", "dead", "suspended", "normal"};
 */

/*
 * Upstream's co_funcs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg co_funcs[] = {
 *   {"create", luaB_cocreate},
 *   {"resume", luaB_coresume},
 *   {"running", luaB_corunning},
 *   {"status", luaB_costatus},
 *   {"wrap", luaB_cowrap},
 *   {"yield", luaB_yield},
 *   {"isyieldable", luaB_yieldable},
 *   {"close", luaB_close},
 *   {NULL, NULL}
 * };
 */

getco :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    not_ported("lcorolib.c's getco isn't ported")
}

/*
 ** Resumes a coroutine. Returns the number of results for non-error
 ** cases or -1 for errors.
 */
auxresume :: fn(L : ptr[mut lua_State], co : ptr[mut lua_State], narg : i32) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's auxresume isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_coresume :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_coresume isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_auxwrap :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_auxwrap isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_cocreate :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_cocreate isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_cowrap :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_cowrap isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_yield :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_yield isn't ported")
}

auxstatus :: fn(L : ptr[mut lua_State], co : ptr[mut lua_State]) -> i32 {
    not_ported("lcorolib.c's auxstatus isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_costatus :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_costatus isn't ported")
}

getoptco :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    not_ported("lcorolib.c's getoptco isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_yieldable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_yieldable isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_corunning :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_corunning isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_close :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaB_close isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_coroutine :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lcorolib.c's luaopen_coroutine isn't ported")
}
