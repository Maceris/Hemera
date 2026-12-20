package lua

/*
 * lbaselib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Basic library
 */

/** Whether all of lbaselib.c is ported. */
LBASELIB_PORTED :: false

/*
 * Upstream's base_funcs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg base_funcs[] = {
 *   {"assert", luaB_assert},
 *   {"collectgarbage", luaB_collectgarbage},
 *   {"dofile", luaB_dofile},
 *   {"error", luaB_error},
 *   {"getmetatable", luaB_getmetatable},
 *   {"ipairs", luaB_ipairs},
 *   {"loadfile", luaB_loadfile},
 *   {"load", luaB_load},
 *   {"next", luaB_next},
 *   {"pairs", luaB_pairs},
 *   {"pcall", luaB_pcall},
 *   {"print", luaB_print},
 *   {"warn", luaB_warn},
 *   {"rawequal", luaB_rawequal},
 *   {"rawlen", luaB_rawlen},
 *   {"rawget", luaB_rawget},
 *   {"rawset", luaB_rawset},
 *   {"select", luaB_select},
 *   {"setmetatable", luaB_setmetatable},
 *   {"tonumber", luaB_tonumber},
 *   {"tostring", luaB_tostring},
 *   {"type", luaB_type},
 *   {"xpcall", luaB_xpcall},
 *   / * placeholders * /
 *   {LUA_GNAME, NULL},
 *   {"_VERSION", NULL},
 *   {NULL, NULL}
 * };
 */

// Upstream: a lua_CFunction; its type is that function type's
luaB_print :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_print isn't ported")
}

/*
 ** Creates a warning with all given arguments.
 ** Check first for errors; otherwise an error may interrupt
 ** the composition of a warning, leaving it unfinished.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_warn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_warn isn't ported")
}

b_str2int :: fn(s : string, base : u32, pn : ptr[mut lua_Integer]) -> string {
    not_ported("lbaselib.c's b_str2int isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_tonumber :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_tonumber isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_error :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_error isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_getmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_getmetatable isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_setmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_setmetatable isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_rawequal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_rawequal isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_rawlen :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_rawlen isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_rawget :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_rawget isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_rawset :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_rawset isn't ported")
}

pushmode :: fn(L : ptr[mut lua_State], oldmode : i32) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's pushmode isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_collectgarbage :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_collectgarbage isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_type :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_type isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_next :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_next isn't ported")
}

// Upstream: a lua_KFunction; its type is that function type's
pairscont :: fn(L : ptr[mut lua_State], status : i32, k : lua_KContext) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's pairscont isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_pairs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_pairs isn't ported")
}

/*
 ** Traversal function for 'ipairs'
 */
// Upstream: a lua_CFunction; its type is that function type's
ipairsaux :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's ipairsaux isn't ported")
}

/*
 ** 'ipairs' function. Returns 'ipairsaux', given "table", 0.
 ** (The given "table" may not be a table.)
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_ipairs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_ipairs isn't ported")
}

load_aux :: fn(L : ptr[mut lua_State], status : i32, envidx : i32) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's load_aux isn't ported")
}

getMode :: fn(L : ptr[mut lua_State], idx : i32) -> Result[string, Thrown] {
    not_ported("lbaselib.c's getMode isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_loadfile :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_loadfile isn't ported")
}

/*
 ** Reader for generic 'load' function.
 */
// Upstream: a lua_Reader; its type is that function type's
generic_reader :: fn(L : ptr[mut lua_State], ud : rawptr, size : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lbaselib.c's generic_reader isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_load :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_load isn't ported")
}

// Upstream: a lua_KFunction; its type is that function type's
dofilecont :: fn(L : ptr[mut lua_State], d1 : i32, d2 : lua_KContext) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's dofilecont isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_dofile :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_dofile isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_assert :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_assert isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_select :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_select isn't ported")
}

/*
 ** Continuation function for 'pcall' and 'xpcall'. Both functions
 ** already pushed a 'true' before doing the call, so in case of success
 ** 'finishpcall' only has to return everything in the stack minus
 ** 'extra' values (where 'extra' is exactly the number of items to be
 ** ignored).
 */
// Upstream: a lua_KFunction; its type is that function type's
finishpcall :: fn(L : ptr[mut lua_State], status : i32, extra : lua_KContext) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's finishpcall isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_pcall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_pcall isn't ported")
}

/*
 ** Do a protected call with error handling. After 'lua_rotate', the
 ** stack will have <f, err, true, f, [args...]>; so, the function passes
 ** 2 to 'finishpcall' to skip the 2 first values when returning results.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_xpcall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_xpcall isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaB_tostring :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaB_tostring isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_base :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lbaselib.c's luaopen_base isn't ported")
}
