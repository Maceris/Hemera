package lua

import runtime from "base:runtime"
import testing from "std:testing"
import text_buffer from "std:text_buffer"

/*
 * Tests of lauxlib.hsc, with upstream's behavior as the expectation: C Lua 5.5.1's (lua.exe of the reference build)
 * output for the same chunks, where a chunk runs. Chunks are named "=t" and run by lua_pcall straight from the host,
 * so a traceback ends at the chunk, where lua.exe's goes on through its own frames ("[C]: in ?").
 */

/** A state for these tests, luaL_newstate's: the context's allocator, panic, warnings on. */
aux_state :: fn() -> ptr[mut lua_State]? {
    return luaL_newstate()
}

/**
 * Why the tests of lauxlib's warning functions are left out of the test build: those functions switch with
 * lua_setwarnf, an API call, from inside lua_warning's lock, which ltests.h's lock checks refuse; upstream's test build
 * never installs them (its luaL_newstate sets no warning function, and the T library sets ltests' warnf).
 */
LAUXLIB_WARNINGS_SKIP :: "the test build's lock checks refuse lauxlib's warning functions, as upstream's would"

/** What a state's write function was given: the text, both outputs together, and how much went to the error output. */
Captured :: struct {
    text : u8[2048],
    count : usize,
    errors : usize,
}

/** A lua_WriteFunction into a Captured (ud), dropping what doesn't fit. */
capture_write :: fn(ud : rawptr, s : string, toerror : bool) {
    c := cast[ptr[mut Captured]](ud)
    bytes :: string_bytes(s)
    for i in 0..<bytes.count {
        if c.count < c.text.count {
            c.text[c.count] = bytes[i]
            c.count += 1
        }
    }
    if toerror {
        c.errors += bytes.count
    }
}

/** What c holds, as text. */
captured :: fn(c : ptr[Captured]) -> string {
    return bytes_string(head_bytes(c.text[..], c.count))
}

/** Loads text as chunk "=t" and runs it with lua_pcall, no handler; gives the status, the results or error on top. */
run_chunk :: fn(L : ptr[mut lua_State], text #escaping : string, nresults : i32 = 1) -> i32 {
    status := test_ok(luaL_loadbufferx(L, text, text.count, "=t", null))
    if status != LUA_OK {
        return status
    }
    return test_ok(lua_pcall(L, 0, nresults, 0))
}

/** The string at L's top, or "" when it isn't one. */
top_string :: fn(L : ptr[mut lua_State]) -> string {
    if lua_type(L, -1) != LUA_TSTRING {
        return ""
    }
    return test_ok(lua_tostring(L, -1)) or_else ""
}

/** Sets global name to C function f. */
set_cfunction :: fn(L : ptr[mut lua_State], name : string, f : lua_CFunction) {
    lua_pushcfunction(L, f)
    test_done(lua_setglobal(L, name))
}

/** A C function: luaL_traceback of its own thread from level 1, with argument 1 as the message if given. */
traceback_fn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    msg := lua_tostring(L, 1)?
    luaL_traceback(L, L, msg, 1)?
    return .Ok(1)
}

/** A C function like math.abs over a float: argument 1 must be a number. */
need_number :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, luaL_checknumber(L, 1)?)
    return .Ok(1)
}

/** A C function like string.rep's checks: a string, then an integer. */
need_string_integer :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checklstring(L, 1, null)?
    luaL_checkinteger(L, 2)?
    return .Ok(0)
}

/** A C function raising luaL_error("boom %d", 7). */
boom_fn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return luaL_error(L, "boom %d", 7)
}

/** The options option_fn takes. */
OPTIONS :: string.["one", "two", "three"]

/** A C function choosing among OPTIONS, default "two"; gives the index. */
option_fn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](luaL_checkoption(L, 1, "two", OPTIONS)?))
    return .Ok(1)
}

/** A C function: argument 1, a string, added byte by byte with luaL_addchar, argument 2 times. */
addchar_fn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    s := luaL_checklstring(L, 1, null)?
    n := luaL_checkinteger(L, 2)?
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    bytes :: string_bytes(s)
    for k in 0..<n {
        for i in 0..<bytes.count {
            luaL_addchar(&b, bytes[i])?
        }
    }
    luaL_pushresult(&b)?
    return .Ok(1)
}

/** A module's open function for luaL_requiref: a table whose "opened" counts how often it's been opened. */
open_mod :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_getfield(L, LUA_REGISTRYINDEX, "mod_opens")?
    opens := lua_tointeger(L, -1) + 1 // nil: 0
    lua_pushinteger(L, opens)
    lua_setfield(L, LUA_REGISTRYINDEX, "mod_opens")?
    lua_createtable(L, 0, 1)?
    lua_pushinteger(L, opens)
    lua_setfield(L, -2, "opened")?
    return .Ok(1)
}

/** The port's cstr_ helpers read their strings as C does, up to the first '\0'. */
cstr_helpers_stop_at_the_first_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, cstr_eq("abc", "abc"), "equal strings")
    testing.expect(t, cstr_eq("abc", "abc\u{0}x"), "strcmp stops at the '\\0'")
    testing.expect(t, !cstr_eq("ab", "abc"), "a prefix isn't equal")
    testing.expect(t, cstr_eq("", ""), "two empty strings")
    testing.expect_eq(t, cstr_str("hello world", "o w"), 4, "strstr finds the first occurrence")
    testing.expect_eq(t, cstr_str("aaa", "aa"), 0, "the first of overlapping ones")
    testing.expect_eq(t, cstr_str("a\u{0}b", "b"), -1, "nothing past the '\\0' is searched")
    testing.expect_eq(t, cstr_str("abc", ""), 0, "an empty pattern is found at the start, as strstr's")
    testing.expect_eq(t, cstr_str("ab", "abc"), -1, "a pattern longer than the text")
    return .Ok
}

/** LUAL_NUMSIZES is upstream's with 64-bit integers and floats: 8 * 16 + 8. */
numsizes_are_upstreams #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, LUAL_NUMSIZES, 136, "sizeof(lua_Integer) * 16 + sizeof(lua_Number)")
    return .Ok
}

/** luaL_newstate's state passes luaL_checkversion. */
checkversion_accepts_the_core #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    test_done(luaL_checkversion(L))
    return .Ok
}

/*
 * Upstream: a buffer starts in its init space with a light userdata placeholder on the stack; past LUAL_BUFFERSIZE it
 * moves into a box (a full userdata) in the placeholder's slot; luaL_pushresult leaves only the string.
 */
buffer_grows_from_its_init_space_into_a_box #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    top := lua_gettop(L)
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    testing.expect_eq(t, lua_gettop(L), top + 1, "buffinit pushes one slot")
    testing.expect_eq(t, lua_type(L, -1), LUA_TLIGHTUSERDATA, "the placeholder is a light userdata")
    testing.expect(t, !buffonstack(&b), "no box yet")
    test_done(luaL_addstring(&b, "hello"))
    testing.expect_eq(t, luaL_bufflen(&b), 5, "five bytes")
    testing.expect(t, !buffonstack(&b), "five bytes fit the init space")
    testing.expect_eq(t, luaL_buffaddr(&b).count, LUAL_BUFFERSIZE, "the init space's size")
    for i in 0..<LUAL_BUFFERSIZE {
        test_done(luaL_addchar(&b, cast[u8]('a') + cast[u8](i % 26)))
    }
    testing.expect(t, buffonstack(&b), "past LUAL_BUFFERSIZE it has a box")
    testing.expect_eq(t, lua_type(L, -1), LUA_TUSERDATA, "the box is in the placeholder's slot")
    testing.expect_eq(t, lua_gettop(L), top + 1, "still one slot")
    testing.expect_eq(t, luaL_buffaddr(&b).count, b.size, "the box's bytes are the buffer's size")
    testing.expect_eq(t, b.n, 5 + LUAL_BUFFERSIZE, "every byte counted")
    test_done(luaL_pushresult(&b))
    testing.expect_eq(t, lua_gettop(L), top + 1, "the result replaces the box")
    len : usize = 0
    s := test_ok(lua_tolstring(L, -1, &len)) or_else ""
    testing.expect_eq(t, len, 5 + LUAL_BUFFERSIZE, "the result's length")
    bytes :: string_bytes(s)
    testing.require_eq(t, bytes.count, 5 + LUAL_BUFFERSIZE, "the result's bytes")?
    testing.expect_eq(t, bytes_string(head_bytes(bytes, 5)), "hello", "the init space's bytes were copied into the box")
    testing.expect_eq(t, cast[u8](cstr_at(s, 5)), cast[u8]('a'), "then the added bytes")
    if LUAL_BUFFERSIZE > 26 {
        // the alphabet comes round again (not in the test build, whose LUAL_BUFFERSIZE is 23)
        testing.expect_eq(t, cast[u8](cstr_at(s, 5 + 26)), cast[u8]('a'), "in order")
    }
    testing.expect_eq(
        t,
        cast[u8](cstr_at(s, cast[int](4 + LUAL_BUFFERSIZE))),
        cast[u8]('a') + cast[u8]((LUAL_BUFFERSIZE - 1) % 26),
        "to the last"
    )
    return .Ok
}

/** A small result is a plain string; luaL_buffsub drops bytes from the end; pushresultsize counts what was written. */
buffer_small_result_and_buffsub #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    top := lua_gettop(L)
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    test_done(luaL_addlstring(&b, "abcdef", 4))
    luaL_buffsub(&b, 1)
    testing.expect_eq(t, test_ok(write_xy(&b)), 3, "the free area holds at least the 3 bytes asked for")
    test_done(luaL_pushresultsize(&b, 2))
    testing.expect_eq(t, lua_gettop(L), top + 1, "only the result is left")
    testing.expect_eq(t, top_string(L), "abcxy", "abc, then the two bytes written")
    return .Ok
}

/** luaL_addvalue adds the value at the top, with the buffer's slot below it, growing into a box there if need be. */
buffer_addvalue_takes_the_top #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    top := lua_gettop(L)
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    test_ok(lua_pushstring(L, "one,"))
    test_done(luaL_addvalue(&b))
    lua_pushinteger(L, 42)
    test_done(luaL_addvalue(&b)) // a number is converted, as lua_tolstring does
    testing.expect_eq(t, lua_gettop(L), top + 1, "each value is popped")
    big : u8[3000]
    for i in 0..<big.count {
        big[i] = cast[u8]('z')
    }
    test_ok(lua_pushlstring(L, bytes_string(big[..]), big.count))
    test_done(luaL_addvalue(&b))
    testing.expect(t, buffonstack(&b), "a value bigger than the init space makes a box")
    testing.expect_eq(t, lua_gettop(L), top + 1, "the box took the placeholder's slot")
    test_done(luaL_pushresult(&b))
    len : usize = 0
    s := test_ok(lua_tolstring(L, -1, &len)) or_else ""
    testing.expect_eq(t, len, 6 + 3000, "one,42 and the 3000 bytes")
    testing.require(t, string_bytes(s).count >= 7, "the bytes")?
    testing.expect_eq(t, bytes_string(head_bytes(string_bytes(s), 7)), "one,42z", "in order")
    return .Ok
}

/** luaL_gsub replaces every occurrence, as upstream's strstr loop. */
gsub_replaces_every_occurrence #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, test_ok(luaL_gsub(L, "a.b.c", ".", "::")), "a::b::c", "each '.'")
    testing.expect_eq(t, test_ok(luaL_gsub(L, "none here", "xyz", "!")), "none here", "no occurrence: as it is")
    testing.expect_eq(t, test_ok(luaL_gsub(L, "..", ".", "")), "", "every occurrence removed")
    return .Ok
}

/** References: nil gives LUA_REFNIL; others count up from 2 (t[1] heads the free list), and a freed one is reused. */
references_reuse_freed_slots #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    test_done(lua_newtable(L))
    top := lua_gettop(L)
    lua_pushnil(L)
    testing.expect_eq(t, test_ok(luaL_ref(L, top)), LUA_REFNIL, "nil's fixed reference")
    test_ok(lua_pushstring(L, "a"))
    r1 := test_ok(luaL_ref(L, -2))
    test_ok(lua_pushstring(L, "b"))
    r2 := test_ok(luaL_ref(L, top))
    testing.expect_eq(t, r1, 2, "the first reference is 2: t[1] is the free list")
    testing.expect_eq(t, r2, 3, "then 3")
    testing.expect_eq(t, lua_gettop(L), top, "each value is popped")
    test_done(luaL_unref(L, top, r1))
    test_ok(lua_pushstring(L, "c"))
    testing.expect_eq(t, test_ok(luaL_ref(L, top)), r1, "the freed reference is given again")
    testing.expect_eq(t, lua_rawgeti(L, top, cast[lua_Integer](r1)), LUA_TSTRING, "holding the new value")
    testing.expect_eq(t, top_string(L), "c", "c")
    test_done(luaL_unref(L, top, LUA_REFNIL)) // negative: nothing
    return .Ok
}

/** luaL_newmetatable makes registry[name] once; luaL_testudata matches a userdata's metatable against it. */
metatables_by_name #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    top := lua_gettop(L)
    testing.expect_eq(t, test_ok(luaL_newmetatable(L, "Thing")), 1, "made")
    testing.expect_eq(t, test_ok(lua_getfield(L, -1, "__name")), LUA_TSTRING, "with __name")
    testing.expect_eq(t, top_string(L), "Thing", "the name")
    test_done(lua_settop(L, top))
    testing.expect_eq(t, test_ok(luaL_newmetatable(L, "Thing")), 0, "already there")
    testing.expect_eq(t, lua_type(L, -1), LUA_TTABLE, "its table pushed anyway")
    test_done(lua_settop(L, top))
    test_ok(lua_newuserdatauv(L, 8, 0))
    testing.expect(t, test_ok(luaL_testudata(L, -1, "Thing")) == null, "no metatable yet")
    test_done(luaL_setmetatable(L, "Thing"))
    testing.expect(t, test_ok(luaL_testudata(L, -1, "Thing")) != null, "now it's a Thing")
    testing.expect(t, test_ok(luaL_testudata(L, -1, "Other")) == null, "not an Other")
    testing.expect_eq(t, lua_gettop(L), top + 1, "testudata leaves the stack as it was")
    return .Ok
}

/** luaL_tolstring writes values as tostring does in C Lua 5.5.1. */
tolstring_writes_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 3)
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "3", "an integer")
    lua_pushnumber(L, 1e100)
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "1e+100", "a float, %.14g")
    lua_pushnumber(L, 1.5)
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "1.5", "1.5")
    lua_pushnumber(L, -0.0)
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "-0.0", "a float that looks integral gets .0")
    lua_pushboolean(L, 1)
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "true", "true")
    lua_pushnil(L)
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "nil", "nil")
    test_ok(lua_pushstring(L, "s"))
    testing.expect_eq(t, test_ok(luaL_tolstring(L, -1, null)), "s", "a string as itself")
    test_done(lua_newtable(L))
    test_ok(luaL_newmetatable(L, "My"))
    test_ok(lua_setmetatable(L, -2))
    s := test_ok(luaL_tolstring(L, -1, null))
    testing.expect(t, cstr_str(s, "My: ") == 0 && cstr_len(s) > 4, "__name: then the address")
    return .Ok
}

/*
 * Upstream: luaL_traceback names each level as the calling code does, marks tail calls, and with more than 22 levels
 * shows the first 10, a line counting the skipped ones, and the last 11. lua.exe's (load(c, "=t") under pcall) goes
 * on with "[C]: in global 'pcall'" and its own frames; here the chunk is the outermost level.
 */
traceback_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    set_cfunction(L, "tb", traceback_fn)
    status := run_chunk(
        L,
        "local function g() return (tb('msg')) end\nlocal function f() local x = g() return x end\nreturn f()"
    )
    testing.expect_eq(t, status, LUA_OK, "the chunk ran")
    testing.expect_eq(
        t,
        top_string(L),
        "msg\nstack traceback:\n\tt:1: in upvalue 'g'\n\tt:2: in function <t:2>\n\t(...tail calls...)",
        "a named upvalue, then a tail-called function"
    )
    status = run_chunk(L, "local function g() return tb('msg') end\nlocal function f() return g() end\nreturn (f())")
    testing.expect_eq(t, status, LUA_OK, "the chunk ran")
    testing.expect_eq(
        t,
        top_string(L),
        "msg\nstack traceback:\n\tt:1: in function <t:1>\n\t(...tail calls...)\n\tt:3: in main chunk",
        "the main chunk"
    )
    status = run_chunk(L, "local function r(n) if n == 0 then return (tb()) end return (r(n - 1)) end\nreturn r(30)")
    testing.expect_eq(t, status, LUA_OK, "the chunk ran")
    // levels 1 to 31: the first 10, 9 skipped (31 - 12 - 11 + 1), then the last 11
    expected : u8[1024]
    text := text_buffer.make(expected[..])
    text_buffer.append(&text, "stack traceback:")
    for i in 0..<10 {
        text_buffer.append(&text, "\n\tt:1: in upvalue 'r'")
    }
    text_buffer.append(&text, "\n\t...\t(skipping 9 levels)")
    for i in 0..<10 {
        text_buffer.append(&text, "\n\tt:1: in upvalue 'r'")
    }
    text_buffer.append(&text, "\n\tt:1: in function <t:1>\n\t(...tail calls...)")
    testing.expect_eq(t, top_string(L), text_buffer.as_string(&text), "the levels in between skipped")
    return .Ok
}

/** An argument error and the chunk that makes it. */
ArgCase :: struct {
    chunk : string,
    expected : string,
}

/** lua.exe's messages for the same calls (need as math.abs, rep as string.rep). */
ARG_CASES :: ArgCase.[
    ArgCase.{
        chunk = "need = need\nneed('x')",
        expected = "t:2: bad argument #1 to 'need' (number expected, got string)",
    },
    ArgCase.{
        chunk = "local t = {need = need}\nt.need({})",
        expected = "t:2: bad argument #1 to 'need' (number expected, got table)",
    },
    ArgCase.{
        chunk = "local t = {m = rep}\nt:m()",
        expected = "t:2: calling 'm' on bad self (string expected, got table)",
    },
    ArgCase.{
        chunk = "local t = {m = rep}\nt.m('x', {})",
        expected = "t:2: bad argument #2 to 'm' (number expected, got table)",
    },
    ArgCase.{
        chunk = "local need = need\nneed(nil)",
        expected = "t:2: bad argument #1 to 'need' (number expected, got nil)",
    },
    ArgCase.{
        chunk = "rep = rep\nrep('x', 1.5)",
        expected = "t:2: bad argument #2 to 'rep' (number has no integer representation)",
    },
    ArgCase.{chunk = "need = need\nneed()", expected = "t:2: bad argument #1 to 'need' (number expected, got no value)"}
]

/** Argument errors read as upstream's, naming the function from the calling code. */
argument_errors_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    set_cfunction(L, "need", need_number)
    set_cfunction(L, "rep", need_string_integer)
    for i in 0..<ARG_CASES.count {
        status := run_chunk(L, ARG_CASES[i].chunk)
        testing.expect_eq(t, status, LUA_ERRRUN, "an error")
        testing.expect_eq(t, top_string(L), ARG_CASES[i].expected, "upstream's message")
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/** luaL_error prefixes the Lua caller's position; luaL_checkoption takes its default and names a bad option. */
errors_and_options #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    set_cfunction(L, "boom", boom_fn)
    set_cfunction(L, "opt", option_fn)
    testing.expect_eq(t, run_chunk(L, "\nboom()"), LUA_ERRRUN, "an error")
    testing.expect_eq(t, top_string(L), "t:2: boom 7", "where, then the message")
    testing.expect_eq(t, run_chunk(L, "return opt('three')"), LUA_OK, "an option")
    testing.expect_eq(t, lua_tointeger(L, -1), 2, "its index")
    testing.expect_eq(t, run_chunk(L, "return opt()"), LUA_OK, "the default")
    testing.expect_eq(t, lua_tointeger(L, -1), 1, "two's index")
    testing.expect_eq(t, run_chunk(L, "return opt('four')"), LUA_ERRRUN, "not an option")
    testing.expect_eq(t, top_string(L), "t:1: bad argument #1 to 'opt' (invalid option 'four')", "upstream's message")
    return .Ok
}

/**
 * A buffer built from Lua through a C function, growing many times (into a box, closed at the end), keeps every byte.
 */
buffer_through_a_c_function #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    set_cfunction(L, "build", addchar_fn)
    testing.expect_eq(t, run_chunk(L, "local s = build('abc', 5000) return #s"), LUA_OK, "it ran")
    testing.expect_eq(t, lua_tointeger(L, -1), 15000, "every byte")
    test_done(lua_settop(L, 0))
    testing.expect_eq(t, run_chunk(L, "return build('xy', 3)"), LUA_OK, "it ran")
    testing.expect_eq(t, top_string(L), "xyxyxy", "in order")
    return .Ok
}

/** luaL_loadstring reports a syntax error as lua_load does; luaL_dostring runs a chunk. */
loadstring_and_dostring #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, test_ok(luaL_loadstring(L, "x = = 1")), LUA_ERRSYNTAX, "a syntax error")
    testing.expect_eq(t, top_string(L), "[string \"x = = 1\"]:1: unexpected symbol near '='", "luac's message")
    test_done(lua_settop(L, 0))
    testing.expect_eq(t, test_ok(luaL_dostring(L, "answer = 42")), 0, "ran")
    testing.expect_eq(t, test_ok(lua_getglobal(L, "answer")), LUA_TNUMBER, "set its global")
    testing.expect_eq(t, lua_tointeger(L, -1), 42, "42")
    return .Ok
}

/** luaL_newstate's warnings: on, to the error output; "@off" and "@on" switch them; pieces continue a line. */
warnings_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_TESTS {
        return testing.skip(t, LAUXLIB_WARNINGS_SKIP)
    }
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    c := runtime.new(Captured)
    defer runtime.free(c)
    lua_setwritef(L, capture_write, cast[rawptr](c))
    lua_warning(L, "one", 0)
    lua_warning(L, "@off", 0)
    lua_warning(L, "hidden", 0)
    lua_warning(L, "@on", 0)
    lua_warning(L, "two ", 1)
    lua_warning(L, "@notcontrol", 0) // continuing a message: not a control
    lua_warning(L, "@unknown", 0) // a control nothing knows: ignored
    testing.expect_eq(t, captured(c), "Lua warning: one\nLua warning: two @notcontrol\n", "upstream's lines")
    testing.expect_eq(t, c.errors, c.count, "all to the error output")
    return .Ok
}

/** luaL_getsubtable makes a table once; luaL_requiref opens a module once, keeping it in _LOADED and as a global. */
subtables_and_requiref #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    test_done(lua_newtable(L))
    testing.expect_eq(t, test_ok(luaL_getsubtable(L, -1, "sub")), 0, "made")
    test_done(lua_pop(L, 1))
    testing.expect_eq(t, test_ok(luaL_getsubtable(L, -1, "sub")), 1, "there")
    test_done(lua_settop(L, 0))
    test_done(luaL_requiref(L, "mod", open_mod, 1))
    testing.expect_eq(t, lua_type(L, -1), LUA_TTABLE, "the module")
    test_done(luaL_requiref(L, "mod", open_mod, 0))
    testing.expect_eq(t, test_ok(lua_getfield(L, -1, "opened")), LUA_TNUMBER, "opened")
    testing.expect_eq(t, lua_tointeger(L, -1), 1, "once")
    testing.expect_eq(t, test_ok(lua_getglobal(L, "mod")), LUA_TTABLE, "and set as a global")
    return .Ok
}

/** bytes' first n, or all of them when there are fewer. */
head_bytes :: fn(bytes : u8[], n : usize) -> u8[] {
    if n > bytes.count {
        return bytes
    }
    return bytes[..<n]
}

/**
 * Writes "xy" into B's free area of at least 3 bytes, through luaL_prepbuffsize, without counting it; gives 3 or less.
 */
write_xy :: fn(B : ptr[mut luaL_Buffer]) -> Result[usize, Thrown] {
    free := luaL_prepbuffsize(B, 3)?
    if free.count < 3 {
        return .Ok(free.count)
    }
    free[0] = cast[u8]('x')
    free[1] = cast[u8]('y')
    return .Ok(3)
}

/** Without files, luaL_loadfilex pushes upstream's errfile message without errno's text, and gives LUA_ERRFILE. */
loadfilex_reports_it_cannot_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    top := lua_gettop(L)
    testing.expect_eq(t, test_ok(luaL_loadfile(L, "some.lua")), LUA_ERRFILE, "LUA_ERRFILE")
    testing.expect_eq(t, lua_gettop(L), top + 1, "only the message is left")
    testing.expect_eq(t, top_string(L), "cannot open some.lua", "the name without its '@'")
    testing.expect_eq(t, test_ok(luaL_loadfilex(L, null, "t")), LUA_ERRFILE, "standard input")
    testing.expect_eq(t, top_string(L), "cannot open stdin", "named stdin")
    return .Ok
}

/*
 * Upstream: a box's block comes from the state's lua_Alloc and becomes the result's own memory, an external string
 * freed with the state; a box dropped without a result (a raise before luaL_pushresult) is freed by its __gc, or here,
 * with no collector yet, when its slot is closed. Every block the state took is back when it's closed.
 */
buffer_box_memory_is_given_back #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    defer close_counted(t, counted)
    L := testing.require_some(t, counted.L, "a state")?
    big : u8[3000]
    for i in 0..<big.count {
        big[i] = cast[u8]('q')
    }
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    test_done(luaL_addlstring(&b, bytes_string(big[..]), big.count))
    testing.expect(t, buffonstack(&b), "a box")
    test_done(luaL_pushresult(&b))
    testing.expect_eq(t, lua_rawlen(L, -1), 3000, "the result, an external string over the box's block")
    // a second buffer abandoned with its box: closing its slot frees the block
    b2 : luaL_Buffer
    luaL_buffinit(L, &b2)
    test_done(luaL_addlstring(&b2, bytes_string(big[..]), big.count))
    test_done(lua_closeslot(L, -1))
    test_done(lua_settop(L, 0))
    return .Ok
}

/** A buffer grown into a box, then a raise with the box live. */
rp_buffer_then_raise :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    for i in 0..<3000 {
        luaL_addchar(&b, cast[u8]('r'))?
    }
    return luaL_error(L, "after %d", 3000)
}

/** A buffer grown into a box and abandoned: the function returns without pushing the result. */
rp_buffer_abandoned :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    for i in 0..<3000 {
        luaL_addchar(&b, cast[u8]('r'))?
    }
    return .Ok(0)
}

buffer_box_freed_on_a_raise_and_on_return #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    defer close_counted(t, counted)
    L := testing.require_some(t, counted.L, "a state")?
    lua_pushcfunction(L, rp_buffer_then_raise)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_ERRRUN, "raised")
    testing.expect_eq(t, api_top_text(L), "after 3000", "its message")
    test_done(lua_settop(L, 0))
    lua_pushcfunction(L, rp_buffer_abandoned)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_OK, "returned")
    return .Ok
}

/** Builds a buffer across a stack reallocation and a deep Lua call; gives the result and whether the stack grew. */
rp_buffer_across_growth :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    before := stacksize(L)
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    for i in 0..<2000 {
        luaL_addchar(&b, cast[u8]('a'))?
    }
    luaL_checkstack(L, 3000, null)?
    for i in 0..<3000 {
        lua_pushinteger(L, cast[lua_Integer](i))
    }
    lua_settop(L, -3001)?
    text :: "local function r(n) if n == 0 then return 0 end return 1 + r(n - 1) end return r(3000)"
    if luaL_loadbufferx(L, text, text.count, "=r", null)? != LUA_OK {
        return lua_error(L)
    }
    lua_call(L, 0, 1)?
    luaL_addvalue(&b)?
    luaL_addchar(&b, cast[u8]('z'))?
    luaL_pushresult(&b)?
    lua_pushboolean(L, if stacksize(L) > before { 1 } else { 0 })
    return .Ok(2)
}

buffer_across_a_growing_stack #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    defer close_counted(t, counted)
    L := testing.require_some(t, counted.L, "a state")?
    lua_pushcfunction(L, rp_buffer_across_growth)
    testing.require_eq(t, test_ok(lua_pcall(L, 0, 2, 0)), LUA_OK, "it ran")?
    testing.expect_eq(t, lua_toboolean(L, 2), 1, "the stack was reallocated")
    len : usize = 0
    s := test_ok(lua_tolstring(L, 1, &len)) or_else ""
    testing.expect_eq(t, len, 2005, "2000 a's, 3000, z")
    bytes :: string_bytes(s)
    if bytes.count == 2005 {
        testing.expect_eq(t, bytes[0], cast[u8]('a'), "first")
        testing.expect_eq(t, bytes[1999], cast[u8]('a'), "last a")
        testing.expect_eq(t, bytes_string(bytes[2000..]), "3000z", "the value, then z")
    }
    test_done(lua_settop(L, 0))
    return .Ok
}

/** A result from a box cut short with luaL_buffsub is an external string equal to the short one. */
buffer_short_result_from_a_box #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    b : luaL_Buffer
    free := luaL_buffinitsize(L, &b, 2000) or_else abort_state("raised")
    testing.expect(t, buffonstack(&b), "a size past LUAL_BUFFERSIZE makes a box at once")
    testing.expect(t, free.count >= 2000, "the room")
    for i in 0..<free.count {
        free[i] = cast[u8]('k')
    }
    luaL_addsize(&b, 2000)
    luaL_buffsub(&b, 1997)
    test_done(luaL_pushresult(&b))
    test_ok(lua_pushstring(L, "kkk"))
    testing.expect_eq(t, lua_rawequal(L, -1, -2), 1, "equal to the short string")
    testing.expect_eq(t, test_ok(lua_compare(L, -1, -2, LUA_OPEQ)), 1, "for == too")
    testing.expect_eq(t, lua_gettop(L), 2, "only the two strings")
    return .Ok
}

/** Returns its upvalues 1 and 2. */
rp_two_upvalues :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushvalue(L, lua_upvalueindex(1))
    lua_pushvalue(L, lua_upvalueindex(2))
    return .Ok(2)
}

RP_FUNCS :: luaL_Reg.[
    luaL_Reg.{name = "f", func = rp_two_upvalues},
    luaL_Reg.{name = "placeholder", func = null},
    luaL_Reg.{name = "g", func = rp_two_upvalues}
]

setfuncs_with_upvalues_and_placeholders #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    test_done(lua_newtable(L))
    test_ok(lua_pushstring(L, "u1"))
    lua_pushinteger(L, 2)
    test_done(luaL_setfuncs(L, RP_FUNCS, 2))
    testing.expect_eq(t, lua_gettop(L), 1, "only the table is left")
    testing.expect_eq(t, test_ok(lua_getfield(L, 1, "placeholder")), LUA_TBOOLEAN, "a placeholder is false")
    testing.expect_eq(t, lua_toboolean(L, -1), 0, "false")
    test_done(lua_pop(L, 1))
    testing.expect_eq(t, test_ok(lua_getfield(L, 1, "g")), LUA_TFUNCTION, "g")
    test_done(lua_call(L, 0, 2))
    testing.expect_eq(t, api_str(test_ok(lua_tostring(L, 2))), "u1", "g's upvalue 1")
    testing.expect_eq(t, lua_tointeger(L, 3), 2, "g's upvalue 2")
    return .Ok
}

/** luaL_checkversion_ with another version, then another size. */
rp_bad_version :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkversion_(L, 504.0, LUAL_NUMSIZES)?
    return .Ok(0)
}

rp_bad_sizes :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkversion_(L, cast[lua_Number](LUA_VERSION_NUM), 1)?
    return .Ok(0)
}

/** luaL_len of argument 1. */
rp_len :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, luaL_len(L, 1)?)
    return .Ok(1)
}

checkversion_and_len_messages #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    lua_pushcfunction(L, rp_bad_version)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_ERRRUN, "a mismatch")
    testing.expect_eq(t, api_top_text(L), "version mismatch: app. needs 504.0, Lua core provides 505.0", "%f's")
    test_done(lua_settop(L, 0))
    lua_pushcfunction(L, rp_bad_sizes)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_ERRRUN, "a mismatch")
    testing.expect_eq(t, api_top_text(L), "core and library have incompatible numeric types", "sizes")
    test_done(lua_settop(L, 0))
    test_done(luaL_openlibs(L))
    lua_pushcfunction(L, rp_len)
    testing.require_eq(
        t,
        api_run(L, "return setmetatable({}, {__len = function() return 'x' end})", "=l"),
        LUA_OK,
        "a table"
    )?
    testing.expect_eq(t, test_ok(lua_pcall(L, 1, 1, 0)), LUA_ERRRUN, "a length that's no integer")
    testing.expect_eq(t, api_top_text(L), "object length is not an integer", "luaL_len's message")
    test_done(lua_settop(L, 0))
    lua_pushcfunction(L, rp_len)
    testing.require_eq(
        t,
        api_run(L, "return setmetatable({}, {__len = function() return 2.0 end})", "=l"),
        LUA_OK,
        "a table"
    )?
    testing.expect_eq(t, test_ok(lua_pcall(L, 1, 1, 0)), LUA_OK, "2.0 is an integer")
    testing.expect_eq(t, lua_tointeger(L, -1), 2, "2")
    return .Ok
}

/** lua.exe: debug.traceback(co, "m", 0) of a coroutine suspended in coroutine.yield. */
traceback_of_a_suspended_thread #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    L1 := test_ok(lua_newthread(L))
    text :: "local function f() coroutine.yield() end\nf()"
    testing.require_eq(t, test_ok(luaL_loadbufferx(L1, text, text.count, "=t", null)), LUA_OK, "loaded")?
    nres : i32 = 0
    testing.require_eq(t, test_ok(lua_resume(L1, L, 0, &nres)), LUA_YIELD, "suspended")?
    test_done(luaL_traceback(L, L1, "m", 0))
    testing.expect_eq(
        t,
        api_top_text(L),
        "m\nstack traceback:\n\t[C]: in field 'yield'\n\tt:1: in local 'f'\n\tt:2: in main chunk",
        "level 0"
    )
    test_done(luaL_traceback(L, L1, null, 1))
    testing.expect_eq(t, api_top_text(L), "stack traceback:\n\tt:1: in local 'f'\n\tt:2: in main chunk", "level 1")
    test_done(luaL_traceback(L, L1, "m", 5))
    testing.expect_eq(t, api_top_text(L), "m\nstack traceback:", "past the last level")
    return .Ok
}

gsub_and_refs_edges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, test_ok(luaL_gsub(L, "a.b\u{0}.c", ".", "!")), "a!b", "s ends at its '\\0'")
    testing.expect_eq(t, test_ok(luaL_gsub(L, "ab.", ".", "!")), "ab!", "at the end")
    testing.expect_eq(t, test_ok(luaL_gsub(L, "aaaa", "aa", "b")), "bb", "no overlaps")
    test_done(lua_settop(L, 0))
    test_done(lua_newtable(L))
    test_ok(lua_pushstring(L, "x"))
    r1 := test_ok(luaL_ref(L, 1))
    test_ok(lua_pushstring(L, "y"))
    r2 := test_ok(luaL_ref(L, 1))
    test_done(luaL_unref(L, 1, r1))
    test_done(luaL_unref(L, 1, r2))
    test_ok(lua_pushstring(L, "z"))
    testing.expect_eq(t, test_ok(luaL_ref(L, 1)), r2, "the last freed first")
    test_ok(lua_pushstring(L, "w"))
    testing.expect_eq(t, test_ok(luaL_ref(L, 1)), r1, "then the one before")
    test_ok(lua_pushstring(L, "v"))
    testing.expect_eq(t, test_ok(luaL_ref(L, 1)), 4, "then a new one")
    return .Ok
}

/** warnfcont writes a message up to its first '\0', as upstream's lua_writestringerror("%s", message). */
warning_stops_at_a_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_TESTS {
        return testing.skip(t, LAUXLIB_WARNINGS_SKIP)
    }
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    c := runtime.new(Captured)
    defer runtime.free(c)
    lua_setwritef(L, capture_write, cast[rawptr](c))
    lua_warning(L, "a\u{0}b", 0)
    lua_warning(L, "x\u{0}y", 1)
    lua_warning(L, "z", 0)
    testing.expect_eq(
        t,
        captured(c),
        "Lua warning: a\nLua warning: xz\n",
        "lua.exe -W's output for warn('a\\0b'), warn('x\\0y', 'z')"
    )
    return .Ok
}

/** A C function: luaL_traceback of its own thread from level 0, itself, with argument 1 as the message if given. */
traceback_here_fn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    msg := lua_tostring(L, 1)?
    luaL_traceback(L, L, msg, 0)?
    return .Ok(1)
}

/*
 * pushglobalfuncname names a function with no name from code (one pcall calls) by where the registry's _LOADED has
 * it: "mod.f" for a module's, its "_G." cut for a global's. lua.exe of the reference build: pcall(string.rep) and
 * pcall(setmetatable) give "bad argument #1 to 'string.rep' (string expected, got no value)" and "... to
 * 'setmetatable' (table expected, got no value)"; select(2, pcall(debug.traceback, "m", 0)) gives "m\nstack
 * traceback:\n\t[C]: in function 'debug.traceback'\n\t[C]: in global 'pcall'\n\t...: in main chunk", and the same
 * function made global mytb (and taken out of debug) "[C]: in function 'mytb'".
 */
names_functions_from_the_loaded_modules #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, aux_state(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    testing.require_eq(t, run_chunk(L, "return select(2, pcall(string.rep))"), LUA_OK, "ran")?
    testing.expect_eq(t, top_string(L), "bad argument #1 to 'string.rep' (string expected, got no value)", "a module's")
    testing.require_eq(t, run_chunk(L, "return select(2, pcall(setmetatable))"), LUA_OK, "ran")?
    testing.expect_eq(t, top_string(L), "bad argument #1 to 'setmetatable' (table expected, got no value)", "_G. cut")
    test_done(lua_settop(L, 0))
    // tb as a global only (_LOADED._G.mytb)
    set_cfunction(L, "mytb", traceback_here_fn)
    testing.require_eq(t, run_chunk(L, "return select(2, pcall(mytb, 'm'))"), LUA_OK, "ran")?
    testing.expect_eq(
        t,
        top_string(L),
        "m\nstack traceback:\n\t[C]: in function 'mytb'\n\t[C]: in global 'pcall'\n\tt:1: in main chunk",
        "a global's name, its \"_G.\" cut"
    )
    test_done(lua_settop(L, 0))
    // then as a module's function only (_LOADED.tbmod.tb), reached through a global the chunk takes out first
    lua_pushnil(L)
    test_done(lua_setglobal(L, "mytb"))
    test_ok(lua_getfield(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE))
    test_done(lua_newtable(L))
    lua_pushcfunction(L, traceback_here_fn)
    test_done(lua_setfield(L, -2, "tb"))
    test_done(lua_setfield(L, -2, "tbmod"))
    test_done(lua_settop(L, 0))
    set_cfunction(L, "f", traceback_here_fn)
    testing.require_eq(t, run_chunk(L, "local g = f; f = nil; return select(2, pcall(g))"), LUA_OK, "ran")?
    testing.expect_eq(
        t,
        top_string(L),
        "stack traceback:\n\t[C]: in function 'tbmod.tb'\n\t[C]: in global 'pcall'\n\tt:1: in main chunk",
        "a module's name"
    )
    return .Ok
}

/**
 * A box's __gc called with what isn't a box: a type error, where upstream reads the value as a box (the fuzzer's binary
 * chunk reached boxgc through a register a buffer had left, and called it with nil: an access violation).
 */
boxgc_checks_its_argument #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local s = string.rep("x", 10000) -- a buffer past LUAL_BUFFERSIZE: a box, and its metatable registered
        \\local gc = debug.getregistry()["_UBOX*"].__gc
        \\print(pcall(gc))
        \\print(pcall(gc, {}))
        \\print(pcall(gc, debug.getregistry()["_UBOX*"]))
        \\print(#s)
    expected :: string.[
        "false\tbad argument #1 to '?' (_UBOX* expected, got no value)",
        "false\tbad argument #1 to '?' (_UBOX* expected, got table)",
        "false\tbad argument #1 to '?' (_UBOX* expected, got table)",
        "10000"
    ]
    return expect_snippet(t, code, expected)
}
