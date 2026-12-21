package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of ldblib.hsc: each debug function through Lua snippets, with C lua.exe's output as the expectation (the
 * snippet loaded as "=snippet" by a runner, so names and lines agree). Where C's traceback shows the runner's frames
 * below the snippet's main chunk, the port's shows none, since the tests call the chunk from the host directly.
 */

/** The lines debug_reads_commands' host input gives, in turn. */
DEBUG_INPUT :: string.[
    "x = 1 + 1\n",
    "print(x)\n",
    "error(\"boom\")\n",
    "syntax(\n",
    "error(setmetatable({}, {__tostring = function () return \"obj\" end}))\n",
    "return 1, 2\n",
    "cont\n",
    "print(\"never\")\n"
]

/** debug_input's cursor: the next line of DEBUG_INPUT to give. */
DebugInput :: struct {
    next : usize,
}

/** The tests' lua_ReadFunction: DEBUG_INPUT's next line, as fgets reads one; 0 past the last. */
debug_input :: fn(ud : rawptr, buffer : mut u8[]) -> usize {
    input := cast[ptr[mut DebugInput]](ud)
    if input.next >= DEBUG_INPUT.count {
        return 0
    }
    line := DEBUG_INPUT[input.next]
    input.next += 1
    n : usize = 0
    for b in line {
        if n >= buffer.count {
            break
        }
        buffer[n] = cast[u8](b)
        n += 1
    }
    return n
}

/**
 * debug.debug: a prompt before each line, each run as "=(debug command)", errors written with luaL_tolstring, until
 * "cont"; a second call goes on reading where the first stopped, and ends at the input's end. As C lua.exe given
 * DEBUG_INPUT on standard input, its standard output and error together.
 */
debug_reads_commands #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture")?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    input := runtime.new(DebugInput)
    defer runtime.free(input)
    input.next = 0
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    lua_setwritef(L, snippet_write, capture)
    lua_setreadf(L, debug_input, input)
    test_done(luaL_openlibs(L))
    code :: "debug.debug() print('after') debug.debug() print('end')"
    status := test_ok(luaL_loadbufferx(L, code, code.count, "=snippet", null))
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 0, 0))
    }
    testing.expect_eq(t, status, LUA_OK, "the snippet runs")
    expected :: "lua_debug> lua_debug> 2\nlua_debug> (debug command):1: boom\n"
        + "lua_debug> (debug command):2: unexpected symbol near <eof>\nlua_debug> obj\nlua_debug> lua_debug> after\n"
        + "lua_debug> never\nlua_debug> end\n"
    testing.expect_eq(t, string_of(&capture.bytes[0], capture.count), expected, "prompts, output and errors")
    return .Ok
}

/** debug.debug with no host input (no lua_setreadf): the input has ended at once, after the prompt. */
debug_without_input_returns #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return expect_snippet(t, "debug.debug() print('back')", string.["lua_debug> back"])
}

/**
 * debug.getinfo: every option on a level and on a function, a C function, a thread's levels, a tail call, and the
 * errors.
 */
getinfo_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function f (a, b, ...)
        \\  local t = debug.getinfo(1, "SlnrtuL")
        \\  return t
        \\end
        \\local t = f(1, 2, 3)
        \\print(t.source, t.short_src, t.what, t.linedefined, t.lastlinedefined, t.currentline)
        \\print(t.nups, t.nparams, t.isvararg, t.name, t.namewhat, t.istailcall, t.extraargs, t.ftransfer, t.ntransfer)
        \\local lines = {}
        \\for l in pairs(t.activelines) do lines[#lines + 1] = l end
        \\print(#lines, t.activelines[2], t.activelines[3], t.activelines[4], t.activelines[1])
        \\local i = debug.getinfo(print)
        \\print(i.what, i.source, i.short_src, i.currentline, i.linedefined, i.nups, i.nparams, i.isvararg, i.func == print, i.name)
        \\print(debug.getinfo(100), pcall(debug.getinfo, 1, ">"), pcall(debug.getinfo, 1, "X"))
        \\print(pcall(debug.getinfo, {}))
        \\local co = coroutine.create(function (x) coroutine.yield(x) end)
        \\coroutine.resume(co, 10)
        \\local ci = debug.getinfo(co, 1, "Sl")
        \\print(ci and ci.currentline, debug.getinfo(co, 0, "n").name, debug.getinfo(co, 2))
        \\local function g () return debug.getinfo(1, "t") end
        \\local function h () return g() end
        \\local ti = h()
        \\print(ti.istailcall, ti.extraargs)
        \\print(debug.getinfo(1, "f").func ~= nil, debug.getinfo(1, "S").what)
    expected :: string.[
        "=snippet\tsnippet\tLua\t1\t4\t2",
        "1\t2\ttrue\tf\tlocal\tfalse\t0\t0\t0",
        "3\ttrue\ttrue\ttrue\tnil",
        "C\t=[C]\t[C]\t-1\t-1\t0\t0\ttrue\ttrue\tnil",
        "nil\tfalse\tfalse\tbad argument #2 to 'debug.getinfo' (invalid option)",
        "false\tbad argument #1 to 'debug.getinfo' (number expected, got table)",
        "15\tyield\tnil",
        "true\t0",
        "true\tmain"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * debug.getinfo's options cut at a '\0', '>' first (its own message) or later (lua_getinfo's), the empty options; and
 * getinfo and sethook given another thread: "f" and "L" moved from its stack, a function inspected through it, levels
 * past its ends, a dead thread, a hook that runs only in that thread (getinfo inside it reading that thread's levels),
 * a count hook, and gethook of a thread with none.
 */
getinfo_options_and_other_threads #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local t = debug.getinfo(1, "l\0X")
        \\print(t.currentline, t.source, t.what)
        \\print(pcall(debug.getinfo, 1, "S>"))
        \\print(pcall(debug.getinfo, 1, ">S"))
        \\print(pcall(debug.getinfo, print, ">S"))
        \\print(pcall(debug.getinfo, print, "S>"))
        \\local e = debug.getinfo(1, "")
        \\print(next(e))
        \\local function body (x)
        \\  coroutine.yield(x)
        \\end
        \\local co = coroutine.create(body)
        \\coroutine.resume(co, 1)
        \\local i = debug.getinfo(co, 1, "fLSl")
        \\print(i.func == body, i.currentline, i.what, i.activelines[10], i.activelines[11], i.activelines[9])
        \\local c0 = debug.getinfo(co, 0, "fn")
        \\print(c0.func == coroutine.yield, c0.name, c0.namewhat)
        \\print(debug.getinfo(co, 2), debug.getinfo(co, -1))
        \\local fi = debug.getinfo(co, body, "fS")
        \\print(fi.func == body, fi.linedefined, fi.lastlinedefined)
        \\print(pcall(debug.getinfo, co))
        \\print(pcall(debug.getinfo, co, 1, ">f"))
        \\print(pcall(debug.getinfo, co, 1, "fX"))
        \\print(debug.gethook(co))
        \\local ev = {}
        \\debug.sethook(co, function (e, l)
        \\  local d = debug.getinfo(2, "Sl")
        \\  ev[#ev + 1] = e .. ":" .. tostring(l) .. ":" .. tostring(d and d.currentline)
        \\end, "lr")
        \\print(debug.gethook() == nil, select(2, debug.gethook(co)), select(3, debug.gethook(co)))
        \\coroutine.resume(co)
        \\for k = 1, #ev do print(ev[k]) end
        \\print(coroutine.status(co), debug.getinfo(co, 0), debug.gethook(co) ~= nil)
        \\debug.sethook(co)
        \\print(debug.gethook(co))
        \\local co2 = coroutine.create(function () for k = 1, 3 do coroutine.yield(k) end end)
        \\local n = 0
        \\debug.sethook(co2, function () n = n + 1 end, "", 1)
        \\coroutine.resume(co2); coroutine.resume(co2)
        \\print(n > 0, debug.gethook() == nil, select(3, debug.gethook(co2)))
        \\local dead = coroutine.create(function () end)
        \\coroutine.resume(dead)
        \\print(debug.getinfo(dead, 0), debug.getinfo(dead, 1))
        \\print(debug.getinfo(coroutine.running(), 1, "l").currentline)
    expected :: string.[
        "1\tnil\tnil",
        "false\tbad argument #2 to 'debug.getinfo' (invalid option)",
        "false\tbad argument #2 to 'debug.getinfo' (invalid option '>')",
        "false\tbad argument #2 to 'debug.getinfo' (invalid option '>')",
        "false\tbad argument #2 to 'debug.getinfo' (invalid option)",
        "nil",
        "true\t10\tLua\ttrue\ttrue\tnil",
        "true\tyield\tfield",
        "nil\tnil",
        "true\t9\t11",
        "false\tbad argument #2 to 'debug.getinfo' (number expected, got no value)",
        "false\tbad argument #3 to 'debug.getinfo' (invalid option '>')",
        "false\tbad argument #3 to 'debug.getinfo' (invalid option)",
        "nil",
        "true\trl\t0",
        "return:nil:-1",
        "line:11:11",
        "return:nil:11",
        "dead\tnil\ttrue",
        "nil",
        "true\ttrue\t1",
        "nil\tnil",
        "44"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * debug.getlocal and setlocal: parameters, locals, varargs by negative index, a function's parameter names, a thread's,
 * and the errors.
 */
getlocal_and_setlocal_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function f (a, b, ...)
        \\  local c = a + b
        \\  print(debug.getlocal(1, 1), debug.getlocal(1, 2), debug.getlocal(1, 3))
        \\  print(debug.getlocal(1, -1), debug.getlocal(1, -2), debug.getlocal(1, -3))
        \\  print(debug.setlocal(1, 3, 99), c, debug.setlocal(1, 10, 1), debug.setlocal(1, -1, "v"))
        \\  print(debug.getlocal(1, -1), (debug.getlocal(2, 1)))
        \\  return c
        \\end
        \\local outer = 7
        \\f(1, 2, "x", "y")
        \\print(debug.getlocal(f, 1), debug.getlocal(f, 2), debug.getlocal(f, 3), debug.getlocal(print, 1))
        \\print(pcall(debug.getlocal, 100, 1))
        \\print(pcall(debug.setlocal, 100, 1, 1))
        \\print(pcall(debug.setlocal, 1, 1))
        \\local co = coroutine.create(function (p) local q = p * 2; coroutine.yield() end)
        \\coroutine.resume(co, 5)
        \\print(debug.getlocal(co, 1, 1), debug.getlocal(co, 1, 2), debug.setlocal(co, 1, 2, 0), debug.getlocal(co, 1, 2))
    expected :: string.[
        "a\tb\t(vararg table)\tnil",
        "(vararg)\t(vararg)\tnil",
        "(vararg table)\t3\tnil\t(vararg)",
        "(vararg)\tf",
        "a\tb\tnil\tnil",
        "false\tbad argument #1 to 'debug.getlocal' (level out of range)",
        "false\tbad argument #1 to 'debug.setlocal' (level out of range)",
        "false\tbad argument #3 to 'debug.setlocal' (value expected)",
        "p\tq\tq\tq\t0"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * debug.getlocal and debug.setlocal on a C function's slots ("(C temporary)"): nil, the slot neither read nor written
 * (an addition to upstream: C lua.exe reads and sets them, printing "(C temporary)" and the slot's value where these
 * lines have nil, "y" for "a", "ZZ" for "ABC"), from a gsub replacement function, a call hook and a suspended
 * coroutine's yield; but the call hook reads its argument, as C lua.exe does. A Lua function's temporaries, named
 * locals and varargs are read and set as C lua.exe does.
 */
getlocal_and_setlocal_refuse_c_temporaries #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local s = string.gsub("ab", "a", function ()
        \\  print(debug.getlocal(2, 1), select(2, debug.getlocal(2, 2)))
        \\  print(debug.setlocal(2, 1, "x"), debug.setlocal(2, 2, "y"), debug.setlocal(2, 9, 1))
        \\  print(debug.getlocal(2, 1), select(2, debug.getlocal(2, 2)))
        \\  return "A"
        \\end)
        \\print(s)
        \\local function peek ()
        \\  print(debug.getlocal(2, 1), debug.getlocal(2, 3))
        \\  print(debug.setlocal(2, 3, 42), debug.setlocal(2, 1, 5))
        \\  return 0
        \\end
        \\local function f ()
        \\  local a = 10
        \\  local r = math.max(a, peek())
        \\  return r, a
        \\end
        \\print(f())
        \\local function g (...)
        \\  print(debug.setlocal(1, -1, "v"), ...)
        \\end
        \\g("w", "z")
        \\debug.sethook(function (ev)
        \\  if debug.getinfo(2, "f").func == string.upper then
        \\    print(debug.getlocal(2, 1), debug.setlocal(2, 1, "zz"))
        \\  end
        \\end, "c")
        \\local u = string.upper("abc")
        \\debug.sethook()
        \\print(u)
        \\local co = coroutine.create(function (p) coroutine.yield(p, "k") end)
        \\coroutine.resume(co, "m")
        \\print(debug.getlocal(co, 0, 1), debug.getlocal(co, 0, 2), debug.setlocal(co, 0, 1, 1), debug.getlocal(co, 0, 1))
        \\print(coroutine.resume(co))
    expected :: string.[
        "nil",
        "nil\tnil\tnil",
        "nil",
        "Ab",
        "a\t(temporary)\t10",
        "(temporary)\ta",
        "42\t5",
        "(vararg)\tv\tz",
        "(C temporary)\tnil",
        "ABC",
        "nil\tnil\tnil\tnil",
        "true"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * The L7 review's box1.lua: a gsub replacement function finds the buffer's box among gsub's slots with debug.getlocal
 * and calls its __gc, which frees the block gsub goes on writing (heap corruption in C lua.exe, and in the port before
 * lua_getlocal refused C frames). Here getlocal finds no userdata, and gsub finishes.
 */
getlocal_cannot_reach_a_buffer_box #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local hits, seen = 0, 0
        \\local s = string.gsub(string.rep("a", 3000), "a", function(c)
        \\  for i = 1, 30 do
        \\    local n, v = debug.getlocal(2, i)
        \\    if n == nil then break end
        \\    seen = seen + 1
        \\    if type(v) == "userdata" then
        \\      local m = debug.getmetatable(v)
        \\      if m and m.__gc then m.__gc(v) hits = hits + 1 end
        \\    end
        \\  end
        \\  return string.rep("b", 50)
        \\end)
        \\print(hits, seen, #s, s == string.rep("b", 150000))
    expected :: string.["0\t0\t150000\ttrue"]
    return expect_snippet(t, code, expected)
}

/**
 * A call or return hook still reads the values its C function transfers (db.lua's "inspection of parameters/returned
 * values"): the arguments in the call hook, the results in the return hook, and nothing past them (upstream reads any
 * slot there: "(C temporary)").
 */
getlocal_reads_a_c_functions_transfers_in_its_hooks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local got = {}
        \\local function hook (event)
        \\  local ar = debug.getinfo(2, "rS")
        \\  if ar.what ~= "C" then return end
        \\  local t = {}
        \\  for i = ar.ftransfer, ar.ftransfer + ar.ntransfer - 1 do t[#t + 1] = select(2, debug.getlocal(2, i)) end
        \\  local past = debug.getlocal(2, ar.ftransfer + ar.ntransfer)
        \\  got[#got + 1] = event .. ":" .. table.concat(t, ",") .. ":" .. tostring(past) .. ":" .. tostring(debug.getlocal(2, 1))
        \\end
        \\debug.sethook(hook, "cr"); local x = select(2, 10, 20, 30); local y = math.max(4, 9); debug.sethook()
        \\for _, l in ipairs(got) do print(l) end
    expected :: string.[
        "return::nil:nil",
        "call:2,10,20,30:nil:(C temporary)",
        "return:20,30:nil:nil",
        "call:4,9:nil:(C temporary)",
        "return:9:nil:nil",
        "call::nil:nil"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * The L5 review's uaf.lua: a gsub replacement function unanchors the subject with debug.setlocal(2, 1, "x") and
 * collects; in C lua.exe (and the port before lua_setlocal refused C frames) str_gsub then reads the freed subject.
 * Here setlocal gives nil and gsub finishes on the live subject.
 */
setlocal_cannot_unanchor_gsub_subject #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local n, set = 0, false
        \\local r = string.gsub(string.rep("q", 1 << 24) .. "z", "^q", function ()
        \\  n = n + 1
        \\  if n == 1 then
        \\    set = debug.setlocal(2, 1, "x")
        \\    collectgarbage() collectgarbage()
        \\    local junk = {} for i = 1, 100 do junk[i] = string.rep("W", 1 << 20) .. i end
        \\  end
        \\  return "Q"
        \\end)
        \\print(set, #r, r:sub(1, 8), r:sub(-4), select(2, r:gsub("q", "")))
    expected :: string.["nil\t16777217\tQqqqqqqq\tqqqz\t16777215"]
    return expect_snippet(t, code, expected)
}

/** debug.getupvalue, setupvalue, upvalueid and upvaluejoin, on Lua and C closures, and the errors. */
upvalues_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local a, b = 1, 2
        \\local function f () return a + b end
        \\local function g () return b end
        \\print(debug.getupvalue(f, 1), debug.getupvalue(f, 2), debug.getupvalue(f, 3))
        \\print(debug.setupvalue(f, 1, 10), f(), debug.setupvalue(f, 5, 1))
        \\print(debug.upvalueid(f, 2) == debug.upvalueid(g, 1), debug.upvalueid(f, 1) == debug.upvalueid(g, 1), debug.upvalueid(f, 3))
        \\debug.upvaluejoin(f, 1, g, 1)
        \\print(f(), debug.upvalueid(f, 1) == debug.upvalueid(g, 1))
        \\print(pcall(debug.upvaluejoin, f, 9, g, 1))
        \\print(pcall(debug.upvaluejoin, print, 1, g, 1))
        \\local w = coroutine.wrap(function () end)
        \\print(debug.getupvalue(w, 1) == "", debug.getupvalue(w, 9))
        \\print(pcall(debug.getupvalue, 1, 1), pcall(debug.setupvalue, f, 1))
        \\print(type(debug.upvalueid(w, 1)), debug.upvalueid(print, 1))
        \\print(pcall(debug.upvalueid, w, 1.5))
    expected :: string.[
        "a\tb",
        "a\t12",
        "true\tfalse\tnil",
        "4\ttrue",
        "false\tbad argument #2 to 'debug.upvaluejoin' (invalid upvalue index)",
        "false\tbad argument #2 to 'debug.upvaluejoin' (invalid upvalue index)",
        "true",
        "false\tfalse\tbad argument #3 to 'debug.setupvalue' (value expected)",
        "userdata\tnil",
        "false\tbad argument #2 to 'debug.upvalueid' (number has no integer representation)"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * The L7 review's up1-up3.lua: debug.setupvalue on a C closure (gmatch's iterator, math.random, coroutine.wrap's
 * function) sets nothing and gives nothing, as for an upvalue that doesn't exist (an addition to upstream: C lua.exe
 * sets them, and then reads the table as gmatch's state, the random state or a thread: access violations). Each
 * function still works after, getupvalue still reads a C closure's upvalues, and a Lua closure's are set.
 */
setupvalue_refuses_c_closures #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local it = string.gmatch("abc", "a")
        \\print(select("#", debug.setupvalue(it, 3, {})), select("#", debug.setupvalue(it, 1, 5)), it())
        \\print(debug.getupvalue(it, 1))
        \\print(select("#", debug.setupvalue(math.random, 1, {})), math.type(math.random(1, 10)))
        \\local w = coroutine.wrap(function () return 7 end)
        \\print(select("#", debug.setupvalue(w, 1, {})), w())
        \\local x = 1
        \\local function f () return x end
        \\print(debug.setupvalue(f, 1, 2), f())
    expected :: string.["0\t0\ta", "\tabc", "0\tinteger", "0\t7", "x\t2"]
    return expect_snippet(t, code, expected)
}

/**
 * debug.getregistry, getmetatable and setmetatable past __metatable and on a type, and getuservalue/setuservalue on
 * non-userdata.
 */
registry_metatables_and_uservalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(debug.getregistry() ~= nil, type(debug.getregistry()))
        \\print(debug.getmetatable(1), debug.getmetatable("") == getmetatable(""))
        \\local t = setmetatable({}, {__metatable = "locked"})
        \\print(getmetatable(t), type(debug.getmetatable(t)))
        \\print(debug.setmetatable(10, {__index = {x = 5}}), (10).x)
        \\debug.setmetatable(10, nil)
        \\print(pcall(debug.setmetatable, 1, 2), pcall(debug.getmetatable))
        \\print(debug.getuservalue(1), debug.getuservalue({}, 2))
        \\print(pcall(debug.setuservalue, {}, 1), pcall(debug.setuservalue))
    expected :: string.[
        "true\ttable",
        "nil\ttrue",
        "locked\ttable",
        "10\t5",
        "false\tfalse\tbad argument #1 to 'debug.getmetatable' (value expected)",
        "nil\tnil",
        "false\tfalse\tbad argument #1 to 'debug.setuservalue' (userdata expected, got no value)"
    ]
    return expect_snippet(t, code, expected)
}

/** debug.traceback: levels, a message, non-string messages, a thread's, and a deep stack's skipped levels. */
db_traceback_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function lvl3 () return debug.traceback("msg", 1) end
        \\local function lvl2 () return lvl3() .. "" end
        \\print(lvl2())
        \\print(debug.traceback())
        \\print(debug.traceback(nil, 2))
        \\print(debug.traceback(12))
        \\print(debug.traceback({}) ~= nil, type(debug.traceback({})))
        \\print(debug.traceback("a\nb", 50))
        \\local co = coroutine.create(function () local x = 1; coroutine.yield() end)
        \\coroutine.resume(co)
        \\print(debug.traceback(co))
        \\print(debug.traceback(co, "hi", 1))
        \\print(debug.traceback(co, nil, 1))
        \\local function rec (n) if n == 0 then return debug.traceback("deep") end return (rec(n - 1)) end
        \\print(rec(30))
    expected :: string.[
        "msg",
        "stack traceback:",
        "\tsnippet:1: in upvalue 'lvl3'",
        "\tsnippet:2: in local 'lvl2'",
        "\tsnippet:3: in main chunk",
        "stack traceback:",
        "\tsnippet:4: in main chunk",
        "stack traceback:",
        "12",
        "stack traceback:",
        "\tsnippet:6: in main chunk",
        "true\ttable",
        "a",
        "b",
        "stack traceback:",
        "stack traceback:",
        "\t[C]: in field 'yield'",
        "\tsnippet:9: in function <snippet:9>",
        "hi",
        "stack traceback:",
        "\tsnippet:9: in function <snippet:9>",
        "stack traceback:",
        "\tsnippet:9: in function <snippet:9>",
        "deep",
        "stack traceback:",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\t...\t(skipping 10 levels)",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in upvalue 'rec'",
        "\tsnippet:14: in local 'rec'",
        "\tsnippet:15: in main chunk"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * debug.sethook and gethook: call, return, line and count events in order and counted exactly, a thread's hook, tail
 * calls, getinfo inside a hook, and the errors.
 */
hooks_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local events = {}
        \\local function hook (ev, line) events[#events + 1] = ev .. ":" .. tostring(line) end
        \\local function add (a, b)
        \\  return a + b
        \\end
        \\debug.sethook(hook, "crl")
        \\local x = add(1, 2)
        \\debug.sethook()
        \\for i = 1, #events do print(events[i]) end
        \\print(debug.gethook())
        \\debug.sethook(hook, "cr", 0)
        \\print(select(2, debug.gethook()), select(3, debug.gethook()), debug.gethook() == hook)
        \\debug.sethook(hook, "l", 3)
        \\print(select(2, debug.gethook()), select(3, debug.gethook()))
        \\debug.sethook()
        \\local count = 0
        \\debug.sethook(function (ev) count = count + 1 end, "", 1)
        \\local s = 0
        \\for i = 1, 10 do s = s + i end
        \\debug.sethook()
        \\print(count)
        \\count = 0
        \\debug.sethook(function (ev) count = count + 1 end, "", 7)
        \\for i = 1, 100 do s = s + i end
        \\debug.sethook()
        \\print(count)
        \\local co = coroutine.create(function () local y = 1; coroutine.yield(); y = 2 end)
        \\local ce = {}
        \\debug.sethook(co, function (ev, l) ce[#ce + 1] = ev .. ":" .. tostring(l) end, "lr")
        \\print(debug.gethook() == nil, select(2, debug.gethook(co)))
        \\coroutine.resume(co); coroutine.resume(co)
        \\for i = 1, #ce do print(ce[i]) end
        \\events = {}
        \\debug.sethook(hook, "c")
        \\local z = (function (...) return select("#", ...) end)(1, 2)
        \\local function tail () return add(1, 1) end
        \\tail()
        \\debug.sethook()
        \\for i = 1, #events do print(events[i]) end
        \\local depth = 0
        \\debug.sethook(function () depth = depth + 1; if depth == 1 then local d = debug.getinfo(2, "Sl"); print("in hook", d.currentline, d.short_src) end end, "l")
        \\local w = 1
        \\debug.sethook()
        \\print(pcall(debug.sethook, hook))
        \\print(pcall(debug.sethook, 1, "c"))
    expected :: string.[
        "return:nil",
        "line:7",
        "call:nil",
        "line:4",
        "return:nil",
        "line:8",
        "call:nil",
        "nil",
        "cr\t0\ttrue",
        "l\t3",
        "28",
        "67",
        "true\trl\t0",
        "line:27",
        "return:nil",
        "return:nil",
        "call:nil",
        "call:nil",
        "call:nil",
        "tail call:nil",
        "call:nil",
        "in hook\t42\tsnippet",
        "false\tbad argument #2 to 'debug.sethook' (string expected, got no value)",
        "false\tbad argument #1 to 'debug.sethook' (function expected, got number)"
    ]
    return expect_snippet(t, code, expected)
}
