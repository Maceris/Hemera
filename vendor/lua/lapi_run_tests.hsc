package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * End-to-end tests of lapi.hsc: chunks loaded with lua_load and run with lua_pcall and lua_call, C functions
 * called from them, and what needs a running call (upvalue pseudo-indices, to-be-closed slots, lua_error). Messages
 * are C Lua 5.5.1's (lua.exe of the reference build), as each test says.
 */

/**
 * Loads text as chunk name with lua_load, through read_chunk (parse_harness_tests.hsc).
 *
 * @return lua_load's status; the function, or the message, is on L's top.
 */
api_load :: fn(L : ptr[mut lua_State], text #escaping : string, name #escaping : string?) -> i32 {
    chunk := runtime.new(ChunkText)
    defer runtime.free(chunk)
    chunk.text = text
    return test_ok(lua_load(L, read_chunk, cast[rawptr](chunk), name, null))
}

/**
 * Loads text and calls it in protected mode with no arguments, all results wanted.
 *
 * @return The status: lua_load's when it fails, else lua_pcall's. The results, or the message, are on L's top.
 */
api_run :: fn(L : ptr[mut lua_State], text #escaping : string, name #escaping : string) -> i32 {
    status := api_load(L, text, name)
    if status != LUA_OK {
        return status
    }
    return test_ok(lua_pcall(L, 0, LUA_MULTRET, 0))
}

/** The string on L's top, "(not a string)" when it isn't one. */
api_top_text :: fn(L : ptr[mut lua_State]) -> string {
    if lua_type(L, -1) != LUA_TSTRING {
        return "(not a string)"
    }
    return api_str(test_ok(lua_tostring(L, -1)))
}

loads_and_runs_a_chunk #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    // lua.exe: pcall(load("return 1 + 2", "=s")) gives true, 3
    testing.require_eq(t, api_run(L, "return 1 + 2", "=s"), LUA_OK, "it runs")?
    testing.expect_eq(t, lua_gettop(L), 1, "one result")
    testing.expect_eq(t, lua_tointeger(L, 1), 3, "1 + 2")
    // LUA_MULTRET keeps every result, and the frame's top covers them (adjustresults)
    test_done(lua_settop(L, 0))
    testing.require_eq(t, api_run(L, "return 1, 2, 3", "=m"), LUA_OK, "it runs")?
    testing.expect_eq(t, lua_gettop(L), 3, "three results")
    return .Ok
}

reports_load_and_run_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    // lua.exe: load("x=", "=c") gives nil, "c:1: unexpected symbol near <eof>"
    testing.expect_eq(t, api_load(L, "x=", "=c"), LUA_ERRSYNTAX, "a syntax error")
    testing.expect_eq(t, api_top_text(L), "c:1: unexpected symbol near <eof>", "its message")
    test_done(lua_settop(L, 0))
    // lua.exe: pcall(load("local x; return x + 1", "=e"))
    testing.expect_eq(t, api_run(L, "local x; return x + 1", "=e"), LUA_ERRRUN, "a runtime error")
    testing.expect_eq(t, api_top_text(L), "e:1: attempt to perform arithmetic on a nil value (local 'x')", "message")
    test_done(lua_settop(L, 0))
    // an absent global is nil, through luaV_finishget; indexing it fails
    testing.expect_eq(t, api_run(L, "return undefinedglobal.x", "=g"), LUA_ERRRUN, "indexing nil")
    testing.expect_eq(t, api_top_text(L), "g:1: attempt to index a nil value (global 'undefinedglobal')", "message")
    test_done(lua_settop(L, 0))
    // a null chunk name is "?"
    testing.expect_eq(t, api_load(L, "x=", null), LUA_ERRSYNTAX, "a syntax error")
    testing.expect_eq(t, api_top_text(L), "[string \"?\"]:1: unexpected symbol near <eof>", "named \"?\"")
    return .Ok
}

sets_and_reads_globals_through_the_environment #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    // a new global from C (luaV_finishset inserts it), read from Lua through _ENV, lua_load's first upvalue
    lua_pushinteger(L, 41)
    test_done(lua_setglobal(L, "g"))
    testing.require_eq(t, api_run(L, "h = g + 1", "=env"), LUA_OK, "it runs")?
    testing.expect_eq(t, test_ok(lua_getglobal(L, "h")), LUA_TNUMBER, "h was set by the chunk")
    testing.expect_eq(t, lua_tointeger(L, -1), 42, "g + 1")
    testing.expect_eq(t, test_ok(lua_getglobal(L, "nothing")), LUA_TNIL, "an absent global is nil")
    return .Ok
}

/** Raises the string "boom" with lua_error. */
api_raise_boom :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushstring(L, "boom")?
    return lua_error(L)
}

/** Returns its upvalue 1 and the number of its arguments. */
api_return_upvalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L)
    lua_pushvalue(L, lua_upvalueindex(1))
    lua_pushinteger(L, cast[lua_Integer](n))
    // an upvalue it hasn't is no value
    lua_pushboolean(L, if lua_type(L, lua_upvalueindex(2)) == LUA_TNONE { 1 } else { 0 })
    return .Ok(3)
}

/** A message handler: the message with " (handled)" after it. */
api_handler :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushstring(L, " (handled)")?
    lua_concat(L, 2)?
    return .Ok(1)
}

calls_c_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    // lua_error's value is the error object, unchanged
    lua_pushcfunction(L, api_raise_boom)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_ERRRUN, "lua_error raises")
    testing.expect_eq(t, api_top_text(L), "boom", "its object")
    test_done(lua_settop(L, 0))
    // a message handler at an index sees the error first
    lua_pushcfunction(L, api_handler)
    lua_pushcfunction(L, api_raise_boom)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 1)), LUA_ERRRUN, "raised")
    testing.expect_eq(t, api_top_text(L), "boom (handled)", "through the handler")
    test_done(lua_settop(L, 0))
    // a C closure reads its upvalues through pseudo-indices
    test_ok(lua_pushstring(L, "up"))
    test_done(lua_pushcclosure(L, api_return_upvalue, 1))
    lua_pushinteger(L, 1)
    lua_pushinteger(L, 2)
    test_done(lua_call(L, 2, 3))
    testing.expect_eq(t, api_str(test_ok(lua_tostring(L, 1))), "up", "upvalue 1")
    testing.expect_eq(t, lua_tointeger(L, 2), 2, "two arguments")
    testing.expect_eq(t, lua_toboolean(L, 3), 1, "upvalue 2 is no value")
    return .Ok
}

reads_and_joins_lua_upvalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    text :: "local a, b = 1, 2; return function() return a end, function() return b end"
    testing.require_eq(t, api_run(L, text, "=u"), LUA_OK, "it runs")?
    // lua.exe: debug.getupvalue(f, 1) is "a", 1; there's no upvalue 2
    testing.expect_eq(t, api_str(lua_getupvalue(L, 1, 1)), "a", "f's upvalue 1")
    testing.expect_eq(t, lua_tointeger(L, -1), 1, "its value")
    test_done(lua_pop(L, 1))
    testing.expect(t, lua_getupvalue(L, 1, 2) is_none, "f has one upvalue")
    testing.expect(t, lua_upvalueid(L, 1, 1) != lua_upvalueid(L, 2, 1), "a and b are different upvalues")
    // after joining, f's upvalue 1 is g's: b
    lua_upvaluejoin(L, 1, 1, 2, 1)
    testing.expect(t, lua_upvalueid(L, 1, 1) == lua_upvalueid(L, 2, 1), "now the same")
    lua_pushvalue(L, 1)
    test_done(lua_call(L, 0, 1))
    testing.expect_eq(t, lua_tointeger(L, -1), 2, "f returns b")
    return .Ok
}

/** __close for the to-be-closed tests: counts its calls in the registry's "closed". */
api_count_close :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_getfield(L, LUA_REGISTRYINDEX, "closed")?
    n := lua_tointeger(L, -1)
    lua_pushinteger(L, n + 1)
    lua_setfield(L, LUA_REGISTRYINDEX, "closed")?
    return .Ok(0)
}

/** Pushes a table whose metatable's __close is api_count_close. */
push_closable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    lua_newtable(L)?
    lua_newtable(L)?
    lua_pushcfunction(L, api_count_close)
    lua_setfield(L, -2, "__close")?
    lua_setmetatable(L, -2)?
    return .Ok
}

/** How many times api_count_close ran. */
closed_count :: fn(L : ptr[mut lua_State]) -> lua_Integer {
    test_ok(lua_getfield(L, LUA_REGISTRYINDEX, "closed"))
    n := lua_tointeger(L, -1)
    test_done(lua_pop(L, 1))
    return n
}

/** A C function marking its argument to be closed, then closing it through lua_closeslot and lua_settop. */
api_tbc_body :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    push_closable(L)?
    lua_toclose(L, -1)?
    lua_closeslot(L, -1)? // closes it, and sets the slot nil
    push_closable(L)?
    lua_toclose(L, -1)?
    lua_settop(L, 0)? // closes the second
    return .Ok(0)
}

closes_to_be_closed_slots #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 0)
    test_done(lua_setfield(L, LUA_REGISTRYINDEX, "closed"))
    lua_pushcfunction(L, api_tbc_body)
    test_done(lua_call(L, 0, 0))
    testing.expect_eq(t, closed_count(L), 2, "each marked value closed once")
    return .Ok
}

compares_with_metamethods_and_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 1)
    lua_pushinteger(L, 2)
    testing.expect_eq(t, test_ok(lua_compare(L, 1, 2, LUA_OPLT)), 1, "1 < 2")
    testing.expect_eq(t, test_ok(lua_compare(L, 2, 1, LUA_OPLE)), 0, "2 <= 1 is false")
    // lua.exe: pcall(load("x = 1 < {}", "=lt")) gives "lt:1: attempt to compare number with table"
    testing.expect_eq(t, api_run(L, "x = 1 < {}", "=lt"), LUA_ERRRUN, "an order error")
    testing.expect_eq(t, api_top_text(L), "lt:1: attempt to compare number with table", "its message")
    test_done(lua_settop(L, 0))
    // lua_concat and lua_len, as Lua's .. and #
    test_ok(lua_pushstring(L, "a"))
    lua_pushinteger(L, 1)
    lua_pushnumber(L, 2.5)
    test_done(lua_concat(L, 3))
    testing.expect_eq(t, api_top_text(L), "a12.5", "concat")
    test_done(lua_len(L, -1))
    testing.expect_eq(t, lua_tointeger(L, -1), 5, "#\"a12.5\"")
    return .Ok
}

/** A C closure with upvalue 1 a number: what the upvalue pseudo-indices give, and upvalue 1 converted in place. */
rp_upvalues :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](lua_type(L, lua_upvalueindex(2))))
    lua_pushinteger(L, cast[lua_Integer](lua_type(L, lua_upvalueindex(256))))
    s := lua_tolstring(L, lua_upvalueindex(1), null)?
    lua_pushinteger(L, cast[lua_Integer](lua_type(L, lua_upvalueindex(1))))
    lua_pushstring(L, s)?
    return .Ok(4)
}

/** A light C function: the type at upvalue pseudo-index 1. */
rp_light_upvalue :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](lua_type(L, lua_upvalueindex(1))))
    return .Ok(1)
}

upvalue_pseudo_indices_past_the_count #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 7)
    test_done(lua_pushcclosure(L, rp_upvalues, 1))
    test_done(lua_call(L, 0, 4))
    testing.expect_eq(t, lua_tointeger(L, 1), LUA_TNONE, "upvalue 2 of 1: none")
    testing.expect_eq(t, lua_tointeger(L, 2), LUA_TNONE, "upvalue 256: none")
    testing.expect_eq(t, lua_tointeger(L, 3), LUA_TSTRING, "lua_tolstring converted upvalue 1 in place")
    testing.expect_eq(t, api_top_text(L), "7", "its text")
    test_done(lua_settop(L, 0))
    lua_pushcfunction(L, rp_light_upvalue)
    test_done(lua_call(L, 0, 1))
    testing.expect_eq(t, lua_tointeger(L, 1), LUA_TNONE, "a light C function has no upvalues")
    return .Ok
}

/** __close raising "close err" with lua_error. */
rp_raise_in_close :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushstring(L, "close err")?
    return lua_error(L)
}

/** Pushes a table whose __close raises. */
rp_push_raising_closable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    lua_newtable(L)?
    lua_newtable(L)?
    lua_pushcfunction(L, rp_raise_in_close)
    lua_setfield(L, -2, "__close")?
    lua_setmetatable(L, -2)?
    return .Ok
}

/** Marks a raising closable and drops it with lua_settop. */
rp_settop_raises :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    rp_push_raising_closable(L)?
    lua_toclose(L, -1)?
    lua_pushinteger(L, 1)
    lua_settop(L, 0)?
    lua_pushstring(L, "not reached")?
    return .Ok(1)
}

/** Marks a raising closable and closes it with lua_closeslot. */
rp_closeslot_raises :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    rp_push_raising_closable(L)?
    lua_toclose(L, -1)?
    lua_closeslot(L, -1)?
    lua_pushstring(L, "not reached")?
    return .Ok(1)
}

/** Marks a number to be closed. */
rp_toclose_number :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, 42)
    lua_toclose(L, -1)?
    return .Ok(0)
}

closing_raises_through_settop_and_closeslot #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushcfunction(L, rp_settop_raises)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 1, 0)), LUA_ERRRUN, "settop raises __close's error")
    testing.expect_eq(t, api_top_text(L), "close err", "its object")
    test_done(lua_settop(L, 0))
    lua_pushcfunction(L, rp_closeslot_raises)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 1, 0)), LUA_ERRRUN, "closeslot raises __close's error")
    testing.expect_eq(t, api_top_text(L), "close err", "its object")
    test_done(lua_settop(L, 0))
    // lfunc.c's checkclosemth names a C function's slot with luaG_findlocal: "(C temporary)"
    lua_pushcfunction(L, rp_toclose_number)
    testing.expect_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_ERRRUN, "not closable")
    testing.expect_eq(t, api_top_text(L), "variable '(C temporary)' got a non-closable value", "upstream's message")
    return .Ok
}
