package lua

import testing from "std:testing"

/*
 * End-to-end tests of ldebug.hsc: chunks loaded as "=t" and run with lua_pcall (api_run, lapi_run_tests.hsc) on a
 * state with the libraries L3 opens, checking what the debug interface gives running code: runtime errors' messages
 * and the names in them, tracebacks, lua_getinfo and the locals of live calls, and hooks. Every expected text is
 * what the reference build's lua.exe gives for the same chunk: for getinfo and locals, through Lua versions of the C
 * functions here using debug.getinfo(2) and debug.getlocal(2); for hooks, through debug.sethook on a coroutine
 * running the chunk (so counting starts with the chunk), its hook logging what debug.getinfo(2, "nSl") says.
 */

/** A chunk and the message lua.exe's pcall gives for it. */
RunError :: struct {
    code : string,
    message : string,
}

/** Runtime errors and their messages, as lua.exe gives them for each chunk loaded as "=t". */
run_errors :: RunError.[
    .{
        code = "local t = setmetatable({}, {__index = function(t, k) return k() end}); local _ = t.x",
        message = "t:1: attempt to call a string value (local 'k')",
    },
    .{code = "local t = {}; t.x.y.z = 1", message = "t:1: attempt to index a nil value (field 'x')"},
    .{code = "local a = {}; a.b = {}; a.b.c()", message = "t:1: attempt to call a nil value (field 'c')"},
    .{code = "local s = 'x'; s:nope()", message = "t:1: attempt to call a nil value (method 'nope')"},
    .{code = "local t = {}; local q = -t", message = "t:1: attempt to perform arithmetic on a table value (local 't')"},
    .{code = "local t = {}; local q = #t + {}", message = "t:1: attempt to perform arithmetic on a table value"},
    .{
        code = "local u = {}; local function f() return u + 1 end; f()",
        message = "t:1: attempt to perform arithmetic on a table value (upvalue 'u')",
    },
    .{code = "x = 1 .. {}", message = "t:1: attempt to concatenate a table value"},
    .{code = "local a, b = 1.5, 2; local c = a | b", message = "t:1: number (local 'a') has no integer representation"},
    .{code = "local a = 2^53; local c = a // 0.0 | 1", message = "t:1: number has no integer representation"},
    .{code = "for i = 1, 10, {} do end", message = "t:1: bad 'for' step (number expected, got table)"},
    .{code = "for i = 1.5, 'x' do end", message = "t:1: bad 'for' limit (number expected, got string)"},
    .{code = "local a = {} <= 1", message = "t:1: attempt to compare table with number"},
    .{code = "local a = 'a' < 1", message = "t:1: attempt to compare string with number"},
    .{code = "local f = 3; f.x = 1", message = "t:1: attempt to index a number value (local 'f')"},
    .{code = "local function f() error('bad', 2) end; f()", message = "t:1: bad"},
    .{code = "local function f() error('bad') end; f()", message = "t:1: bad"},
    .{
        code = "local t = setmetatable({}, {__call = 1}); t()",
        message = "t:1: attempt to call a number value (local 't')",
    },
    .{
        code = "coroutine.wrap(function() local x; x() end)()",
        message = "t:1: t:1: attempt to call a nil value (local 'x')",
    },
    .{code = "local t = {} ; t[nil] = 1", message = "t:1: table index is nil"},
    .{code = "string.rep()", message = "t:1: bad argument #1 to 'rep' (string expected, got no value)"},
    .{code = "('x'):rep({})", message = "t:1: bad argument #1 to 'rep' (number expected, got table)"},
    .{
        code = "local mt = {__index = function() error('deep') end}; local t = setmetatable({}, mt); return t.k",
        message = "t:1: deep",
    },
    .{code = "print2('x')", message = "t:1: attempt to call a nil value (global 'print2')"},
    .{code = "local t = {}; t[1]()", message = "t:1: attempt to call a nil value (field 'integer index')"},
    .{code = "for k in 1 do end", message = "t:1: attempt to call a number value (for iterator 'for iterator')"},
    .{
        code = "local s = 'a'; local k = 'b'; local t = {}; t[k]()",
        message = "t:1: attempt to call a nil value (field '?')",
    },
    .{code = "x = #nil", message = "t:1: attempt to get length of a nil value"}
]

/** A state with the libraries L3 opens (base, coroutine, string), and debug_where, debug_locals, debug_setlocal. */
debug_run_state :: fn() -> ptr[mut lua_State]? {
    L := state_for_tests() or_return null
    test_done(luaL_openlibs(L))
    test_done(lua_register(L, "where", debug_where))
    test_done(lua_register(L, "locals", debug_locals))
    test_done(lua_register(L, "setlocal", debug_setlocal))
    return L
}

raises_runtime_errors_with_names #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    for c in run_errors {
        testing.expect_eq(t, api_run(L, c.code, "=t"), LUA_ERRRUN, "the chunk raises")
        testing.expect_eq(t, api_top_text(L), c.message, "the message lua.exe gives")
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/** A message handler: the message with luaL_traceback's traceback from the function that raised (level 1). */
debug_traceback_handler :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    msg := lua_tostring(L, 1)?
    luaL_traceback(L, L, msg, 1)?
    return .Ok(1)
}

/** Loads code as "=t" and runs it under debug_traceback_handler, expecting a raise with message. */
expect_traceback :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code #escaping : string,
    message : string,
    location := #caller_location
) {
    lua_pushcfunction(L, debug_traceback_handler)
    testing.expect_eq(t, api_load(L, code, "=t"), LUA_OK, "loads", location)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 1)), LUA_ERRRUN, "raises", location)
    testing.expect_eq(t, api_top_text(L), message, "the traceback", location)
    test_done(lua_settop(L, 0))
}

/*
 * As lua.exe's xpcall(f, function(m) return debug.traceback(m, 2) end), down to the main chunk: lua.exe's goes on
 * with xpcall and its script, where these run under lua_pcall from the host, which isn't a level.
 */
traces_back_through_named_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    expect_traceback(
        t,
        L,
        "local function f() error('bad') end\nlocal function g() f() end\ng()",
        "t:1: bad\nstack traceback:\n\t[C]: in global 'error'\n\tt:1: in upvalue 'f'\n\tt:2: in local 'g'\n\tt:3: in main chunk"
    )
    expect_traceback(
        t,
        L,
        "function gf() local x; x() end\nlocal t = {m = function(self) gf() end}\nt:m()",
        "t:1: attempt to call a nil value (local 'x')\nstack traceback:\n\tt:1: in global 'gf'\n\tt:2: in method 'm'\n\tt:3: in main chunk"
    )
    expect_traceback(
        t,
        L,
        "local function r(n) if n == 0 then error('deep') end return (r(n - 1)) end\nr(3)",
        "t:1: deep\nstack traceback:\n\t[C]: in global 'error'\n\tt:1: in upvalue 'r'\n\tt:1: in upvalue 'r'\n\tt:1: in upvalue 'r'\n\tt:1: in local 'r'\n\tt:2: in main chunk"
    )
    expect_traceback(
        t,
        L,
        "local x = nil + 1",
        "t:1: attempt to perform arithmetic on a nil value\nstack traceback:\n\tt:1: in main chunk"
    )
    return .Ok
}

/** "yes" or "no" as lua.exe's tostring writes a boolean field of lua_Debug. */
debug_bool :: fn(b : u8) -> string {
    return if b != 0 { "true" } else { "false" }
}

/**
 * Returns what lua_getinfo(L, "nSlut") says of its caller (level 1), as
 * "namewhat|name|what|short_src|currentline|linedefined|lastlinedefined|nparams|isvararg|istailcall|nups".
 */
debug_where :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ar : lua_Debug
    if lua_getstack(L, 1, &ar) == 0 {
        return luaL_error(L, "no caller")
    }
    _ = lua_getinfo(L, "nSlut", &ar)?
    src := cstr_string(ar.short_src)
    _ = lua_pushfstring(
        L,
        "%s|%s|%s|%s|%d|%d|%d|%d|%s|%s|%d",
        ar.namewhat,
        ar.name or_else "nil",
        ar.what,
        src,
        ar.currentline,
        ar.linedefined,
        ar.lastlinedefined,
        cast[i32](ar.nparams),
        debug_bool(ar.isvararg),
        debug_bool(ar.istailcall),
        cast[i32](ar.nups)
    )?
    return .Ok(1)
}

/**
 * Returns its caller's locals (lua_getlocal at level 1) as "name=value ...", from 1 up and then the varargs from -1
 * down; a table's value is written "table", others as tostring writes them.
 */
debug_locals :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ar : lua_Debug
    if lua_getstack(L, 1, &ar) == 0 {
        return luaL_error(L, "no caller")
    }
    pieces : i32 = 0
    n : i32 = 1
    step : i32 = 1
    loop {
        name := lua_getlocal(L, &ar, n) or_else {
            if step < 0 {
                break
            }
            step = -1
            n = -1
            continue
        }
        if lua_type(L, -1) == LUA_TTABLE {
            lua_pop(L, 1)?
            _ = lua_pushstring(L, "table")?
        }
        else {
            _ = luaL_tolstring(L, -1, null)?
            lua_remove(L, -2)?
        }
        value := lua_tostring(L, -1)? or_else ""
        _ = lua_pushfstring(L, "%s%s=%s", if pieces == 0 { "" } else { " " }, name, value)?
        lua_remove(L, -2)?
        pieces += 1
        n += step
    }
    if pieces == 0 {
        _ = lua_pushstring(L, "")?
        return .Ok(1)
    }
    lua_concat(L, pieces)?
    return .Ok(1)
}

/** setlocal(n, v): sets its caller's local n to v (lua_setlocal at level 1), returning the local's name or nil. */
debug_setlocal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ar : lua_Debug
    if lua_getstack(L, 1, &ar) == 0 {
        return luaL_error(L, "no caller")
    }
    n := cast[i32](luaL_checkinteger(L, 1)?)
    lua_settop(L, 2)?
    name := lua_setlocal(L, &ar, n)
    if name is_none {
        lua_pop(L, 1)? // lua_setlocal pops nothing when there's no such local
    }
    _ = lua_pushstring(L, name)?
    return .Ok(1)
}

/** Runs code as "=t", expecting it to return the string result. */
expect_result :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code #escaping : string,
    result : string,
    location := #caller_location
) {
    testing.expect_eq(t, api_run(L, code, "=t"), LUA_OK, "runs", location)
    testing.expect_eq(t, api_top_text(L), result, "what it returns", location)
    test_done(lua_settop(L, 0))
}

gets_info_on_live_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    expect_result(t, L, "local r = where()\nreturn r", "|nil|main|t|1|0|0|0|true|false|1")
    expect_result(
        t,
        L,
        "local function g(a, b)\n  local r = where()\n  return r\nend\nlocal r = g()\nreturn r",
        "local|g|Lua|t|2|1|4|2|false|false|1"
    )
    expect_result(
        t,
        L,
        "local function g(...)\n  local r = where()\n  return r\nend\nlocal r = g()\nreturn r",
        "local|g|Lua|t|2|1|4|0|true|false|1"
    )
    expect_result(
        t,
        L,
        "local t = {}\nfunction t.m(self)\n  local r = where()\n  return r\nend\nlocal r = t:m()\nreturn r",
        "method|m|Lua|t|3|2|5|1|false|false|1"
    )
    expect_result(
        t,
        L,
        "local t = {}\nfunction t.f()\n  local r = where()\n  return r\nend\nlocal r = t.f()\nreturn r",
        "field|f|Lua|t|3|2|5|0|false|false|1"
    )
    expect_result(
        t,
        L,
        "function gg()\n  local r = where()\n  return r\nend\nlocal r = gg()\nreturn r",
        "global|gg|Lua|t|2|1|4|0|false|false|1"
    )
    expect_result(
        t,
        L,
        "local up\nlocal function h()\n  local r = where()\n  return r\nend\nup = h\nreturn (function() local r = up() return r end)()",
        "upvalue|up|Lua|t|3|2|5|0|false|false|1"
    )
    expect_result(
        t,
        L,
        "for k in function() local r = where() return r end do return k end",
        "for iterator|for iterator|Lua|t|1|1|1|0|false|false|1"
    )
    expect_result(
        t,
        L,
        "local mt = {__index = function() local r = where() return r end}\nlocal r = setmetatable({}, mt).x\nreturn r",
        "metamethod|index|Lua|t|1|1|1|0|false|false|1"
    )
    // a tail call: the caller's name is lost (lua.exe: a Lua function tail called, its getinfo "t")
    expect_result(
        t,
        L,
        "local function g()\n  local r = where()\n  return r\nend\nlocal function f() return g() end\nlocal r = f()\nreturn r",
        "|nil|Lua|t|2|1|4|0|false|true|1"
    )
    return .Ok
}

gets_and_sets_live_locals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    expect_result(t, L, "local a, b = 1, 'two'\nlocal c = {}\nlocal r = locals()\nreturn r", "a=1 b=two c=table")
    expect_result(
        t,
        L,
        "local function f(x, ...)\n  local y = 2\n  local r = locals()\n  return r\nend\nlocal r = f(1, 'a', 'b')\nreturn r",
        "x=1 (vararg table)=nil y=2 (vararg)=a (vararg)=b"
    )
    expect_result(t, L, "local a = 1\nlocal r = setlocal(1, 42)\nreturn r .. ' ' .. a", "a 42")
    expect_result(t, L, "local a = 1\nlocal r = setlocal(5, 42)\nreturn tostring(r)", "nil")
    return .Ok
}

/**
 * setown(v): lua_setlocal of its own slot 1 (a C function's, level 0) to "new", then "name top v", with name the
 * result or "nil", top the stack's height after the call, and v slot 1's value. Upstream gives "(C temporary) 1 new";
 * the port refuses C frames' slots, so "nil 2 <v>": nothing written, nothing popped.
 */
debug_setown :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ar : lua_Debug
    if lua_getstack(L, 0, &ar) == 0 {
        return luaL_error(L, "no frame")
    }
    lua_settop(L, 1)?
    _ = lua_pushstring(L, "new")?
    name := lua_setlocal(L, &ar, 1)
    top := lua_gettop(L)
    _ = lua_pushfstring(L, "%s %d %s", name or_else "nil", top, luaL_tolstring(L, 1, null)?)?
    return .Ok(1)
}

/** lua_setlocal on a C function's own slots: refused (an addition to upstream), the slot and the stack left. */
refuses_c_frame_slots #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    test_done(lua_register(L, "setown", debug_setown))
    expect_result(t, L, "return setown('old')", "nil 2 old")
    return .Ok
}

/**
 * getown(v): lua_getlocal of its own slot 1 (a C function's, level 0), then "name top", with name the result or "nil"
 * and top the stack's height after it. Upstream gives "(C temporary) 2" (the slot pushed); the port refuses C frames'
 * slots, so "nil 1": nothing pushed.
 */
debug_getown :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ar : lua_Debug
    if lua_getstack(L, 0, &ar) == 0 {
        return luaL_error(L, "no frame")
    }
    lua_settop(L, 1)?
    name := lua_getlocal(L, &ar, 1)
    top := lua_gettop(L)
    _ = lua_pushfstring(L, "%s %d", name or_else "nil", top)?
    return .Ok(1)
}

/**
 * lua_getlocal on a C function's own slots: refused (an addition to upstream, as lua_setlocal's), nothing pushed; a
 * Lua function's locals are still read (locals, above).
 */
getlocal_refuses_c_frame_slots #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    test_done(lua_register(L, "getown", debug_getown))
    expect_result(t, L, "return getown('old')", "nil 1")
    return .Ok
}

/** The hook's event names, by LUA_HOOK* number, as ldblib's hookf gives them. */
debug_hook_events :: string.["call", "return", "line", "count", "tail call"]

/**
 * A hook logging each event in a function of chunk "=t" as "event:currentline:name" into the registry's "hooklog",
 * space-separated, as the Lua hook of the lua.exe runs does.
 */
debug_log_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    _ = lua_getinfo(L, "nSl", ar)?
    if ar.source != "=t" {
        return .Ok
    }
    event := cast[usize](ar.event)
    if event >= debug_hook_events.count {
        return .Ok
    }
    _ = lua_getfield(L, LUA_REGISTRYINDEX, "hooklog")?
    sep := if lua_rawlen(L, -1) == 0 { "" } else { " " }
    _ = lua_pushfstring(L, "%s%s:%d:%s", sep, debug_hook_events[event], ar.currentline, ar.name or_else "nil")?
    lua_concat(L, 2)?
    lua_setfield(L, LUA_REGISTRYINDEX, "hooklog")?
    return .Ok
}

/** Runs code as "=t" on a new thread with debug_log_hook set for mask and count, expecting the hook's log. */
expect_hook_log :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code #escaping : string,
    mask : i32,
    count : i32,
    log : string,
    location := #caller_location
) {
    _ = test_ok(lua_pushstring(L, ""))
    test_done(lua_setfield(L, LUA_REGISTRYINDEX, "hooklog"))
    lua_sethook(L, debug_log_hook, mask, count)
    status := api_run(L, code, "=t")
    lua_sethook(L, null, 0, 0)
    testing.expect_eq(t, status, LUA_OK, "runs", location)
    test_done(lua_settop(L, 0))
    test_ok(lua_getfield(L, LUA_REGISTRYINDEX, "hooklog"))
    testing.expect_eq(t, api_top_text(L), log, "the hook's events", location)
    test_done(lua_settop(L, 0))
}

calls_hooks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    code :: "local x = 1\nlocal function f(a)\n  return a + 1\nend\nx = f(x)\nfor i = 1, 2 do\n  x = x + i\nend\n"
    expect_hook_log(
        t,
        L,
        code,
        LUA_MASKLINE,
        0,
        "line:1:nil line:4:nil line:5:nil line:3:f line:6:nil line:7:nil line:6:nil line:7:nil line:6:nil line:8:nil"
    )
    expect_hook_log(t, L, code, LUA_MASKCALL | LUA_MASKRET, 0, "call:1:nil call:3:f return:3:f return:8:nil")
    expect_hook_log(
        t,
        L,
        code,
        LUA_MASKCOUNT,
        1,
        "count:1:nil count:4:nil count:5:nil count:5:nil count:5:nil count:3:f count:3:f count:5:nil count:6:nil count:6:nil count:6:nil count:6:nil count:7:nil count:6:nil count:7:nil count:6:nil count:8:nil"
    )
    /*
     * With a count above 1, lua.exe can't serve: its hooks are Lua functions, whose own instructions run on the hooked
     * thread and count too (luaG_traceexec counts every traced instruction; luaD_hook only refuses the nested hook),
     * and whose returns reset L.oldpc (rethook). A C hook runs no instructions, so the events are every count-th of the
     * count-1 run above: instructions 4, 8, 12, 16 here, and 3, 6, 9, 12, 15 below, with the line events of the
     * call-return-line run (which lua.exe gives as below) around them, the count hook first, as luaG_traceexec calls it
     */
    expect_hook_log(t, L, code, LUA_MASKCOUNT, 4, "count:5:nil count:5:nil count:6:nil count:6:nil")
    expect_hook_log(
        t,
        L,
        code,
        LUA_MASKCALL | LUA_MASKRET | LUA_MASKLINE,
        0,
        "call:1:nil line:1:nil line:4:nil line:5:nil call:3:f line:3:f return:3:f line:6:nil line:7:nil line:6:nil line:7:nil line:6:nil line:8:nil return:8:nil"
    )
    expect_hook_log(
        t,
        L,
        code,
        LUA_MASKCALL | LUA_MASKRET | LUA_MASKLINE | LUA_MASKCOUNT,
        3,
        "call:1:nil line:1:nil line:4:nil count:5:nil line:5:nil call:3:f count:3:f line:3:f return:3:f count:6:nil line:6:nil count:6:nil line:7:nil line:6:nil count:7:nil line:7:nil line:6:nil line:8:nil return:8:nil"
    )
    expect_hook_log(
        t,
        L,
        "local function g() return 1 end\nlocal function f() return g() end\nf()\n",
        LUA_MASKCALL | LUA_MASKRET,
        0,
        "call:1:nil call:2:f tail call:1:nil return:1:nil return:3:nil"
    )
    expect_hook_log(
        t,
        L,
        "local function f(...)\n  return ...\nend\nf(1, 2)\n",
        LUA_MASKCALL | LUA_MASKRET | LUA_MASKLINE,
        0,
        "call:3:nil line:3:nil line:4:nil call:2:f line:2:f return:2:f return:4:nil"
    )
    expect_hook_log(
        t,
        L,
        "local t = setmetatable({}, {__index = function(t, k) return k end})\nlocal v = t.x\n",
        LUA_MASKCALL | LUA_MASKRET,
        0,
        "call:1:nil call:1:index return:1:index return:2:nil"
    )
    return .Ok
}

/*
 * luaL_traceback(L, L1, ...) names a level with no name from code through pushglobalfuncname, whose lua_getinfo(L,
 * "f", ar) reads the function of ar, a level of L1: in L1's stack (lua_Debug's i_L), not L's, where slot 1 holds a
 * table (the api review's probe, item 1). lua.exe: debug.traceback(co, nil, 0) of a coroutine whose body is an
 * anonymous function gives "function <t:1>".
 */
traceback_of_a_thread_reads_its_own_stack #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, luaL_newstate(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    test_ok(lua_getglobal(L, "string")) // L's slot 1: a table package.loaded has
    L1 := test_ok(lua_newthread(L))
    text :: "return function() coroutine.yield() end"
    testing.require_eq(t, test_ok(luaL_loadbufferx(L1, text, text.count, "=t", null)), LUA_OK, "loaded")?
    test_done(lua_call(L1, 0, 1)) // L1's slot 1: the body
    nres : i32 = 0
    testing.require_eq(t, test_ok(lua_resume(L1, L, 0, &nres)), LUA_YIELD, "suspended")?
    test_done(luaL_traceback(L, L1, null, 0))
    testing.expect_eq(
        t,
        vm_text(L, lua_gettop(L)),
        "stack traceback:\n\t[C]: in field 'yield'\n\tt:1: in function <t:1>",
        "the body, unnamed"
    )
    return .Ok
}

/*
 * lua_getinfo, lua_getlocal and lua_setlocal called on L with a level of another thread (lua_getstack(L1, ...)) read
 * and write that thread's stack, as upstream's pointers do (api review item 1). L's own slots hold tables where L1's
 * hold the coroutine's function and locals. The expectations are lua.exe's debug.getinfo(co, 1, "nSl"),
 * debug.getinfo(co, 0, "nSl"), debug.getlocal(co, 1, n), debug.setlocal(co, 1, 2, 40) and debug.traceback(co, nil, 0)
 * for the same coroutine.
 */
debug_interface_reads_another_threads_levels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, luaL_newstate(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    for slot in 0..<4 {
        test_ok(lua_getglobal(L, "string")) // L's slots 1 to 4: tables
    }
    L1 := test_ok(lua_newthread(L))
    text :: "return function(x)\n  local y = x + 1\n  coroutine.yield(y)\nend"
    testing.require_eq(t, test_ok(luaL_loadbufferx(L1, text, text.count, "=t", null)), LUA_OK, "loaded")?
    test_done(lua_call(L1, 0, 1)) // L1's slot 1: the body
    lua_pushinteger(L1, 5)
    nres : i32 = 0
    testing.require_eq(t, test_ok(lua_resume(L1, L, 1, &nres)), LUA_YIELD, "suspended")?
    ar : lua_Debug
    testing.require_eq(t, lua_getstack(L1, 1, &ar), 1, "level 1: the body")?
    testing.expect_eq(t, test_ok(lua_getinfo(L, "nSl", &ar)), 1, "options known")
    testing.expect_eq(t, ar.currentline, 3, "at the yield")
    testing.expect_eq(t, ar.source, "=t", "its source")
    testing.expect_eq(t, ar.what, "Lua", "a Lua function")
    testing.expect_eq(t, ar.linedefined, 1, "defined at line 1")
    testing.expect_eq(t, ar.lastlinedefined, 4, "to line 4")
    testing.expect(t, ar.name is_none, "no name: resume called it")
    testing.expect_eq(t, ar.namewhat, "", "nor what")
    ar0 : lua_Debug
    testing.require_eq(t, lua_getstack(L1, 0, &ar0), 1, "level 0: the yield")?
    testing.expect_eq(t, test_ok(lua_getinfo(L, "nSl", &ar0)), 1, "options known")
    testing.expect_eq(t, ar0.currentline, -1, "a C function has no line")
    testing.expect_eq(t, ar0.what, "C", "a C function")
    testing.expect_eq(t, ar0.name or_else "(none)", "yield", "named from the body's code")
    testing.expect_eq(t, ar0.namewhat, "field", "a field")
    top := lua_gettop(L)
    testing.expect_eq(t, lua_getlocal(L, &ar, 1) or_else "(none)", "x", "local 1")
    testing.expect_eq(t, vm_text(L, lua_gettop(L)), "5", "its value, pushed on L")
    testing.expect_eq(t, lua_getlocal(L, &ar, 2) or_else "(none)", "y", "local 2")
    testing.expect_eq(t, vm_text(L, lua_gettop(L)), "6", "its value")
    testing.expect(t, lua_getlocal(L, &ar, 3) is_none, "no local 3: the yield's frame starts there")
    test_done(lua_settop(L, top))
    lua_pushinteger(L, 40)
    testing.expect_eq(t, lua_setlocal(L, &ar, 2) or_else "(none)", "y", "set local 2")
    testing.expect_eq(t, lua_gettop(L), top, "popped from L")
    testing.expect_eq(t, lua_getlocal(L, &ar, 2) or_else "(none)", "y", "local 2 again")
    testing.expect_eq(t, vm_text(L, lua_gettop(L)), "40", "set in L1's stack")
    test_done(lua_settop(L, top))
    testing.expect_eq(t, test_ok(lua_getinfo(L, "f", &ar)), 1, "'f'")
    testing.expect_eq(t, lua_type(L, -1), LUA_TFUNCTION, "pushes L1's function on L")
    test_done(lua_settop(L, top))
    test_done(luaL_traceback(L, L1, null, 0))
    testing.expect_eq(
        t,
        vm_text(L, lua_gettop(L)),
        "stack traceback:\n\t[C]: in field 'yield'\n\tt:3: in function <t:1>",
        "lua.exe's debug.traceback(co, nil, 0)"
    )
    return .Ok
}
