package lua

/*
 * linit.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Initialization of libraries for lua.c and other clients
 */

/** Whether all of linit.c is ported. */
LINIT_PORTED :: false

// lualib.h's constants
LUA_GLIBK :: 1

/** What versioned environment variables' names end in: LUA_INIT_5_5, LUA_PATH_5_5. */
LUA_VERSUFFIX :: "_" + LUA_VERSION_MAJOR + "_" + LUA_VERSION_MINOR

LUA_LOADLIBNAME :: "package"
LUA_LOADLIBK :: LUA_GLIBK << 1

LUA_COLIBNAME :: "coroutine"
LUA_COLIBK :: LUA_LOADLIBK << 1

LUA_DBLIBNAME :: "debug"
LUA_DBLIBK :: LUA_COLIBK << 1

LUA_IOLIBNAME :: "io"
LUA_IOLIBK :: LUA_DBLIBK << 1

LUA_MATHLIBNAME :: "math"
LUA_MATHLIBK :: LUA_IOLIBK << 1

LUA_OSLIBNAME :: "os"
LUA_OSLIBK :: LUA_MATHLIBK << 1

LUA_STRLIBNAME :: "string"
LUA_STRLIBK :: LUA_OSLIBK << 1

LUA_TABLIBNAME :: "table"
LUA_TABLIBK :: LUA_STRLIBK << 1

LUA_UTF8LIBNAME :: "utf8"
LUA_UTF8LIBK :: LUA_TABLIBK << 1

/**
 * Opens (requires) every standard library luaL_openselectedlibs can open, into the registry's _LOADED table (what
 * package.loaded is, once package is open) and the globals.
 *
 * @return Raises a memory error, or what a library's opener raises.
 */
luaL_openlibs :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    return luaL_openselectedlibs(L, ~0, 0)
}

/*
 ** Standard Libraries. (Must be listed in the same ORDER of their
 ** respective constants LUA_<libname>K.)
 */

/**
 * The standard libraries and their openers, in the order of their LUA_<libname>K bits.
 *
 * Upstream: io's and os's openers are luaopen_io and luaopen_os; here they're in os_lib (package lua_os, which
 * imports this one and so can't be imported by it), their entries placeholders that luaL_openselectedlibs skips. A
 * host that grants them opens them itself, with luaL_requiref.
 */
stdlibs :: luaL_Reg.[
    .{name = LUA_GNAME, func = luaopen_base},
    .{name = LUA_LOADLIBNAME, func = luaopen_package},
    .{name = LUA_COLIBNAME, func = luaopen_coroutine},
    .{name = LUA_DBLIBNAME, func = luaopen_debug},
    .{name = LUA_IOLIBNAME, func = null},
    .{name = LUA_MATHLIBNAME, func = luaopen_math},
    .{name = LUA_OSLIBNAME, func = null},
    .{name = LUA_STRLIBNAME, func = luaopen_string},
    .{name = LUA_TABLIBNAME, func = luaopen_table},
    .{name = LUA_UTF8LIBNAME, func = luaopen_utf8}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/**
 * The libraries luaL_openselectedlibs opens or preloads so far: those whose openers are ported (L3: base, coroutine,
 * string; L5: package, math, table, utf8). The others' openers are stubs that would end the program. Goes, with its
 * use, when linit is ported whole (LINIT_PORTED).
 */
LINIT_PORTED_LIBS :: LUA_GLIBK | LUA_LOADLIBK | LUA_COLIBK | LUA_STRLIBK | LUA_MATHLIBK | LUA_TABLIBK | LUA_UTF8LIBK

/*
 ** require and preload selected standard libraries
 */

/**
 * Requires (opens, into the registry's _LOADED table and a global of its name) each standard library whose
 * LUA_<libname>K bit is set in load, and adds to the registry's _PRELOAD table each one whose bit is set in preload
 * but not in load. package.loaded and package.preload are those tables, once package is open.
 *
 * Upstream: opens every library selected; here only those of LINIT_PORTED_LIBS, and never io and os (stdlibs).
 *
 * @param load The libraries to open: an OR of LUA_<libname>K bits; ~0 for all of them.
 * @param preload The libraries to preload, likewise.
 * @return Leaves the stack as it found it. Raises a memory error, or what a library's opener raises.
 */
luaL_openselectedlibs :: fn(L : ptr[mut lua_State], load : i32, preload : i32) -> Result[void, Thrown] {
    load_ported := load & LINIT_PORTED_LIBS // Upstream: load
    preload_ported := preload & LINIT_PORTED_LIBS // Upstream: preload
    luaL_getsubtable(L, LUA_REGISTRYINDEX, LUA_PRELOAD_TABLE)?
    mask : i32 = 1
    for lib in stdlibs {
        if lib.func is_none {
            // Upstream: none; io and os are os_lib's (stdlibs)
        }
        else if (load_ported & mask) != 0 {
            // selected?
            luaL_requiref(L, lib.name, bit_cast[lua_CFunction](lib.func), 1)? // require library
            lua_pop(L, 1)? // remove result from the stack
        }
        else if (preload_ported & mask) != 0 {
            // selected?
            lua_pushcfunction(L, bit_cast[lua_CFunction](lib.func))
            lua_setfield(L, -2, lib.name)? // add library to PRELOAD table
        }
        mask <<= 1
    }
    lua_assert((mask >> 1) == LUA_UTF8LIBK)
    lua_pop(L, 1)? // remove PRELOAD table
    return .Ok
}
