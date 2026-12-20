package lua

/*
 * lstate.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Global State
 */

/** Whether all of lstate.c is ported. */
LSTATE_PORTED :: false

/*
 ** set GCdebt to a new value keeping the real number of allocated
 ** objects (GCtotalobjs - GCdebt) invariant and avoiding overflows in
 ** 'GCtotalobjs'.
 */
luaE_setdebt :: fn(g : ptr[mut global_State], debt : l_mem) {
    not_ported("lstate.c's luaE_setdebt isn't ported")
}

luaE_extendCI :: fn(L : ptr[mut lua_State], err : i32) -> Result[ptr[mut CallInfo], Thrown] {
    not_ported("lstate.c's luaE_extendCI isn't ported")
}

/*
 ** free all CallInfo structures not in use by a thread
 */
freeCI :: fn(L : ptr[mut lua_State]) {
    not_ported("lstate.c's freeCI isn't ported")
}

/*
 ** free half of the CallInfo structures not in use by a thread,
 ** keeping the first one.
 */
luaE_shrinkCI :: fn(L : ptr[mut lua_State]) {
    not_ported("lstate.c's luaE_shrinkCI isn't ported")
}

/*
 ** Called when 'getCcalls(L)' larger or equal to LUAI_MAXCCALLS.
 ** If equal, raises an overflow error. If value is larger than
 ** LUAI_MAXCCALLS (which means it is handling an overflow) but
 ** not much larger, does not report an error (to allow overflow
 ** handling to work).
 */
luaE_checkcstack :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstate.c's luaE_checkcstack isn't ported")
}

luaE_incCstack :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstate.c's luaE_incCstack isn't ported")
}

resetCI :: fn(L : ptr[mut lua_State]) {
    not_ported("lstate.c's resetCI isn't ported")
}

stack_init :: fn(L1 : ptr[mut lua_State], L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstate.c's stack_init isn't ported")
}

freestack :: fn(L : ptr[mut lua_State]) {
    not_ported("lstate.c's freestack isn't ported")
}

/*
 ** Create registry table and its predefined values
 */
init_registry :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    not_ported("lstate.c's init_registry isn't ported")
}

/*
 ** open parts of the state that may cause memory-allocation errors.
 */
// Upstream: a Pfunc; its type is that function type's
f_luaopen :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("lstate.c's f_luaopen isn't ported")
}

/*
 ** preinitialize a thread with consistent values without allocating
 ** any memory (to avoid errors)
 */
preinit_thread :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) {
    not_ported("lstate.c's preinit_thread isn't ported")
}

luaE_threadsize :: fn(L : ptr[mut lua_State]) -> lu_mem {
    not_ported("lstate.c's luaE_threadsize isn't ported")
}

close_state :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstate.c's close_state isn't ported")
}

lua_newthread :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    not_ported("lstate.c's lua_newthread isn't ported")
}

luaE_freethread :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State]) {
    not_ported("lstate.c's luaE_freethread isn't ported")
}

luaE_resetthread :: fn(L : ptr[mut lua_State], status : TStatus) -> Result[TStatus, Thrown] {
    not_ported("lstate.c's luaE_resetthread isn't ported")
}

lua_closethread :: fn(L : ptr[mut lua_State], from : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstate.c's lua_closethread isn't ported")
}

lua_newstate :: fn(f : lua_Alloc, ud : rawptr, seed : u32) -> Result[ptr[mut lua_State], Thrown] {
    not_ported("lstate.c's lua_newstate isn't ported")
}

lua_close :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstate.c's lua_close isn't ported")
}

luaE_warning :: fn(L : ptr[mut lua_State], msg : string, tocont : i32) {
    not_ported("lstate.c's luaE_warning isn't ported")
}

/*
 ** Generate a warning from an error message
 */
luaE_warnerror :: fn(L : ptr[mut lua_State], where : string) {
    not_ported("lstate.c's luaE_warnerror isn't ported")
}
