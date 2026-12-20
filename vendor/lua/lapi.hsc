package lua

/*
 * lapi.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua API
 */

/** Whether all of lapi.c is ported. */
LAPI_PORTED :: false

lua_Debug :: struct {
    event           : i32,
    name            : string?, // Upstream: NULL when there's none; null here
    namewhat        : string,
    what            : string,
    source          : string,
    srclen          : usize,
    currentline     : i32,
    linedefined     : i32,
    lastlinedefined : i32,
    nups            : u8,
    nparams         : u8,
    isvararg        : u8,
    extraargs       : u8,
    istailcall      : u8,
    ftransfer       : i32,
    ntransfer       : i32,
    short_src       : u8[60],
    i_ci            : ptr[mut CallInfo]?,
}

CallS :: struct {
    func : StkId,
    nresults : i32,
}

lua_Number :: alias f64

lua_Integer :: alias i64

lua_Unsigned :: alias u64

lua_KContext :: alias int

lua_CFunction :: alias fn(L : ptr[mut lua_State]) -> Result[i32, Thrown]

lua_KFunction :: alias fn(L : ptr[mut lua_State], status : i32, ctx : lua_KContext) -> Result[i32, Thrown]

/*
 * A chunk's reader: its next block, sz set to its size, or an empty block at the end. The block is the reader's own
 * memory, never what it's given: #unrestricted, so the stream (ZIO) can keep it.
 */
lua_Reader :: alias fn(L : ptr[mut lua_State], ud : rawptr, sz : ptr[mut usize]) -> Result[string, Thrown] #unrestricted

lua_Writer :: alias fn(L : ptr[mut lua_State], p : rawptr, sz : usize, ud : rawptr) -> Result[i32, Thrown]

lua_Alloc :: alias fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr

lua_WarnFunction :: alias fn(ud : rawptr, msg : string, tocont : i32)

lua_Hook :: alias fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown]

/**
 * Where lua_writestring and its kin write (Upstream: none; stdout and stderr): s to the program's output, or to its
 * error output when toerror is true. It owns nothing it's given; s is valid only during the call.
 *
 * @param ud What lua_setwritef was given with it.
 */
lua_WriteFunction :: alias fn(ud : rawptr, s : string, toerror : bool)

// lua.h's constants
LUA_VERSION_MAJOR_N   :: 5
LUA_VERSION_MINOR_N   :: 5
LUA_VERSION_RELEASE_N :: 1
LUA_MULTRET           :: -1

/** mark for precompiled code ('<esc>Lua') */
LUA_SIGNATURE       :: "\u{1B}Lua"
LUA_OK              :: 0
LUA_YIELD           :: 1
LUA_ERRRUN          :: 2
LUA_ERRSYNTAX       :: 3
LUA_ERRMEM          :: 4
LUA_ERRERR          :: 5
LUA_TNONE           :: -1
LUA_TNIL            :: 0
LUA_TBOOLEAN        :: 1
LUA_TLIGHTUSERDATA  :: 2
LUA_TNUMBER         :: 3
LUA_TSTRING         :: 4
LUA_TTABLE          :: 5
LUA_TFUNCTION       :: 6
LUA_TUSERDATA       :: 7
LUA_TTHREAD         :: 8
LUA_NUMTYPES        :: 9
LUA_MINSTACK        :: 20
LUA_RIDX_GLOBALS    :: 2
LUA_RIDX_MAINTHREAD :: 3
LUA_RIDX_LAST       :: 3
LUA_OPADD           :: 0
LUA_OPSUB           :: 1
LUA_OPMUL           :: 2
LUA_OPMOD           :: 3
LUA_OPPOW           :: 4
LUA_OPDIV           :: 5
LUA_OPIDIV          :: 6
LUA_OPBAND          :: 7
LUA_OPBOR           :: 8
LUA_OPBXOR          :: 9
LUA_OPSHL           :: 10
LUA_OPSHR           :: 11
LUA_OPUNM           :: 12
LUA_OPBNOT          :: 13
LUA_OPEQ            :: 0
LUA_OPLT            :: 1
LUA_OPLE            :: 2
LUA_GCSTOP          :: 0
LUA_GCRESTART       :: 1
LUA_GCCOLLECT       :: 2
LUA_GCCOUNT         :: 3
LUA_GCCOUNTB        :: 4
LUA_GCSTEP          :: 5
LUA_GCISRUNNING     :: 6
LUA_GCGEN           :: 7
LUA_GCINC           :: 8
LUA_GCPARAM         :: 9
LUA_GCPMINORMUL     :: 0
LUA_GCPMAJORMINOR   :: 1
LUA_GCPMINORMAJOR   :: 2
LUA_GCPPAUSE        :: 3
LUA_GCPSTEPMUL      :: 4
LUA_GCPSTEPSIZE     :: 5
LUA_GCPN            :: 6
LUA_N2SBUFFSZ       :: 64
LUA_HOOKCALL        :: 0
LUA_HOOKRET         :: 1
LUA_HOOKLINE        :: 2
LUA_HOOKCOUNT       :: 3
LUA_HOOKTAILCALL    :: 4

// Event masks: which hooks lua_sethook sets, one bit per LUA_HOOK* event
LUA_MASKCALL  :: 1 << LUA_HOOKCALL
LUA_MASKRET   :: 1 << LUA_HOOKRET
LUA_MASKLINE  :: 1 << LUA_HOOKLINE
LUA_MASKCOUNT :: 1 << LUA_HOOKCOUNT

/**
 * Yields the running coroutine with its top nresults values, with no continuation (lua_yield): lua_yieldk's.
 *
 * @return Always an error: LUA_YIELD's raise, which lua_resume catches, or the error raised when L can't yield.
 */
lua_yield :: fn(L : ptr[mut lua_State], nresults : i32) -> Result[i32, Thrown] {
    return lua_yieldk(L, nresults, 0, null)
}

/*
 * lua.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUA_COPYRIGHT LUA_RELEASE "  Copyright (C) 1994-2026 Lua.org, PUC-Rio"
 * #define LUA_AUTHORS "R. Ierusalimschy, L. H. de Figueiredo, W. Celes"
 * #define LUA_VERSION_NUM (LUA_VERSION_MAJOR_N * 100 + LUA_VERSION_MINOR_N)
 * #define LUA_VERSION_RELEASE_NUM (LUA_VERSION_NUM * 100 + LUA_VERSION_RELEASE_N)
 * #define LUA_REGISTRYINDEX (-(INT_MAX/2 + 1000))
 * #define lua_upvalueindex(i) (LUA_REGISTRYINDEX - (i))
 * #define lua_call(L,n,r) lua_callk(L, (n), (r), 0, NULL)
 * #define lua_pcall(L,n,r,f) lua_pcallk(L, (n), (r), (f), 0, NULL)
 * #define lua_getextraspace(L) ((void *)((char *)(L) - LUA_EXTRASPACE))
 * #define lua_tonumber(L,i) lua_tonumberx(L,(i),NULL)
 * #define lua_tointeger(L,i) lua_tointegerx(L,(i),NULL)
 * #define lua_pop(L,n) lua_settop(L, -(n)-1)
 * #define lua_newtable(L) lua_createtable(L, 0, 0)
 * #define lua_register(L,n,f) (lua_pushcfunction(L, (f)), lua_setglobal(L, (n)))
 * #define lua_pushcfunction(L,f) lua_pushcclosure(L, (f), 0)
 * #define lua_isfunction(L,n) (lua_type(L, (n)) == LUA_TFUNCTION)
 * #define lua_istable(L,n) (lua_type(L, (n)) == LUA_TTABLE)
 * #define lua_islightuserdata(L,n) (lua_type(L, (n)) == LUA_TLIGHTUSERDATA)
 * #define lua_isnil(L,n) (lua_type(L, (n)) == LUA_TNIL)
 * #define lua_isboolean(L,n) (lua_type(L, (n)) == LUA_TBOOLEAN)
 * #define lua_isthread(L,n) (lua_type(L, (n)) == LUA_TTHREAD)
 * #define lua_isnone(L,n) (lua_type(L, (n)) == LUA_TNONE)
 * #define lua_isnoneornil(L, n) (lua_type(L, (n)) <= 0)
 * #define lua_pushliteral(L, s) lua_pushstring(L, "" s)
 * #define lua_pushglobaltable(L) \
 * 	((void)lua_rawgeti(L, LUA_REGISTRYINDEX, LUA_RIDX_GLOBALS))
 * #define lua_tostring(L,i) lua_tolstring(L, (i), NULL)
 * #define lua_insert(L,idx) lua_rotate(L, (idx), 1)
 * #define lua_remove(L,idx) (lua_rotate(L, (idx), -1), lua_pop(L, 1))
 * #define lua_replace(L,idx) (lua_copy(L, -1, (idx)), lua_pop(L, 1))
 * #define lua_newuserdata(L,s) lua_newuserdatauv(L,s,1)
 * #define lua_getuservalue(L,idx) lua_getiuservalue(L,idx,1)
 * #define lua_setuservalue(L,idx) lua_setiuservalue(L,idx,1)
 * #define lua_resetthread(L) lua_closethread(L,NULL)
 * #define LUAI_TOSTRAUX(x) #x
 * #define LUAI_TOSTR(x) LUAI_TOSTRAUX(x)
 * #define LUA_VERSION_MAJOR LUAI_TOSTR(LUA_VERSION_MAJOR_N)
 * #define LUA_VERSION_MINOR LUAI_TOSTR(LUA_VERSION_MINOR_N)
 * #define LUA_VERSION_RELEASE LUAI_TOSTR(LUA_VERSION_RELEASE_N)
 * #define LUA_VERSION "Lua " LUA_VERSION_MAJOR "." LUA_VERSION_MINOR
 * #define LUA_RELEASE LUA_VERSION "." LUA_VERSION_RELEASE
 */

/*
 * lapi.h's lua_lock and lua_unlock are empty (plan 2.1: a state belongs to one thread at a time), so their calls
 * are left out.
 */

/**
 * Upstream's check of an API call's arguments: when LUAI_ASSERT is on, ends the program saying msg if e is false.
 *
 * @param location Where it's checked; the caller's location by default.
 */
api_check :: fn(L : ptr[lua_State], e : bool, msg : string, location := #caller_location) {
    if LUAI_ASSERT && !e {
        abort_state(msg, location)
    }
}

/**
 * After a call that left its results on the stack: when it wanted all of them (nres LUA_MULTRET), raises the current
 * frame's top to L's top, so the results are inside the frame (adjustresults).
 */
adjustresults :: fn(L : ptr[mut lua_State], nres : i32) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    if nres <= LUA_MULTRET && ci.top.p < L.top.p {
        ci.top.p = L.top.p
    }
}

/** Checks that the current frame holds more than n values (api_checknelems): n of them and the function. */
api_checknelems :: fn(L : ptr[mut lua_State], n : i32, location := #caller_location) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    api_check(L, cast[i64](n) < cast[i64](L.top.p) - cast[i64](ci.func.p), "not enough elements in the stack", location)
}

/**
 * Checks that n values can be popped from the current frame (api_checkpop): it holds more than n, and no
 * to-be-closed slot is among the top n.
 */
api_checkpop :: fn(L : ptr[mut lua_State], n : i32, location := #caller_location) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    api_check(
        L,
        cast[i64](n) < cast[i64](L.top.p) - cast[i64](ci.func.p)
            && cast[i64](L.tbclist.p) < cast[i64](L.top.p) - cast[i64](n),
        "not enough free elements in the stack",
        location
    )
}

/** Pushes the slot at L's top, which the caller has set, checking it's within the current call's frame. */
api_incr_top :: fn(L : ptr[mut lua_State]) {
    L.top.p += 1
    api_check(L, L.top.p <= bit_cast[ptr[mut CallInfo]](L.ci).top.p, "stack overflow")
}

/*
 * Upstream's lua_ident, to port as a constant (README, Writing the Code):
 *
 * const char lua_ident[] =
 *   "$LuaVersion: " LUA_COPYRIGHT " $"
 *   "$LuaAuthors: " LUA_AUTHORS " $";
 */

/*
 ** Convert an acceptable index to a pointer to its respective value.
 ** Non-valid indices return the special nil value 'G(L)->nilvalue'.
 */
index2value :: fn(L : ptr[mut lua_State], idx : i32) -> ptr[mut TValue] {
    not_ported("lapi.c's index2value isn't ported")
}

/*
 ** Convert a valid actual index (not a pseudo-index) to its address.
 */
index2stack :: fn(L : ptr[mut lua_State], idx : i32) -> StkId {
    not_ported("lapi.c's index2stack isn't ported")
}

lua_checkstack :: fn(L : ptr[mut lua_State], n : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_checkstack isn't ported")
}

lua_xmove :: fn(from : ptr[mut lua_State], to : ptr[mut lua_State], n : i32) {
    not_ported("lapi.c's lua_xmove isn't ported")
}

lua_atpanic :: fn(L : ptr[mut lua_State], panicf : lua_CFunction) -> lua_CFunction {
    not_ported("lapi.c's lua_atpanic isn't ported")
}

lua_version :: fn(L : ptr[mut lua_State]) -> lua_Number {
    not_ported("lapi.c's lua_version isn't ported")
}

/*
 ** convert an acceptable stack index into an absolute index
 */
lua_absindex :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_absindex isn't ported")
}

lua_gettop :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("lapi.c's lua_gettop isn't ported")
}

lua_settop :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_settop isn't ported")
}

lua_closeslot :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_closeslot isn't ported")
}

/*
 ** Reverse the stack segment from 'from' to 'to'
 ** (auxiliary to 'lua_rotate')
 ** Note that we move(copy) only the value inside the stack.
 ** (We do not move additional fields that may exist.)
 */
reverse :: fn(L : ptr[mut lua_State], from : StkId, to : StkId) {
    not_ported("lapi.c's reverse isn't ported")
}

/*
 ** Let x = AB, where A is a prefix of length 'n'. Then,
 ** rotate x n == BA. But BA == (A^r . B^r)^r.
 */
lua_rotate :: fn(L : ptr[mut lua_State], idx : i32, n : i32) {
    not_ported("lapi.c's lua_rotate isn't ported")
}

lua_copy :: fn(L : ptr[mut lua_State], fromidx : i32, toidx : i32) {
    not_ported("lapi.c's lua_copy isn't ported")
}

lua_pushvalue :: fn(L : ptr[mut lua_State], idx : i32) {
    not_ported("lapi.c's lua_pushvalue isn't ported")
}

lua_type :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_type isn't ported")
}

lua_typename :: fn(L : ptr[mut lua_State], t : i32) -> string {
    not_ported("lapi.c's lua_typename isn't ported")
}

lua_iscfunction :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_iscfunction isn't ported")
}

lua_isinteger :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_isinteger isn't ported")
}

lua_isnumber :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_isnumber isn't ported")
}

lua_isstring :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_isstring isn't ported")
}

lua_isuserdata :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_isuserdata isn't ported")
}

lua_rawequal :: fn(L : ptr[mut lua_State], index1 : i32, index2 : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_rawequal isn't ported")
}

lua_arith :: fn(L : ptr[mut lua_State], op : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_arith isn't ported")
}

lua_compare :: fn(L : ptr[mut lua_State], index1 : i32, index2 : i32, op : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_compare isn't ported")
}

lua_numbertocstring :: fn(L : ptr[mut lua_State], idx : i32, buff : mut u8[]) -> u32 {
    not_ported("lapi.c's lua_numbertocstring isn't ported")
}

lua_stringtonumber :: fn(L : ptr[mut lua_State], s : string) -> usize {
    not_ported("lapi.c's lua_stringtonumber isn't ported")
}

lua_tonumberx :: fn(L : ptr[mut lua_State], idx : i32, pisnum : ptr[mut i32]) -> lua_Number {
    not_ported("lapi.c's lua_tonumberx isn't ported")
}

lua_tointegerx :: fn(L : ptr[mut lua_State], idx : i32, pisnum : ptr[mut i32]) -> lua_Integer {
    not_ported("lapi.c's lua_tointegerx isn't ported")
}

lua_toboolean :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_toboolean isn't ported")
}

lua_tolstring :: fn(L : ptr[mut lua_State], idx : i32, len : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lapi.c's lua_tolstring isn't ported")
}

lua_rawlen :: fn(L : ptr[mut lua_State], idx : i32) -> lua_Unsigned {
    not_ported("lapi.c's lua_rawlen isn't ported")
}

lua_tocfunction :: fn(L : ptr[mut lua_State], idx : i32) -> lua_CFunction {
    not_ported("lapi.c's lua_tocfunction isn't ported")
}

touserdata :: fn(o : ptr[TValue]) -> rawptr {
    not_ported("lapi.c's touserdata isn't ported")
}

lua_touserdata :: fn(L : ptr[mut lua_State], idx : i32) -> rawptr {
    not_ported("lapi.c's lua_touserdata isn't ported")
}

lua_tothread :: fn(L : ptr[mut lua_State], idx : i32) -> ptr[mut lua_State] {
    not_ported("lapi.c's lua_tothread isn't ported")
}

/*
 ** Returns a pointer to the internal representation of an object.
 ** Note that ISO C does not allow the conversion of a pointer to
 ** function to a 'void*', so the conversion here goes through
 ** a 'size_t'. (As the returned pointer is only informative, this
 ** conversion should not be a problem.)
 */
lua_topointer :: fn(L : ptr[mut lua_State], idx : i32) -> rawptr {
    not_ported("lapi.c's lua_topointer isn't ported")
}

lua_pushnil :: fn(L : ptr[mut lua_State]) {
    not_ported("lapi.c's lua_pushnil isn't ported")
}

lua_pushnumber :: fn(L : ptr[mut lua_State], n : lua_Number) {
    not_ported("lapi.c's lua_pushnumber isn't ported")
}

lua_pushinteger :: fn(L : ptr[mut lua_State], n : lua_Integer) {
    not_ported("lapi.c's lua_pushinteger isn't ported")
}

/*
 ** Pushes on the stack a string with given length. Avoid using 's' when
 ** 'len' == 0 (as 's' can be NULL in that case), due to later use of
 ** 'memcmp' and 'memcpy'.
 */
lua_pushlstring :: fn(L : ptr[mut lua_State], s : string, len : usize) -> Result[string, Thrown] {
    not_ported("lapi.c's lua_pushlstring isn't ported")
}

lua_pushexternalstring :: fn(
    L : ptr[mut lua_State],
    s : string,
    len : usize,
    falloc : lua_Alloc,
    ud : rawptr
) -> Result[string, Thrown] {
    not_ported("lapi.c's lua_pushexternalstring isn't ported")
}

lua_pushstring :: fn(L : ptr[mut lua_State], s : string) -> Result[string, Thrown] {
    not_ported("lapi.c's lua_pushstring isn't ported")
}

lua_pushvfstring :: fn(L : ptr[mut lua_State], fmt : string, argp : any[]) -> Result[string, Thrown] {
    not_ported("lapi.c's lua_pushvfstring isn't ported")
}

lua_pushfstring :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Result[string, Thrown] {
    not_ported("lapi.c's lua_pushfstring isn't ported")
}

lua_pushcclosure :: fn(L : ptr[mut lua_State], fn_ : lua_CFunction, n : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_pushcclosure isn't ported")
}

lua_pushboolean :: fn(L : ptr[mut lua_State], b : i32) {
    not_ported("lapi.c's lua_pushboolean isn't ported")
}

lua_pushlightuserdata :: fn(L : ptr[mut lua_State], p : rawptr) {
    not_ported("lapi.c's lua_pushlightuserdata isn't ported")
}

lua_pushthread :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("lapi.c's lua_pushthread isn't ported")
}

auxgetstr :: fn(L : ptr[mut lua_State], t : ptr[TValue], k : string) -> Result[i32, Thrown] {
    not_ported("lapi.c's auxgetstr isn't ported")
}

/*
 ** The following function assumes that the registry cannot be a weak
 ** table; so, an emergency collection while using the global table
 ** cannot collect it.
 */
getGlobalTable :: fn(L : ptr[mut lua_State], gt : ptr[mut TValue]) {
    not_ported("lapi.c's getGlobalTable isn't ported")
}

lua_getglobal :: fn(L : ptr[mut lua_State], name : string) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_getglobal isn't ported")
}

lua_gettable :: fn(L : ptr[mut lua_State], idx : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_gettable isn't ported")
}

lua_getfield :: fn(L : ptr[mut lua_State], idx : i32, k : string) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_getfield isn't ported")
}

lua_geti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_geti isn't ported")
}

finishrawget :: fn(L : ptr[mut lua_State], tag : lu_byte) -> i32 {
    not_ported("lapi.c's finishrawget isn't ported")
}

gettable :: fn(L : ptr[mut lua_State], idx : i32) -> ptr[mut Table] {
    not_ported("lapi.c's gettable isn't ported")
}

lua_rawget :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    not_ported("lapi.c's lua_rawget isn't ported")
}

lua_rawgeti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> i32 {
    not_ported("lapi.c's lua_rawgeti isn't ported")
}

lua_rawgetp :: fn(L : ptr[mut lua_State], idx : i32, p : rawptr) -> i32 {
    not_ported("lapi.c's lua_rawgetp isn't ported")
}

lua_createtable :: fn(L : ptr[mut lua_State], narray : i32, nrec : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_createtable isn't ported")
}

lua_getmetatable :: fn(L : ptr[mut lua_State], objindex : i32) -> i32 {
    not_ported("lapi.c's lua_getmetatable isn't ported")
}

lua_getiuservalue :: fn(L : ptr[mut lua_State], idx : i32, n : i32) -> i32 {
    not_ported("lapi.c's lua_getiuservalue isn't ported")
}

/*
 ** t[k] = value at the top of the stack (where 'k' is a string)
 */
auxsetstr :: fn(L : ptr[mut lua_State], t : ptr[TValue], k : string) -> Result[void, Thrown] {
    not_ported("lapi.c's auxsetstr isn't ported")
}

lua_setglobal :: fn(L : ptr[mut lua_State], name : string) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_setglobal isn't ported")
}

lua_settable :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_settable isn't ported")
}

lua_setfield :: fn(L : ptr[mut lua_State], idx : i32, k : string) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_setfield isn't ported")
}

lua_seti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_seti isn't ported")
}

aux_rawset :: fn(L : ptr[mut lua_State], idx : i32, key : ptr[mut TValue], n : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's aux_rawset isn't ported")
}

lua_rawset :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_rawset isn't ported")
}

lua_rawsetp :: fn(L : ptr[mut lua_State], idx : i32, p : rawptr) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_rawsetp isn't ported")
}

lua_rawseti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_rawseti isn't ported")
}

lua_setmetatable :: fn(L : ptr[mut lua_State], objindex : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_setmetatable isn't ported")
}

lua_setiuservalue :: fn(L : ptr[mut lua_State], idx : i32, n : i32) -> i32 {
    not_ported("lapi.c's lua_setiuservalue isn't ported")
}

lua_callk :: fn(
    L : ptr[mut lua_State],
    nargs : i32,
    nresults : i32,
    ctx : lua_KContext,
    k : lua_KFunction
) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_callk isn't ported")
}

// Upstream: a Pfunc; its type is that function type's
f_call :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("lapi.c's f_call isn't ported")
}

lua_pcallk :: fn(
    L : ptr[mut lua_State],
    nargs : i32,
    nresults : i32,
    errfunc : i32,
    ctx : lua_KContext,
    k : lua_KFunction
) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_pcallk isn't ported")
}

lua_load :: fn(
    L : ptr[mut lua_State],
    reader : lua_Reader,
    data : rawptr,
    chunkname : string,
    mode : string
) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_load isn't ported")
}

/*
 ** Dump a Lua function, calling 'writer' to write its parts. Ensure
 ** the stack returns with its original size.
 */
lua_dump :: fn(L : ptr[mut lua_State], writer : lua_Writer, data : rawptr, strip : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_dump isn't ported")
}

lua_status :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("lapi.c's lua_status isn't ported")
}

/*
 ** Garbage-collection function
 */
lua_gc :: fn(L : ptr[mut lua_State], what : i32, args : any...) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_gc isn't ported")
}

lua_error :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_error isn't ported")
}

lua_next :: fn(L : ptr[mut lua_State], idx : i32) -> Result[i32, Thrown] {
    not_ported("lapi.c's lua_next isn't ported")
}

lua_toclose :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_toclose isn't ported")
}

lua_concat :: fn(L : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_concat isn't ported")
}

lua_len :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    not_ported("lapi.c's lua_len isn't ported")
}

lua_getallocf :: fn(L : ptr[mut lua_State], ud : ptr[mut rawptr]) -> lua_Alloc {
    not_ported("lapi.c's lua_getallocf isn't ported")
}

lua_setallocf :: fn(L : ptr[mut lua_State], f : lua_Alloc, ud : rawptr) {
    not_ported("lapi.c's lua_setallocf isn't ported")
}

/**
 * Sets where print, warnings and error reports are written (Upstream: none; they go to stdout and stderr), with ud
 * passed to f on every call; null f drops them, as a new state does.
 */
lua_setwritef :: fn(L : ptr[mut lua_State], f : lua_WriteFunction?, ud #escaping : rawptr) {
    g := G(L)
    g.writef = f
    g.ud_write = ud
}

lua_setwarnf :: fn(L : ptr[mut lua_State], f : lua_WarnFunction, ud : rawptr) {
    not_ported("lapi.c's lua_setwarnf isn't ported")
}

lua_warning :: fn(L : ptr[mut lua_State], msg : string, tocont : i32) {
    not_ported("lapi.c's lua_warning isn't ported")
}

lua_newuserdatauv :: fn(L : ptr[mut lua_State], size : usize, nuvalue : i32) -> Result[rawptr, Thrown] {
    not_ported("lapi.c's lua_newuserdatauv isn't ported")
}

aux_upvalue :: fn(
    fi : ptr[mut TValue],
    n : i32,
    val : ptr[mut ptr[mut TValue]],
    owner : ptr[mut ptr[mut GCObject]]
) -> string {
    not_ported("lapi.c's aux_upvalue isn't ported")
}

lua_getupvalue :: fn(L : ptr[mut lua_State], funcindex : i32, n : i32) -> string {
    not_ported("lapi.c's lua_getupvalue isn't ported")
}

lua_setupvalue :: fn(L : ptr[mut lua_State], funcindex : i32, n : i32) -> string {
    not_ported("lapi.c's lua_setupvalue isn't ported")
}

getupvalref :: fn(
    L : ptr[mut lua_State],
    fidx : i32,
    n : i32,
    pf : ptr[mut ptr[mut LClosure]]
) -> ptr[mut ptr[mut UpVal]] {
    not_ported("lapi.c's getupvalref isn't ported")
}

lua_upvalueid :: fn(L : ptr[mut lua_State], fidx : i32, n : i32) -> rawptr {
    not_ported("lapi.c's lua_upvalueid isn't ported")
}

lua_upvaluejoin :: fn(L : ptr[mut lua_State], fidx1 : i32, n1 : i32, fidx2 : i32, n2 : i32) {
    not_ported("lapi.c's lua_upvaluejoin isn't ported")
}
