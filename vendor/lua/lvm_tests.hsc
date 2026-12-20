package lua

import compiler from "base:compiler"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of lvm.hsc: lvm.h's macros, the conversions, arithmetic and comparisons on their own, and luaV_execute on
 * chunks compiled with parse_chunk. Upstream's behavior (lua 5.5.1, the reference lua.exe) is the expectation.
 */

/** A short string value made in L, or the program ends when there's no memory. */
vm_string :: fn(L : ptr[mut lua_State], o : ptr[mut TValue], text : string) {
    setsvalue(L, o, luaS_new(L, text) or_else abort_state("no memory"))
}

/*
 * The fast gets and sets work on tables only, without metamethods: anything else is LUA_VNOTABLE or HNOTATABLE, an
 * absent key an empty tag, which luaV_finishget/luaV_finishset finish.
 */
fast_gets_and_sets_reach_tables_only #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    h := luaH_new(L) or_else abort_state("no memory")
    tv : TValue
    sethvalue(L, &tv, h)
    // the key in a stack slot: luaV_fastset's key is #escaping
    key := s2v(L, L.top.p)
    vm_string(L, key, "x")
    val : TValue
    setivalue(&val, 7)
    res : TValue
    notable : TValue
    setivalue(&notable, 1)
    testing.expect_eq(t, luaV_fastget(&notable, key, &res, luaH_get), LUA_VNOTABLE, "an integer isn't a table")
    testing.expect_eq(t, luaV_fastgeti(&notable, 1, &res), LUA_VNOTABLE, "nor for an integer key")
    testing.expect_eq(t, luaV_fastset(&notable, key, &val, luaH_pset), HNOTATABLE, "nor to set")
    testing.expect_eq(t, luaV_fastseti(&notable, 1, &val), HNOTATABLE, "nor to set an integer key")
    testing.expect(t, tagisempty(luaV_fastget(&tv, tsvalue(key), &res, luaH_getshortstr)), "x absent at first")
    testing.expect(t, luaV_fastset(&tv, tsvalue(key), &val, luaH_psetshortstr) != HOK, "a new key needs finishset")
    testing.require(t, luaH_finishset(L, h, key, &val, luaH_pset(h, key, &val)) is_ok, "inserted")?
    testing.expect_eq(t, luaV_fastset(&tv, tsvalue(key), &val, luaH_psetshortstr), HOK, "now set in place")
    luaV_finishfastset(L, &tv, &val)
    testing.expect_eq(t, luaV_fastget(&tv, key, &res, luaH_get), LUA_VNUMINT, "found by the generic get")
    testing.expect_eq(t, ivalue(&res), 7, "its value")
    testing.expect(t, tagisempty(luaV_fastgeti(&tv, 1, &res)), "t[1] absent")
    return .Ok
}

/*
 * tonumber and tointeger coerce strings holding a whole numeral, as Lua's arithmetic does ("10" + 1 is 11, " 0x10 "
 * converts, "1e1" is the float 10.0, "3.5" isn't an integer, "1\0" isn't a numeral).
 */
conversions_coerce_numerals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    o : TValue
    n : lua_Number
    i : lua_Integer
    vm_string(L, &o, "10")
    testing.expect(t, tonumber(&o, &n) && n == 10.0, "\"10\" as a float")
    testing.expect(t, tointeger(&o, &i) && i == 10, "\"10\" as an integer")
    vm_string(L, &o, " 0x10 ")
    testing.expect(t, tointeger(&o, &i) && i == 16, "hex with spaces")
    vm_string(L, &o, "1e1")
    testing.expect(t, tointeger(&o, &i) && i == 10, "1e1 has an integral value")
    vm_string(L, &o, "3.5")
    testing.expect(t, tonumber(&o, &n) && n == 3.5, "3.5 as a float")
    testing.expect(t, !tointeger(&o, &i), "3.5 isn't an integer")
    testing.expect_eq(t, luaV_tointeger(&o, &i, .F2Ifloor), 1, "but floors")
    testing.expect_eq(t, i, 3, "to 3")
    vm_string(L, &o, "1\u{00}")
    testing.expect(t, !tonumber(&o, &n), "a '\\0' ends no numeral")
    vm_string(L, &o, "x")
    testing.expect(t, !tonumber(&o, &n), "x isn't a numeral")
    setbtvalue(&o)
    testing.expect(t, !tonumber(&o, &n) && !tointeger(&o, &i), "true isn't a number")
    setfltvalue(&o, 2.0)
    testing.expect(t, tointeger(&o, &i) && i == 2, "2.0 is 2")
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * luaV_execute end to end: chunks loaded with luaL_loadstring and run with lua_pcall, their results read back as
 * text. Each expectation is what the reference lua.exe (5.5.1) prints for the same chunk.
 */

/** A raise that reached the test outside a protected call: released, and given as status -1. */
vm_status :: fn(r : Result[i32, Thrown]) -> i32 {
    held := r
    match compiler.take(&held) {
        case Ok(status) => return status
        case Error(thrown) => {
            Thrown_release(thrown)
            return -1
        }
    }
}

/** Whether r is Ok: a raise outside a protected call is released, and false. */
vm_done :: fn(r : Result[void, Thrown]) -> bool {
    held := r
    match compiler.take(&held) {
        case Ok => return true
        case Error(thrown) => {
            Thrown_release(thrown)
            return false
        }
    }
}

/** Value idx of L's stack as print would write it: tostring's text for strings and numbers, else the type's name. */
vm_text :: fn(L : ptr[mut lua_State], idx : i32) -> string {
    o := s2v(L, cast[StkId](cast[i32](bit_cast[ptr[mut CallInfo]](L.ci).func.p) + idx))
    if ttisnil(o) {
        return "nil"
    }
    if ttisboolean(o) {
        return if ttistrue(o) { "true" } else { "false" }
    }
    if ttisnumber(o) {
        if luaO_tostring(L, o) is_error {
            abort_state("no memory")
        }
    }
    if ttisstring(o) {
        return getstring(tsvalue(o))
    }
    return ttypename(ttype(o))
}

/**
 * Runs chunk on a fresh state and expects its status and its results (or the error message), joined by tabs as print
 * joins them.
 */
run_expect :: fn(
    t : ptr[mut testing.T],
    chunk #escaping : string,
    status : i32,
    wanted : string,
    libs : bool = false,
    location := #caller_location
) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state", location)?
    if libs {
        testing.require(t, vm_done(luaL_openlibs(L)), "libraries opened", location)?
    }
    base := lua_gettop(L)
    got := vm_status(luaL_loadstring(L, chunk))
    if got == LUA_OK {
        got = vm_status(lua_pcall(L, 0, LUA_MULTRET, 0))
    }
    testing.expect_eq(t, got, status, "status of %1", location)
    b := strings.make_builder()
    defer strings.free_builder(&b)
    top := lua_gettop(L)
    for idx in (base + 1)..=top {
        if idx > base + 1 {
            strings.builder_append(&b, "\t")
        }
        strings.builder_append(&b, vm_text(L, idx))
    }
    testing.expect_eq(t, strings.builder_string(&b), wanted, "results", location)
    L.top.p = cast[StkId](cast[i32](bit_cast[ptr[mut CallInfo]](L.ci).func.p) + base + 1) // pop what's left
    close_counted(t, counted, location)
    return .Ok
}

/**
 * Arithmetic on integers and floats, wrapping, floor division and modulo with negative operands, and the bitwise ops.
 */
runs_arithmetic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect(t, "return 1 + 2", LUA_OK, "3")?
    run_expect(
        t,
        "local a, b = 7, -2 return a // b, a % b, a / b, -a, a * b, a - b",
        LUA_OK,
        "-4\t-1\t-3.5\t-7\t-14\t9"
    )?
    run_expect(
        t,
        "local a = 7.5 return a // 2, a % -2, a + 1, 2 ^ 10, 10 // 0.0",
        LUA_OK,
        "3.0\t-0.5\t8.5\t1024.0\tinf"
    )?
    run_expect(
        t,
        "local a = 6 return a & 3, a | 9, a ~ 5, ~a, a << 2, a >> 1, 1 << 64, -1 >> 63",
        LUA_OK,
        "2\t15\t3\t-7\t24\t3\t0\t1"
    )?
    run_expect(t, "local m = math return 9223372036854775807 + 1", LUA_OK, "-9223372036854775808")?
    run_expect(
        t,
        "local x = 3 return x + 1, x - 1.5, x * 2, x % 2, x // 2, x / 2, x ^ 2",
        LUA_OK,
        "4\t1.5\t6\t1\t1\t1.5\t9.0"
    )?
    /*
     * strings in arithmetic go through the string library's metamethods (lstrlib), unopened here; concatenation
     * converts numbers
     */
    run_expect(
        t,
        "return 10 .. '', 1.5 .. 'x', -0.0 .. '', 2^63 .. ''",
        LUA_OK,
        "10\t1.5x\t-0.0\t9.2233720368547758e+18"
    )?
    run_expect(t, "local a = 5 return a & 1.0, 3.0 | 0", LUA_OK, "1\t3")?
    return .Ok
}

/** Errors raised by the VM carry upstream's messages, with the chunk's position. */
raises_arithmetic_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect(
        t,
        "local x = 0 return 1 // x",
        LUA_ERRRUN,
        "[string \"local x = 0 return 1 // x\"]:1: attempt to divide by zero"
    )?
    run_expect(
        t,
        "local x = 0 return 1 % x",
        LUA_ERRRUN,
        "[string \"local x = 0 return 1 % x\"]:1: attempt to perform 'n%0'"
    )?
    run_expect(
        t,
        "local t = {} return t + 1",
        LUA_ERRRUN,
        "[string \"local t = {} return t + 1\"]:1: attempt to perform arithmetic on a table value (local 't')"
    )?
    run_expect(
        t,
        "local s = 1.5 return s | 1",
        LUA_ERRRUN,
        "[string \"local s = 1.5 return s | 1\"]:1: number (local 's') has no integer representation"
    )?
    run_expect(t, "return {} < {}", LUA_ERRRUN, "[string \"return {} < {}\"]:1: attempt to compare two table values")?
    run_expect(
        t,
        "local x return x.y",
        LUA_ERRRUN,
        "[string \"local x return x.y\"]:1: attempt to index a nil value (local 'x')"
    )?
    run_expect(
        t,
        "local x return #x",
        LUA_ERRRUN,
        "[string \"local x return #x\"]:1: attempt to get length of a nil value (local 'x')"
    )?
    run_expect(
        t,
        "local x = {} return 'a' .. x",
        LUA_ERRRUN,
        "[string \"local x = {} return 'a' .. x\"]:1: attempt to concatenate a table value (local 'x')"
    )?
    run_expect(t, "for i = 1, 10, 0 do end", LUA_ERRRUN, "[string \"for i = 1, 10, 0 do end\"]:1: 'for' step is zero")?
    run_expect(
        t,
        "for i = 1, {} do end",
        LUA_ERRRUN,
        "[string \"for i = 1, {} do end\"]:1: bad 'for' limit (number expected, got table)"
    )?
    return .Ok
}

/** Comparisons: integers and floats exactly, strings by bytes, NaN unordered. */
runs_comparisons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect(
        t,
        "local a, b = 1, 2.0 return a < b, a <= b, a > b, a >= b, a == b, a ~= b",
        LUA_OK,
        "true\ttrue\tfalse\tfalse\tfalse\ttrue"
    )?
    run_expect(
        t,
        "local i, f = 9007199254740993, 2^53 return i > f, i == f, f < i, 1 == 1.0",
        LUA_OK,
        "true\tfalse\ttrue\ttrue"
    )?
    run_expect(
        t,
        "local a, b = 'a\\0b', 'a\\0c' return a < b, 'abc' < 'abd', 'ab' < 'abc', '' < 'a', 'b' <= 'a'",
        LUA_OK,
        "true\ttrue\ttrue\ttrue\tfalse"
    )?
    run_expect(t, "local n = 0/0 return n == n, n < 1, n >= 1, 1 < n", LUA_OK, "false\tfalse\tfalse\tfalse")?
    run_expect(
        t,
        "local x = 5 return x < 10, x > 10, x <= 5, x >= 6, x == 5, 5.0 == x",
        LUA_OK,
        "true\tfalse\ttrue\tfalse\ttrue\ttrue"
    )?
    run_expect(t, "local x = 'a' return x == 'a', x ~= 'b', not x, not nil", LUA_OK, "true\ttrue\tfalse\ttrue")?
    return .Ok
}

/** Loops of every kind, and goto. */
runs_loops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect(t, "local s = 0 for i = 1, 100 do s = s + i end return s", LUA_OK, "5050")?
    run_expect(t, "local s = 0 for i = 10, 1, -3 do s = s * 10 + i end return s", LUA_OK, "10741")?
    run_expect(t, "local s = 0 for i = 1, 2, 0.5 do s = s + i end return s", LUA_OK, "4.5")?
    run_expect(
        t,
        "local n = 0 for i = math, 1 do end",
        LUA_ERRRUN,
        "[string \"local n = 0 for i = math, 1 do end\"]:1: bad 'for' initial value (number expected, got nil)"
    )?
    run_expect(
        t,
        "local n = 0 for i = 9223372036854775806, 9223372036854775807 do n = n + 1 end return n",
        LUA_OK,
        "2"
    )?
    run_expect(t, "local n = 0 for i = 1, 3.7 do n = i end return n", LUA_OK, "3")?
    run_expect(t, "local n = 0 for i = 1, -1e300 do n = n + 1 end return n", LUA_OK, "0")?
    run_expect(t, "local i, s = 0, 0 while i < 5 do i = i + 1 s = s + i end return s", LUA_OK, "15")?
    run_expect(t, "local i = 0 repeat i = i + 1 until i >= 7 return i", LUA_OK, "7")?
    run_expect(t, "local i = 0 ::top:: i = i + 1 if i < 3 then goto top end return i", LUA_OK, "3")?
    run_expect(
        t,
        "local function it(s, c) if c < s then return c + 1 end end local n = 0 for i in it, 4, 0 do n = n + i end return n",
        LUA_OK,
        "10"
    )?
    return .Ok
}

/** Calls, returns, varargs, closures and their upvalues, tail calls, recursion. */
runs_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect(
        t,
        "local function fib(n) if n < 2 then return n end return fib(n - 1) + fib(n - 2) end return fib(20)",
        LUA_OK,
        "6765"
    )?
    run_expect(t, "local function f(...) return ... end return f(1, nil, 3)", LUA_OK, "1\tnil\t3")?
    run_expect(t, "local function f(a, ...) local x, y = ... return a, x, y end return f(1, 2)", LUA_OK, "1\t2\tnil")?
    run_expect(t, "local function f() return 1, 2 end local t = {f(), f()} return #t, f()", LUA_OK, "3\t1\t2")?
    run_expect(
        t,
        "local function c() local n = 0 return function() n = n + 1 return n end end local a, b = c(), c() a() a() return a(), b()",
        LUA_OK,
        "3\t1"
    )?
    run_expect(
        t,
        "local fs = {} for i = 1, 3 do fs[i] = function() return i end end return fs[1](), fs[2](), fs[3]()",
        LUA_OK,
        "1\t2\t3"
    )?
    run_expect(
        t,
        "local function loop(n) if n == 0 then return 'done' end return loop(n - 1) end return loop(100000)",
        LUA_OK,
        "done"
    )?
    run_expect(t, "local function f() end return f()", LUA_OK, "")?
    run_expect(t, "local function f() return end local a, b = f() return a, b", LUA_OK, "nil\tnil")?
    run_expect(t, "local x <const> = 10 local function f() return x * 2 end return f()", LUA_OK, "20")?
    run_expect(t, "local function f(...) local t = {...} return #t end return f(1, 2, 3, 4)", LUA_OK, "4")?
    run_expect(t, "local x = 1 local function f() x = x + 1 end f() f() return x", LUA_OK, "3")?
    run_expect(t, "return (nil)()", LUA_ERRRUN, "[string \"return (nil)()\"]:1: attempt to call a nil value")?
    return .Ok
}

/** Tables: constructors (big ones through SETLIST with an extra argument), fields, methods, length, concat. */
runs_tables_and_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect(
        t,
        "local t = {10, 20, 30, x = 1, ['y'] = 2} return #t, t[2], t.x, t.y, t[4]",
        LUA_OK,
        "3\t20\t1\t2\tnil"
    )?
    run_expect(
        t,
        "local t = {} for i = 1, 100 do t[i] = i * i end return #t, t[50], t[100]",
        LUA_OK,
        "100\t2500\t10000"
    )?
    run_expect(t, "local o = {n = 2} function o:add(x) return self.n + x end return o:add(3)", LUA_OK, "5")?
    run_expect(t, "local t = {} t[1.0] = 'a' t[2^53] = 'b' return t[1], t[9007199254740992]", LUA_OK, "a\tb")?
    run_expect(t, "local s = 'ab' .. 'cd' .. 1 .. 2.5 return s, #s, #''", LUA_OK, "abcd12.5\t8\t0")?
    run_expect(
        t,
        "local a = string.rep return a",
        LUA_ERRRUN,
        "[string \"local a = string.rep return a\"]:1: attempt to index a nil value (global 'string')"
    )?
    run_expect(t, "local s = '' for i = 1, 50 do s = s .. 'x' end return #s", LUA_OK, "50")?
    run_expect(t, "x = 5 y = x * 2 return y, z", LUA_OK, "10\tnil")?
    run_expect(t, "local t = {1, 2, 3, nil} return #t", LUA_OK, "3")?
    return .Ok
}

/** run_expect on a state with the libraries L3 has (base, coroutine, string) opened. */
run_expect_libs :: fn(
    t : ptr[mut testing.T],
    chunk #escaping : string,
    status : i32,
    wanted : string,
    location := #caller_location
) -> testing.Outcome {
    return run_expect(t, chunk, status, wanted, true, location)
}

/** Metamethods of every kind the VM calls, through tables' metatables. */
runs_metamethods #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect_libs(
        t,
        "local t = setmetatable({}, {__add = function(a, b) return 42 end}) return t + 1, 1 + t, t + t",
        LUA_OK,
        "42\t42\t42"
    )?
    run_expect_libs(
        t,
        "local base = {x = 1} local mid = setmetatable({}, {__index = base}) local t = setmetatable({}, {__index = mid}) return t.x, t.y, t[1]",
        LUA_OK,
        "1\tnil\tnil"
    )?
    run_expect_libs(
        t,
        "local t = setmetatable({}, {__index = function(t, k) return k .. '!' end}) return t.a, t[1], t[2.5]",
        LUA_OK,
        "a!\t1!\t2.5!"
    )?
    run_expect_libs(
        t,
        "local t = setmetatable({}, {__newindex = function(t, k, v) rawset(t, k, v * 2) end}) t.a = 5 t[1] = 6 return t.a, t[1]",
        LUA_OK,
        "10\t12"
    )?
    run_expect_libs(
        t,
        "local store = {} local t = setmetatable({}, {__newindex = store}) t.a = 1 t[3] = 2 return rawget(t, 'a'), store.a, store[3]",
        LUA_OK,
        "nil\t1\t2"
    )?
    run_expect_libs(
        t,
        "local mt = {__eq = function() return true end, __lt = function() return true end, __le = function() return false end} local a, b = setmetatable({}, mt), setmetatable({}, mt) return a == b, a < b, a <= b, a > b, a ~= b",
        LUA_OK,
        "true\ttrue\tfalse\ttrue\tfalse"
    )?
    run_expect_libs(
        t,
        "local mt = {__len = function() return 7 end, __concat = function(a, b) return 'cat' end, __unm = function() return 'neg' end, __bnot = function() return 'not' end, __call = function(self, x) return x + 1 end} local t = setmetatable({}, mt) return #t, t .. 'x', 'x' .. t, -t, ~t, t(4)",
        LUA_OK,
        "7\tcat\tcat\tneg\tnot\t5"
    )?
    run_expect_libs(
        t,
        "local t = setmetatable({}, {__add = function(a, b) return type(a) .. type(b) end, __sub = function(a, b) return type(a) .. type(b) end, __band = function(a, b) return type(a) .. type(b) end}) return t + 1, 1 + t, t - 2.5, 2.5 - t, t & 1, 1 & t",
        LUA_OK,
        "tablenumber\tnumbertable\ttablenumber\tnumbertable\ttablenumber\tnumbertable"
    )?
    run_expect_libs(
        t,
        "local t = setmetatable({}, {__lt = function(a, b) return type(a) == 'table' end, __le = function(a, b) return type(b) == 'table' end}) return t < 1, 1 < t, t > 1, t <= 2.5, 2.5 >= t",
        LUA_OK,
        "true\tfalse\tfalse\tfalse\tfalse"
    )?
    run_expect_libs(
        t,
        "local t = {} setmetatable(t, {__index = t}) return t.x",
        LUA_ERRRUN,
        "[string \"local t = {} setmetatable(t, {__index = t}) r...\"]:1: '__index' chain too long; possible loop"
    )?
    run_expect_libs(
        t,
        "local t = {} setmetatable(t, {__newindex = t}) t.x = 1",
        LUA_ERRRUN,
        "[string \"local t = {} setmetatable(t, {__newindex = t}...\"]:1: '__newindex' chain too long; possible loop"
    )?
    run_expect_libs(t, "return '10' + 1, '0x10' * 2, '1e1' // 1, -'2', 10 .. 20", LUA_OK, "11\t32\t10.0\t-2\t1020")?
    run_expect_libs(
        t,
        "return pcall(function() local x = nil; x.y = 1 end)",
        LUA_OK,
        "false\t[string \"return pcall(function() local x = nil; x.y = ...\"]:1: attempt to index a nil value (local 'x')"
    )?
    run_expect_libs(
        t,
        "local function f() return 1 + f() end local ok, e = pcall(f) return ok, e",
        LUA_OK,
        "false\t[string \"local function f() return 1 + f() end local o...\"]:1: stack overflow"
    )?
    return .Ok
}

/*
 * Yields inside metamethods, iterators and __close: the coroutine's frames are only data, and luaV_finishOp completes
 * each interrupted opcode on the next resume.
 */
yields_across_metamethods #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run_expect_libs(
        t,
        "local y = coroutine.yield local mt = {__index = function(t, k) return y(k) end, __add = function() return y('add') end, __lt = function() return y('lt') end, __le = function() return y('le') end, __concat = function() return y('cat') end, __eq = function() return y('eq') end, __len = function() return y('len') end, __unm = function() return y('unm') end, __newindex = function(t, k, v) y('set') end} local t, u = setmetatable({}, mt), setmetatable({}, mt) local co = coroutine.create(function() local a = t.foo local b = t + 1 local c = t < u local d = 'a' .. t .. 'b' local e = t == u local f = #t local g = -t t.z = 1 local h = 2 <= t local i = t >= 3 return a, b, c, d, e, f, g, h, i end) local log, res = '', {coroutine.resume(co)} local n = 0 while coroutine.status(co) ~= 'dead' do log = log .. tostring(res[2]) .. ';' n = n + 1 res = {coroutine.resume(co, n)} end return log, res[1], res[2], res[3], res[4], res[5], res[6], res[7], res[8], res[9], res[10]",
        LUA_OK,
        "foo;add;lt;cat;eq;len;unm;set;le;le;\ttrue\t1\t2\ttrue\ta4\ttrue\t6\t7\ttrue\ttrue"
    )?
    run_expect_libs(
        t,
        "local co = coroutine.wrap(function() for i in function(s, c) if c < 3 then coroutine.yield(c) return c + 1 end end, nil, 0 do end return 'end' end) return co(), co(), co(), co()",
        LUA_OK,
        "0\t1\t2\tend"
    )?
    run_expect_libs(
        t,
        "local co = coroutine.wrap(function() do local x <close> = setmetatable({}, {__close = function() coroutine.yield('closing') end}) end return 'done' end) return co(), co()",
        LUA_OK,
        "closing\tdone"
    )?
    run_expect_libs(
        t,
        "local co = coroutine.wrap(function(...) local x <close> = setmetatable({}, {__close = function() coroutine.yield('closing') end}) return ... end) return co(1, 2, 3), co()",
        LUA_OK,
        "closing\t1\t2\t3"
    )?
    run_expect_libs(
        t,
        "local co = coroutine.wrap(function() local t = setmetatable({}, {__concat = function(a, b) return coroutine.yield('c') end}) return 1 .. 2 .. t .. 3 .. 4 end) return co(), co('x')",
        LUA_OK,
        "c\t12x"
    )?
    return .Ok
}
