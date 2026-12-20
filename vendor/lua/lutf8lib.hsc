package lua

/*
 * lutf8lib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard library for UTF-8 manipulation
 */

/** Whether all of lutf8lib.c is ported. */
LUTF8LIB_PORTED :: false

/*
 * Upstream's funcs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg funcs[] = {
 *   {"offset", byteoffset},
 *   {"codepoint", codepoint},
 *   {"char", utfchar},
 *   {"len", utflen},
 *   {"codes", iter_codes},
 *   / * placeholders * /
 *   {"charpattern", NULL},
 *   {NULL, NULL}
 * };
 */

/* translate a relative string position: negative means back from end */
u_posrelat :: fn(pos : lua_Integer, len : usize) -> lua_Integer {
    not_ported("lutf8lib.c's u_posrelat isn't ported")
}

/*
 ** Decode one UTF-8 sequence, returning NULL if byte sequence is
 ** invalid.  The array 'limits' stores the minimum value for each
 ** sequence length, to check for overlong representations. Its first
 ** entry forces an error for non-ASCII bytes with no continuation
 ** bytes (count == 0).
 */
utf8_decode :: fn(s : string, val : ptr[mut l_uint32], strict : i32) -> string {
    not_ported("lutf8lib.c's utf8_decode isn't ported")
}

/*
 ** utf8len(s [, i [, j [, lax]]]) --> number of characters that
 ** start in the range [i,j], or nil + current position if 's' is not
 ** well formed in that interval
 */
// Upstream: a lua_CFunction; its type is that function type's
utflen :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's utflen isn't ported")
}

/*
 ** codepoint(s, [i, [j [, lax]]]) -> returns codepoints for all
 ** characters that start in the range [i,j]
 */
// Upstream: a lua_CFunction; its type is that function type's
codepoint :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's codepoint isn't ported")
}

pushutfchar :: fn(L : ptr[mut lua_State], arg : i32) -> Result[void, Thrown] {
    not_ported("lutf8lib.c's pushutfchar isn't ported")
}

/*
 ** utfchar(n1, n2, ...)  -> char(n1)..char(n2)...
 */
// Upstream: a lua_CFunction; its type is that function type's
utfchar :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's utfchar isn't ported")
}

/*
 ** offset(s, n, [i])  -> indices where n-th character counting from
 **   position 'i' starts and ends; 0 means character at 'i'.
 */
// Upstream: a lua_CFunction; its type is that function type's
byteoffset :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's byteoffset isn't ported")
}

iter_aux :: fn(L : ptr[mut lua_State], strict : i32) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's iter_aux isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
iter_auxstrict :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's iter_auxstrict isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
iter_auxlax :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's iter_auxlax isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
iter_codes :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's iter_codes isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_utf8 :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lutf8lib.c's luaopen_utf8 isn't ported")
}
