package lua

/*
 * lstring.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * String table (keeps all strings handled by Lua)
 */

/** Whether all of lstring.c is ported. */
LSTRING_PORTED :: false

NewExt :: struct {
    kind : ls_byte,
    s    : string,
    len  : usize,
    ts   : ptr[mut TString]?,
}

// lstring.h's constants
LUAI_MAXSHORTLEN :: 40

/*
 * lstring.h's macros, to port as functions or constants (README, Names):
 *
 * #define MEMERRMSG "not enough memory"
 * #define sizestrshr(l) \
 * 	(offsetof(TString, contents) + ((l) + 1) * sizeof(char))
 * #define luaS_newliteral(L, s) (luaS_newlstr(L, "" s, \
 *                                  (sizeof(s)/sizeof(char))-1))
 * #define isreserved(s) (strisshr(s) && (s)->extra > 0)
 * #define eqshrstr(a,b) check_exp((a)->tt == LUA_VSHRSTR, (a) == (b))
 */

/*
 ** generic equality for strings
 */
luaS_eqstr :: fn(a : ptr[mut TString], b : ptr[mut TString]) -> i32 {
    not_ported("lstring.c's luaS_eqstr isn't ported")
}

luaS_hash :: fn(str : string, l : usize, seed : u32) -> u32 {
    not_ported("lstring.c's luaS_hash isn't ported")
}

luaS_hashlongstr :: fn(ts : ptr[mut TString]) -> u32 {
    not_ported("lstring.c's luaS_hashlongstr isn't ported")
}

tablerehash :: fn(vect : ptr[mut ptr[mut TString]], osize : i32, nsize : i32) {
    not_ported("lstring.c's tablerehash isn't ported")
}

/*
 ** Resize the string table. If allocation fails, keep the current size.
 ** (This can degrade performance, but any non-zero size should work
 ** correctly.)
 */
luaS_resize :: fn(L : ptr[mut lua_State], nsize : i32) -> Result[void, Thrown] {
    not_ported("lstring.c's luaS_resize isn't ported")
}

/*
 ** Clear API string cache. (Entries cannot be empty, so fill them with
 ** a non-collectable string.)
 */
luaS_clearcache :: fn(g : ptr[mut global_State]) {
    not_ported("lstring.c's luaS_clearcache isn't ported")
}

/*
 ** Initialize the string table and the string cache
 */
luaS_init :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstring.c's luaS_init isn't ported")
}

luaS_sizelngstr :: fn(len : usize, kind : i32) -> usize {
    not_ported("lstring.c's luaS_sizelngstr isn't ported")
}

/*
 ** creates a new string object
 */
createstrobj :: fn(
    L : ptr[mut lua_State],
    totalsize : usize,
    tag : lu_byte,
    h : u32
) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's createstrobj isn't ported")
}

luaS_createlngstrobj :: fn(L : ptr[mut lua_State], l : usize) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's luaS_createlngstrobj isn't ported")
}

luaS_remove :: fn(L : ptr[mut lua_State], ts : ptr[mut TString]) {
    not_ported("lstring.c's luaS_remove isn't ported")
}

growstrtab :: fn(L : ptr[mut lua_State], tb : ptr[mut stringtable]) -> Result[void, Thrown] {
    not_ported("lstring.c's growstrtab isn't ported")
}

/*
 ** Checks whether short string exists and reuses it or creates a new one.
 */
internshrstr :: fn(L : ptr[mut lua_State], str : string, l : usize) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's internshrstr isn't ported")
}

/*
 ** new string (with explicit length)
 */
luaS_newlstr :: fn(L : ptr[mut lua_State], str : string, l : usize) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's luaS_newlstr isn't ported")
}

/*
 ** Create or reuse a zero-terminated string, first checking in the
 ** cache (using the string address as a key). The cache can contain
 ** only zero-terminated strings, so it is safe to use 'strcmp' to
 ** check hits.
 */
luaS_new :: fn(L : ptr[mut lua_State], str : string) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's luaS_new isn't ported")
}

luaS_newudata :: fn(L : ptr[mut lua_State], s : usize, nuvalue : u16) -> Result[ptr[mut Udata], Thrown] {
    not_ported("lstring.c's luaS_newudata isn't ported")
}

// Upstream: a Pfunc; its type is that function type's
f_newext :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("lstring.c's f_newext isn't ported")
}

luaS_newextlstr :: fn(
    L : ptr[mut lua_State],
    s : string,
    len : usize,
    falloc : lua_Alloc,
    ud : rawptr
) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's luaS_newextlstr isn't ported")
}

/*
 ** Normalize an external string: If it is short, internalize it.
 */
luaS_normstr :: fn(L : ptr[mut lua_State], ts : ptr[mut TString]) -> Result[ptr[mut TString], Thrown] {
    not_ported("lstring.c's luaS_normstr isn't ported")
}
