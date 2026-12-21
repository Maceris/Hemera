package lua

import memory from "std:memory"
import testing from "std:testing"

/*
 * Tests of ltm.hsc that need no lstate: type names, the flags cache's test, tag methods of values with no
 * metatable, and the hidden varargs of a vararg call, on lfunc_tests.hsc's fake_state. What needs strings interned
 * or tables (luaT_init, luaT_gettm_, __name, vararg tables) is in ltm_state_tests.hsc.
 */

/** The type names are upstream's, by LUA_T constant plus 1; both userdata types are "userdata". */
type_names_are_upstreams #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, ttypename(LUA_TNONE), "no value", "LUA_TNONE")
    testing.expect_eq(t, ttypename(LUA_TNIL), "nil", "LUA_TNIL")
    testing.expect_eq(t, ttypename(LUA_TBOOLEAN), "boolean", "LUA_TBOOLEAN")
    testing.expect_eq(t, ttypename(LUA_TLIGHTUSERDATA), "userdata", "LUA_TLIGHTUSERDATA")
    testing.expect_eq(t, ttypename(LUA_TNUMBER), "number", "LUA_TNUMBER")
    testing.expect_eq(t, ttypename(LUA_TSTRING), "string", "LUA_TSTRING")
    testing.expect_eq(t, ttypename(LUA_TTABLE), "table", "LUA_TTABLE")
    testing.expect_eq(t, ttypename(LUA_TFUNCTION), "function", "LUA_TFUNCTION")
    testing.expect_eq(t, ttypename(LUA_TUSERDATA), "userdata", "LUA_TUSERDATA")
    testing.expect_eq(t, ttypename(LUA_TTHREAD), "thread", "LUA_TTHREAD")
    testing.expect_eq(t, ttypename(LUA_TUPVAL), "upvalue", "LUA_TUPVAL, for tests")
    testing.expect_eq(t, ttypename(LUA_TPROTO), "proto", "LUA_TPROTO, for tests")
    testing.expect_eq(t, luaT_typenames_.count, cast[usize](LUA_TOTALTYPES), "LUA_TOTALTYPES names")
    return .Ok
}

/** The event names are upstream's, in ORDER TM. */
event_names_are_upstreams #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, luaT_eventname.count, cast[usize](TMS.TM_N), "one per event")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_INDEX)], "__index", "TM_INDEX")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_EQ)], "__eq", "TM_EQ, the last fast one")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_ADD)], "__add", "TM_ADD")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_IDIV)], "__idiv", "TM_IDIV")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_BNOT)], "__bnot", "TM_BNOT")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_CONCAT)], "__concat", "TM_CONCAT")
    testing.expect_eq(t, luaT_eventname[cast[usize](TMS.TM_CLOSE)], "__close", "TM_CLOSE, the last")
    return .Ok
}

/** maskflags covers the fast events, TM_INDEX to TM_EQ; checknoTM reads the cache, and a missing table has none. */
flags_cache_test #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, maskflags, cast[lu_byte](0x3F), "bits 0 to 5")
    testing.expect(t, checknoTM(null, .TM_INDEX), "no metatable: no tag method")
    mt : Table
    testing.expect(t, !checknoTM(&mt, .TM_INDEX), "flags clear: there may be one")
    mt.flags = cast[lu_byte](1 << cast[u32](TMS.TM_LEN))
    testing.expect(t, checknoTM(&mt, .TM_LEN), "TM_LEN's bit set: there's none")
    testing.expect(t, !checknoTM(&mt, .TM_EQ), "other bits are other events'")
    nilv : TValue
    testing.expect(t, notm(&nilv), "nil is no tag method")
    setivalue(&nilv, 1)
    testing.expect(t, !notm(&nilv), "a number is one")
    return .Ok
}

/** luaT_objtypename of values with no metatable is their type's name, never asking for __name. */
objtypename_without_metatables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    v : TValue
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "nil", "nil")
    setbtvalue(&v)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "boolean", "true")
    setbfvalue(&v)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "boolean", "false")
    setivalue(&v, -3)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "number", "an integer")
    setfltvalue(&v, -0.0)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "number", "a float, -0.0")
    setfltvalue(&v, 0.0 / 0.0)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "number", "NaN")
    setpvalue(&v, null)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "userdata", "a light userdata")
    setsvalue(L, &v, fake_string(L, "x"))
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "string", "a string")
    table := gco2t(luaC_newobj(L, LUA_VTABLE, size_of(Table)) or_else abort_state("no memory"))
    sethvalue(L, &v, table)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "table", "a table with no metatable")
    udata := gco2u(luaC_newobj(L, LUA_VUSERDATA, sizeudata(0, 0)) or_else abort_state("no memory"))
    setuvalue(L, &v, udata)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "userdata", "a full userdata with no metatable")
    cl := luaF_newLclosure(L, 0) or_else abort_state("no memory")
    setclLvalue(L, &v, cl)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "function", "a Lua closure")
    setthvalue(L, &v, L)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "thread", "a thread")
    return .Ok
}

/** luaT_gettmbyobj of a value whose type has no metatable is G(L).nilvalue itself, which is no tag method. */
gettmbyobj_without_metatables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    v : TValue
    setivalue(&v, 1)
    tm := luaT_gettmbyobj(L, &v, .TM_ADD)
    testing.expect(t, cast[rawptr](tm) == cast[rawptr](&G(L).nilvalue), "a number: the global nil")
    testing.expect(t, notm(tm), "no tag method")
    table := gco2t(luaC_newobj(L, LUA_VTABLE, size_of(Table)) or_else abort_state("no memory"))
    sethvalue(L, &v, table)
    tm = luaT_gettmbyobj(L, &v, .TM_INDEX)
    testing.expect(t, cast[rawptr](tm) == cast[rawptr](&G(L).nilvalue), "a table with no metatable: the same")
    return .Ok
}

/**
 * A vararg call with hidden arguments (PF_VAHID): luaT_adjustvarargs moves the function and fixed parameters above
 * the extra arguments, as upstream's drawing shows; luaT_getvararg and luaT_getvarargs read the extra ones back.
 */
hidden_varargs_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    // func arg1 ... arg5 at 0 to 5: a function of 2 fixed parameters given 5 arguments
    setivalue(s2v(L, 0), 100) // stands for the function
    for i in 1..=5 {
        setivalue(s2v(L, cast[StkId](i)), cast[lua_Integer](i))
    }
    L.top.p = 6
    p := luaF_newproto(L) or_else abort_state("no memory")
    p.numparams = 2
    p.flag = PF_VAHID
    p.maxstacksize = 10
    ci := &L.base_ci
    ci.func.p = 0
    ci.top.p = 1 + cast[StkId](p.maxstacksize)
    testing.require(t, luaT_adjustvarargs(L, ci, p) is_ok, "adjustvarargs")?
    // final stack: func nil nil extra1 extra2 extra3 func arg1 arg2 nil
    testing.expect_eq(t, ci.func.p, cast[StkId](6), "func now lives after the hidden arguments")
    testing.expect_eq(t, ci.top.p, cast[StkId](17), "top moved with it")
    testing.expect_eq(t, ci.u.l.nextraargs, 3, "3 extra arguments")
    testing.expect_eq(t, ivalue(s2v(L, 6)), cast[lua_Integer](100), "the function copied")
    testing.expect_eq(t, ivalue(s2v(L, 7)), cast[lua_Integer](1), "the first fixed parameter moved")
    testing.expect_eq(t, ivalue(s2v(L, 8)), cast[lua_Integer](2), "the second")
    testing.expect(t, ttisnil(s2v(L, 9)), "the vararg parameter nil")
    testing.expect(t, ttisnil(s2v(L, 1)) && ttisnil(s2v(L, 2)), "the originals erased, for the GC")
    testing.expect_eq(t, ivalue(s2v(L, 3)), cast[lua_Integer](3), "the extra arguments stay")
    testing.expect_eq(t, L.top.p, cast[StkId](9), "top after the moved parameters")

    // ...[n]: an integral key from 1 to nextra, or "n"; anything else is nil
    ra : StkId = 30
    key : TValue
    for n in 1..=3 {
        setivalue(&key, cast[lua_Integer](n))
        luaT_getvararg(L, ci, ra, &key)
        testing.expect_eq(t, ivalue(s2v(L, ra)), cast[lua_Integer](n) + 2, "extra argument n")
    }
    for bad in lua_Integer.[0, 4, -1, 0x7FFF_FFFF_FFFF_FFFF, -0x7FFF_FFFF_FFFF_FFFF - 1] {
        setivalue(s2v(L, ra), 9)
        setivalue(&key, bad)
        luaT_getvararg(L, ci, ra, &key)
        testing.expect(t, ttisnil(s2v(L, ra)), "out of range: nil, without wrapping into range")
    }
    setfltvalue(&key, 2.0)
    luaT_getvararg(L, ci, ra, &key)
    testing.expect_eq(t, ivalue(s2v(L, ra)), cast[lua_Integer](4), "a float with an integral value counts")
    setfltvalue(&key, 2.5)
    luaT_getvararg(L, ci, ra, &key)
    testing.expect(t, ttisnil(s2v(L, ra)), "a fraction doesn't")
    setfltvalue(&key, 0.0 / 0.0)
    luaT_getvararg(L, ci, ra, &key)
    testing.expect(t, ttisnil(s2v(L, ra)), "nor NaN")
    setsvalue(L, &key, fake_string(L, "n"))
    luaT_getvararg(L, ci, ra, &key)
    testing.expect_eq(t, ivalue(s2v(L, ra)), cast[lua_Integer](3), "\"n\" is the count")
    setsvalue(L, &key, fake_string(L, "nn"))
    luaT_getvararg(L, ci, ra, &key)
    testing.expect(t, ttisnil(s2v(L, ra)), "another string is nil")
    setbtvalue(&key)
    luaT_getvararg(L, ci, ra, &key)
    testing.expect(t, ttisnil(s2v(L, ra)), "a boolean is nil")

    // ...: all of them, setting top; or as many as wanted, padded with nil
    testing.require(t, luaT_getvarargs(L, ci, 40, -1, -1) is_ok, "all varargs")?
    testing.expect_eq(t, L.top.p, cast[StkId](43), "top after the three")
    for i in 0..<3 {
        testing.expect_eq(t, ivalue(s2v(L, 40 + cast[StkId](i))), cast[lua_Integer](i) + 3, "each in order")
    }
    testing.require(t, luaT_getvarargs(L, ci, 50, 2, -1) is_ok, "two varargs")?
    testing.expect_eq(t, ivalue(s2v(L, 50)), cast[lua_Integer](3), "the first")
    testing.expect_eq(t, ivalue(s2v(L, 51)), cast[lua_Integer](4), "the second")
    setivalue(s2v(L, 52), 9)
    testing.require(t, luaT_getvarargs(L, ci, 50, 0, -1) is_ok, "no varargs wanted")?
    testing.expect_eq(t, ivalue(s2v(L, 50)), cast[lua_Integer](3), "touches nothing")
    testing.require(t, luaT_getvarargs(L, ci, 50, 5, -1) is_ok, "five varargs of three")?
    testing.expect_eq(t, ivalue(s2v(L, 52)), cast[lua_Integer](5), "the third")
    testing.expect(t, ttisnil(s2v(L, 53)) && ttisnil(s2v(L, 54)), "padded with nil")
    return .Ok
}

/** A vararg call given fewer arguments than it has fixed parameters (after luaD_precall's padding) has no extras. */
hidden_varargs_with_no_extras #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    setivalue(s2v(L, 0), 100)
    setivalue(s2v(L, 1), 1)
    L.top.p = 2 // one argument for one fixed parameter
    p := luaF_newproto(L) or_else abort_state("no memory")
    p.numparams = 1
    p.flag = PF_VAHID
    p.maxstacksize = 4
    ci := &L.base_ci
    ci.top.p = 1 + cast[StkId](p.maxstacksize)
    testing.require(t, luaT_adjustvarargs(L, ci, p) is_ok, "adjustvarargs")?
    testing.expect_eq(t, ci.u.l.nextraargs, 0, "no extra arguments")
    testing.expect_eq(t, ci.func.p, cast[StkId](2), "func after the (empty) hidden ones")
    testing.require(t, luaT_getvarargs(L, ci, 20, -1, -1) is_ok, "all varargs")?
    testing.expect_eq(t, L.top.p, cast[StkId](20), "none: top at where")
    key : TValue
    setivalue(&key, 1)
    luaT_getvararg(L, ci, 30, &key)
    testing.expect(t, ttisnil(s2v(L, 30)), "...[1] is nil")
    return .Ok
}
