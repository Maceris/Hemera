package lua

/*
 * linit.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Initialization of libraries for lua.c and other clients
 */

/** Whether all of linit.c is ported. */
LINIT_PORTED :: false

// lualib.h's constants
LUA_GLIBK :: 1

/*
 * lualib.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUA_VERSUFFIX "_" LUA_VERSION_MAJOR "_" LUA_VERSION_MINOR
 * #define LUA_LOADLIBNAME "package"
 * #define LUA_LOADLIBK (LUA_GLIBK << 1)
 * #define LUA_COLIBNAME "coroutine"
 * #define LUA_COLIBK (LUA_LOADLIBK << 1)
 * #define LUA_DBLIBNAME "debug"
 * #define LUA_DBLIBK (LUA_COLIBK << 1)
 * #define LUA_IOLIBNAME "io"
 * #define LUA_IOLIBK (LUA_DBLIBK << 1)
 * #define LUA_MATHLIBNAME "math"
 * #define LUA_MATHLIBK (LUA_IOLIBK << 1)
 * #define LUA_OSLIBNAME "os"
 * #define LUA_OSLIBK (LUA_MATHLIBK << 1)
 * #define LUA_STRLIBNAME "string"
 * #define LUA_STRLIBK (LUA_OSLIBK << 1)
 * #define LUA_TABLIBNAME "table"
 * #define LUA_TABLIBK (LUA_STRLIBK << 1)
 * #define LUA_UTF8LIBNAME "utf8"
 * #define LUA_UTF8LIBK (LUA_TABLIBK << 1)
 * #define luaL_openlibs(L) luaL_openselectedlibs(L, ~0, 0)
 */

/*
 * Upstream's stdlibs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg stdlibs[] = {
 *   {LUA_GNAME, luaopen_base},
 *   {LUA_LOADLIBNAME, luaopen_package},
 *   {LUA_COLIBNAME, luaopen_coroutine},
 *   {LUA_DBLIBNAME, luaopen_debug},
 *   {LUA_IOLIBNAME, luaopen_io},
 *   {LUA_MATHLIBNAME, luaopen_math},
 *   {LUA_OSLIBNAME, luaopen_os},
 *   {LUA_STRLIBNAME, luaopen_string},
 *   {LUA_TABLIBNAME, luaopen_table},
 *   {LUA_UTF8LIBNAME, luaopen_utf8},
 *   {NULL, NULL}
 * };
 */

/*
 ** require and preload selected standard libraries
 */
luaL_openselectedlibs :: fn(L : ptr[mut lua_State], load : i32, preload : i32) -> Result[void, Thrown] {
    not_ported("linit.c's luaL_openselectedlibs isn't ported")
}
