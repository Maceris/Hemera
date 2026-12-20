package lua_os

import lua from "vendor:lua"

/*
 * loslib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard Operating System library
 */

/** Whether all of loslib.c is ported. */
LOSLIB_PORTED :: false

/*
 * Upstream's syslib, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg syslib[] = {
 *   {"clock",     os_clock},
 *   {"date",      os_date},
 *   {"difftime",  os_difftime},
 *   {"execute",   os_execute},
 *   {"exit",      os_exit},
 *   {"getenv",    os_getenv},
 *   {"remove",    os_remove},
 *   {"rename",    os_rename},
 *   {"setlocale", os_setlocale},
 *   {"time",      os_time},
 *   {"tmpname",   os_tmpname},
 *   {NULL, NULL}
 * };
 */

// Upstream: a lua_CFunction; its type is that function type's
os_execute :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_execute isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_remove :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_remove isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_rename :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_rename isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_tmpname :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_tmpname isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_getenv :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_getenv isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_clock :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_clock isn't ported")
}

/*
 ** About the overflow check: an overflow cannot occur when time
 ** is represented by a lua_Integer, because either lua_Integer is
 ** large enough to represent all int fields or it is not large enough
 ** to represent a time that cause a field to overflow.  However, if
 ** times are represented as doubles and lua_Integer is int, then the
 ** time 0x1.e1853b0d184f6p+55 would cause an overflow when adding 1900
 ** to compute the year.
 */
setfield :: fn(L : ptr[mut lua.lua_State], key : string, value : i32, delta : i32) -> Result[void, lua.Thrown] {
    lua.not_ported("loslib.c's setfield isn't ported")
}

setboolfield :: fn(L : ptr[mut lua.lua_State], key : string, value : i32) -> Result[void, lua.Thrown] {
    lua.not_ported("loslib.c's setboolfield isn't ported")
}

/*
 ** Set all fields from structure 'tm' in the table on top of the stack
 */
setallfields :: fn(L : ptr[mut lua.lua_State], stm : ptr[mut u8]) -> Result[void, lua.Thrown] {
    lua.not_ported("loslib.c's setallfields isn't ported")
}

getboolfield :: fn(L : ptr[mut lua.lua_State], key : string) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's getboolfield isn't ported")
}

getfield :: fn(L : ptr[mut lua.lua_State], key : string, d : i32, delta : i32) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's getfield isn't ported")
}

checkoption :: fn(
    L : ptr[mut lua.lua_State],
    conv : string,
    convlen : usize,
    buff : mut u8[]
) -> Result[string, lua.Thrown] {
    lua.not_ported("loslib.c's checkoption isn't ported")
}

l_checktime :: fn(L : ptr[mut lua.lua_State], arg : i32) -> Result[i64, lua.Thrown] {
    lua.not_ported("loslib.c's l_checktime isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_date :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_date isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_time :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_time isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_difftime :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_difftime isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_setlocale :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_setlocale isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
os_exit :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's os_exit isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_os :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("loslib.c's luaopen_os isn't ported")
}
