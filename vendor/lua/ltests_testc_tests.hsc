package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of ltests_testc.hsc: T.testC scripts, a group of runC's instructions each, and the other T functions it
 * owns, run as Lua snippets (expect_testc_snippet), with the C T build's output for the same snippets (ltests.c's
 * lua.exe) as the expectation.
 */

/**
 * Opens the T library's testC part for these tests: a table of testc_funcs, with the status names registered.
 *
 * Upstream: luaB_opentests opens all of T; ltests.hsc's needs a test build's debug allocator, which these tests don't
 * run under.
 */
testc_open :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, testc_funcs)?
    regcodes(L)?
    return .Ok(1)
}

/**
 * expect_snippet (lbaselib_tests.hsc) with T loaded as a module (luaL_requiref, so an argument error names
 * 'T.testC' as upstream's does): runs code as "=snippet" and checks its output, line by line, is expected.
 */
expect_testc_snippet :: fn(
    t : ptr[mut testing.T],
    code #escaping : string,
    expected : string[],
    location := #caller_location
) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture", location)?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    L := state_for_tests() or_return testing.require(t, false, "a state", location)
    defer lua_close(L)
    lua_setwritef(L, snippet_write, capture)
    lua_setwarnf(L, snippet_warn, capture)
    test_done(luaL_openlibs(L), location)
    test_done(luaL_requiref(L, "T", testc_open, 1), location)
    test_done(lua_pop(L, 1), location)
    status := test_ok(luaL_loadbufferx(L, code, code.count, "=snippet", null), location)
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 0, 0), location)
    }
    if status != LUA_OK {
        snippet_append(capture, "ERROR: ")
        snippet_append(capture, test_ok(lua_tostring(L, -1), location) or_else "(not a string)")
        snippet_append(capture, "\n")
    }
    testing.expect(t, capture.count < capture.bytes.count, "the output fits the capture", location)
    output := string_of(&capture.bytes[0], capture.count)
    // Each line of output against expected's, then the counts
    line_start : usize = 0
    line : usize = 0
    for i in 0..<output.count {
        if output[i] == '\n' && line_start <= i {
            // Bounds: line_start is past an earlier newline, so at most i
            got := output[line_start..<i]
            if line < expected.count {
                testing.expect_eq(t, got, expected[line], "an output line", location)
            }
            else {
                testing.expect_eq(t, got, "", "no more lines than expected", location)
            }
            line += 1
            line_start = i + 1
        }
    }
    testing.expect_eq(t, line_start, output.count, "the output ends with a newline", location)
    testing.expect_eq(t, line, expected.count, "as many lines as expected", location)
    return .Ok
}

/**
 * settop, gettop, absindex, push*, insert, remove, replace, copy, rotate and return, as api.lua's first checks; numbers
 * read with '.', '*', '!G' and '-'; comments and delimiters; the script's own errors ("number expected", "unknown
 * instruction", "unfinished string") raised in L.
 */
testc_stack_instructions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(T.testC("settop 10; absindex -1; return 1"))
        \\print(T.testC("settop 5; absindex -5; return 1"))
        \\print(T.testC("settop 10; absindex R; return 1") < -10)
        \\print(T.testC("pushnum 1; pushnum 2; pushnum 3; return 2"))
        \\print(T.testC("pushbool 1; pushbool 2; pushbool 0; return 3"))
        \\print(T.testC"pushbool 0; pushbool 10; pushnil;\
        \\                      tobool -3; tobool -3; tobool -3; return 3")
        \\print(T.testC("gettop; return 2", 10, 20, 30, 40))
        \\print(T.testC("settop 5; return *", 2, 3))
        \\print(select('#', T.testC("settop 0; settop 15; return 10", 3, 1, 23)))
        \\print(T.testC("remove -2; return *", 2, 3, 4))
        \\print(T.testC("insert -1; return *", 2, 3))
        \\print(T.testC("insert 3; return *", 2, 3, 4, 5))
        \\print(T.testC("replace 2; return *", 2, 3, 4, 5))
        \\print(T.testC("replace -2; return *", 2, 3, 4, 5))
        \\print(T.testC("remove 3; return *", 2, 3, 4, 5))
        \\print(T.testC("copy 3 4; return *", 2, 3, 4, 5))
        \\print(T.testC("copy -3 -1; return *", 2, 3, 4, 5))
        \\for i = -6, 6 do
        \\  print(T.testC(string.format("rotate 2 %d; return 7", i), 10, 20, 30, 40, 50, 60))
        \\end
        \\print(T.testC("rotate -2 1; return *", 10, 20, 30, 40))
        \\print(T.testC("rotate 5 -1; return *", 10, 20, 30, 40))
        \\print(T.testC("pushint 5 # a comment\n pushint -7, pushnum 2; return 3"))
        \\print(T.testC("pushint 3; pushint 4; pushint .; return *"))
        \\print(T.testC("pushint !G; pushint !M; return 2"))
        \\print(T.testC("pushupvalueindex 1; pushupvalueindex 2; return 2"))
        \\print(pcall(T.testC, "pushint x"))
        \\print(pcall(T.testC, "frobnicate 1"))
        \\print(pcall(T.testC, "pushstring 'abc"))
        \\print(T.testC("pushstring \"a b\"; pushstring 'c;d'; return 2"))
        \\print(pcall(T.testC, "pushstring e,f; return 1"))
    expected :: string.[
        "10",
        "1",
        "true",
        "2.0\t3.0",
        "true\ttrue\tfalse",
        "false\ttrue\tfalse",
        "40\t5",
        "settop 5; return *\t2\t3\tnil\tnil",
        "10",
        "remove -2; return *\t2\t4",
        "insert -1; return *\t2\t3",
        "insert 3; return *\t2\t5\t3\t4",
        "replace 2; return *\t5\t3\t4",
        "replace -2; return *\t2\t3\t5",
        "remove 3; return *\t2\t4\t5",
        "copy 3 4; return *\t2\t3\t3\t5",
        "copy -3 -1; return *\t2\t3\t4\t3",
        "rotate 2 -6; return 7\t10\t20\t30\t40\t50\t60",
        "rotate 2 -5; return 7\t60\t10\t20\t30\t40\t50",
        "rotate 2 -4; return 7\t50\t60\t10\t20\t30\t40",
        "rotate 2 -3; return 7\t40\t50\t60\t10\t20\t30",
        "rotate 2 -2; return 7\t30\t40\t50\t60\t10\t20",
        "rotate 2 -1; return 7\t20\t30\t40\t50\t60\t10",
        "rotate 2 0; return 7\t10\t20\t30\t40\t50\t60",
        "rotate 2 1; return 7\t60\t10\t20\t30\t40\t50",
        "rotate 2 2; return 7\t50\t60\t10\t20\t30\t40",
        "rotate 2 3; return 7\t40\t50\t60\t10\t20\t30",
        "rotate 2 4; return 7\t30\t40\t50\t60\t10\t20",
        "rotate 2 5; return 7\t20\t30\t40\t50\t60\t10",
        "rotate 2 6; return 7\t10\t20\t30\t40\t50\t60",
        "rotate -2 1; return *\t10\t20\t40\t30",
        "rotate 5 -1; return *\t10\t20\t30\t40",
        "5\t-7\t2.0",
        "pushint 3; pushint 4; pushint .; return *\t3\t4",
        "2\t3",
        "-1073742824\t-1073742825",
        "false\tnumber expected (x)",
        "false\tunknown instruction frobnicate",
        "false\tunfinished string in C script",
        "a b\tc;d",
        "false\tunknown instruction f"
    ]
    return expect_testc_snippet(t, code, expected)
}

/**
 * is*, type, to*, tostring, Ltolstring, objsize, len, Llen, compare, every arith operator's letter, concat, gsub and
 * pushfstring's I and S forms.
 */
testc_query_and_conversion_instructions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function to (s, x, n)
        \\  n = n or 2
        \\  return T.testC(string.format("%s %d; return 1", s, n), x)
        \\end
        \\print(to("isnumber", 10), to("isnumber", "10"), to("isnumber", "x"), to("isnumber", {}))
        \\print(to("isstring", 10), to("isstring", "x"), to("isstring", nil))
        \\print(to("istable", {}), to("istable", 1), to("isnil", nil), to("isnil", false))
        \\print(to("isnull", nil, 5), to("isnull", nil, 2))
        \\print(to("isfunction", print), to("isfunction", 1), to("iscfunction", print), to("iscfunction", function () end))
        \\print(to("isuserdata", 1), to("isudataval", 1))
        \\print(to("type", 10), to("type", "x"), to("type", nil), to("type", print), to("type", true))
        \\print(to("tointeger", 12), to("tointeger", "-34"), to("tointeger", 3.5), to("tointeger", "x"))
        \\print(to("tonumber", 12.5), to("tonumber", "  0x10  "), to("tonumber", {}))
        \\print(to("tostring", 12), to("tostring", "alo"), to("tostring", 1.5), to("tostring", {}))
        \\print(to("Ltolstring", 12), to("Ltolstring", true), to("Ltolstring", nil))
        \\print(to("tobool", 0), to("tobool", false), to("tobool", nil))
        \\print(to("objsize", "abcd"), to("objsize", 10))
        \\print(to("len", "abcde"), to("Llen", "abc"))
        \\print(pcall(to, "Llen", 10))
        \\print(T.testC("compare EQ 2 3; compare LT 2 3; compare LE 3 2; return 3", 1, 2))
        \\print(T.testC("compare EQ 2 4; return 1", 1, 1, nil))
        \\print(T.testC("arith +; arith -; return 1", 10, 20, 30))
        \\print(T.testC("arith *; return 1", 3, 4), T.testC("arith %; return 1", 13, 4), T.testC("arith ^; return 1", 2, 10))
        \\print(T.testC("arith /; return 1", 1, 4), T.testC("arith \\; return 1", 13, 4), T.testC("arith &; return 1", 12, 10))
        \\print(T.testC("arith |; return 1", 12, 10), T.testC("arith ~; return 1", 12, 10), T.testC("arith <; return 1", 1, 4))
        \\print(T.testC("arith >; return 1", 16, 2), T.testC("arith _; return 1", 5), T.testC("arith !; return 1", 0))
        \\print(pcall(T.testC, "arith +; return 1", 1, {}))
        \\print(T.testC("concat 3; return 1", "a", 1, "b"), T.testC("concat 0; return 1"), T.testC("concat 1; return 1", 4))
        \\print(T.testC("gsub 2 3 4; return 1", "hello world", "o", "0"))
        \\print(T.testC("pushfstringI; return 1", "<%d>", 42))
        \\print(T.testC("pushfstringS; return 1", "[%s]", "x"))
    expected :: string.[
        "true\ttrue\tfalse\tfalse",
        "true\ttrue\tfalse",
        "true\tfalse\ttrue\tfalse",
        "true\tfalse",
        "true\tfalse\ttrue\tfalse",
        "false\tfalse",
        "number\tstring\tnil\tfunction\tboolean",
        "12\t-34\t0\t0",
        "12.5\t16.0\t0.0",
        "12\talo\t1.5\tnil",
        "12\ttrue\tnil",
        "true\tfalse\tfalse",
        "4\t0",
        "5\t3",
        "false\tattempt to get length of a number value",
        "false\ttrue\tfalse",
        "false",
        "-40",
        "12\t1\t1024.0",
        "0.25\t3\t8",
        "14\t6\t16",
        "4\t-5\t-1",
        "false\tattempt to perform arithmetic on a table value",
        "a1b\t\t4",
        "hell0 w0rld",
        "<42>",
        "[x]"
    ]
    return expect_testc_snippet(t, code, expected)
}

/**
 * getfield/setfield, gettable/settable, the raw forms (rawgetp/rawsetp as api.lua's), seti, append, globals, next,
 * metatables, newmetatable, newuserdata and testudata.
 */
testc_table_instructions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local t = {}
        \\T.testC("pushstring v1; setfield 2 k1; pushint 10; pushint 20; settable 2; return 0", t)
        \\print(t.k1, t[10])
        \\print(T.testC("getfield 2 k1; pushint 10; gettable 2; return 2", t))
        \\print(T.testC("pushint 1; pushstring x; rawset 2; pushint 1; rawget 2; return 1", t))
        \\print(T.testC("pushstring y; rawseti 2 2; rawgeti 2 2; return 1", t))
        \\print(T.testC("pushstring z; seti 2 3; return 0", t), t[3])
        \\print(T.testC("pushstring a; append 2; pushstring b; append 2; return 0", {}))
        \\local a = {}
        \\T.testC("pushstring w; append 2", a); T.testC("pushstring u; append 2", a)
        \\print(a[1], a[2], #a)
        \\T.testC("pushint 55; setglobal G55; getglobal G55; setglobal G56")
        \\print(G55, G56)
        \\print(T.testC("newtable; pushint 3; setfield -2 x; getfield -1 x; return 1"))
        \\local mt = setmetatable({}, {__index = function (_, k) return k .. "!" end})
        \\print(T.testC("getfield 2 abc; return 1", mt))
        \\print(T.testC("getmetatable 2; return 1", 1))
        \\print(select(2, T.testC("newmetatable meta1; newmetatable meta1; return 2")))
        \\print(T.testC("newuserdata 0; newmetatable meta2; pop 1; setmetatable -2; testudata -1 meta2; testudata -1 meta1; return 2"))
        \\print(T.testC("newuserdata 10; isuserdata -1; objsize -2; return 2"))
        \\local a = {}
        \\local a1 = T.testC("rawsetp 2 1; return 1", a, 20)
        \\print(a == a1)
        \\print(T.testC("rawgetp -1 1; return 1", a))
        \\local n = {}
        \\local t1 = setmetatable({}, {__newindex = function (t, k, v) n[k] = v end})
        \\T.testC("pushint 7; setfield 2 q; return 0", t1)
        \\print(n.q, rawget(t1, "q"))
        \\local keys = {}
        \\local tn = {x = 1}
        \\print(T.testC("pushnil; next; return 2", tn))
        \\print(T.testC("pushvalue R; pushint 2; rawget -2; return 1") == _G)
        \\print(T.testC("rawgeti R !G; return 1") == _G)
    expected :: string.[
        "v1\t20",
        "v1\t20",
        "x",
        "y",
        "nil\tz",
        "",
        "w\tu\t2",
        "55\t55",
        "3",
        "abc!",
        "nil",
        "false",
        "true\tfalse",
        "true\t10",
        "true",
        "20",
        "7\tnil",
        "x\t1",
        "true",
        "true"
    ]
    return expect_testc_snippet(t, code, expected)
}

/**
 * loadstring with each mode, call, pcall with a message handler, pushstatus, error, argerror, throw ("C++" in a C
 * build), checkstack's messages, rawcheckstack, makeCfunc and pushcclosure with their upvalues.
 */
testc_call_and_error_instructions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(T.testC("pushstring 'return 1 + 2, ...'; loadstring -1 chunk t; pushint 10; call 1 -1; return *"))
        \\print(T.testC("pushstring 'return 1 +'; loadstring -1 chunk t; pushstatus; return *"))
        \\print(T.testC("pushstring 'error(\"boom\")'; loadstring -1 =chunk t; pcall 0 1 0; pushstatus; return 2"))
        \\print(T.testC("pushstring 'return 7'; loadstring -1 =chunk b; return 1"))
        \\print(pcall(T.testC, "pushstring hi; error"))
        \\print(pcall(T.testC, "argerror 2 'my message'"))
        \\print(pcall(T.testC, "throw"))
        \\print(pcall(T.testC, "checkstack 1000000 XXX"))
        \\print(pcall(T.testC, "checkstack 1000000 ''"))
        \\print(T.testC("rawcheckstack 10; rawcheckstack 10000000; return 2"))
        \\print(T.testC("checkstack 10 X; return 0"))
        \\local f = T.makeCfunc("pushnum 1; pushnum 2; pushnum 3; return 2")
        \\print(f())
        \\local g = T.makeCfunc("pushvalue U1; pushvalue U2; pushvalue U3; return 3", "x", "y")
        \\print(select(2, g()))
        \\print(pcall(T.testC, "pushint 1; pushint 2; pushcclosure 2; call 0 2; return 2"))
        \\print(T.testC("pushvalue 2; pushstring 'gettop; return 1'; call 1 1; return 1", function (...) return select('#', ...) end))
        \\local function h(...) return "h", ... end
        \\print(T.testC("pushvalue 2; pushint 5; pushint 6; call 2 -1; return 3", h))
        \\print(T.testC("pushvalue 2; call 0 0; gettop; return 1", h))
        \\print(T.testC("pushint 3; pushint 4; pushstring 'return'; pushvalue 2; insert -4; pcall 3 2 0; return 2", function (a, b, c) return a + b end))
        \\print(T.testC("pushvalue 2; pcall 0 0 0; type -1; pushstatus; return 2", function () error({}) end))
        \\print(T.testC("pushvalue 2; pushvalue 3; pcall 0 1 -2; return 1", function (m) return "handled: " .. m end, function () error("deep", 0) end))
        \\print(pcall(T.testC, "pushnil; call 0 0"))
        \\print(T.testC("pushstring 'abc'; type -1; return 1"))
    expected :: string.[
        "pushstring 'return 1 + 2, ...'; loadstring -1 chunk t; pushint 10; call 1 -1; return *\treturn 1 + 2, ...\t3\t10",
        "pushstring 'return 1 +'; loadstring -1 chunk t; pushstatus; return *\treturn 1 +\t[string \"t\"]:1: unexpected symbol near <eof>\tOK",
        "[string \"t\"]:1: boom\tERRRUN",
        "attempt to load a text chunk (mode is 'b')",
        "false\thi",
        "false\tbad argument #2 to 'T.testC' (my message)",
        "false\tC++",
        "false\tstack overflow (XXX)",
        "false\tstack overflow",
        "true\tfalse",
        "",
        "2.0\t3.0",
        "x\ty",
        "false\tbad argument #1 to '?' (string expected, got no value)",
        "1",
        "h\t5\t6",
        "2",
        "7\tnil",
        "table\tERRRUN",
        "handled: deep",
        "false\tattempt to call a nil value",
        "string"
    ]
    return expect_testc_snippet(t, code, expected)
}

/**
 * newthread, xmove, resume, yield, threadstatus, isyieldable, T.resume, and the continuations of callk, yieldk and
 * pcallk (Cfunck setting globals status and ctx).
 */
testc_coroutine_instructions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(T.testC("newthread; pushstring 'return 1, 2, 3'; loadstring -1 x t; xmove 0 2 1; resume 2 0; pushstatus; threadstatus; return 2"))
        \\local co = coroutine.create(function (a, b) local c = coroutine.yield(a + b); return c * 2 end)
        \\print(T.testC("pushint 3; pushint 4; xmove 0 2 2; resume 2 2; pushstatus; return 1", co))
        \\print(coroutine.status(co))
        \\print(T.testC("pushint 10; xmove 0 2 1; resume 2 1; pushstatus; return 1", co), coroutine.status(co))
        \\print(T.testC(co, "gettop; return 1"))
        \\local co2 = coroutine.wrap(function (...)
        \\  local r = T.testC("pushint 1; pushint 2; yield 2", 99)
        \\  return "after", r
        \\end)
        \\print(co2())
        \\print(co2("resumed"))
        \\print(T.testC("isyieldable 2; return 1", coroutine.running()))
        \\co = coroutine.create(function () return T.testC("isyieldable -1; return 1", (coroutine.running())) end)
        \\print(coroutine.resume(co))
        \\print(T.resume(coroutine.create(function () coroutine.yield() end)))
        \\print((T.resume(coroutine.create(function () error("bad", 0) end))))
        \\print(pcall(T.resume, 1))
        \\-- continuations
        \\co = coroutine.wrap(function ()
        \\  return T.testC([[
        \\    pushstring 'pushint 77; return 1'
        \\    pushvalue 2
        \\    callk 0 0 3
        \\    return 0
        \\  ]], function () coroutine.yield("y1") end)
        \\end)
        \\print(co())
        \\print(co(), status, ctx)
        \\co = coroutine.wrap(function ()
        \\  return T.testC([[
        \\    pushstring 'pushint 88; pushstatus; return 2'
        \\    yieldk 0 2
        \\  ]])
        \\end)
        \\print(co())
        \\print(co(), status, ctx)
        \\co = coroutine.wrap(function ()
        \\  return T.testC([[
        \\    pushstring 'pushstatus; gettop; return 2'
        \\    pushvalue 2
        \\    pcallk 0 0 3
        \\    return 0
        \\  ]], function () coroutine.yield("y2"); error("after yield", 0) end)
        \\end)
        \\print(co())
        \\print(co(), status, ctx)
    expected :: string.[
        "OK\tOK",
        "YIELD",
        "suspended",
        "OK\tsuspended",
        "1",
        "1\t2",
        "after\tresumed",
        "false",
        "true\ttrue",
        "true",
        "false",
        "false\tbad argument #1 to 'T.resume' (coroutine expected)",
        "y1",
        "77\tYIELD\t3",
        "",
        "88\tYIELD\t2",
        "y2",
        "OK\tERRRUN\t3"
    ]
    return expect_testc_snippet(t, code, expected)
}

/**
 * T.newstate, T.doremote (results as strings, errors as nil, message, status), T.testC on another state, T.closestate,
 * and T.checkpanic's api.lua cases: the error, the thread status and the stack inside the panic code, argerror with no
 * frames, a stack overflow, and to-be-closed variables closed before the panic.
 */
testc_states_and_checkpanic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        return testing.skip(t, "LUA_HARDSTACKTESTS: a stack overflow moves the whole stack at each call (quadratic)")
    }
    code : string :
        \\local L1 = T.newstate()
        \\print(type(L1))
        \\print(T.doremote(L1, "return 1 + 2, 'x', nil, true"))
        \\print(T.doremote(L1, "x = 10; return x"))
        \\print(T.doremote(L1, "return x"))
        \\print(T.doremote(L1, "return +"))
        \\print(T.doremote(L1, "error('oops')"))
        \\print(T.testC(L1, "pushint 5; pushstring hi; return 2"))
        \\print(T.testC(L1, "gettop; return 1"))
        \\T.closestate(L1)
        \\print(pcall(T.doremote, nil, "return 1"))
        \\print(T.checkpanic("pushstring hi; error"))
        \\print(T.checkpanic("pushstring hi; error", "threadstatus; return 2"))
        \\print(T.checkpanic("pushstring hi; error;", [[checkstack 5 XX
        \\      pushstring ' alo'
        \\      pushstring ' mundo'
        \\      concat 3]]))
        \\print(T.checkpanic("loadstring 4 name bt"))
        \\print(T.checkpanic("pushint 1; pop 1"))
        \\local msg = T.checkpanic[[
        \\  pushstring "function f() f() end"
        \\  loadstring -1 name t; call 0 0
        \\  getglobal f; call 0 0
        \\]]
        \\print(string.find(msg, "stack overflow") ~= nil)
        \\print(T.checkpanic([[
        \\    pushstring "return {__close = function () Y = 'ho'; end}"
        \\    newtable
        \\    loadstring -2 name t
        \\    call 0 1
        \\    setmetatable -2
        \\    toclose -1
        \\    pushstring "hi"
        \\    error
        \\  ]],
        \\  [[
        \\    getglobal Y
        \\    concat 2         # concat original error with global Y
        \\  ]]))
    expected :: string.[
        "userdata",
        "3\tx\tnil\tnil",
        "10",
        "10",
        "nil\t[string \"return +\"]:1: unexpected symbol near '+'\t3",
        "nil\t[string \"error('oops')\"]:1: attempt to call a nil value (global 'error')\t2",
        "5\thi",
        "3",
        "false\tbad argument #1 to 'T.doremote' (state expected)",
        "hi",
        "ERRRUN",
        "hi alo mundo",
        "bad argument #4 (string expected, got no value)",
        "no errors",
        "true",
        "hiho"
    ]
    return expect_testc_snippet(t, code, expected)
}

/**
 * T.sethook's line and call hooks (Chook pushing the event and line), the sethook instruction, toclose and closeslot,
 * and traceback.
 */
testc_hooks_and_closing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local lines = {}
        \\T.sethook([[
        \\  pushvalue -2
        \\  setglobal X
        \\]], "l")
        \\local a = 1
        \\local b = 2
        \\T.sethook()
        \\print(X)
        \\local count = 0
        \\T.sethook("pushstring c; setglobal EV", "c")
        \\local function f () end
        \\f()
        \\T.sethook()
        \\print(EV)
        \\EV = nil
        \\T.testC("sethook 1 0 'pushvalue -2; setglobal EV2'; pushvalue 2; call 0 0; sethook 0 0 ''; return 0", function () end)
        \\print(EV2)
        \\-- close slots
        \\local closed = {}
        \\local mt = {__close = function (o) closed[#closed + 1] = o.name end}
        \\T.testC([[
        \\  newtable; pushstring one; setfield -2 name; pushvalue 2; setmetatable -2; toclose -1
        \\  newtable; pushstring two; setfield -2 name; pushvalue 2; setmetatable -2; toclose -1
        \\  closeslot 4
        \\  return 0
        \\]], mt)
        \\print(closed[1], closed[2])
        \\print(T.testC("pushstring abc; traceback 'msg' 0; return 1"):sub(1, 20))
    expected :: string.["line", "c", "call", "two\tone", "msg", "stack traceback:"]
    return expect_testc_snippet(t, code, expected)
}
