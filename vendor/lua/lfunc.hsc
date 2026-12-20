package lua

/*
 * lfunc.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Auxiliary functions to manipulate prototypes and closures
 */

/** Whether all of lfunc.c is ported. */
LFUNC_PORTED :: false

// lfunc.h's constants
MAXUPVAL :: 255
MAXMISS :: 10

/*
 * lfunc.h's macros, to port as functions or constants (README, Names):
 *
 * #define isintwups(L) (L->twups != L)
 * #define uplevel(up) check_exp(upisopen(up), cast(StkId, (up)->v.p))
 * #define CLOSEKTOP (LUA_ERRERR + 1)
 */

/**
 * The size in bytes of a C closure with n upvalues: its header, then the upvalues (sizeCclosure). Upstream:
 * offsetof(CClosure, upvalue); the header rounded up to a TValue's alignment here, where cclosure_upvalue starts.
 */
sizeCclosure :: fn(n : i32) -> usize {
    return header_size(size_of(CClosure), align_of(TValue)) + size_of(TValue) * cast[usize](cast[u32](n))
}

/**
 * The size in bytes of a Lua closure with n upvalues: its header, then the upvalue pointers (sizeLclosure). Upstream:
 * offsetof(LClosure, upvals); the header rounded up to a pointer's alignment here, where lclosure_upvals starts.
 */
sizeLclosure :: fn(n : i32) -> usize {
    return header_size(size_of(LClosure), align_of(Optional[ptr[mut UpVal]]))
        + size_of(Optional[ptr[mut UpVal]]) * cast[usize](cast[u32](n))
}

/** Whether upvalue up is open: it points into its thread's stack, not at its own u.value (upisopen). */
upisopen :: fn(up : ptr[mut UpVal]) -> bool {
    return up.v.p != &up.u.value
}

luaF_newCclosure :: fn(L : ptr[mut lua_State], nupvals : i32) -> Result[ptr[mut CClosure], Thrown] {
    not_ported("lfunc.c's luaF_newCclosure isn't ported")
}

luaF_newLclosure :: fn(L : ptr[mut lua_State], nupvals : i32) -> Result[ptr[mut LClosure], Thrown] {
    not_ported("lfunc.c's luaF_newLclosure isn't ported")
}

/*
 ** fill a closure with new closed upvalues
 */
luaF_initupvals :: fn(L : ptr[mut lua_State], cl : ptr[mut LClosure]) -> Result[void, Thrown] {
    not_ported("lfunc.c's luaF_initupvals isn't ported")
}

/*
 ** Create a new upvalue at the given level, and link it to the list of
 ** open upvalues of 'L' after entry 'prev'.
 */
newupval :: fn(
    L : ptr[mut lua_State],
    level : StkId,
    prev : ptr[mut ptr[mut UpVal]]
) -> Result[ptr[mut UpVal], Thrown] {
    not_ported("lfunc.c's newupval isn't ported")
}

/*
 ** Find and reuse, or create if it does not exist, an upvalue
 ** at the given level.
 */
luaF_findupval :: fn(L : ptr[mut lua_State], level : StkId) -> Result[ptr[mut UpVal], Thrown] {
    not_ported("lfunc.c's luaF_findupval isn't ported")
}

/*
 ** Call closing method for object 'obj' with error object 'err'. The
 ** boolean 'yy' controls whether the call is yieldable.
 ** (This function assumes EXTRA_STACK.)
 */
callclosemethod :: fn(
    L : ptr[mut lua_State],
    obj : ptr[mut TValue],
    err : ptr[mut TValue],
    yy : i32
) -> Result[void, Thrown] {
    not_ported("lfunc.c's callclosemethod isn't ported")
}

/*
 ** Check whether object at given level has a close metamethod and raise
 ** an error if not.
 */
checkclosemth :: fn(L : ptr[mut lua_State], level : StkId) -> Result[void, Thrown] {
    not_ported("lfunc.c's checkclosemth isn't ported")
}

/*
 ** Prepare and call a closing method.
 ** If status is CLOSEKTOP, the call to the closing method will be pushed
 ** at the top of the stack. Otherwise, values can be pushed right after
 ** the 'level' of the upvalue being closed, as everything after that
 ** won't be used again.
 */
prepcallclosemth :: fn(L : ptr[mut lua_State], level : StkId, status : TStatus, yy : i32) -> Result[void, Thrown] {
    not_ported("lfunc.c's prepcallclosemth isn't ported")
}

/*
 ** Insert a variable in the list of to-be-closed variables.
 */
luaF_newtbcupval :: fn(L : ptr[mut lua_State], level : StkId) -> Result[void, Thrown] {
    not_ported("lfunc.c's luaF_newtbcupval isn't ported")
}

luaF_unlinkupval :: fn(uv : ptr[mut UpVal]) {
    not_ported("lfunc.c's luaF_unlinkupval isn't ported")
}

/*
 ** Close all upvalues up to the given stack level.
 */
luaF_closeupval :: fn(L : ptr[mut lua_State], level : StkId) {
    not_ported("lfunc.c's luaF_closeupval isn't ported")
}

/*
 ** Remove first element from the tbclist plus its dummy nodes.
 */
poptbclist :: fn(L : ptr[mut lua_State]) {
    not_ported("lfunc.c's poptbclist isn't ported")
}

/*
 ** Close all upvalues and to-be-closed variables up to the given stack
 ** level. Return restored 'level'.
 */
luaF_close :: fn(L : ptr[mut lua_State], level : StkId, status : TStatus, yy : i32) -> Result[StkId, Thrown] {
    not_ported("lfunc.c's luaF_close isn't ported")
}

luaF_newproto :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut Proto], Thrown] {
    not_ported("lfunc.c's luaF_newproto isn't ported")
}

luaF_protosize :: fn(p : ptr[mut Proto]) -> lu_mem {
    not_ported("lfunc.c's luaF_protosize isn't ported")
}

luaF_freeproto :: fn(L : ptr[mut lua_State], f : ptr[mut Proto]) {
    not_ported("lfunc.c's luaF_freeproto isn't ported")
}

/*
 ** Look for n-th local variable at line 'line' in function 'func'.
 ** Returns NULL if not found.
 */
luaF_getlocalname :: fn(f : ptr[Proto], local_number : i32, pc : i32) -> string {
    not_ported("lfunc.c's luaF_getlocalname isn't ported")
}
