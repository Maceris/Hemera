package lua

/*
 * ltm.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Tag methods
 */

/** Whether all of ltm.c is ported. */
LTM_PORTED :: false

TMS :: enum #backed_by(u8) {
    TM_INDEX,
    TM_NEWINDEX,
    TM_GC,
    TM_MODE,
    TM_LEN,
    TM_EQ,
    TM_ADD,
    TM_SUB,
    TM_MUL,
    TM_MOD,
    TM_POW,
    TM_DIV,
    TM_IDIV,
    TM_BAND,
    TM_BOR,
    TM_BXOR,
    TM_SHL,
    TM_SHR,
    TM_UNM,
    TM_BNOT,
    TM_LT,
    TM_LE,
    TM_CONCAT,
    TM_CALL,
    TM_CLOSE,
    TM_N,
}

/*
 * ltm.h's macros, to port as functions or constants (README, Names):
 *
 * #define maskflags cast_byte(~(~0u << (TM_EQ + 1)))
 * #define notm(tm) ttisnil(tm)
 * #define checknoTM(mt,e) ((mt) == NULL || (mt)->flags & (1u<<(e)))
 * #define gfasttm(g,mt,e) \
 *   (checknoTM(mt, e) ? NULL : luaT_gettm(mt, e, (g)->tmname[e]))
 * #define fasttm(l,mt,e) gfasttm(G(l), mt, e)
 * #define ttypename(x) luaT_typenames_[(x) + 1]
 */

/*
 * Upstream's udatatypename, to port as a constant (README, Writing the Code):
 *
 * static const char udatatypename[] = "userdata";
 */

/*
 * Upstream's luaT_typenames_, to port as a constant (README, Writing the Code):
 *
 * LUAI_DDEF const char *const luaT_typenames_[LUA_TOTALTYPES] = {
 *   "no value",
 *   "nil", "boolean", udatatypename, "number",
 *   "string", "table", "function", udatatypename, "thread",
 *   "upvalue", "proto" / * these last cases are used for tests only * /
 * };
 */

luaT_init :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_init isn't ported")
}

/*
 ** function to be used with macro "fasttm": optimized for absence of
 ** tag methods
 */
luaT_gettm :: fn(events : ptr[mut Table], event : TMS, ename : ptr[mut TString]) -> ptr[TValue] {
    not_ported("ltm.c's luaT_gettm isn't ported")
}

luaT_gettmbyobj :: fn(L : ptr[mut lua_State], o : ptr[TValue], event : TMS) -> ptr[TValue] {
    not_ported("ltm.c's luaT_gettmbyobj isn't ported")
}

/*
 ** Return the name of the type of an object. For tables and userdata
 ** with metatable, use their '__name' metafield, if present.
 */
luaT_objtypename :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> Result[string, Thrown] {
    not_ported("ltm.c's luaT_objtypename isn't ported")
}

luaT_callTM :: fn(
    L : ptr[mut lua_State],
    f : ptr[TValue],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    p3 : ptr[TValue]
) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_callTM isn't ported")
}

luaT_callTMres :: fn(
    L : ptr[mut lua_State],
    f : ptr[TValue],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId
) -> Result[lu_byte, Thrown] {
    not_ported("ltm.c's luaT_callTMres isn't ported")
}

callbinTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId,
    event : TMS
) -> Result[i32, Thrown] {
    not_ported("ltm.c's callbinTM isn't ported")
}

luaT_trybinTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId,
    event : TMS
) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_trybinTM isn't ported")
}

/*
 ** The use of 'p1' after 'callbinTM' is safe because, when a tag
 ** method is not found, 'callbinTM' cannot change the stack.
 */
luaT_tryconcatTM :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_tryconcatTM isn't ported")
}

luaT_trybinassocTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    flip : i32,
    res : StkId,
    event : TMS
) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_trybinassocTM isn't ported")
}

luaT_trybiniTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    i2 : lua_Integer,
    flip : i32,
    res : StkId,
    event : TMS
) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_trybiniTM isn't ported")
}

/*
 ** Calls an order tag method.
 */
luaT_callorderTM :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue], event : TMS) -> Result[i32, Thrown] {
    not_ported("ltm.c's luaT_callorderTM isn't ported")
}

luaT_callorderiTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    v2 : i32,
    flip : i32,
    isfloat : i32,
    event : TMS
) -> Result[i32, Thrown] {
    not_ported("ltm.c's luaT_callorderiTM isn't ported")
}

/*
 ** Create a vararg table at the top of the stack, with 'n' elements
 ** starting at 'f'.
 */
createvarargtab :: fn(L : ptr[mut lua_State], f : StkId, n : i32) -> Result[void, Thrown] {
    not_ported("ltm.c's createvarargtab isn't ported")
}

/*
 ** initial stack:  func arg1 ... argn extra1 ...
 **                 ^ ci->func                    ^ L->top
 ** final stack: func nil ... nil extra1 ... func arg1 ... argn
 **                                          ^ ci->func
 */
buildhiddenargs :: fn(
    L : ptr[mut lua_State],
    ci : ptr[mut CallInfo],
    p : ptr[Proto],
    totalargs : i32,
    nfixparams : i32,
    nextra : i32
) -> Result[void, Thrown] {
    not_ported("ltm.c's buildhiddenargs isn't ported")
}

luaT_adjustvarargs :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], p : ptr[Proto]) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_adjustvarargs isn't ported")
}

luaT_getvararg :: fn(ci : ptr[mut CallInfo], ra : StkId, rc : ptr[mut TValue]) {
    not_ported("ltm.c's luaT_getvararg isn't ported")
}

/*
 ** Get the number of extra arguments in a vararg function. If vararg
 ** table has been optimized away, that number is in the call info.
 ** Otherwise, get the field 'n' from the vararg table and check that it
 ** has a proper value (non-negative integer not larger than the stack
 ** limit).
 */
getnumargs :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], h : ptr[mut Table]) -> Result[i32, Thrown] {
    not_ported("ltm.c's getnumargs isn't ported")
}

/*
 ** Get 'wanted' vararg arguments and put them in 'where'. 'vatab' is
 ** the register of the vararg table or -1 if there is no vararg table.
 */
luaT_getvarargs :: fn(
    L : ptr[mut lua_State],
    ci : ptr[mut CallInfo],
    where : StkId,
    wanted : i32,
    vatab : i32
) -> Result[void, Thrown] {
    not_ported("ltm.c's luaT_getvarargs isn't ported")
}
