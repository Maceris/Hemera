package lua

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
