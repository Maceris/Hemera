package lua

/*
 * lauxlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Auxiliary functions for building Lua libraries
 */

/** Whether all of lauxlib.c is ported. */
LAUXLIB_PORTED :: false

luaL_Reg :: struct {
    name : string,
    func : lua_CFunction,
}

luaL_Buffer_init :: struct #union {
    u : f64,
    s : rawptr,
    l : i64,
    b : u8[1024],
}

luaL_Buffer :: struct {
    b    : mut u8[],
    size : usize,
    n    : usize,
    L    : ptr[mut lua_State]?,
    init : luaL_Buffer_init,
}

luaL_Stream :: struct {
    f : ptr[mut u8]?,
    closef : lua_CFunction,
}

UBox :: struct {
    box : rawptr,
    bsize : usize,
}

LoadF :: struct {
    n : u32,
    f : ptr[mut u8]?,
    buff : u8[512],
}

LoadS :: struct {
    s : string,
    size : usize,
}

// lauxlib.h's constants
LUA_NOREF :: -2
LUA_REFNIL :: -1

/*
 * lauxlib.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUA_GNAME "_G"
 * #define LUA_ERRFILE (LUA_ERRERR+1)
 * #define LUA_LOADED_TABLE "_LOADED"
 * #define LUA_PRELOAD_TABLE "_PRELOAD"
 * #define LUAL_NUMSIZES (sizeof(lua_Integer)*16 + sizeof(lua_Number))
 * #define luaL_checkversion(L) \
 * 	  luaL_checkversion_(L, LUA_VERSION_NUM, LUAL_NUMSIZES)
 * #define luaL_loadfile(L,f) luaL_loadfilex(L,f,NULL)
 * #define luaL_newlibtable(L,l) \
 *   lua_createtable(L, 0, sizeof(l)/sizeof((l)[0]) - 1)
 * #define luaL_newlib(L,l) \
 *   (luaL_checkversion(L), luaL_newlibtable(L,l), luaL_setfuncs(L,l,0))
 * #define luaL_argcheck(L, cond,arg,extramsg) \
 * 	((void)(luai_likely(cond) || luaL_argerror(L, (arg), (extramsg))))
 * #define luaL_argexpected(L,cond,arg,tname) \
 * 	((void)(luai_likely(cond) || luaL_typeerror(L, (arg), (tname))))
 * #define luaL_checkstring(L,n) (luaL_checklstring(L, (n), NULL))
 * #define luaL_optstring(L,n,d) (luaL_optlstring(L, (n), (d), NULL))
 * #define luaL_typename(L,i) lua_typename(L, lua_type(L,(i)))
 * #define luaL_dofile(L, fn) \
 * 	(luaL_loadfile(L, fn) || lua_pcall(L, 0, LUA_MULTRET, 0))
 * #define luaL_dostring(L, s) \
 * 	(luaL_loadstring(L, s) || lua_pcall(L, 0, LUA_MULTRET, 0))
 * #define luaL_getmetatable(L,n) (lua_getfield(L, LUA_REGISTRYINDEX, (n)))
 * #define luaL_opt(L,f,n,d) (lua_isnoneornil(L,(n)) ? (d) : f(L,(n)))
 * #define luaL_loadbuffer(L,s,sz,n) luaL_loadbufferx(L,s,sz,n,NULL)
 * #define luaL_intop(op,v1,v2) \
 * 	((lua_Integer)((lua_Unsigned)(v1) op (lua_Unsigned)(v2)))
 * #define luaL_pushfail(L) lua_pushboolean(L, 0)  (defined more than once, under #if)
 * #define luaL_bufflen(bf) ((bf)->n)
 * #define luaL_buffaddr(bf) ((bf)->b)
 * #define luaL_addchar(B,c) \
 *   ((void)((B)->n < (B)->size || luaL_prepbuffsize((B), 1)), \
 *    ((B)->b[(B)->n++] = (c)))
 * #define luaL_addsize(B,s) ((B)->n += (s))
 * #define luaL_buffsub(B,s) ((B)->n -= (s))
 * #define luaL_prepbuffer(B) luaL_prepbuffsize(B, LUAL_BUFFERSIZE)
 * #define LUA_FILEHANDLE "FILE*"
 * #define luaL_checkunsigned(L,a) ((lua_Unsigned)luaL_checkinteger(L,a))
 * #define luaL_optunsigned(L,a,d) \
 * 	((lua_Unsigned)luaL_optinteger(L,a,(lua_Integer)(d)))
 * #define luaL_checkint(L,n) ((int)luaL_checkinteger(L, (n)))
 * #define luaL_optint(L,n,d) ((int)luaL_optinteger(L, (n), (d)))
 * #define luaL_checklong(L,n) ((long)luaL_checkinteger(L, (n)))
 * #define luaL_optlong(L,n,d) ((long)luaL_optinteger(L, (n), (d)))
 */

/*
 * Upstream's boxmt, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg boxmt[] = {  / * box metamethods * /
 *   {"__gc", boxgc},
 *   {"__close", boxgc},
 *   {NULL, NULL}
 * };
 */

/*
 ** Search for 'objidx' in table at index -1. ('objidx' must be an
 ** absolute index.) Return 1 + string at top if it found a good name.
 */
findfield :: fn(L : ptr[mut lua_State], objidx : i32, level : i32) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's findfield isn't ported")
}

/*
 ** Search for a name for a function in all loaded modules
 */
pushglobalfuncname :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's pushglobalfuncname isn't ported")
}

pushfuncname :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    not_ported("lauxlib.c's pushfuncname isn't ported")
}

lastlevel :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("lauxlib.c's lastlevel isn't ported")
}

luaL_traceback :: fn(
    L : ptr[mut lua_State],
    L1 : ptr[mut lua_State],
    msg : string,
    level : i32
) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_traceback isn't ported")
}

luaL_argerror :: fn(L : ptr[mut lua_State], arg : i32, extramsg : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_argerror isn't ported")
}

luaL_typeerror :: fn(L : ptr[mut lua_State], arg : i32, tname : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_typeerror isn't ported")
}

tag_error :: fn(L : ptr[mut lua_State], arg : i32, tag : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's tag_error isn't ported")
}

/*
 ** The use of 'lua_pushfstring' ensures this function does not
 ** need reserved stack space when called.
 */
luaL_where :: fn(L : ptr[mut lua_State], level : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_where isn't ported")
}

/*
 ** Again, the use of 'lua_pushvfstring' ensures this function does
 ** not need reserved stack space when called. (At worst, it generates
 ** a memory error instead of the given message.)
 */
luaL_error :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_error isn't ported")
}

luaL_fileresult :: fn(L : ptr[mut lua_State], stat : i32, fname : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_fileresult isn't ported")
}

luaL_execresult :: fn(L : ptr[mut lua_State], stat : i32) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_execresult isn't ported")
}

luaL_newmetatable :: fn(L : ptr[mut lua_State], tname : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_newmetatable isn't ported")
}

luaL_setmetatable :: fn(L : ptr[mut lua_State], tname : string) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_setmetatable isn't ported")
}

luaL_testudata :: fn(L : ptr[mut lua_State], ud : i32, tname : string) -> Result[rawptr, Thrown] {
    not_ported("lauxlib.c's luaL_testudata isn't ported")
}

luaL_checkudata :: fn(L : ptr[mut lua_State], ud : i32, tname : string) -> Result[rawptr, Thrown] {
    not_ported("lauxlib.c's luaL_checkudata isn't ported")
}

luaL_checkoption :: fn(L : ptr[mut lua_State], arg : i32, def : string, lst : ptr[mut u8[]]) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_checkoption isn't ported")
}

/*
 ** Ensures the stack has at least 'space' extra slots, raising an error
 ** if it cannot fulfill the request. (The error handling needs a few
 ** extra slots to format the error message. In case of an error without
 ** this extra space, Lua will generate the same 'stack overflow' error,
 ** but without 'msg'.)
 */
luaL_checkstack :: fn(L : ptr[mut lua_State], space : i32, msg : string) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_checkstack isn't ported")
}

luaL_checktype :: fn(L : ptr[mut lua_State], arg : i32, t : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_checktype isn't ported")
}

luaL_checkany :: fn(L : ptr[mut lua_State], arg : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_checkany isn't ported")
}

luaL_checklstring :: fn(L : ptr[mut lua_State], arg : i32, len : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lauxlib.c's luaL_checklstring isn't ported")
}

luaL_optlstring :: fn(L : ptr[mut lua_State], arg : i32, def : string, len : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lauxlib.c's luaL_optlstring isn't ported")
}

luaL_checknumber :: fn(L : ptr[mut lua_State], arg : i32) -> Result[lua_Number, Thrown] {
    not_ported("lauxlib.c's luaL_checknumber isn't ported")
}

luaL_optnumber :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Number) -> Result[lua_Number, Thrown] {
    not_ported("lauxlib.c's luaL_optnumber isn't ported")
}

interror :: fn(L : ptr[mut lua_State], arg : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's interror isn't ported")
}

luaL_checkinteger :: fn(L : ptr[mut lua_State], arg : i32) -> Result[lua_Integer, Thrown] {
    not_ported("lauxlib.c's luaL_checkinteger isn't ported")
}

luaL_optinteger :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Integer) -> Result[lua_Integer, Thrown] {
    not_ported("lauxlib.c's luaL_optinteger isn't ported")
}

/*
 * Resize the buffer used by a box. Optimize for the common case of
 ** resizing to the old size. (For instance, __gc will resize the box
 ** to 0 even after it was closed. 'pushresult' may also resize it to a
 ** final size that is equal to the one set when the buffer was created.)
 */
resizebox :: fn(L : ptr[mut lua_State], idx : i32, newsize : usize) -> Result[rawptr, Thrown] {
    not_ported("lauxlib.c's resizebox isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
boxgc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's boxgc isn't ported")
}

/*
 ** Get/create metatable (MT) for boxes
 */
getBoxMT :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lauxlib.c's getBoxMT isn't ported")
}

newbox :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lauxlib.c's newbox isn't ported")
}

/*
 ** Compute new size for buffer 'B', enough to accommodate extra 'sz'
 ** bytes plus one for a terminating zero.
 */
newbuffsize :: fn(B : ptr[mut luaL_Buffer], sz : usize) -> Result[usize, Thrown] {
    not_ported("lauxlib.c's newbuffsize isn't ported")
}

/*
 ** Returns a pointer to a free area with at least 'sz' bytes in buffer
 ** 'B'. 'boxidx' is the relative position in the stack where is the
 ** buffer's box or its placeholder.
 */
prepbuffsize :: fn(B : ptr[mut luaL_Buffer], sz : usize, boxidx : i32) -> Result[mut u8[], Thrown] {
    not_ported("lauxlib.c's prepbuffsize isn't ported")
}

/*
 ** returns a pointer to a free area with at least 'sz' bytes
 */
luaL_prepbuffsize :: fn(B : ptr[mut luaL_Buffer], sz : usize) -> Result[mut u8[], Thrown] {
    not_ported("lauxlib.c's luaL_prepbuffsize isn't ported")
}

luaL_addlstring :: fn(B : ptr[mut luaL_Buffer], s : string, l : usize) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_addlstring isn't ported")
}

luaL_addstring :: fn(B : ptr[mut luaL_Buffer], s : string) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_addstring isn't ported")
}

luaL_pushresult :: fn(B : ptr[mut luaL_Buffer]) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_pushresult isn't ported")
}

luaL_pushresultsize :: fn(B : ptr[mut luaL_Buffer], sz : usize) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_pushresultsize isn't ported")
}

/*
 ** 'luaL_addvalue' is the only function in the Buffer system where the
 ** box (if existent) is not on the top of the stack. So, instead of
 ** calling 'luaL_addlstring', it replicates the code using -2 as the
 ** last argument to 'prepbuffsize', signaling that the box is (or will
 ** be) below the string being added to the buffer. (Box creation can
 ** trigger an emergency GC, so we should not remove the string from the
 ** stack before we have the space guaranteed.)
 */
luaL_addvalue :: fn(B : ptr[mut luaL_Buffer]) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_addvalue isn't ported")
}

luaL_buffinit :: fn(L : ptr[mut lua_State], B : ptr[mut luaL_Buffer]) {
    not_ported("lauxlib.c's luaL_buffinit isn't ported")
}

luaL_buffinitsize :: fn(L : ptr[mut lua_State], B : ptr[mut luaL_Buffer], sz : usize) -> Result[mut u8[], Thrown] {
    not_ported("lauxlib.c's luaL_buffinitsize isn't ported")
}

/*
 ** The previously freed references form a linked list: t[1] is the index
 ** of a first free index, t[t[1]] is the index of the second element,
 ** etc. A zero signals the end of the list.
 */
luaL_ref :: fn(L : ptr[mut lua_State], t : i32) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_ref isn't ported")
}

luaL_unref :: fn(L : ptr[mut lua_State], t : i32, ref : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_unref isn't ported")
}

// Upstream: a lua_Reader; its type is that function type's
getF :: fn(L : ptr[mut lua_State], ud : rawptr, size : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lauxlib.c's getF isn't ported")
}

errfile :: fn(L : ptr[mut lua_State], what : string, fnameindex : i32) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's errfile isn't ported")
}

/*
 ** Skip an optional BOM at the start of a stream. If there is an
 ** incomplete BOM (the first character is correct but the rest is
 ** not), returns the first character anyway to force an error
 ** (as no chunk can start with 0xEF).
 */
skipBOM :: fn(f : ptr[mut u8]) -> i32 {
    not_ported("lauxlib.c's skipBOM isn't ported")
}

/*
 ** reads the first character of file 'f' and skips an optional BOM mark
 ** in its beginning plus its first line if it starts with '#'. Returns
 ** true if it skipped the first line.  In any case, '*cp' has the
 ** first "valid" character of the file (after the optional BOM and
 ** a first-line comment).
 */
skipcomment :: fn(f : ptr[mut u8], cp : ptr[mut i32]) -> i32 {
    not_ported("lauxlib.c's skipcomment isn't ported")
}

luaL_loadfilex :: fn(L : ptr[mut lua_State], filename : string, mode : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_loadfilex isn't ported")
}

// Upstream: a lua_Reader; its type is that function type's
getS :: fn(L : ptr[mut lua_State], ud : rawptr, size : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lauxlib.c's getS isn't ported")
}

luaL_loadbufferx :: fn(
    L : ptr[mut lua_State],
    buff : string,
    size : usize,
    name : string,
    mode : string
) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_loadbufferx isn't ported")
}

luaL_loadstring :: fn(L : ptr[mut lua_State], s : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_loadstring isn't ported")
}

luaL_getmetafield :: fn(L : ptr[mut lua_State], obj : i32, event : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_getmetafield isn't ported")
}

luaL_callmeta :: fn(L : ptr[mut lua_State], obj : i32, event : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_callmeta isn't ported")
}

luaL_len :: fn(L : ptr[mut lua_State], idx : i32) -> Result[lua_Integer, Thrown] {
    not_ported("lauxlib.c's luaL_len isn't ported")
}

luaL_tolstring :: fn(L : ptr[mut lua_State], idx : i32, len : ptr[mut usize]) -> Result[string, Thrown] {
    not_ported("lauxlib.c's luaL_tolstring isn't ported")
}

/*
 ** set functions from list 'l' into table at top - 'nup'; each
 ** function gets the 'nup' elements at the top as upvalues.
 ** Returns with only the table at the stack.
 */
luaL_setfuncs :: fn(L : ptr[mut lua_State], l : ptr[luaL_Reg], nup : i32) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_setfuncs isn't ported")
}

/*
 ** ensure that stack[idx][fname] has a table and push that table
 ** into the stack
 */
luaL_getsubtable :: fn(L : ptr[mut lua_State], idx : i32, fname : string) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's luaL_getsubtable isn't ported")
}

/*
 ** Stripped-down 'require': After checking "loaded" table, calls 'openf'
 ** to open a module, registers the result in 'package.loaded' table and,
 ** if 'glb' is true, also registers the result in the global table.
 ** Leaves resulting module on the top.
 */
luaL_requiref :: fn(
    L : ptr[mut lua_State],
    modname : string,
    openf : lua_CFunction,
    glb : i32
) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_requiref isn't ported")
}

luaL_addgsub :: fn(b : ptr[mut luaL_Buffer], s : string, p : string, r : string) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_addgsub isn't ported")
}

luaL_gsub :: fn(L : ptr[mut lua_State], s : string, p : string, r : string) -> Result[string, Thrown] {
    not_ported("lauxlib.c's luaL_gsub isn't ported")
}

luaL_alloc :: fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr {
    not_ported("lauxlib.c's luaL_alloc isn't ported")
}

/*
 ** Standard panic function just prints an error message. The test
 ** with 'lua_type' avoids possible memory errors in 'lua_tostring'.
 */
// Upstream: a lua_CFunction; its type is that function type's
panic :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lauxlib.c's panic isn't ported")
}

/*
 ** Check whether message is a control message. If so, execute the
 ** control or ignore it if unknown.
 */
checkcontrol :: fn(L : ptr[mut lua_State], message : string, tocont : i32) -> i32 {
    not_ported("lauxlib.c's checkcontrol isn't ported")
}

warnfoff :: fn(ud : rawptr, message : string, tocont : i32) {
    not_ported("lauxlib.c's warnfoff isn't ported")
}

/*
 ** Writes the message and handle 'tocont', finishing the message
 ** if needed and setting the next warn function.
 */
warnfcont :: fn(ud : rawptr, message : string, tocont : i32) {
    not_ported("lauxlib.c's warnfcont isn't ported")
}

warnfon :: fn(ud : rawptr, message : string, tocont : i32) {
    not_ported("lauxlib.c's warnfon isn't ported")
}

luai_makeseed :: fn() -> u32 {
    not_ported("lauxlib.c's luai_makeseed isn't ported")
}

luaL_makeseed :: fn(L : ptr[mut lua_State]) -> u32 {
    not_ported("lauxlib.c's luaL_makeseed isn't ported")
}

/*
 ** Use the name with parentheses so that headers can redefine it
 ** as a macro.
 */
luaL_newstate :: fn() -> Result[ptr[mut lua_State], Thrown] {
    not_ported("lauxlib.c's luaL_newstate isn't ported")
}

luaL_checkversion_ :: fn(L : ptr[mut lua_State], ver : lua_Number, sz : usize) -> Result[void, Thrown] {
    not_ported("lauxlib.c's luaL_checkversion_ isn't ported")
}
