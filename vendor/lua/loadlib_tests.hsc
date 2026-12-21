package lua

import testing from "std:testing"

/*
 * Tests of loadlib.hsc: require, package and its searchers through Lua snippets (expect_snippet_after), with C
 * lua.exe's output for the same snippets over the same files on disk as the expectation, except where the port
 * differs on purpose: "/" for the directory separator (C's Windows build uses "\\"), and C libraries, which never
 * load here (C's Windows build tries LoadLibrary: "%1 is not a valid Win32 application." and "open"; here
 * DLMSG and "absent", as a C Lua built without LUA_USE_DLOPEN gives).
 */

/** A file the tests' host has: its path and text. */
MemFile :: struct {
    name : string,
    text : string,
}

/** The tests' files, which the snippets require (C Lua's run had them on disk with the same names and text). */
MEM_FILES :: MemFile.[
    .{name = "mods/a.lua", text = "return {name = ..., file = select(2, ...)}"},
    .{name = "mods/c25.lua", text = "package.loaded[...] = 25"},
    .{name = "mods/none.lua", text = "X = 1"},
    .{name = "mods/synerr.lua", text = "B ="},
    .{name = "mods/err.lua", text = "local a = nil + 1"},
    .{name = "mods/P1/xuxu.lua", text = "return \"sub \" .. ..."},
    .{name = "mods/P1/init.lua", text = "return \"init\""},
    .{name = "mods/cmod.so", text = ""},
    .{name = "libs/C.lua", text = ""},
    .{name = "libs/XXxX", text = ""}
]

/** The tests' lua_ReadableFunction: whether MEM_FILES has filename. */
mem_readable :: fn(ud : rawptr, filename : string) -> bool {
    for f in MEM_FILES {
        if f.name == filename {
            return true
        }
    }
    return false
}

/** The tests' lua_LoadFileFunction: MEM_FILES's text for filename, loaded as "@filename"; else "cannot open". */
mem_loadfile :: fn(
    L : ptr[mut lua_State],
    ud : rawptr,
    filename : string,
    mode #escaping : string?
) -> Result[i32, Thrown] {
    for f in MEM_FILES {
        if f.name == filename {
            chunkname := lua_pushfstring(L, "@%s", filename)?
            status := luaL_loadbufferx(L, f.text, f.text.count, chunkname, mode)?
            lua_remove(L, -2)? // the chunk's name
            return .Ok(status)
        }
    }
    lua_pushfstring(L, "cannot open %s", filename)?
    return .Ok(LUA_ERRFILE)
}

/** Pushes value and returns true when it's set (not null). */
push_env :: fn(L : ptr[mut lua_State], value : string?) -> Result[bool, Thrown] {
    if value is_none {
        return .Ok(false)
    }
    lua_pushstring(L, value)?
    return .Ok(true)
}

/** An environment with LUA_PATH_5_5 "a;;b", LUA_PATH "x" (shadowed by it) and LUA_CPATH "c". */
env_versioned :: fn(L : ptr[mut lua_State], ud : rawptr, name : string) -> Result[bool, Thrown] {
    if name == "LUA_PATH_5_5" {
        return push_env(L, "a;;b")
    }
    if name == "LUA_PATH" {
        return push_env(L, "x")
    }
    if name == "LUA_CPATH" {
        return push_env(L, "c")
    }
    return .Ok(false)
}

/** An environment with LUA_PATH ";;b" and LUA_CPATH_5_5 "d;;". */
env_edges :: fn(L : ptr[mut lua_State], ud : rawptr, name : string) -> Result[bool, Thrown] {
    if name == "LUA_PATH" {
        return push_env(L, ";;b")
    }
    if name == "LUA_CPATH_5_5" {
        return push_env(L, "d;;")
    }
    return .Ok(false)
}

/** An environment with LUA_PATH ";;" and LUA_CPATH "e;f" (no ";;" to replace). */
env_only_default :: fn(L : ptr[mut lua_State], ud : rawptr, name : string) -> Result[bool, Thrown] {
    if name == "LUA_PATH" {
        return push_env(L, ";;")
    }
    if name == "LUA_CPATH" {
        return push_env(L, "e;f")
    }
    return .Ok(false)
}

/** Setup: the tests' files, no environment. */
with_mem_files :: fn(L : ptr[mut lua_State]) {
    lua_setpackagef(L, lua_PackageFunctions.{readable = mem_readable, loadfile = mem_loadfile}, null)
}

with_env_versioned :: fn(L : ptr[mut lua_State]) {
    lua_setpackagef(L, lua_PackageFunctions.{getenv = env_versioned}, null)
}

with_env_edges :: fn(L : ptr[mut lua_State]) {
    lua_setpackagef(L, lua_PackageFunctions.{getenv = env_edges}, null)
}

with_env_only_default :: fn(L : ptr[mut lua_State]) {
    lua_setpackagef(L, lua_PackageFunctions.{getenv = env_only_default}, null)
}

/** Setup: env_versioned's environment, and the registry's LUA_NOENV true, as lua.c's -E sets it. */
with_noenv :: fn(L : ptr[mut lua_State]) {
    lua_setpackagef(L, lua_PackageFunctions.{getenv = env_versioned}, null)
    lua_pushboolean(L, 1)
    test_done(lua_setfield(L, LUA_REGISTRYINDEX, "LUA_NOENV"))
}

/** attrib.lua's "testing 'require' message": each searcher's message, in package.searchers' order. */
require_lists_what_it_tried #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\package.path = "?.lua;?/?"
        \\package.cpath = "?.so;?/init"
        \\print(select(2, pcall(require, "XXX")))
    expected :: string.[
        "module 'XXX' not found:",
        "\tno field package.preload['XXX']",
        "\tno file 'XXX.lua'",
        "\tno file 'XXX/XXX'",
        "\tno file 'XXX.so'",
        "\tno file 'XXX/init'"
    ]
    return expect_snippet_after(t, with_mem_files, code, expected)
}

/** With no host functions, nothing is readable: require lists the default paths' files, as C Lua on Linux. */
require_without_a_host_lists_the_defaults #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(select(2, pcall(require, "x")))
        \\print(package.config == "/\n;\n?\n!\n-\n")
        \\print(#package.searchers, type(package.loaded), package.loaded._G == _G, package.preload ~= nil)
    expected :: string.[
        "module 'x' not found:",
        "\tno field package.preload['x']",
        "\tno file '/usr/local/share/lua/5.5/x.lua'",
        "\tno file '/usr/local/share/lua/5.5/x/init.lua'",
        "\tno file '/usr/local/lib/lua/5.5/x.lua'",
        "\tno file '/usr/local/lib/lua/5.5/x/init.lua'",
        "\tno file './x.lua'",
        "\tno file './x/init.lua'",
        "\tno file '/usr/local/lib/lua/5.5/x.so'",
        "\tno file '/usr/local/lib/lua/5.5/loadall.so'",
        "\tno file './x.so'",
        "true",
        "4\ttable\ttrue\ttrue"
    ]
    return expect_snippet(t, code, expected)
}

/** attrib.lua's "testing preload": the loader gets the name and ":preload:", which require returns second. */
require_through_preload #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\package.preload.pl = function (...) return {...} end
        \\local pl, ext = require "pl"
        \\print(pl[1], pl[2], ext, require "pl" == pl)
        \\print(require "string" == string, require "coroutine" == coroutine, require "package" == package)
    expected :: string.["pl\t:preload:\t:preload:\ttrue", "true\ttrue\ttrue"]
    return expect_snippet(t, code, expected)
}

/**
 * The Lua searcher over the host's files: the module's name and file as its arguments, kept in package.loaded (once,
 * the value a module sets itself, or true for none), submodules through the separator, and load and run errors.
 */
require_through_the_lua_searcher #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\package.path = "mods/?.lua;mods/?/init.lua"
        \\local a, f = require "a"
        \\print(a.name, a.file, f, require "a" == a)
        \\print(require "c25", require "c25")
        \\print(require "none", X, package.loaded.none)
        \\print(pcall(require, "synerr"))
        \\print(pcall(require, "err"))
        \\print(require "P1", require "P1.xuxu")
    expected :: string.[
        "a\tmods/a.lua\tmods/a.lua\ttrue",
        "25\t25",
        "true\t1\ttrue",
        "false\terror loading module 'synerr' from file 'mods/synerr.lua':",
        "\tmods/synerr.lua:1: unexpected symbol near <eof>",
        "false\tmods/err.lua:1: attempt to perform arithmetic on a nil value",
        "init\tsub P1.xuxu\tmods/P1/xuxu.lua"
    ]
    return expect_snippet_after(t, with_mem_files, code, expected)
}

/** package.searchpath: separators, empty templates, a '\0' in the path, and attrib.lua's explicit separators. */
searchpath_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local path = "mods/?.lua;mods/?/init.lua"
        \\print(package.searchpath("P1.xuxu", path))
        \\print(package.searchpath("P1.xuxu", path, "", ""))
        \\print(package.searchpath("nope", "mods/?.lua;;mods/?.x;"))
        \\print(package.searchpath("", ""))
        \\print(package.searchpath("C.lua", "libs/?", "", ""))
        \\print(package.searchpath("C.lua", "libs/?", ".", "."))
        \\print(package.searchpath("--x-", "libs/?", "-", "X"))
        \\print(package.searchpath("---xX", "libs/?", "---", "XX"))
        \\print(package.searchpath("libs/C.lua", "?", "/"))
        \\print(package.searchpath("a", "??\0?"))
        \\print(pcall(package.searchpath, "a"))
    expected :: string.[
        "mods/P1/xuxu.lua",
        "nil\tno file 'mods/P1.xuxu.lua'",
        "\tno file 'mods/P1.xuxu/init.lua'",
        "nil\tno file 'mods/nope.lua'",
        "\tno file ''",
        "\tno file 'mods/nope.x'",
        "\tno file ''",
        "nil\tno file ''",
        "libs/C.lua",
        "libs/C.lua",
        "libs/XXxX",
        "libs/XXxX",
        "libs/C.lua",
        "nil\tno file 'aa'",
        "false\tbad argument #2 to 'package.searchpath' (string expected, got no value)"
    ]
    return expect_snippet_after(t, with_mem_files, code, expected)
}

/**
 * package.searchpath's strings end at a '\0', as C's: in the name, the separator, the replacement and the path. Then
 * an empty separator (no replacing), a separator of two characters, an empty replacement, and paths of empty
 * templates.
 */
searchpath_cuts_and_separators #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(package.searchpath("a\0b", "x/?.lua;y/?"))
        \\print(package.searchpath("a.b", "x/?.lua", "\0.", "/"))
        \\print(package.searchpath("a.b", "x/?.lua", ".", "\0/"))
        \\print(package.searchpath("a.b", "x/?\0.lua;?", ".", "/"))
        \\print(package.searchpath("a.b.c", "?", "", "/"))
        \\print(package.searchpath("a.b.c", "?", ".", "%"))
        \\print(package.searchpath("a-b", "?", "-", ""))
        \\print(package.searchpath("a.b", "?", "ab", "XY"))
        \\print(package.searchpath("a.b", "?;;?;", ".", "::"))
        \\print(package.searchpath("", "?;"))
        \\print(package.searchpath("x", ";"))
    expected :: string.[
        "nil\tno file 'x/a.lua'",
        "\tno file 'y/a'",
        "nil\tno file 'x/a.b.lua'",
        "nil\tno file 'x/ab.lua'",
        "nil\tno file 'x/a/b'",
        "nil\tno file 'a.b.c'",
        "nil\tno file 'a%b%c'",
        "nil\tno file 'ab'",
        "nil\tno file 'a.b'",
        "nil\tno file 'a::b'",
        "\tno file ''",
        "\tno file 'a::b'",
        "\tno file ''",
        "nil\tno file ''",
        "\tno file ''",
        "nil\tno file ''",
        "\tno file ''"
    ]
    return expect_snippet_after(t, with_mem_files, code, expected)
}

/** C libraries: never loaded, with the message of a C Lua built without dynamic libraries. */
c_libraries_are_absent #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\package.cpath = "mods/?.so"
        \\print(pcall(require, "cmod"))
        \\print(pcall(require, "cmod.sub"))
        \\print(package.loadlib("mods/cmod.so", "f"))
        \\print(package.loadlib("mods/cmod.so", "*"))
        \\print(package.loadlib("donotexist", "xuxu"))
    expected :: string.[
        "false\terror loading module 'cmod' from file 'mods/cmod.so':",
        "\tdynamic libraries not enabled; check your Lua installation",
        "false\terror loading module 'cmod.sub' from file 'mods/cmod.so':",
        "\tdynamic libraries not enabled; check your Lua installation",
        "nil\tdynamic libraries not enabled; check your Lua installation\tabsent",
        "nil\tdynamic libraries not enabled; check your Lua installation\tabsent",
        "nil\tdynamic libraries not enabled; check your Lua installation\tabsent"
    ]
    return expect_snippet_after(t, with_mem_files, code, expected)
}

/** require's errors: package.path or package.searchers of the wrong type, a missing name, a searcher's number. */
require_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\package.path = {}
        \\print(pcall(require, "q"))
        \\package.path = "mods/?.lua"
        \\local s = package.searchers
        \\package.searchers = 3
        \\print(pcall(require, "q"))
        \\package.searchers = s
        \\print(pcall(require))
        \\package.searchers = {function () return 10 end, function () return nil end}
        \\print(pcall(require, "q"))
    expected :: string.[
        "false\t'package.path' must be a string",
        "false\t'package.searchers' must be a table",
        "false\tbad argument #1 to 'require' (string expected, got no value)",
        "false\tmodule 'q' not found:",
        "\t10"
    ]
    return expect_snippet(t, code, expected)
}

/** package.path and cpath from the environment: the versioned name first, ";;" as the default. */
paths_from_the_environment #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code :: "print(package.path)\nprint(package.cpath)"
    expect_snippet_after(t, with_env_versioned, code, string.["a;" + LUA_PATH_DEFAULT + ";b", "c"])?
    expect_snippet_after(t, with_env_edges, code, string.[LUA_PATH_DEFAULT + ";b", "d;" + LUA_CPATH_DEFAULT])?
    expect_snippet_after(t, with_env_only_default, code, string.[LUA_PATH_DEFAULT, "e;f"])?
    // lua.c's -E: the registry's LUA_NOENV, so the defaults whatever the environment
    return expect_snippet_after(t, with_noenv, code, string.[LUA_PATH_DEFAULT, LUA_CPATH_DEFAULT])
}

/** A stand-in for os_lib's luaopen_io: a table naming itself. */
fake_open_io :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_newtable(L)?
    lua_pushliteral(L, "io stand-in")?
    lua_setfield(L, -2, "name")?
    return .Ok(1)
}

/** A stand-in for os_lib's luaopen_os: a table naming itself. */
fake_open_os :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_newtable(L)?
    lua_pushliteral(L, "os stand-in")?
    lua_setfield(L, -2, "name")?
    return .Ok(1)
}

/** Setup: the stand-ins as io's and os's openers. */
with_fake_oslibs :: fn(L : ptr[mut lua_State]) {
    luaL_setoslibs(L, fake_open_io, fake_open_os)
}

/** luaL_setoslibs's openers: luaL_openlibs opens io and os through them, as globals and in package.loaded. */
openlibs_opens_the_hosts_io_and_os #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(io.name, os.name, require "io" == io, package.loaded.os == os)
    return expect_snippet_after(t, with_fake_oslibs, code, string.["io stand-in\tos stand-in\ttrue\ttrue"])
}

/** Without luaL_setoslibs, io and os aren't opened, nor preloaded; require says so as for any missing module. */
openlibs_without_oslibs_skips_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(io, os, package.preload.io, package.loaded.os)
    return expect_snippet(t, code, string.["nil\tnil\tnil\tnil"])
}

/**
 * api.lua's T.loadlib(L1, 2, ~2): package alone loaded, the rest preloaded, io among them through the host's opener;
 * requiring each gives it, once.
 */
openselectedlibs_preloads_the_hosts_io #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    luaL_setoslibs(L, fake_open_io, fake_open_os)
    test_done(luaL_openselectedlibs(L, LUA_LOADLIBK, ~LUA_LOADLIBK))
    testing.expect_eq(t, lua_getglobal(L, "io") or_else -1, LUA_TNIL, "io isn't opened")
    test_done(lua_settop(L, 0))
    code :: "local io = require 'io'; local st = require 'string'; return io.name, require 'io' == io, st.rep('a', 2)"
    status := test_ok(luaL_loadbufferx(L, code, code.count, "=snippet", null))
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 3, 0))
    }
    testing.require_eq(t, status, LUA_OK, "the chunk runs")?
    testing.expect_eq(t, test_ok(lua_tostring(L, 1)) or_else "", "io stand-in", "io from its preload entry")
    testing.expect_eq(t, lua_toboolean(L, 2), 1, "kept in package.loaded")
    testing.expect_eq(t, test_ok(lua_tostring(L, 3)) or_else "", "aa", "string from its preload entry")
    return .Ok
}
