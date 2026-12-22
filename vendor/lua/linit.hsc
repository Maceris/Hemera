package lua

/*
 * linit.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Initialization of libraries for lua.c and other clients
 */

/** Whether all of linit.c is ported. */
LINIT_PORTED :: true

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
 * imports this one and so can't be imported by it), their entries placeholders for the openers the host gives
 * luaL_setoslibs. With none given, luaL_openselectedlibs skips them.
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
 * Sets the openers luaL_openselectedlibs uses for io and os (Upstream: none; linit.c names luaopen_io and luaopen_os),
 * which this package doesn't hold (stdlibs): a host with os_lib gives lua_os's. Set before opening the libraries; a
 * new state has none, and then neither library is opened or preloaded. T.newstate's states take their maker's.
 *
 * @param openio io's opener; null for none.
 * @param openos os's opener; null for none.
 */
luaL_setoslibs :: fn(L : ptr[mut lua_State], openio : lua_CFunction?, openos : lua_CFunction?) {
    g := G(L)
    g.openio = openio
    g.openos = openos
}

/*
 ** require and preload selected standard libraries
 */

/**
 * Requires (opens, into the registry's _LOADED table and a global of its name) each standard library whose
 * LUA_<libname>K bit is set in load, and adds to the registry's _PRELOAD table each one whose bit is set in preload
 * but not in load. package.loaded and package.preload are those tables, once package is open.
 *
 * Upstream: io and os are linit.c's own; here they're the openers luaL_setoslibs gave, skipped without them.
 *
 * @param load The libraries to open: an OR of LUA_<libname>K bits; ~0 for all of them.
 * @param preload The libraries to preload, likewise.
 * @return Leaves the stack as it found it. Raises a memory error, or what a library's opener raises.
 */
luaL_openselectedlibs :: fn(L : ptr[mut lua_State], load : i32, preload : i32) -> Result[void, Thrown] {
    luaL_getsubtable(L, LUA_REGISTRYINDEX, LUA_PRELOAD_TABLE)?
    mask : i32 = 1
    for lib in stdlibs {
        func := lib.func
        // Upstream: none; io's and os's openers are the host's (stdlibs)
        if mask == LUA_IOLIBK {
            func = G(L).openio
        }
        else if mask == LUA_OSLIBK {
            func = G(L).openos
        }
        match func {
            // Upstream: none; the host gave no opener (luaL_setoslibs)
            case None => {}
            case Some(opener) => {
                if (load & mask) != 0 {
                    // selected?
                    luaL_requiref(L, lib.name, opener, 1)? // require library
                    lua_pop(L, 1)? // remove result from the stack
                }
                else if (preload & mask) != 0 {
                    // selected?
                    lua_pushcfunction(L, opener)
                    lua_setfield(L, -2, lib.name)? // add library to PRELOAD table
                }
            }
        }
        mask <<= 1
    }
    lua_assert((mask >> 1) == LUA_UTF8LIBK)
    lua_pop(L, 1)? // remove PRELOAD table
    return .Ok
}
