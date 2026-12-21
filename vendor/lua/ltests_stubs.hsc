package lua

/*
 * Stand-ins for the names ltests_testc.hsc takes from ltests.hsc, until ltests.hsc is merged; its merge deletes this
 * file.
 */

/** Stand-in for ltests.hsc's debug allocator data: only the count limit the alloccount instruction sets. */
Memcontrol :: struct {
    countlimit : u64, // allocations left before one fails
}

/** Stand-in: no state runs on the debug allocator yet, so this ends the program. */
getmemcontrol :: fn(L : ptr[lua_State]) -> ptr[mut Memcontrol] {
    abort_state("ltests.hsc's debug allocator isn't merged yet")
}

/** Stand-in for ltests.hsc's panic function for T.newstate's states: ends the program, as upstream's does. */
tpanic :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    abort_state("PANIC: unprotected error in call to Lua API")
}

/** Stand-in for ltests.hsc's luaopen of T: a table of testc_funcs alone, with the status names registered. */
luaB_opentests :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, testc_funcs)?
    regcodes(L)?
    return .Ok(1)
}

/** Stand-in for ltests.hsc's stack printer: prints nothing. */
lua_printstack :: fn(L : ptr[mut lua_State]) {}

/** Stand-in for ltests.hsc's value printer: prints nothing. */
lua_printvalue :: fn(L : ptr[mut lua_State], v : ptr[TValue]) {}
