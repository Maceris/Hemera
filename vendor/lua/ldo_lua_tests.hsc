package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * End-to-end tests of ldo.hsc: Lua chunks loaded with lua_load and run with lua_pcall or lua_resume, so calls go
 * through luaD_precall, luaD_pretailcall and luaD_poscall from the VM. Each expectation is what the reference lua.exe
 * (D:\Documents\Programming\lua\build\jumptable) gives for the same chunk, named "=test".
 */

/** Loads src as chunk "=test" and calls it protected, keeping all its results above the stack's base (slot 1 on). */
ldo_run_chunk :: fn(L : ptr[mut lua_State], src #escaping : string) -> i32 {
    chunk := runtime.new(ChunkText)
    defer runtime.free(chunk)
    chunk.text = src
    status := test_ok(lua_load(L, read_chunk, cast[rawptr](chunk), "=test", null))
    if status != LUA_OK {
        return status
    }
    return test_ok(lua_pcall(L, 0, LUA_MULTRET, 0))
}

/** Loads src as chunk "=test" on L, leaving the function on L's top; the load must succeed. */
ldo_load_chunk :: fn(L : ptr[mut lua_State], src #escaping : string) {
    chunk := runtime.new(ChunkText)
    defer runtime.free(chunk)
    chunk.text = src
    if test_ok(lua_load(L, read_chunk, cast[rawptr](chunk), "=test", null)) != LUA_OK {
        abort_state("ldo_load_chunk: the chunk doesn't load")
    }
}

/** Whether stack slot o holds integer v. */
ldo_is_int :: fn(L : ptr[mut lua_State], o : StkId, v : lua_Integer) -> bool {
    return ttisinteger(s2v(L, o)) && ivalue(s2v(L, o)) == v
}

/*
 * Lua calls of every arity: a vararg function adjusted to 3 values (1, 2, nil) and expanded into a constructor (3
 * values); fixed parameters with extra arguments ("1 2 3"). lua.exe: "1 2 nil 3" and "1 2 3".
 */
lua_calls_adjust_their_results #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    src :: "local function f(...) return ... end local a, b, c = f(1, 2) local t = {f(1, 2, 3)} return a, b, c, #t"
    testing.expect_eq(t, ldo_run_chunk(L, src), LUA_OK, "runs")
    testing.expect_eq(t, L.top.p, cast[StkId](5), "4 results")
    testing.expect(
        t,
        ldo_is_int(L, 1, 1) && ldo_is_int(L, 2, 2) && ttisnil(s2v(L, 3)) && ldo_is_int(L, 4, 3),
        "1 2 nil 3"
    )
    L.top.p = 1
    testing.expect_eq(
        t,
        ldo_run_chunk(L, "local function f(a, ...) local x, y = ... return a, x, y end return f(1, 2, 3, 4)"),
        LUA_OK,
        "runs"
    )
    testing.expect_eq(t, L.top.p, cast[StkId](4), "3 results")
    testing.expect(t, ldo_is_int(L, 1, 1) && ldo_is_int(L, 2, 2) && ldo_is_int(L, 3, 3), "1 2 3")
    L.top.p = 1
    close_counted(t, counted)
    return .Ok
}

/** 100000 tail calls reuse one frame: "done", and the stack stays small. */
tail_calls_run_in_constant_stack #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    src :: "local function loop(n) if n == 0 then return 'done' end return loop(n - 1) end return loop(100000)"
    testing.expect_eq(t, ldo_run_chunk(L, src), LUA_OK, "runs")
    testing.expect_eq(t, string_at(L, 1), "done", "its result")
    testing.expect(t, stacksize(L) < 200, "no growth")
    L.top.p = 1
    close_counted(t, counted)
    return .Ok
}

/*
 * Unbounded Lua recursion raises "test:1: stack overflow" (lua.exe's message), the stack shrinks back afterwards,
 * and the state runs the next chunk. Calling nil names the variable (luaG_callerror), as lua.exe.
 */
lua_errors_through_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        return testing.skip(t, "LUA_HARDSTACKTESTS: a stack overflow moves the whole stack at each call (quadratic)")
    }
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    testing.expect_eq(t, ldo_run_chunk(L, "local function f() return 1 + f() end return f()"), LUA_ERRRUN, "overflows")
    testing.expect_eq(t, string_at(L, 1), "test:1: stack overflow", "the message")
    testing.expect(t, stacksize(L) < MAXSTACK, "shrunk back")
    L.top.p = 1
    testing.expect_eq(t, ldo_run_chunk(L, "local x = nil; return x()"), LUA_ERRRUN, "calls nil")
    testing.expect_eq(t, string_at(L, 1), "test:1: attempt to call a nil value (local 'x')", "the message")
    L.top.p = 1
    testing.expect_eq(t, ldo_run_chunk(L, "return 40 + 2"), LUA_OK, "runs after")
    testing.expect(t, ldo_is_int(L, 1, 42), "42")
    L.top.p = 1
    close_counted(t, counted)
    return .Ok
}

/** Counts call hooks in note 0 and return hooks in note 1. */
count_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    if ar.event == LUA_HOOKCALL || ar.event == LUA_HOOKTAILCALL {
        note(L, 0, noted(L, 0) + 1)
    }
    else if ar.event == LUA_HOOKRET {
        note(L, 1, noted(L, 1) + 1)
    }
    return .Ok
}

/*
 * Call and return hooks see each Lua call: the chunk and two calls of f, three of each (lua.exe's debug.sethook with
 * "cr" counts the same, less its own sethook calls).
 */
hooks_see_lua_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    clear_notes(L)
    ldo_load_chunk(L, "local function f() end f() f()")
    lua_sethook(L, count_hook, LUA_MASKCALL | LUA_MASKRET, 0)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_OK, "runs")
    lua_sethook(L, null, 0, 0)
    testing.expect_eq(t, noted(L, 0), cast[u8](3), "three calls")
    testing.expect_eq(t, noted(L, 1), cast[u8](3), "three returns")
    close_counted(t, counted)
    return .Ok
}

/**
 * A to-be-closed variable in Lua is closed when its block ends, once (note 0), with the value alone (lua.exe: 1 arg).
 */
lua_closes_its_variables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    clear_notes(L)
    ldo_load_chunk(L, "local t = ... do local x <close> = t end return 1")
    sethvalue2s(L, L.top.p, closable_by(L, close_recorder))
    L.top.p += 1
    testing.expect_eq(t, test_ok(lua_pcall(L, 1, 1, 0)), LUA_OK, "runs")
    testing.expect_eq(t, noted(L, 0), cast[u8](1), "closed once")
    testing.expect_eq(t, noted(L, 1), cast[u8](1), "with the value alone")
    testing.expect(t, ldo_is_int(L, 1, 1), "then returns")
    L.top.p = 1
    close_counted(t, counted)
    return .Ok
}

/** Yields its arguments (coroutine.yield without the library). */
yield_args :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return lua_yield(L, test_nargs(L))
}

/*
 * A Lua coroutine body yields through a C function, and the next resume's value comes back as that call's result:
 * resume(y, 5) yields 5, resume(10) ends with 10 + 1.
 */
lua_coroutines_yield_and_resume #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    co := test_ok(lua_newthread(L))
    ldo_load_chunk(co, "local y, v = ... local r = y(v) return r + 1")
    push_cfunction(co, yield_args)
    push_int(co, 5)
    n : i32 = 0
    testing.expect_eq(t, test_ok(lua_resume(co, L, 2, &n)), LUA_YIELD, "yields")
    testing.expect_eq(t, n, 1, "one value")
    testing.expect(t, ldo_is_int(co, co.top.p - 1, 5), "5")
    co.top.p -= cast[StkId](n)
    push_int(co, 10)
    testing.expect_eq(t, test_ok(lua_resume(co, L, 1, &n)), LUA_OK, "ends")
    testing.expect_eq(t, n, 1, "one result")
    testing.expect(t, ldo_is_int(co, co.top.p - 1, 11), "11")
    close_counted(t, counted)
    return .Ok
}

/*
 * Errors through pcall and xpcall: the error object, a message handler's result, a handler overflowing the
 * stack again ("error in error handling"), pcall's own argument error, and __call through pcall. Expected: C lua.exe's
 * output.
 */
lua_errors_through_pcall #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        return testing.skip(t, "LUA_HARDSTACKTESTS: a stack overflow moves the whole stack at each call (quadratic)")
    }
    code : string :
        \\print(pcall(error, "x"))
        \\print(pcall(function() error({}) end) == false)
        \\print(select(2, pcall(function() local a = nil; return a.b end)))
        \\print(xpcall(function() error("e", 0) end, function(m) return "h:" .. m end))
        \\print(select(2, xpcall(function() local function f() return 1 + f() end return f() end, function(m) local function g() return 1 + g() end return g() end)))
        \\print(pcall(pcall))
        \\local t = setmetatable({}, {__call = function(self, a, b) return a + b end})
        \\print(t(1, 2), pcall(t, 3, 4))
        \\print(select('#', pcall(function() return 1, 2, 3 end)))
    expected :: string.[
        "false\tx",
        "true",
        "snippet:3: attempt to index a nil value (local 'a')",
        "false\th:e",
        "error in error handling",
        "false\tbad argument #1 to 'pcall' (value expected)",
        "3\ttrue\t7",
        "4"
    ]
    return expect_snippet(t, code, expected)
}

/*
 * Coroutines: yields across pcall (lua_pcallk's continuation: finishpcallk after a yield and after an error),
 * to-be-closed variables closed by coroutine.close and by a coroutine closing itself (lua_closethread),
 * isyieldable, and resume's errors. Expected: C lua.exe's output.
 */
lua_coroutines_and_yields_across_pcall #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local co = coroutine.wrap(function(a)
        \\  local ok, v = pcall(function() local x = coroutine.yield(a + 1); error("in " .. x, 0) end)
        \\  print("caught", ok, v)
        \\  local y = coroutine.yield("second")
        \\  return y * 2
        \\end)
        \\print(co(1)) print(co("e")) print(co(21))
        \\local co2 = coroutine.create(function() local x <close> = setmetatable({}, {__close = function(o, e) print("closing", e) end}) coroutine.yield(1) error("boom", 0) end)
        \\print(coroutine.resume(co2)) print(coroutine.resume(co2)) print(coroutine.status(co2))
        \\local co3 = coroutine.create(function() local x <close> = setmetatable({}, {__close = function() print("closed by close") end}) coroutine.yield() end)
        \\coroutine.resume(co3) print(coroutine.close(co3))
        \\local co4 = coroutine.create(function() local x <close> = setmetatable({}, {__close = function() print("closed itself") end}) coroutine.close(coroutine.running()) print("not here") end)
        \\print(coroutine.resume(co4)) print(coroutine.status(co4))
        \\print(coroutine.isyieldable(), coroutine.resume(coroutine.create(function() return coroutine.isyieldable() end)))
        \\local c5 = coroutine.create(function() local ok, v = pcall(coroutine.yield, 5) return ok, v, "after" end)
        \\print(coroutine.resume(c5)) print(coroutine.resume(c5, 6))
        \\print(coroutine.close(co2))
        \\print(select(2, coroutine.resume(coroutine.wrap(function() end))))
    expected :: string.[
        "2",
        "caught\tfalse\tin e",
        "second",
        "42",
        "true\t1",
        "false\tboom",
        "dead",
        "closed by close",
        "true",
        "closed itself",
        "true",
        "dead",
        "false\ttrue\ttrue",
        "true\t5",
        "true\ttrue\t6\tafter",
        "closing\tboom",
        "false\tboom",
        "ERROR: snippet:18: bad argument #1 to 'resume' (thread expected, got function)"
    ]
    return expect_snippet(t, code, expected)
}

/*
 * The stack grows for deep recursion (10000 frames) and long varargs (200), overflows with "stack overflow",
 * and works again after; calls adjust their results. Expected: C lua.exe's output.
 */
lua_stack_grows_and_shrinks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        return testing.skip(t, "LUA_HARDSTACKTESTS: a stack overflow moves the whole stack at each call (quadratic)")
    }
    code : string :
        \\local function depth(n) if n == 0 then return 0 end return 1 + depth(n - 1) end
        \\print(depth(10000))
        \\local function count(n, ...) if n == 0 then return select('#', ...) end return count(n - 1, n, ...) end
        \\print(count(200))
        \\print(select(2, pcall(function() local function f() return 1 + f() end return f() end)))
        \\print(depth(100))
        \\local function f(a, b, c) return c, b, a end
        \\print(f(1), f(1, 2, 3, 4))
        \\print((f(1, 2, 3)))
    expected :: string.["10000", "200", "snippet:5: stack overflow", "100", "nil\t3\t2\t1", "3"]
    return expect_snippet(t, code, expected)
}

/** A count hook that yields: the coroutine suspends before the instruction and goes on with it when resumed. */
ldo_count_yield_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    if ar.event == LUA_HOOKCOUNT {
        _ = lua_yield(L, 0)?
    }
    return .Ok
}

/*
 * A count hook yielding on every instruction (lua_yieldk from a hook: CIST_HOOKYIELD, resume's isLua branch) still
 * runs the chunk to its end with the right result.
 */
count_hook_yields_every_instruction #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    co := test_ok(lua_newthread(L))
    ldo_load_chunk(co, "local s = 0 for i = 1, 3 do s = s + i end local t = {} t.x = s return t.x, 'end'")
    lua_sethook(co, ldo_count_yield_hook, LUA_MASKCOUNT, 1)
    n : i32 = -1
    yields := 0
    status := LUA_YIELD
    loop {
        status = test_ok(lua_resume(co, L, 0, &n))
        if status != LUA_YIELD || yields > 1000 {
            break
        }
        testing.expect_eq(t, n, 0, "a hook yields no values")
        yields += 1
    }
    testing.expect_eq(t, status, LUA_OK, "ends")
    testing.expect(t, yields > 10, "yielded at the instructions")
    testing.expect_eq(t, n, 2, "two results")
    testing.expect(t, ldo_is_int(co, co.top.p - 2, 6), "the sum")
    testing.expect_eq(t, string_at(co, co.top.p - 1), "end", "and the string")
    close_counted(t, counted)
    return .Ok
}

/** Logs each call/return of chunk "=t" as "event:name:ftransfer:ntransfer" into the registry's "hooklog". */
ldo_transfer_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    _ = lua_getinfo(L, "rnS", ar)?
    if ar.source != "=t" {
        return .Ok
    }
    event := cast[usize](ar.event)
    if event >= debug_hook_events.count {
        return .Ok
    }
    _ = lua_getfield(L, LUA_REGISTRYINDEX, "hooklog")?
    sep := if lua_rawlen(L, -1) == 0 { "" } else { " " }
    _ = lua_pushfstring(
        L,
        "%s%s:%s:%d:%d",
        sep,
        debug_hook_events[event],
        ar.name or_else "nil",
        cast[i32](ar.ftransfer),
        cast[i32](ar.ntransfer)
    )?
    lua_concat(L, 2)?
    lua_setfield(L, LUA_REGISTRYINDEX, "hooklog")?
    return .Ok
}

ldo_expect_transfer_log :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code #escaping : string,
    log : string,
    location := #caller_location
) {
    _ = test_ok(lua_pushstring(L, ""))
    test_done(lua_setfield(L, LUA_REGISTRYINDEX, "hooklog"))
    lua_sethook(L, ldo_transfer_hook, LUA_MASKCALL | LUA_MASKRET, 0)
    status := api_run(L, code, "=t")
    lua_sethook(L, null, 0, 0)
    testing.expect_eq(t, status, LUA_OK, "runs", location)
    test_done(lua_settop(L, 0))
    test_ok(lua_getfield(L, LUA_REGISTRYINDEX, "hooklog"))
    testing.expect_eq(t, api_top_text(L), log, "the hook's transfers", location)
    test_done(lua_settop(L, 0))
}

/*
 * lua_getinfo's 'r' in call and return hooks: vararg functions' returns (rethook's PF_VAHID delta), fixed ones, a
 * return through a to-be-closed variable (moveresults' rethook), and a tail call. lua.exe's debug.getinfo(2, "rnS")
 * in a "cr" hook on a coroutine gives these (the main chunk's call as "call:nil:1:0" is lua.exe's too).
 */
hooks_see_transferred_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    ldo_expect_transfer_log(
        t,
        L,
        "local function f(a, ...) return ... end\nf(1, 2, 3)\n",
        "call:nil:1:0 call:f:1:1 return:f:3:2 return:nil:2:0"
    )
    ldo_expect_transfer_log(
        t,
        L,
        "local function g(a, b) return a, b, 3 end\ng(1, 2)\n",
        "call:nil:1:0 call:g:1:2 return:g:3:3 return:nil:2:0"
    )
    ldo_expect_transfer_log(
        t,
        L,
        "local function h(...) local x <close> = nil; return 1, ... end\nh(7, 8)\n",
        "call:nil:1:0 call:h:1:0 return:h:3:3 return:nil:2:0"
    )
    ldo_expect_transfer_log(
        t,
        L,
        "local function k(...) return select('#', ...) end\nlocal function j(...) return k(...) end\nj(4, 5, 6)\n",
        "call:nil:1:0 call:j:1:0 tail call:nil:1:0 return:nil:2:1 return:nil:3:0"
    )
    return .Ok
}

/** A C function marking its first argument to be closed, then returning 10 and 20 (lua_toclose). */
ldo_tbc_cfunc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_toclose(L, 1)?
    lua_pushinteger(L, 10)
    lua_pushinteger(L, 20)
    return .Ok(2)
}

/*
 * A C function's to-be-closed variable whose __close yields while the function returns (moveresults: CIST_CLSRET,
 * then finishCcall redoing luaD_poscall on the next resume). Upstream: the first resume yields "closing", the second
 * gives the function's two results through the Lua caller.
 */
c_tbc_close_yields_as_it_returns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, debug_run_state(), "a state")?
    defer lua_close(L)
    test_done(lua_register(L, "tbcf", ldo_tbc_cfunc))
    co := test_ok(lua_newthread(L))
    ldo_load_chunk(
        co,
        "local mt = {__close = function(o, e) coroutine.yield('closing', e) end}\nlocal a, b = tbcf(setmetatable({}, mt))\nreturn a, b, 'end'"
    )
    n : i32 = -1
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_YIELD, "the __close yields")
    testing.expect_eq(t, n, 2, "two values")
    testing.expect_eq(t, string_at(co, co.top.p - 2), "closing", "its first")
    testing.expect(t, ttisnil(s2v(co, co.top.p - 1)), "no error")
    co.top.p -= 2
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_OK, "then returns")
    testing.expect_eq(t, n, 3, "three results")
    testing.expect(t, ldo_is_int(co, co.top.p - 3, 10) && ldo_is_int(co, co.top.p - 2, 20), "10 and 20")
    testing.expect_eq(t, string_at(co, co.top.p - 1), "end", "and the chunk's own")
    return .Ok
}

/*
 * A coroutine closing itself inside a non-yieldable pcall, during a __close of an erroring pcall, with a __close that
 * raises, and twice over; yields in the __close of nested yieldable pcalls; an xpcall handler that yields.
 * testdata/ldo/selfclose.lua against lua.exe's output (vm_expect_script; the calls review's co2.lua), with upstream's
 * fixes for 5.5.1 bugs 4 and 6: closing itself where it can't yield is an error, "cannot close self when
 * non-yieldable". C Lua 5.5.1 still closes the coroutine there (its output differs in the three cases that do).
 */
coroutines_closing_themselves #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return vm_expect_script(
        t,
        "selfclose",
        #file_data("testdata/ldo/selfclose.lua"),
        #file_data("testdata/ldo/selfclose.ref")
    )
}

/*
 * Error positions far into a chunk, where the line information has absolute entries (gaps of over 127 lines, runs
 * of over 128 instructions): luaG_getfuncline's search. testdata/ldo/lines.lua against lua.exe's output.
 */
lines_past_absolute_line_info #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return vm_expect_script(t, "lines", #file_data("testdata/ldo/lines.lua"), #file_data("testdata/ldo/lines.ref"))
}
