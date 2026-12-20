package lua

/*
 * ldblib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Interface from Lua to its debug API
 */

/** Whether all of ldblib.c is ported. */
LDBLIB_PORTED :: false

/*
 * Upstream's HOOKKEY, to port as a constant (README, Writing the Code):
 *
 * static const char *const HOOKKEY = "_HOOKKEY";
 */

/*
 * Upstream's dblib, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg dblib[] = {
 *   {"debug", db_debug},
 *   {"getuservalue", db_getuservalue},
 *   {"gethook", db_gethook},
 *   {"getinfo", db_getinfo},
 *   {"getlocal", db_getlocal},
 *   {"getregistry", db_getregistry},
 *   {"getmetatable", db_getmetatable},
 *   {"getupvalue", db_getupvalue},
 *   {"upvaluejoin", db_upvaluejoin},
 *   {"upvalueid", db_upvalueid},
 *   {"setuservalue", db_setuservalue},
 *   {"sethook", db_sethook},
 *   {"setlocal", db_setlocal},
 *   {"setmetatable", db_setmetatable},
 *   {"setupvalue", db_setupvalue},
 *   {"traceback", db_traceback},
 *   {NULL, NULL}
 * };
 */

/*
 ** If L1 != L, L1 can be in any state, and therefore there are no
 ** guarantees about its stack space; any push in L1 must be
 ** checked.
 */
checkstack :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    not_ported("ldblib.c's checkstack isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_getregistry :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_getregistry isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_getmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_getmetatable isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_setmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_setmetatable isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_getuservalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_getuservalue isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_setuservalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_setuservalue isn't ported")
}

/*
 ** Auxiliary function used by several library functions: check for
 ** an optional thread as function's first argument and set 'arg' with
 ** 1 if this argument is present (so that functions can skip it to
 ** access their other arguments)
 */
getthread :: fn(L : ptr[mut lua_State], arg : ptr[mut i32]) -> ptr[mut lua_State] {
    not_ported("ldblib.c's getthread isn't ported")
}

/*
 ** Variations of 'lua_settable', used by 'db_getinfo' to put results
 ** from 'lua_getinfo' into result table. Key is always a string;
 ** value can be a string, an int, or a boolean.
 */
settabss :: fn(L : ptr[mut lua_State], k : string, v : string) -> Result[void, Thrown] {
    not_ported("ldblib.c's settabss isn't ported")
}

settabsi :: fn(L : ptr[mut lua_State], k : string, v : i32) -> Result[void, Thrown] {
    not_ported("ldblib.c's settabsi isn't ported")
}

settabsb :: fn(L : ptr[mut lua_State], k : string, v : i32) -> Result[void, Thrown] {
    not_ported("ldblib.c's settabsb isn't ported")
}

/*
 ** In function 'db_getinfo', the call to 'lua_getinfo' may push
 ** results on the stack; later it creates the result table to put
 ** these objects. Function 'treatstackoption' puts the result from
 ** 'lua_getinfo' on top of the result table so that it can call
 ** 'lua_setfield'.
 */
treatstackoption :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], fname : string) -> Result[void, Thrown] {
    not_ported("ldblib.c's treatstackoption isn't ported")
}

/*
 ** Calls 'lua_getinfo' and collects all results in a new table.
 ** L1 needs stack space for an optional input (function) plus
 ** two optional outputs (function and line table) from function
 ** 'lua_getinfo'.
 */
// Upstream: a lua_CFunction; its type is that function type's
db_getinfo :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_getinfo isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_getlocal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_getlocal isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_setlocal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_setlocal isn't ported")
}

/*
 ** get (if 'get' is true) or set an upvalue from a closure
 */
auxupvalue :: fn(L : ptr[mut lua_State], get : i32) -> Result[i32, Thrown] {
    not_ported("ldblib.c's auxupvalue isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_getupvalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_getupvalue isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_setupvalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_setupvalue isn't ported")
}

/*
 ** Check whether a given upvalue from a given closure exists and
 ** returns its index
 */
checkupval :: fn(L : ptr[mut lua_State], argf : i32, argnup : i32, pnup : ptr[mut i32]) -> Result[rawptr, Thrown] {
    not_ported("ldblib.c's checkupval isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_upvalueid :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_upvalueid isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_upvaluejoin :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_upvaluejoin isn't ported")
}

/*
 ** Call hook function registered at hook table for the current
 ** thread (if there is one)
 */
// Upstream: a lua_Hook; its type is that function type's
hookf :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    not_ported("ldblib.c's hookf isn't ported")
}

/*
 ** Convert a string mask (for 'sethook') into a bit mask
 */
makemask :: fn(smask : string, count : i32) -> i32 {
    not_ported("ldblib.c's makemask isn't ported")
}

/*
 ** Convert a bit mask (for 'gethook') into a string mask
 */
unmakemask :: fn(mask : i32, smask : mut u8[]) -> mut u8[] {
    not_ported("ldblib.c's unmakemask isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_sethook :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_sethook isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_gethook :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_gethook isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_debug :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_debug isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
db_traceback :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's db_traceback isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_debug :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldblib.c's luaopen_debug isn't ported")
}
