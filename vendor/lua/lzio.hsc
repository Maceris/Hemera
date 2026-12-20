package lua

/*
 * lzio.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Buffered streams
 */

/** Whether all of lzio.c is ported. */
LZIO_PORTED :: false

Mbuffer :: struct {
    buffer : mut u8[],
    n : usize,
    buffsize : usize,
}

ZIO :: struct {
    n      : usize,
    p      : string,
    reader : lua_Reader,
    data   : rawptr,
    L      : ptr[mut lua_State]?,
}

// lzio.h's constants
EOZ :: -1

/*
 * lzio.h's macros, to port as functions or constants (README, Names):
 *
 * #define zgetc(z) (((z)->n--)>0 ?  cast_uchar(*(z)->p++) : luaZ_fill(z))
 * #define luaZ_initbuffer(L, buff) ((buff)->buffer = NULL, (buff)->buffsize = 0)
 * #define luaZ_buffer(buff) ((buff)->buffer)
 * #define luaZ_sizebuffer(buff) ((buff)->buffsize)
 * #define luaZ_bufflen(buff) ((buff)->n)
 * #define luaZ_buffremove(buff,i) ((buff)->n -= cast_sizet(i))
 * #define luaZ_resetbuffer(buff) ((buff)->n = 0)
 * #define luaZ_resizebuffer(L, buff, size) \
 * 	((buff)->buffer = luaM_reallocvchar(L, (buff)->buffer, \
 * 				(buff)->buffsize, size), \
 * 	(buff)->buffsize = size)
 * #define luaZ_freebuffer(L, buff) luaZ_resizebuffer(L, buff, 0)
 */

luaZ_fill :: fn(z : ptr[mut ZIO]) -> Result[i32, Thrown] {
    not_ported("lzio.c's luaZ_fill isn't ported")
}

luaZ_init :: fn(L : ptr[mut lua_State], z : ptr[mut ZIO], reader : lua_Reader, data : rawptr) {
    not_ported("lzio.c's luaZ_init isn't ported")
}

checkbuffer :: fn(z : ptr[mut ZIO]) -> Result[i32, Thrown] {
    not_ported("lzio.c's checkbuffer isn't ported")
}

luaZ_read :: fn(z : ptr[mut ZIO], b : rawptr, n : usize) -> Result[usize, Thrown] {
    not_ported("lzio.c's luaZ_read isn't ported")
}

luaZ_getaddr :: fn(z : ptr[mut ZIO], n : usize) -> Result[rawptr, Thrown] {
    not_ported("lzio.c's luaZ_getaddr isn't ported")
}
