package lua_os

import lua from "vendor:lua"

/*
 * liolib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard I/O (and system) library
 */

/** Whether all of liolib.c is ported. */
LIOLIB_PORTED :: false

RN :: struct {
    f    : ptr[mut u8]?,
    c    : i32,
    n    : i32,
    buff : u8[201],
}

LStream :: alias lua.luaL_Stream

/*
 * Upstream's iolib, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg iolib[] = {
 *   {"close", io_close},
 *   {"flush", io_flush},
 *   {"input", io_input},
 *   {"lines", io_lines},
 *   {"open", io_open},
 *   {"output", io_output},
 *   {"popen", io_popen},
 *   {"read", io_read},
 *   {"tmpfile", io_tmpfile},
 *   {"type", io_type},
 *   {"write", io_write},
 *   {NULL, NULL}
 * };
 */

/*
 * Upstream's meth, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg meth[] = {
 *   {"read", f_read},
 *   {"write", f_write},
 *   {"lines", f_lines},
 *   {"flush", f_flush},
 *   {"seek", f_seek},
 *   {"close", f_close},
 *   {"setvbuf", f_setvbuf},
 *   {NULL, NULL}
 * };
 */

/*
 * Upstream's metameth, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg metameth[] = {
 *   {"__index", NULL},  / * placeholder * /
 *   {"__gc", f_gc},
 *   {"__close", f_gc},
 *   {"__tostring", f_tostring},
 *   {NULL, NULL}
 * };
 */

/* Check whether 'mode' matches '[rwa]%+?[L_MODEEXT]*' */
l_checkmode :: fn(mode : string) -> i32 {
    lua.not_ported("liolib.c's l_checkmode isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_type :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_type isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_tostring :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_tostring isn't ported")
}

tofile :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut u8], lua.Thrown] {
    lua.not_ported("liolib.c's tofile isn't ported")
}

/*
 ** When creating file handles, always creates a 'closed' file handle
 ** before opening the actual file; so, if there is a memory error, the
 ** handle is in a consistent state.
 */
newprefile :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut LStream], lua.Thrown] {
    lua.not_ported("liolib.c's newprefile isn't ported")
}

/*
 ** Calls the 'close' function from a file handle. The 'volatile' avoids
 ** a bug in some versions of the Clang compiler (e.g., clang 3.0 for
 ** 32 bits).
 */
aux_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's aux_close isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_close isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_close isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_gc :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_gc isn't ported")
}

/*
 ** function to close regular files
 */
// Upstream: a lua_CFunction; its type is that function type's
io_fclose :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_fclose isn't ported")
}

newfile :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut LStream], lua.Thrown] {
    lua.not_ported("liolib.c's newfile isn't ported")
}

opencheck :: fn(L : ptr[mut lua.lua_State], fname : string, mode : string) -> Result[void, lua.Thrown] {
    lua.not_ported("liolib.c's opencheck isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_open :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_open isn't ported")
}

/*
 ** function to close 'popen' files
 */
// Upstream: a lua_CFunction; its type is that function type's
io_pclose :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_pclose isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_popen :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_popen isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_tmpfile :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_tmpfile isn't ported")
}

getiofile :: fn(L : ptr[mut lua.lua_State], findex : string) -> Result[ptr[mut u8], lua.Thrown] {
    lua.not_ported("liolib.c's getiofile isn't ported")
}

g_iofile :: fn(L : ptr[mut lua.lua_State], f : string, mode : string) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's g_iofile isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_input :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_input isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_output :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_output isn't ported")
}

/*
 ** Auxiliary function to create the iteration function for 'lines'.
 ** The iteration function is a closure over 'io_readline', with
 ** the following upvalues:
 ** 1) The file being read (first value in the stack)
 ** 2) the number of arguments to read
 ** 3) a boolean, true iff file has to be closed when finished ('toclose')
 ** *) a variable number of format arguments (rest of the stack)
 */
aux_lines :: fn(L : ptr[mut lua.lua_State], toclose : i32) -> Result[void, lua.Thrown] {
    lua.not_ported("liolib.c's aux_lines isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_lines :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_lines isn't ported")
}

/*
 ** Return an iteration function for 'io.lines'. If file has to be
 ** closed, also returns the file itself as a second result (to be
 ** closed as the state at the exit of a generic for).
 */
// Upstream: a lua_CFunction; its type is that function type's
io_lines :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_lines isn't ported")
}

/*
 ** Add current char to buffer (if not out of space) and read next one
 */
nextc :: fn(rn : ptr[mut RN]) -> i32 {
    lua.not_ported("liolib.c's nextc isn't ported")
}

/*
 ** Accept current char if it is in 'set' (of size 2)
 */
test2 :: fn(rn : ptr[mut RN], set : string) -> i32 {
    lua.not_ported("liolib.c's test2 isn't ported")
}

/*
 ** Read a sequence of (hex)digits
 */
readdigits :: fn(rn : ptr[mut RN], hex : i32) -> i32 {
    lua.not_ported("liolib.c's readdigits isn't ported")
}

/*
 ** Read a number: first reads a valid prefix of a numeral into a buffer.
 ** Then it calls 'lua_stringtonumber' to check whether the format is
 ** correct and to convert it to a Lua number.
 */
read_number :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8]) -> i32 {
    lua.not_ported("liolib.c's read_number isn't ported")
}

test_eof :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's test_eof isn't ported")
}

read_line :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8], chop : i32) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's read_line isn't ported")
}

read_all :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8]) -> Result[void, lua.Thrown] {
    lua.not_ported("liolib.c's read_all isn't ported")
}

read_chars :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8], n : usize) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's read_chars isn't ported")
}

g_read :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8], first : i32) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's g_read isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_read :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_read isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_read :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_read isn't ported")
}

/*
 ** Iteration function for 'lines'.
 */
// Upstream: a lua_CFunction; its type is that function type's
io_readline :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_readline isn't ported")
}

g_write :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8], arg : i32) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's g_write isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_write :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_write isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_write :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_write isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_seek :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_seek isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_setvbuf :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_setvbuf isn't ported")
}

aux_flush :: fn(L : ptr[mut lua.lua_State], f : ptr[mut u8]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's aux_flush isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
f_flush :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's f_flush isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
io_flush :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_flush isn't ported")
}

createmeta :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.not_ported("liolib.c's createmeta isn't ported")
}

/*
 ** function to (not) close the standard files stdin, stdout, and stderr
 */
// Upstream: a lua_CFunction; its type is that function type's
io_noclose :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's io_noclose isn't ported")
}

createstdfile :: fn(
    L : ptr[mut lua.lua_State],
    f : ptr[mut u8],
    k : string,
    fname : string
) -> Result[void, lua.Thrown] {
    lua.not_ported("liolib.c's createstdfile isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
luaopen_io :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.not_ported("liolib.c's luaopen_io isn't ported")
}
