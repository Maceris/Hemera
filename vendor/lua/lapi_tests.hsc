package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lapi.hsc on a state's base frame (the C host's, as after lua_newstate): the stack's indices and
 * manipulation, pushing and reading values, raw table access, metatables, userdata, C closures' upvalues, arithmetic,
 * the collector's options. Each expects what C Lua 5.5.1's lapi.c does. Calls into Lua code (lua_call, lua_pcall,
 * lua_load) come with ldo and lvm.
 */

/** A string pushed or read back, null shown as "(null)" so a mismatch shows. */
api_str :: fn(s : string?) -> string {
    return s or_else "(null)"
}

reads_stack_indices_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, lua_gettop(L), 0, "a new state's base frame is empty")
    lua_pushinteger(L, 10)
    lua_pushinteger(L, 20)
    lua_pushinteger(L, 30)
    testing.expect_eq(t, lua_gettop(L), 3, "three values pushed")
    // a negative index counts from the top; lua_absindex makes it positive, and leaves pseudo-indices
    testing.expect_eq(t, lua_absindex(L, -1), 3, "-1 is the top")
    testing.expect_eq(t, lua_absindex(L, -3), 1, "-3 is the bottom")
    testing.expect_eq(t, lua_absindex(L, LUA_REGISTRYINDEX), LUA_REGISTRYINDEX, "a pseudo-index is kept")
    testing.expect_eq(t, lua_tointeger(L, 1), 10, "index 1 is the first pushed")
    testing.expect_eq(t, lua_tointeger(L, -1), 30, "index -1 is the last pushed")
    // an acceptable index past the top reads as no value, not as nil
    testing.expect_eq(t, lua_type(L, 4), LUA_TNONE, "past the top is LUA_TNONE")
    testing.expect(t, lua_isnone(L, 4) && lua_isnoneornil(L, 4) && !lua_isnil(L, 4), "none, not nil")
    testing.expect_eq(t, lua_type(L, LUA_REGISTRYINDEX), LUA_TTABLE, "the registry is a table")
    testing.expect_eq(t, lua_typename(L, LUA_TNONE), "no value", "LUA_TNONE's name")
    testing.expect_eq(t, lua_typename(L, LUA_TNUMBER), "number", "a type's name")
    testing.expect_eq(t, LUA_REGISTRYINDEX, -1073742823, "upstream's -(INT_MAX/2 + 1000)")
    testing.expect_eq(t, lua_upvalueindex(1), LUA_REGISTRYINDEX - 1, "upvalue 1 is just below the registry")
    testing.expect_eq(t, lua_version(L), 505.0, "LUA_VERSION_NUM")
    return .Ok
}

sets_the_top_and_pops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 1)
    // growing the top fills the new slots with nil
    test_done(lua_settop(L, 4))
    testing.expect_eq(t, lua_gettop(L), 4, "top raised to 4")
    testing.expect(t, lua_isnil(L, 2) && lua_isnil(L, 4), "new slots are nil")
    // a negative index sets the top relative to it: -2 drops one
    test_done(lua_settop(L, -2))
    testing.expect_eq(t, lua_gettop(L), 3, "settop(-2) pops one")
    test_done(lua_pop(L, 2))
    testing.expect_eq(t, lua_gettop(L), 1, "pop(2)")
    testing.expect_eq(t, lua_tointeger(L, 1), 1, "the bottom value stays")
    test_done(lua_settop(L, 0))
    testing.expect_eq(t, lua_gettop(L), 0, "settop(0) empties the frame")
    return .Ok
}

/** Pushes the integers 1 to n. */
push_count :: fn(L : ptr[mut lua_State], n : i32) {
    for i in 1..=n {
        lua_pushinteger(L, cast[lua_Integer](i))
    }
}

/** Whether the stack's integers, bottom to top, are digits' ("15234" for 1 5 2 3 4). */
stack_is :: fn(L : ptr[mut lua_State], digits : string) -> bool {
    bytes := string_bytes(digits)
    if cast[usize](lua_gettop(L)) != bytes.count {
        return false
    }
    for i in 0..<bytes.count {
        if lua_tointeger(L, cast[i32](i) + 1) != cast[lua_Integer](bytes[i] - cast[u8]('0')) {
            return false
        }
    }
    return true
}

rotates_inserts_removes_and_replaces #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    push_count(L, 5)
    // rotating toward the top by one moves the top value to idx
    lua_rotate(L, 2, 1)
    testing.expect(t, stack_is(L, "15234"), "rotate(2, 1)")
    lua_rotate(L, 2, -1)
    testing.expect(t, stack_is(L, "12345"), "rotate(2, -1) undoes it")
    lua_rotate(L, 1, 2)
    testing.expect(t, stack_is(L, "45123"), "rotate(1, 2)")
    lua_rotate(L, 1, -2)
    lua_insert(L, 1)
    testing.expect(t, stack_is(L, "51234"), "insert(1) moves the top to the bottom")
    test_done(lua_remove(L, 1))
    testing.expect(t, stack_is(L, "1234"), "remove(1)")
    test_done(lua_replace(L, 2))
    testing.expect(t, stack_is(L, "143"), "replace(2) pops the top into 2")
    lua_copy(L, 1, 3)
    testing.expect(t, stack_is(L, "141"), "copy(1, 3)")
    lua_pushvalue(L, 2)
    testing.expect(t, stack_is(L, "1414"), "pushvalue(2)")
    return .Ok
}

converts_numbers_and_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    isnum : i32 = -1
    lua_pushinteger(L, 42)
    lua_pushnumber(L, 3.5)
    test_ok(lua_pushstring(L, " 0x10 "))
    test_ok(lua_pushstring(L, "abc"))
    lua_pushnumber(L, 3.0)
    testing.expect_eq(t, lua_tonumberx(L, 1, &isnum), 42.0, "an integer as a float")
    testing.expect_eq(t, isnum, 1, "it converts")
    testing.expect_eq(t, lua_tonumberx(L, 3, &isnum), 16.0, "a numeral string, spaces around it")
    testing.expect_eq(t, lua_tonumberx(L, 4, &isnum), 0.0, "a string that isn't a numeral gives 0")
    testing.expect_eq(t, isnum, 0, "and doesn't convert")
    testing.expect_eq(t, lua_tointegerx(L, 2, &isnum), 0, "3.5 has a fraction: no integer")
    testing.expect_eq(t, isnum, 0, "3.5 doesn't convert")
    testing.expect_eq(t, lua_tointegerx(L, 5, &isnum), 3, "3.0 is the integer 3")
    testing.expect_eq(t, isnum, 1, "3.0 converts")
    testing.expect_eq(t, lua_tointeger(L, 3), 16, "a numeral string converts to an integer too")
    testing.expect_eq(t, lua_isnumber(L, 3), 1, "a numeral string is a number for lua_isnumber")
    testing.expect_eq(t, lua_isnumber(L, 4), 0, "\"abc\" isn't")
    testing.expect_eq(t, lua_isinteger(L, 3), 0, "a string is never lua_isinteger")
    testing.expect_eq(t, lua_isinteger(L, 1), 1, "an integer is")
    testing.expect_eq(t, lua_isstring(L, 1), 1, "a number is lua_isstring")
    testing.expect_eq(t, lua_isstring(L, 4), 1, "a string is")
    return .Ok
}

converts_numbers_to_strings_in_place #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    len : usize = 99
    lua_pushinteger(L, 42)
    lua_pushnumber(L, 1e100)
    lua_pushnumber(L, 2.0)
    test_done(lua_newtable(L))
    s := lua_tolstring(L, 1, &len) or_else abort_state("no memory")
    testing.expect_eq(t, api_str(s), "42", "an integer's text")
    testing.expect_eq(t, len, 2, "its length")
    // upstream replaces the number in its slot by the string
    testing.expect_eq(t, lua_type(L, 1), LUA_TSTRING, "the slot now holds a string")
    testing.expect_eq(t, api_str(lua_tostring(L, 2) or_else abort_state("no memory")), "1e+100", "%.14g")
    testing.expect_eq(t, api_str(lua_tostring(L, 3) or_else abort_state("no memory")), "2.0", "a float keeps .0")
    s = lua_tolstring(L, 4, &len) or_else abort_state("no memory")
    testing.expect(t, s is_none, "a table has no text: NULL")
    testing.expect_eq(t, len, 0, "and len is set to 0")
    testing.expect_eq(t, lua_rawlen(L, 1), 2, "a short string's length")
    return .Ok
}

writes_and_reads_numerals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    buff : u8[LUA_N2SBUFFSZ]
    lua_pushnumber(L, 3.0)
    n := lua_numbertocstring(L, 1, buff)
    testing.expect_eq(t, n, 4, "\"3.0\" and its '\\0'")
    testing.expect_eq(t, bytes_string(buff[..<3]), "3.0", "the text")
    testing.expect_eq(t, buff[3], 0, "then a '\\0'")
    test_ok(lua_pushliteral(L, "x"))
    testing.expect_eq(t, lua_numbertocstring(L, 2, buff), 0, "a string isn't a number: 0")
    // the numeral's size plus its '\0'; 0 for no numeral
    testing.expect_eq(t, lua_stringtonumber(L, "0x10"), 5, "\"0x10\" is 4 bytes")
    testing.expect_eq(t, lua_tointeger(L, -1), 16, "and is pushed as 16")
    testing.expect_eq(t, lua_isinteger(L, -1), 1, "an integer")
    top := lua_gettop(L)
    testing.expect_eq(t, lua_stringtonumber(L, "1e"), 0, "\"1e\" isn't a numeral")
    testing.expect_eq(t, lua_gettop(L), top, "and nothing is pushed")
    return .Ok
}

pushes_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    // a null string pushes nil, and gives null
    r := lua_pushstring(L, null) or_else abort_state("no memory")
    testing.expect(t, r is_none && lua_isnil(L, -1), "pushstring(NULL) pushes nil")
    // a length-counted string keeps its '\0's
    s := lua_pushlstring(L, "a\u{00}b!", 3) or_else abort_state("no memory")
    testing.expect_eq(t, s, "a\u{00}b", "the first 3 bytes")
    testing.expect_eq(t, lua_rawlen(L, -1), 3, "'\\0' counted")
    s = lua_pushlstring(L, "ignored", 0) or_else abort_state("no memory")
    testing.expect_eq(t, s, "", "len 0 is the empty string")
    s = lua_pushfstring(L, "%d-%s-%%", 7, "x") or_else abort_state("no memory")
    testing.expect_eq(t, s, "7-x-%", "pushfstring's conversions")
    // lua_concat of none pushes ""
    test_done(lua_concat(L, 0))
    testing.expect_eq(t, api_str(lua_tostring(L, -1) or_else abort_state("no memory")), "", "concat(0)")
    // an external string with no free function: used in place
    ext := lua_pushexternalstring(L, "external text\u{00}", 13, null, null) or_else abort_state("no memory")
    testing.expect_eq(t, ext, "external text", "its bytes, without the '\\0'")
    testing.expect_eq(t, lua_rawlen(L, -1), 13, "its length")
    return .Ok
}

reads_booleans_and_identities #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushboolean(L, 0)
    lua_pushboolean(L, 7)
    lua_pushnil(L)
    lua_pushinteger(L, 0)
    testing.expect_eq(t, lua_toboolean(L, 1), 0, "false")
    testing.expect_eq(t, lua_toboolean(L, 2), 1, "any non-zero b pushes true")
    testing.expect_eq(t, lua_toboolean(L, 3), 0, "nil is false")
    testing.expect_eq(t, lua_toboolean(L, 4), 1, "0 is true in Lua")
    testing.expect_eq(t, lua_toboolean(L, 9), 0, "no value is false")
    testing.expect(t, lua_isboolean(L, 2), "a boolean")
    // pushthread on the main thread gives 1; tothread gives it back
    testing.expect_eq(t, lua_pushthread(L), 1, "the main thread")
    th := testing.require_some(t, lua_tothread(L, -1), "a thread")?
    testing.expect(t, cast[rawptr](th) == cast[rawptr](L), "the same thread")
    testing.expect(t, lua_tothread(L, 1) is_none, "a boolean isn't a thread")
    testing.expect(t, lua_topointer(L, -1) == cast[rawptr](L), "a thread's pointer is its address")
    testing.expect(t, lua_topointer(L, 1) == null, "a boolean has none")
    x := runtime.new(i32)
    defer runtime.free(x)
    lua_pushlightuserdata(L, cast[rawptr](x))
    testing.expect(t, lua_touserdata(L, -1) == cast[rawptr](x), "a light userdata's pointer")
    testing.expect(t, lua_islightuserdata(L, -1) && lua_isuserdata(L, -1) == 1, "light userdata")
    testing.expect(t, lua_touserdata(L, 1) == null, "a boolean isn't a userdata")
    return .Ok
}

reads_and_writes_tables_raw #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(lua_createtable(L, 4, 2))
    testing.expect(t, lua_istable(L, 1), "a table")
    lua_pushinteger(L, 100)
    test_done(lua_rawseti(L, 1, 1))
    test_ok(lua_pushstring(L, "v"))
    test_done(lua_rawseti(L, 1, 1000))
    testing.expect_eq(t, lua_gettop(L), 1, "rawseti pops the value")
    testing.expect_eq(t, lua_rawgeti(L, 1, 1), LUA_TNUMBER, "t[1]'s type")
    testing.expect_eq(t, lua_tointeger(L, -1), 100, "t[1]")
    testing.expect_eq(t, lua_rawgeti(L, 1, 1000), LUA_TSTRING, "t[1000], in the hash part")
    testing.expect_eq(t, lua_rawgeti(L, 1, 2), LUA_TNIL, "an absent key pushes nil")
    test_done(lua_settop(L, 1))
    // rawset takes key and value from the stack
    test_ok(lua_pushstring(L, "k"))
    lua_pushboolean(L, 1)
    test_done(lua_rawset(L, 1))
    testing.expect_eq(t, lua_gettop(L), 1, "rawset pops key and value")
    test_ok(lua_pushstring(L, "k"))
    testing.expect_eq(t, lua_rawget(L, 1), LUA_TBOOLEAN, "t.k")
    testing.expect_eq(t, lua_gettop(L), 2, "rawget replaces the key with the value")
    test_done(lua_pop(L, 1))
    // a light userdata key
    key := runtime.new(i32)
    defer runtime.free(key)
    lua_pushinteger(L, 5)
    test_done(lua_rawsetp(L, 1, cast[rawptr](key)))
    testing.expect_eq(t, lua_rawgetp(L, 1, cast[rawptr](key)), LUA_TNUMBER, "t[key]")
    test_done(lua_pop(L, 1))
    // lua_rawlen is the border: 1 here
    testing.expect_eq(t, lua_rawlen(L, 1), 1, "#t")
    return .Ok
}

gets_and_sets_present_fields #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(lua_createtable(L, 2, 0))
    test_ok(lua_pushstring(L, "name"))
    lua_pushinteger(L, 1)
    test_done(lua_rawset(L, 1))
    // a present key: the fast path, no metamethod looked for
    testing.expect_eq(t, lua_getfield(L, 1, "name") or_else abort_state("raised"), LUA_TNUMBER, "t.name")
    testing.expect_eq(t, lua_tointeger(L, -1), 1, "its value")
    test_done(lua_pop(L, 1))
    lua_pushinteger(L, 2)
    test_done(lua_setfield(L, 1, "name"))
    testing.expect_eq(t, lua_gettop(L), 1, "setfield pops the value")
    test_ok(lua_pushstring(L, "name"))
    testing.expect_eq(t, lua_gettable(L, 1) or_else abort_state("raised"), LUA_TNUMBER, "gettable")
    testing.expect_eq(t, lua_tointeger(L, -1), 2, "setfield changed it")
    test_done(lua_pop(L, 1))
    // an array slot, empty but in the array part with no metatable: set without __newindex
    lua_pushinteger(L, 9)
    test_done(lua_seti(L, 1, 2))
    testing.expect_eq(t, lua_geti(L, 1, 2) or_else abort_state("raised"), LUA_TNUMBER, "t[2]")
    testing.expect_eq(t, lua_tointeger(L, -1), 9, "its value")
    test_done(lua_pop(L, 1))
    lua_pushinteger(L, 1)
    lua_pushinteger(L, 8)
    test_done(lua_settable(L, 1))
    testing.expect_eq(t, lua_rawgeti(L, 1, 1), LUA_TNUMBER, "settable set t[1]")
    testing.expect_eq(t, lua_tointeger(L, -1), 8, "to 8")
    return .Ok
}

reads_the_global_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushglobaltable(L)
    testing.expect(t, lua_istable(L, 1), "the registry's LUA_RIDX_GLOBALS")
    test_ok(lua_pushstring(L, "answer"))
    lua_pushinteger(L, 42)
    test_done(lua_rawset(L, 1))
    testing.expect_eq(t, lua_getglobal(L, "answer") or_else abort_state("raised"), LUA_TNUMBER, "a present global")
    testing.expect_eq(t, lua_tointeger(L, -1), 42, "its value")
    lua_pushinteger(L, 43)
    test_done(lua_setglobal(L, "answer"))
    test_ok(lua_pushstring(L, "answer"))
    lua_rawget(L, 1)
    testing.expect_eq(t, lua_tointeger(L, -1), 43, "setglobal changed it")
    // the main thread is in the registry too
    testing.expect_eq(t, lua_rawgeti(L, LUA_REGISTRYINDEX, LUA_RIDX_MAINTHREAD), LUA_TTHREAD, "the main thread")
    return .Ok
}

sets_and_gets_metatables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(lua_newtable(L)) // 1: the object
    test_done(lua_newtable(L)) // 2: its metatable
    testing.expect_eq(t, lua_getmetatable(L, 1), 0, "a new table has none")
    testing.expect_eq(t, lua_gettop(L), 2, "and nothing is pushed")
    lua_pushvalue(L, 2)
    testing.expect_eq(t, lua_setmetatable(L, 1) or_else abort_state("raised"), 1, "setmetatable gives 1")
    testing.expect_eq(t, lua_gettop(L), 2, "it pops the metatable")
    testing.expect_eq(t, lua_getmetatable(L, 1), 1, "now it has one")
    testing.expect_eq(t, lua_rawequal(L, -1, 2), 1, "the one set")
    test_done(lua_pop(L, 1))
    // a number's metatable is shared by all numbers
    lua_pushinteger(L, 5)
    lua_pushvalue(L, 2)
    test_ok(lua_setmetatable(L, 3))
    lua_pushnumber(L, 0.5)
    testing.expect_eq(t, lua_getmetatable(L, 4), 1, "another number has it too")
    test_done(lua_pop(L, 1))
    // nil removes it
    lua_pushnil(L)
    test_ok(lua_setmetatable(L, 3))
    testing.expect_eq(t, lua_getmetatable(L, 4), 0, "removed for every number")
    lua_pushnil(L)
    test_ok(lua_setmetatable(L, 1))
    testing.expect_eq(t, lua_getmetatable(L, 1), 0, "and for the table")
    return .Ok
}

traverses_with_next #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(lua_createtable(L, 0, 0))
    for i in 1..=3 {
        lua_pushinteger(L, cast[lua_Integer](i * 10))
        test_done(lua_rawseti(L, 1, cast[lua_Integer](i)))
    }
    test_ok(lua_pushstring(L, "x"))
    lua_pushboolean(L, 1)
    test_done(lua_rawset(L, 1))
    count := 0
    sum : lua_Integer = 0
    lua_pushnil(L) // first key
    loop {
        if (lua_next(L, 1) or_else abort_state("raised")) == 0 {
            break
        }
        count += 1
        if lua_isinteger(L, -1) == 1 {
            sum += lua_tointeger(L, -1)
        }
        test_done(lua_pop(L, 1)) // keep the key for the next call
    }
    testing.expect_eq(t, count, 4, "every pair once")
    testing.expect_eq(t, sum, 60, "the integer values")
    testing.expect_eq(t, lua_gettop(L), 1, "the last next popped the key")
    return .Ok
}

keeps_userdata_memory_and_user_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    mem := lua_newuserdatauv(L, 16, 2) or_else abort_state("no memory")
    testing.require_eq(t, mem.count, 16, "the bytes asked for")?
    if mem.count != 16 {
        return .Ok
    }
    testing.expect_eq(t, mem[0], 0, "zeroed")
    mem[15] = 7
    testing.expect(t, lua_touserdata(L, 1) == cast[rawptr](mem.data), "touserdata gives the same memory")
    testing.expect(t, lua_topointer(L, 1) == cast[rawptr](mem.data), "so does topointer")
    testing.expect_eq(t, lua_rawlen(L, 1), 16, "rawlen is its size")
    testing.expect_eq(t, lua_type(L, 1), LUA_TUSERDATA, "a full userdata")
    // user values: 1 to nuvalue; others give LUA_TNONE and push nil
    testing.expect_eq(t, lua_getiuservalue(L, 1, 1), LUA_TNIL, "a new user value is nil")
    test_done(lua_pop(L, 1))
    lua_pushinteger(L, 5)
    testing.expect_eq(t, lua_setiuservalue(L, 1, 2), 1, "user value 2 set")
    testing.expect_eq(t, lua_getiuservalue(L, 1, 2), LUA_TNUMBER, "user value 2")
    testing.expect_eq(t, lua_tointeger(L, -1), 5, "its value")
    test_done(lua_pop(L, 1))
    lua_pushinteger(L, 6)
    testing.expect_eq(t, lua_setiuservalue(L, 1, 3), 0, "there's no user value 3")
    testing.expect_eq(t, lua_gettop(L), 1, "the value is popped all the same")
    testing.expect_eq(t, lua_getiuservalue(L, 1, 0), LUA_TNONE, "nor a user value 0")
    testing.expect(t, lua_isnil(L, -1), "which pushes nil")
    test_done(lua_pop(L, 1))
    testing.expect_eq(t, lua_getuservalue(L, 1), LUA_TNIL, "lua_getuservalue is user value 1")
    return .Ok
}

/** A C function for the closure tests; not called before ldo lands. */
api_test_cfunction :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return .Ok(0)
}

reads_c_closures_upvalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 1)
    test_ok(lua_pushstring(L, "two"))
    test_done(lua_pushcclosure(L, api_test_cfunction, 2))
    testing.expect_eq(t, lua_gettop(L), 1, "the upvalues are popped, the closure pushed")
    testing.expect_eq(t, lua_iscfunction(L, 1), 1, "a C closure is a C function")
    testing.expect(t, lua_tocfunction(L, 1) is_some, "its function")
    // a C closure's upvalues are named ""
    testing.expect_eq(t, api_str(lua_getupvalue(L, 1, 2)), "", "upvalue 2's name")
    testing.expect_eq(t, api_str(lua_tostring(L, -1) or_else abort_state("no memory")), "two", "upvalue 2")
    test_done(lua_pop(L, 1))
    testing.expect(t, lua_getupvalue(L, 1, 3) is_none, "no upvalue 3")
    testing.expect(t, lua_getupvalue(L, 1, 0) is_none, "nor 0")
    // Upstream: sets a C closure's upvalue; the port refuses (an addition: memory safety), as for upvalue 5
    lua_pushinteger(L, 11)
    testing.expect(t, lua_setupvalue(L, 1, 1) is_none, "a C closure's upvalue 1 isn't set")
    testing.expect_eq(t, lua_gettop(L), 2, "nothing popped")
    test_done(lua_pop(L, 1))
    lua_getupvalue(L, 1, 1)
    testing.expect_eq(t, lua_tointeger(L, -1), 1, "its value as it was")
    test_done(lua_pop(L, 1))
    lua_pushinteger(L, 12)
    testing.expect(t, lua_setupvalue(L, 1, 5) is_none, "no upvalue 5 to set")
    testing.expect_eq(t, lua_gettop(L), 2, "and nothing popped")
    test_done(lua_pop(L, 1))
    id1 := lua_upvalueid(L, 1, 1)
    id2 := lua_upvalueid(L, 1, 2)
    testing.expect(t, id1 != null && id2 != null && id1 != id2, "each upvalue its own id")
    testing.expect(t, lua_upvalueid(L, 1, 3) == null, "none past the last")
    // a light C function: no upvalues
    lua_pushcfunction(L, api_test_cfunction)
    testing.expect_eq(t, lua_type(L, 2), LUA_TFUNCTION, "a function")
    testing.expect_eq(t, lua_iscfunction(L, 2), 1, "a C function")
    testing.expect(t, lua_upvalueid(L, 2, 1) == null, "a light C function has no upvalues")
    testing.expect(t, lua_getupvalue(L, 2, 1) is_none, "none to get")
    testing.expect(t, lua_topointer(L, 2) != null, "a light C function's pointer is its code")
    lua_pushinteger(L, 3)
    testing.expect(t, lua_tocfunction(L, 3) is_none, "a number isn't a C function")
    return .Ok
}

does_arithmetic_and_compares #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    lua_pushinteger(L, 7)
    lua_pushinteger(L, 2)
    test_done(lua_arith(L, LUA_OPIDIV))
    testing.expect_eq(t, lua_gettop(L), 1, "two operands popped, one result pushed")
    testing.expect_eq(t, lua_tointeger(L, 1), 3, "7 // 2")
    lua_pushinteger(L, 2)
    test_done(lua_arith(L, LUA_OPDIV))
    testing.expect_eq(t, lua_tonumber(L, 1), 1.5, "3 / 2 is a float")
    // a unary operation takes the top only
    test_done(lua_arith(L, LUA_OPUNM))
    testing.expect_eq(t, lua_tonumber(L, 1), -1.5, "-1.5")
    lua_pushinteger(L, 0)
    test_done(lua_arith(L, LUA_OPBNOT))
    testing.expect_eq(t, lua_tointeger(L, 2), -1, "~0")
    // equality: 1 == 1.0; raw too
    lua_pushinteger(L, 1)
    lua_pushnumber(L, 1.0)
    testing.expect_eq(t, lua_compare(L, 3, 4, LUA_OPEQ) or_else abort_state("raised"), 1, "1 == 1.0")
    testing.expect_eq(t, lua_rawequal(L, 3, 4), 1, "rawequal(1, 1.0)")
    testing.expect_eq(t, lua_rawequal(L, 3, 2), 0, "1 ~= -1")
    // a non-valid index compares false
    testing.expect_eq(t, lua_rawequal(L, 3, 10), 0, "against no value")
    testing.expect_eq(t, lua_compare(L, 3, 10, LUA_OPEQ) or_else abort_state("raised"), 0, "against no value")
    return .Ok
}

moves_values_between_threads #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    L1 := lua_newthread(L) or_else abort_state("no memory")
    testing.expect_eq(t, lua_type(L, 1), LUA_TTHREAD, "the new thread is pushed")
    testing.expect_eq(t, lua_pushthread(L1), 0, "it isn't the main thread")
    test_done(lua_pop(L1, 1))
    lua_pushinteger(L, 1)
    lua_pushinteger(L, 2)
    lua_xmove(L, L1, 2)
    testing.expect_eq(t, lua_gettop(L), 1, "two popped from L")
    testing.expect_eq(t, lua_gettop(L1), 2, "and pushed on L1")
    testing.expect_eq(t, lua_tointeger(L1, 1), 1, "in order")
    testing.expect_eq(t, lua_tointeger(L1, 2), 2, "in order")
    lua_xmove(L1, L1, 1)
    testing.expect_eq(t, lua_gettop(L1), 2, "a move to itself does nothing")
    return .Ok
}

grows_the_stack_on_request #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, lua_checkstack(L, 100) or_else abort_state("raised"), 1, "room for 100 more")
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    testing.expect_ge(t, ci.top.p, L.top.p + 100, "the frame's top raised over them")
    for i in 0..<100 {
        lua_pushinteger(L, cast[lua_Integer](i))
    }
    testing.expect_eq(t, lua_tointeger(L, 100), 99, "all of them pushed")
    // past LUAI_MAXSTACK, lua_checkstack fails rather than raise
    testing.expect_eq(t, lua_checkstack(L, LUAI_MAXSTACK) or_else abort_state("raised"), 0, "too many")
    return .Ok
}

answers_the_collector_options #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    kb := lua_gc(L, LUA_GCCOUNT) or_else abort_state("raised")
    b := lua_gc(L, LUA_GCCOUNTB) or_else abort_state("raised")
    testing.expect_eq(t, cast[l_mem](kb) * 1024 + cast[l_mem](b), gettotalbytes(G(L)), "KiB and bytes")
    testing.expect_eq(t, lua_gc(L, LUA_GCISRUNNING) or_else abort_state("raised"), 1, "running at first")
    test_ok(lua_gc(L, LUA_GCSTOP))
    testing.expect_eq(t, lua_gc(L, LUA_GCISRUNNING) or_else abort_state("raised"), 0, "stopped by the user")
    test_ok(lua_gc(L, LUA_GCRESTART))
    testing.expect_eq(t, lua_gc(L, LUA_GCISRUNNING) or_else abort_state("raised"), 1, "running again")
    // a parameter: its old value, as a percentage; then the new one, which is kept compressed
    old := lua_gc(L, LUA_GCPARAM, LUA_GCPPAUSE, 300) or_else abort_state("raised")
    testing.expect_gt(t, old, 0, "the pause has a value")
    testing.expect_eq(t, lua_gc(L, LUA_GCPARAM, LUA_GCPPAUSE, -1) or_else abort_state("raised"), 300, "set to 300")
    testing.expect_eq(t, lua_gc(L, 99) or_else abort_state("raised"), -1, "an unknown option")
    // while the state stops the collector itself, every option is -1
    G(L).gcstp = GCSTPGC
    testing.expect_eq(t, lua_gc(L, LUA_GCCOUNT) or_else abort_state("raised"), -1, "internally stopped")
    G(L).gcstp = 0
    return .Ok
}

gives_the_state_allocator #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    ud : rawptr = null
    f := lua_getallocf(L, &ud)
    testing.expect(t, ud == cast[rawptr](G(L)), "ud is the global state")
    block := f(ud, null, 0, 32)
    testing.expect(t, block != null, "a block of 32 bytes")
    testing.expect(t, f(ud, block, 32, 0) == null, "freed")
    return .Ok
}

/** What api_test_warn saw. */
WarnSeen :: struct {
    careful : bool, // whether the message was "careful"
    tocont : i32,
    calls : i32,
}

/** A warning function that keeps the last warning in its WarnSeen. */
api_test_warn :: fn(ud : rawptr, msg : string, tocont : i32) {
    seen := cast[ptr[mut WarnSeen]](ud)
    seen.careful = msg == "careful"
    seen.tocont = tocont
    seen.calls += 1
}

sends_warnings_to_the_warning_function #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    seen := runtime.new(WarnSeen)
    defer runtime.free(seen)
    lua_setwarnf(L, api_test_warn, cast[rawptr](seen))
    lua_warning(L, "careful", 1)
    testing.expect(t, seen.careful, "the message")
    testing.expect_eq(t, seen.tocont, 1, "to be continued")
    lua_setwarnf(L, null, null)
    lua_warning(L, "dropped", 0)
    testing.expect_eq(t, seen.calls, 1, "with no function, warnings are dropped")
    return .Ok
}

user_values_out_of_range #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_ok(lua_newuserdatauv(L, 4, 1))
    ns := i32.[0, -1, 2, 0x7FFF_FFFF, -0x7FFF_FFFF - 1]
    for n in ns {
        lua_pushinteger(L, 5)
        testing.expect_eq(t, lua_setiuservalue(L, 1, n), 0, "no such user value: 0")
        testing.expect_eq(t, lua_gettop(L), 1, "the value is popped all the same")
        testing.expect_eq(t, lua_getiuservalue(L, 1, n), LUA_TNONE, "none to get")
        testing.expect(t, lua_isnil(L, -1), "nil pushed")
        test_done(lua_pop(L, 1))
    }
    lua_pushinteger(L, 5)
    testing.expect_eq(t, lua_setiuservalue(L, 1, 1), 1, "user value 1 is there")
    return .Ok
}

/** What rp_ext_free saw. */
RpExtSeen :: struct {
    calls : i32,
    osize : usize,
    nsize : usize,
}

/** An external string's falloc that only records its calls. */
rp_ext_free :: fn(ud : rawptr, p : rawptr, osize : usize, nsize : usize) -> rawptr {
    seen := cast[ptr[mut RpExtSeen]](ud)
    seen.calls += 1
    seen.osize = osize
    seen.nsize = nsize
    return null
}

external_string_freed_with_the_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    seen := runtime.new(RpExtSeen)
    defer runtime.free(seen)
    L := testing.require_some(t, state_for_tests(), "a state")?
    s := test_ok(lua_pushexternalstring(L, "hello\u{0}", 5, rp_ext_free, cast[rawptr](seen)))
    testing.expect_eq(t, s, "hello", "its bytes")
    testing.expect_eq(t, seen.calls, 0, "a short one is kept as it is, not copied")
    test_ok(lua_pushstring(L, "hello"))
    testing.expect_eq(t, lua_rawequal(L, -1, -2), 1, "equal to the interned one")
    lua_close(L)
    testing.expect_eq(t, seen.calls, 1, "freed with the state")
    testing.expect_eq(t, seen.osize, 6, "len + 1")
    testing.expect_eq(t, seen.nsize, 0, "to 0")
    return .Ok
}

/** Byte i (below LUA_EXTRASPACE) of thread L's extra space, read through lua_getextraspace. */
extra_byte :: fn(L : ptr[mut lua_State], i : int) -> u8 {
    return cast[ptr[u8]](lua_getextraspace(L) + cast[usize](i))^
}

/** Sets byte i (below LUA_EXTRASPACE) of thread L's extra space to v, through lua_getextraspace. */
set_extra_byte :: fn(L : ptr[mut lua_State], i : int, v : u8) {
    cast[ptr[mut u8]](lua_getextraspace(L) + cast[usize](i))^ = v
}

/*
 * Upstream: lua_getextraspace(L) is the LUA_EXTRASPACE bytes just before L, and lua_newthread copies the main thread's
 * into the new thread's (lstate.c's lua_newthread memcpy); each thread's are its own after that.
 */
extra_space_is_per_thread_and_copied_from_the_main_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    for i in 0..<LUA_EXTRASPACE {
        set_extra_byte(L, cast[int](i), cast[u8](i + 1))
    }
    testing.expect_eq(t, fromstate(L).extra_[0], 1, "the bytes before the state are its LX's extra_")
    // Hemera: extra_[LUA_EXTRASPACE - 1], which the bounds prover can't see through #run
    testing.expect_eq(t, fromstate(L).extra_[fromstate(L).extra_.count - 1], cast[u8](LUA_EXTRASPACE), "to the last")
    L1 := test_ok(lua_newthread(L))
    testing.expect(t, lua_getextraspace(L1) != lua_getextraspace(L), "a new thread has its own")
    for i in 0..<LUA_EXTRASPACE {
        testing.expect_eq(t, extra_byte(L1, cast[int](i)), cast[u8](i + 1), "a copy of the main thread's")
    }
    set_extra_byte(L1, 0, 99)
    testing.expect_eq(t, extra_byte(L, 0), 1, "the main thread's doesn't change with the new one's")
    set_extra_byte(L, 1, 77)
    testing.expect_eq(t, extra_byte(L1, 1), 2, "nor the new one's with the main thread's")
    // a thread made from another one copies the main thread's, not its maker's
    L2 := test_ok(lua_newthread(L1))
    testing.expect_eq(t, extra_byte(L2, 0), 1, "the main thread's byte 0")
    testing.expect_eq(t, extra_byte(L2, 1), 77, "and its byte 1 as it is now")
    return .Ok
}

/* lua_rotate by the whole segment, either way, and by 0, leaves it as it was (lapi.c's three reversals). */
rotates_by_the_whole_segment #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    push_count(L, 5)
    lua_rotate(L, 1, 5)
    testing.expect(t, stack_is(L, "12345"), "rotate(1, 5)")
    lua_rotate(L, 1, -5)
    testing.expect(t, stack_is(L, "12345"), "rotate(1, -5)")
    lua_rotate(L, 2, 4)
    testing.expect(t, stack_is(L, "12345"), "rotate(2, 4)")
    lua_rotate(L, -4, -4)
    testing.expect(t, stack_is(L, "12345"), "rotate(-4, -4)")
    lua_rotate(L, -1, 1)
    testing.expect(t, stack_is(L, "12345"), "rotate(-1, 1): one value")
    lua_rotate(L, -1, -1)
    testing.expect(t, stack_is(L, "12345"), "rotate(-1, -1)")
    lua_rotate(L, 1, 0)
    testing.expect(t, stack_is(L, "12345"), "rotate(1, 0)")
    lua_rotate(L, 1, 4)
    testing.expect(t, stack_is(L, "23451"), "rotate(1, 4): one short of the count")
    lua_rotate(L, 1, -4)
    testing.expect(t, stack_is(L, "12345"), "rotate(1, -4) undoes it")
    return .Ok
}

/* luaE_warnerror's message is the error object up to its first '\0', as upstream's "%s" of svalue. */
warnerror_cuts_the_message_at_its_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    warnings := runtime.new(Warnings)
    defer runtime.free(warnings)
    lua_setwarnf(L, record_warning, cast[rawptr](warnings))
    test_ok(lua_pushlstring(L, "bo\u{0}om", 5))
    luaE_warnerror(L, "__gc")
    testing.expect_eq(t, string_of(&warnings.text[0], warnings.count), "error in __gc (bo)", "up to the '\\0'")
    testing.expect_eq(t, warnings.calls, 5, "in five pieces still")
    return .Ok
}
