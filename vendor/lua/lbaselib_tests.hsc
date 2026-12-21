package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lbaselib.hsc, with upstream's behavior (C lua.exe's) as the expectation: b_str2int directly, and the
 * library's functions through Lua snippets run in a state with the base, coroutine and string libraries open.
 */

/** What a snippet wrote through the write and warning functions: the first SNIPPET_BYTES bytes. */
SNIPPET_BYTES :: 16384

SnippetCapture :: struct {
    bytes : u8[SNIPPET_BYTES],
    count : usize,
}

/** Appends s to the SnippetCapture at ud, dropping what doesn't fit. */
snippet_append :: fn(ud : rawptr, s : string) {
    c := cast[ptr[mut SnippetCapture]](ud)
    for b in s {
        if c.count >= c.bytes.count {
            return void
        }
        c.bytes[c.count] = cast[u8](b)
        c.count += 1
    }
}

/** The tests' lua_WriteFunction: print's output and error output alike into the SnippetCapture at ud. */
snippet_write :: fn(ud : rawptr, s : string, toerror : bool) {
    snippet_append(ud, s)
}

/** The tests' lua_WarnFunction: each piece as "[piece|tocont]" into the SnippetCapture at ud. */
snippet_warn :: fn(ud : rawptr, msg : string, tocont : i32) {
    snippet_append(ud, "[")
    snippet_append(ud, msg)
    snippet_append(ud, if tocont != 0 { "|1]" } else { "|0]" })
}

/**
 * Runs code as the chunk "=snippet" in a new state with the base, coroutine and string libraries open
 * (luaL_openlibs), and checks what it printed, line by line, is expected: C lua.exe's output for the same chunk run
 * through pcall, a raise out of it adding the line "ERROR: <message>". Every state is closed whatever happens.
 */
expect_snippet :: fn(
    t : ptr[mut testing.T],
    code #escaping : string,
    expected : string[],
    location := #caller_location
) -> testing.Outcome {
    return expect_snippet_after(t, null, code, expected, location)
}

/**
 * expect_snippet, with setup called on the new state before the libraries open, for what a host sets first
 * (lua_setpackagef, lua_setreadf, registry fields such as LUA_NOENV).
 *
 * @param setup Called once with the state; null for nothing.
 */
expect_snippet_after :: fn(
    t : ptr[mut testing.T],
    setup : (fn(L : ptr[mut lua_State]))?,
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
    if setup is_some {
        bit_cast[(fn(L : ptr[mut lua_State]))](setup)(L)
    }
    test_done(luaL_openlibs(L), location)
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

/** b_str2int's result on s in base base: the index past what it read (-1: no numeral), and the value read. */
Str2int :: struct {
    end : i64,
    value : lua_Integer,
}

str2int :: fn(s : string, base : u32) -> Str2int {
    r := Str2int.{end = 0, value = 0x7777}
    r.end = b_str2int(s, base, &r.value)
    return r
}

/** tonumber("ff", 16) and the like: digits and letters of either case, below base, the whole string read. */
str2int_reads_digits_and_letters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, str2int("ff", 16).value, 255, "letters are 10 and up")
    testing.expect_eq(t, str2int("FF", 16).value, 255, "either case")
    testing.expect_eq(t, str2int("ff", 16).end, 2, "the whole string read")
    testing.expect_eq(t, str2int("zz", 36).value, 35 * 36 + 35, "z is 35")
    testing.expect_eq(t, str2int("1010", 2).value, 10, "base 2")
    testing.expect_eq(t, str2int("8", 8).end, -1, "a digit not below base: tonumber('8', 8) is fail")
    testing.expect_eq(t, str2int("g", 16).end, -1, "a letter not below base")
    testing.expect_eq(t, str2int("1_0", 10).end, 1, "'_' isn't a digit (C's isalnum): reading stops before it")
    return .Ok
}

/** Spaces around the numeral and a sign: tonumber("  -7f  ", 16) is -127; an empty or sign-only string isn't one. */
str2int_takes_spaces_and_signs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    r := str2int(" \u{0C}\n\r\t\u{0B}-7f \t", 16)
    testing.expect_eq(t, r.value, -127, "a minus sign negates")
    testing.expect_eq(t, r.end, 11, "every space skipped, the leading C isspace set and the trailing")
    testing.expect_eq(t, str2int("+10", 10).value, 10, "a plus sign")
    testing.expect_eq(t, str2int("", 10).end, -1, "nothing: no digit")
    testing.expect_eq(t, str2int("  ", 10).end, -1, "only spaces")
    testing.expect_eq(t, str2int("-", 10).end, -1, "only a sign")
    testing.expect_eq(t, str2int("- 1", 10).end, -1, "a space after the sign")
    testing.expect_eq(t, str2int("1 1", 10).end, 2, "a second numeral after spaces isn't read (tonumber fails)")
    testing.expect_eq(t, str2int("12\u{0}3", 10).end, 2, "'\\0' ends it, as upstream's C string")
    testing.expect_eq(t, str2int("12\u{0}3", 10).value, 12, "the value before the '\\0'")
    testing.expect_eq(t, str2int("bad", 10).value, 0x7777, "pn untouched when there's no numeral")
    return .Ok
}

/** The value wraps around as an unsigned one: tonumber("ffffffffffffffff", 16) is -1, one digit more wraps again. */
str2int_wraps_around #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, str2int("ffffffffffffffff", 16).value, -1, "2^64 - 1 is -1")
    testing.expect_eq(t, str2int("10000000000000000", 16).value, 0, "2^64 wraps to 0")
    testing.expect_eq(t, str2int("-8000000000000000", 16).value, -0x7fffffffffffffff - 1, "math.mininteger")
    testing.expect_eq(t, str2int("8000000000000000", 16).value, -0x7fffffffffffffff - 1, "2^63 wraps negative")
    return .Ok
}

/**
 * print converts each argument with luaL_tolstring (__tostring, a number __tostring accepted), tab-separated, and ends
 * the line; a __tostring error propagates.
 */
print_writes_through_the_write_function #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(1, "a", nil, true, 1.5, 10//3, 2^53, -0.0, 1e100, 3 / 0, -(3 / 0))
        \\print()
        \\print(setmetatable({}, {__tostring = function() return "custom" end}))
        \\print(setmetatable({}, {__name = "MyType"}) ~= nil)
        \\print(pcall(print, setmetatable({}, {__tostring = function() return 1 end})))
        \\print(pcall(print, setmetatable({}, {__tostring = function() error("in tostring") end})))
        \\print(select('#', print("x")))
    expected :: string.[
        "1\ta\tnil\ttrue\t1.5\t3\t9007199254740992.0\t-0.0\t1e+100\tinf\t-inf",
        "",
        "custom",
        "true",
        "1",
        "true",
        "false\tsnippet:6: in tostring",
        "x",
        "0"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * tostring: numbers as %.14g with '.0' for integral floats, __tostring, __name before the address, 'value expected',
 * and a non-string __tostring rejected.
 */
tostring_converts_with_metamethods #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(tostring(12), tostring(1.0), tostring(-1e15), tostring(nil), tostring(false))
        \\print(tostring(setmetatable({}, {__tostring = function(t) return "T!" end})))
        \\print(string.sub(tostring(setmetatable({}, {__name = "MyType"})), 1, 8))
        \\print(string.sub(tostring(print), 1, 10), string.sub(tostring({}), 1, 7))
        \\print(pcall(tostring))
        \\print(pcall(tostring, setmetatable({}, {__tostring = function() return {} end})))
        \\print(tostring(setmetatable({}, {__name = 42, __tostring = nil})) ~= nil)
    expected :: string.[
        "12\t1.0\t-1e+15\tnil\tfalse",
        "T!",
        "MyType: ",
        "function: \ttable: ",
        "false\tbad argument #1 to 'tostring' (value expected)",
        "false\t'__tostring' must return a string",
        "true"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * tonumber without a base (lua_stringtonumber, the whole string) and with one (b_str2int), its argument errors, and
 * fail for what doesn't convert.
 */
tonumber_converts_strings_and_bases #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(tonumber(10), tonumber(1.5), tonumber("0x10"), tonumber("  12  "), tonumber("1e2"), tonumber("abc"))
        \\print(tonumber(""), tonumber(" "), tonumber("10", 36), tonumber("zz", 36), tonumber("ZZ", 36), tonumber("  -ff  ", 16))
        \\print(tonumber("8", 8), tonumber("1 1", 10), tonumber("ffffffffffffffff", 16), tonumber("1.5", 10), tonumber("12\0", 10))
        \\print(tonumber(nil), tonumber({}), tonumber(true), tonumber("0x"), tonumber("1e"), tonumber("10", nil))
        \\print(tonumber("7fffffffffffffff", 16), tonumber("-8000000000000000", 16), tonumber("+11", 2))
        \\print(pcall(tonumber))
        \\print(pcall(tonumber, 10, 16))
        \\print(pcall(tonumber, "10", 1))
        \\print(pcall(tonumber, "10", 37))
        \\print(pcall(tonumber, "10", 2.5))
        \\print(pcall(tonumber, "10", "x"))
        \\print(tonumber("10", "16"), tonumber("  0x1p4  "), tonumber("inf"), tonumber("nan"), tonumber("1\0"))
    expected :: string.[
        "10\t1.5\t16\t12\t100.0\tnil",
        "nil\tnil\t36\t1295\t1295\t-255",
        "nil\tnil\t-1\tnil\tnil",
        "nil\tnil\tnil\tnil\tnil\t10",
        "9223372036854775807\t-9223372036854775808\t3",
        "false\tbad argument #1 to 'tonumber' (value expected)",
        "false\tbad argument #1 to 'tonumber' (string expected, got number)",
        "false\tbad argument #2 to 'tonumber' (base out of range)",
        "false\tbad argument #2 to 'tonumber' (base out of range)",
        "false\tbad argument #2 to 'tonumber' (number has no integer representation)",
        "false\tbad argument #2 to 'tonumber' (number expected, got string)",
        "16\t16.0\tnil\tnil\tnil"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * error: luaL_where's position at level 1 by default, 2 for the caller, none at 0, none for C callers or non-strings,
 * and the level's own check.
 */
error_adds_positions_by_level #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(error, "x"))
        \\print(pcall(error, "x", 0))
        \\print(pcall(error))
        \\print(pcall(error, nil))
        \\print(type(select(2, pcall(error, {}))))
        \\local t = {}
        \\print(select(2, pcall(error, t)) == t)
        \\local function f() error("in f") end
        \\print(pcall(f))
        \\local function g() error("in g", 2) end
        \\local function h() g() end
        \\print(pcall(h))
        \\print(pcall(function() error("lvl0", 0) end))
        \\print(pcall(function() error(42) end))
        \\print(pcall(function() error("three", 3) end))
        \\print(pcall(error, "x", "notanumber"))
    expected :: string.[
        "false\tx",
        "false\tx",
        "false\t<no error object>",
        "false\t<no error object>",
        "table",
        "true",
        "false\tsnippet:8: in f",
        "false\tsnippet:11: in g",
        "false\tlvl0",
        "false\t42",
        "false\tsnippet:15: three",
        "false\tbad argument #2 to 'error' (number expected, got string)"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * getmetatable and setmetatable: strings' shared metatable, __metatable hiding and protecting it, and their argument
 * errors.
 */
metatables_get_set_and_protect #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local t = {}
        \\local mt = {}
        \\print(setmetatable(t, mt) == t, getmetatable(t) == mt)
        \\print(getmetatable({}), getmetatable(1), getmetatable("abc").__index == string)
        \\mt.__metatable = "locked"
        \\print(getmetatable(t))
        \\print(pcall(setmetatable, t, {}))
        \\print(pcall(setmetatable, t, nil))
        \\print(pcall(setmetatable, {}, 1))
        \\print(pcall(setmetatable, 1, {}))
        \\print(pcall(setmetatable, {}))
        \\print(pcall(getmetatable))
        \\print(setmetatable({}, nil) ~= nil, getmetatable(setmetatable(setmetatable({}, {}), nil)))
        \\print(getmetatable(setmetatable({}, {__metatable = false})))
    expected :: string.[
        "true\ttrue",
        "nil\tnil\ttrue",
        "locked",
        "false\tcannot change a protected metatable",
        "false\tcannot change a protected metatable",
        "false\tbad argument #2 to 'setmetatable' (nil or table expected, got number)",
        "false\tbad argument #1 to 'setmetatable' (table expected, got number)",
        "false\tbad argument #2 to 'setmetatable' (nil or table expected, got no value)",
        "false\tbad argument #1 to 'getmetatable' (value expected)",
        "true\tnil",
        "false"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * rawget, rawset, rawlen and rawequal bypass __index, __newindex, __len and __eq, with their argument errors and nil
 * and NaN keys.
 */
raw_functions_skip_metamethods #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local t = setmetatable({}, {__index = function() return "idx" end, __newindex = function() error("no") end,
        \\  __len = function() return 99 end, __eq = function() return true end})
        \\print(t.x, rawget(t, "x"), #t, rawlen(t), rawlen("abcd"))
        \\print(rawset(t, "x", 1) == t, rawget(t, "x"), t.x)
        \\print(rawequal(t, setmetatable({}, getmetatable(t))), t == setmetatable({}, getmetatable(t)), rawequal(1, 1.0), rawequal("a", "a"))
        \\print(pcall(rawlen, 1))
        \\print(pcall(rawget, 1, 1))
        \\print(pcall(rawget, {}))
        \\print(pcall(rawset, {}, 1))
        \\print(pcall(rawset, {}, nil, 1))
        \\print(pcall(rawset, {}, 0/0, 1))
        \\print(pcall(rawequal, 1))
        \\print(rawget({10, 20}, 2), rawget({}, nil))
    expected :: string.[
        "idx\tnil\t99\t0\t4",
        "true\t1\t1",
        "false\ttrue\ttrue\ttrue",
        "false\tbad argument #1 to 'rawlen' (table or string expected, got number)",
        "false\tbad argument #1 to 'rawget' (table expected, got number)",
        "false\tbad argument #2 to 'rawget' (value expected)",
        "false\tbad argument #3 to 'rawset' (value expected)",
        "false\ttable index is nil",
        "false\ttable index is NaN",
        "false\tbad argument #2 to 'rawequal' (value expected)",
        "20\tnil"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * select('#'), positive and negative indices, an index past the end, a string or float index converted, and 'index out
 * of range'.
 */
select_counts_and_picks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(select('#'), select('#', nil, nil), select('#', 1, 2, 3))
        \\print(select(1, "a", "b", "c"))
        \\print(select(2, "a", "b", "c"))
        \\print(select(-1, "a", "b", "c"))
        \\print(select(-3, "a", "b", "c"))
        \\print(select(5, "a", "b", "c"))
        \\print(select('#x', 1, 2))
        \\print(select("2", "a", "b"))
        \\print(pcall(select, 0, "a"))
        \\print(pcall(select, -4, "a", "b", "c"))
        \\print(pcall(select, "x"))
        \\print(pcall(select))
        \\print(select(2.0, "a", "b"))
        \\print(pcall(select, 1.5, "a"))
        \\print(select(0x7fffffffffffffff, 1), select(-1, "only"))
        \\print(pcall(select, -0x7fffffffffffffff - 1, 1))
    expected :: string.[
        "0\t2\t3",
        "a\tb\tc",
        "b\tc",
        "c",
        "a\tb\tc",
        "",
        "2",
        "b",
        "false\tbad argument #1 to 'select' (index out of range)",
        "false\tbad argument #1 to 'select' (index out of range)",
        "false\tbad argument #1 to 'select' (number expected, got string)",
        "false\tbad argument #1 to 'select' (number expected, got no value)",
        "b",
        "false\tbad argument #1 to 'select' (number has no integer representation)",
        "nil\tonly",
        "false\tbad argument #1 to 'select' (index out of range)"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * next, pairs (with __pairs, its 4 results, an error in it, and a yield in it) and ipairs (stopping at the first nil,
 * through __index, on any value, wrapping at maxinteger).
 */
next_pairs_and_ipairs_iterate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local t = {10, 20, 30, nil, 50}
        \\local s = ""
        \\for i, v in ipairs(t) do s = s .. i .. "=" .. v .. " " end print(s)
        \\local p = setmetatable({}, {__index = function(_, i) if i <= 3 then return i * 2 end end})
        \\s = ""
        \\for i, v in ipairs(p) do s = s .. i .. "=" .. v .. " " end print(s)
        \\local n, sum = 0, 0
        \\for k, v in pairs({a = 1, b = 2, c = 3, 4}) do n = n + 1 sum = sum + v end
        \\print(n, sum)
        \\local pp = setmetatable({}, {__pairs = function(self) return function(_, k) if not k then return 1, "one" end end, self, nil end})
        \\for k, v in pairs(pp) do print(k, v) end
        \\print(next({}), next({5}), next({5}, 1))
        \\print(pcall(next, {}, "nokey"))
        \\print(pcall(next, 1))
        \\print(pcall(pairs))
        \\print(pcall(ipairs))
        \\print(select('#', pairs({})), select('#', ipairs({})))
        \\local f, st, i = ipairs("abc")
        \\print(type(f), st, i)
        \\print(pcall(f, st, i))
        \\print(pcall(f, {}, "x"))
        \\print(f({1, 2}, 0x7fffffffffffffff))
        \\local a, b, c, d = pairs(setmetatable({}, {__pairs = function() return 1, 2, 3, 4, 5 end}))
        \\print(a, b, c, d)
        \\print(select('#', pairs(setmetatable({}, {__pairs = function() return 1 end}))))
        \\print(pcall(pairs, setmetatable({}, {__pairs = function() error("in pairs") end})))
        \\local co = coroutine.wrap(function()
        \\  for k, v in pairs(setmetatable({}, {__pairs = function(t) coroutine.yield("yielded in __pairs") return next, {x = 1}, nil end})) do
        \\    print(k, v)
        \\  end
        \\  return "done"
        \\end)
        \\print(co())
        \\print(co())
    expected :: string.[
        "1=10 2=20 3=30 ",
        "1=2 2=4 3=6 ",
        "4\t10",
        "1\tone",
        "nil\t1\tnil",
        "false\tinvalid key to 'next'",
        "false\tbad argument #1 to 'next' (table expected, got number)",
        "false\tbad argument #1 to 'pairs' (value expected)",
        "false\tbad argument #1 to 'ipairs' (value expected)",
        "4\t3",
        "function\tabc\t0",
        "true\tnil",
        "false\tbad argument #2 to '?' (number expected, got string)",
        "nil",
        "1\t2\t3\t4",
        "4",
        "false\tsnippet:26: in pairs",
        "yielded in __pairs",
        "x\t1",
        "done"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * load from strings and reader functions: chunk names, syntax errors as fail plus message, env as the first upvalue,
 * modes, reader errors, and a name cut at its '\0'.
 */
load_reads_strings_and_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local f = load("return 1 + 1")
        \\print(f())
        \\print(load("syntax error here"))
        \\print(load("return ...", "=chunk")(7, 8))
        \\print(load("x = ", "=named"))
        \\print(pcall(load("error('e')", "@file.lua")))
        \\print(pcall(load("error('e')", "=(load)")))
        \\print(pcall(load("error('e')")))
        \\local parts = {"return ", "4", "2", nil}
        \\local i = 0
        \\print(load(function() i = i + 1 return parts[i] end)())
        \\print(type(load(function() return nil end)))
        \\print(load(function() return {} end))
        \\print(load(function() error("reader") end))
        \\print(pcall(load, 1))
        \\print(load("return x", "=env", "t", {x = "from env"})())
        \\print(load("return 1", "=env", "t", nil)(), select('#', load("return 1", "c", "t", nil)))
        \\print(pcall(load, "return 1", "c", "B"))
        \\print(pcall(load, "return 1", "c", "tB"))
        \\print(load("return 1", "c", "b"))
        \\print(load("\27Lua", "bin", "t"))
        \\print(type(load("local a = 1")))
        \\local env = {}
        \\local g = load("y = 5", "=g", "t", env) g() print(env.y, y)
        \\print(load("return 2", nil, nil)())
        \\print(pcall(load, "return 1", {}))
        \\print(type(load("")), (load("")()))
        \\local n = 0
        \\print(load(function() n = n + 1 if n == 1 then return "return 'a" elseif n == 2 then return "" else return nil end end))
        \\n = 0
        \\print(load(function() n = n + 1 if n == 1 then return "return 'a'" elseif n == 2 then return 3 else return nil end end))
        \\print(type(load("return 1", "=withnul\0after")))
        \\print(pcall(load("error('x')", "=withnul\0after")))
        \\local up = load("local a = 1; return function() return a end")()
        \\print(load("return ...", "=c", "t", "notused") ~= nil)
    expected :: string.[
        "2",
        "nil\t[string \"syntax error here\"]:1: syntax error near 'error'",
        "7\t8",
        "nil\tnamed:1: unexpected symbol near <eof>",
        "false\tfile.lua:1: e",
        "false\t(load):1: e",
        "false\t[string \"error('e')\"]:1: e",
        "42",
        "function",
        "nil\tsnippet:13: reader function must return a string",
        "nil\tsnippet:14: reader",
        "true\tnil\t[string \"1\"]:1: unexpected symbol near '1'",
        "from env",
        "1\t1",
        "false\tbad argument #3 to 'load' (invalid mode)",
        "false\tbad argument #3 to 'load' (invalid mode)",
        "nil\tattempt to load a text chunk (mode is 'b')",
        "nil\tattempt to load a binary chunk (mode is 't')",
        "function",
        "5\tnil",
        "2",
        "false\tbad argument #2 to 'load' (string expected, got table)",
        "function\tnil",
        "nil\t(load):1: unfinished string near <eof>",
        "nil\t(load):1: <eof> expected near '3'",
        "function",
        "false\twithnul:1: x",
        "true"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * assert gives back all its arguments when true; else raises its message (any value) or 'assertion failed!',
 * positioned like error.
 */
assert_returns_or_raises #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(assert(1, 2, 3))
        \\print(assert(true))
        \\print(pcall(assert, false))
        \\print(pcall(assert, nil, "msg"))
        \\print(pcall(assert, false, 42))
        \\print(pcall(assert))
        \\local t = {}
        \\print(select(2, pcall(assert, false, t)) == t)
        \\print(pcall(function() assert(false, "in function") end))
        \\print(pcall(function() assert(1 == 2) end))
        \\print(select('#', assert(1, nil, nil)))
    expected :: string.[
        "1\t2\t3",
        "true",
        "false\tassertion failed!",
        "false\tmsg",
        "false\t42",
        "false\tbad argument #1 to 'assert' (value expected)",
        "true",
        "false\tsnippet:9: in function",
        "false\tsnippet:10: assertion failed!",
        "3"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * pcall and xpcall: results after true, errors as false plus the object, __call, the handler's result, 'error in error
 * handling', and pcall around a yield.
 */
pcall_and_xpcall_catch #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(function(...) return ... end, 1, 2, 3))
        \\print(pcall(function() end))
        \\print(pcall(error, "e"))
        \\print(pcall(pcall))
        \\print(pcall(pcall, error, "inner"))
        \\print(pcall(nil))
        \\print(pcall(1))
        \\print(pcall(setmetatable({}, {__call = function(self, a) return "called", a end}), "arg"))
        \\print(xpcall(function(...) return ... end, print, "a", "b"))
        \\print(xpcall(error, function(m) return "handled: " .. tostring(m) end, "boom"))
        \\print(xpcall(function() error({code = 1}) end, function(m) return m.code end))
        \\print(pcall(xpcall, print))
        \\print(pcall(xpcall, print, 1))
        \\print(xpcall(function() local x = nil; return x.y end, function(m) return "H " .. m end))
        \\print(xpcall(error, function() error("again") end, "first"))
        \\print(select('#', pcall(function() return nil, nil end)))
        \\local co = coroutine.wrap(function(...) return pcall(coroutine.yield, ...) end)
        \\print(co("y1", "y2"))
        \\print(co("r1", "r2"))
    expected :: string.[
        "true\t1\t2\t3",
        "true",
        "false\te",
        "false\tbad argument #1 to 'pcall' (value expected)",
        "true\tfalse\tinner",
        "false\tattempt to call a nil value",
        "false\tattempt to call a number value",
        "true\tcalled\targ",
        "true\ta\tb",
        "false\thandled: boom",
        "false\t1",
        "false\tbad argument #2 to 'xpcall' (function expected, got no value)",
        "false\tbad argument #2 to 'xpcall' (function expected, got number)",
        "false\tH snippet:14: attempt to index a nil value (local 'x')",
        "false\terror in error handling",
        "3",
        "y1\ty2",
        "true\tr1\tr2"
    ]
    return expect_snippet(t, code, expected)
}

/** type's names, its 'value expected', and _G and _VERSION set by luaopen_base. */
type_names_and_globals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(type(nil), type(1), type(1.5), type("s"), type({}), type(print), type(type), type(true), type(coroutine.create(print)))
        \\print(pcall(type))
        \\print(type(type(nil)))
        \\print(_G == _G._G, _VERSION, type(_G))
    expected :: string.[
        "nil\tnumber\tnumber\tstring\ttable\tfunction\tfunction\tboolean\tthread",
        "false\tbad argument #1 to 'type' (value expected)",
        "string",
        "true\tLua 5.5\ttable"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * collectgarbage's option checks (luaL_checkoption's messages) and count's float; lgc_tests.hsc runs each option.
 */
collectgarbage_checks_its_options #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(collectgarbage, "bogus"))
        \\print(pcall(collectgarbage, 1))
        \\print(pcall(collectgarbage, "param", "bogus"))
        \\print(pcall(collectgarbage, "param"))
        \\print(pcall(collectgarbage, "step", "x"))
        \\print(type(collectgarbage("count")))
    expected :: string.[
        "false\tbad argument #1 to 'collectgarbage' (invalid option 'bogus')",
        "false\tbad argument #1 to 'collectgarbage' (invalid option '1')",
        "false\tbad argument #2 to 'collectgarbage' (invalid option 'bogus')",
        "false\tbad argument #2 to 'collectgarbage' (string expected, got no value)",
        "false\tbad argument #2 to 'collectgarbage' (number expected, got string)",
        "number"
    ]
    return expect_snippet(t, code, expected)
}

/** warn checks that every argument is a string before giving any piece to the warning function. */
warn_checks_every_argument_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(warn))
        \\print(pcall(warn, "a", {}))
        \\print(pcall(warn, {}))
        \\print(pcall(warn, "a", nil))
    expected :: string.[
        "false\tbad argument #1 to 'warn' (string expected, got no value)",
        "false\tbad argument #2 to 'warn' (string expected, got table)",
        "false\tbad argument #1 to 'warn' (string expected, got table)",
        "false\tbad argument #2 to 'warn' (string expected, got nil)"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * warn gives lua_warning each argument but the last with tocont 1, and the last with 0, so the warning function sees
 * one message in pieces; numbers are converted (lua_tostring). Upstream's lua.c sets its own warning function, so
 * this expectation is lbaselib.c's code rather than lua.exe's output.
 */
warn_gives_its_pieces_in_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\warn("a", "b", 1)
        \\print()
        \\warn("@on")
        \\print()
        \\print(pcall(warn, "x", false))
    expected :: string.["[a|1][b|1][1|0]", "[@on|0]", "false\tbad argument #2 to 'warn' (string expected, got boolean)"]
    return expect_snippet(t, code, expected)
}

/*
 * warn's pieces are C strings upstream (lua_tostring, then lua_warning's const char *): a piece ends at its first
 * '\0', so lua.exe -W prints "Lua warning: ac" for warn("a\0b", "c\0d").
 */
warn_cuts_a_piece_at_its_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\warn("a\0b", "c\0d")
        \\print()
    expected :: string.["[a|1][c|0]"]
    return expect_snippet(t, code, expected)
}

/* lundump.hsc's luaU_undump before L5: a binary chunk loads as a bad one would, nil and the message */
load_gives_back_binary_chunks_as_not_ported #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(load("\27Lua"))
        \\print(load("\27Lua", "=named"))
        \\print(load("\27Lua", "@file.luac", "b"))
        \\print(load("\27Lua", "chunk"))
        \\print(load("\27Lua", nil, "t"))
        \\local parts = {"\27", "Lua", "more"}
        \\local i = 0
        \\print(load(function() i = i + 1 return parts[i] end, "=reader"))
    expected :: string.[
        "nil\tbinary string: loading a binary chunk is not ported yet",
        "nil\tnamed: loading a binary chunk is not ported yet",
        "nil\tfile.luac: loading a binary chunk is not ported yet",
        "nil\tchunk: loading a binary chunk is not ported yet",
        "nil\tattempt to load a binary chunk (mode is 't')",
        "nil\treader: loading a binary chunk is not ported yet"
    ]
    return expect_snippet(t, code, expected)
}
