package lua

import testing from "std:testing"

/*
 * Tests of ltm.hsc that need a running state (lfunc_state_tests.hsc's state_for_tests): the interned event names,
 * the flags cache, __name, metatables by type, and vararg tables.
 */

/** Sets field name of table t to value, ending the program when there's no memory. */
set_field_for_tests :: fn(L : ptr[mut lua_State], t : ptr[mut Table], name : string, value : ptr[mut TValue]) {
    key : TValue
    setsvalue(L, &key, luaS_new(L, name) or_else abort_state("no memory"))
    if luaH_set(L, t, &key, value) is_error {
        abort_state("no memory")
    }
}

/** luaT_init (run by lua_newstate) interns each event's name, fixed so it's never collected. */
init_interns_fixed_event_names #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    for name, i in luaT_eventname {
        ts := gtmname(G(L), cast[TMS](i))
        testing.expect_eq(t, getstring(ts), name, "the event's name")
        testing.expect(t, strisshr(ts), "a short string")
        testing.expect(t, !iswhite(obj2gco(ts)), "fixed: gray forever, never white")
        same := luaS_new(L, name) or_else abort_state("no memory")
        testing.expect(t, same == ts, "interned: luaS_new gives the same string")
    }
    return .Ok
}

/**
 * luaT_gettm finds a fast event's tag method; when there's none it gives null and sets the event's bit in the flags,
 * which checknoTM and fasttm then read without a lookup.
 */
gettm_caches_absence #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    mt := luaH_new(L) or_else abort_state("no memory")
    value : TValue
    setivalue(&value, 42)
    set_field_for_tests(L, mt, "__eq", &value)
    mt.flags = 0 // a table that changed has its cache cleared, as luaH_set's callers do (invalidateTMcache)
    testing.expect(t, luaT_gettm(mt, .TM_INDEX, gtmname(G(L), .TM_INDEX)) is_none, "no __index")
    testing.expect(t, (mt.flags & (1 << cast[u32](TMS.TM_INDEX))) != 0, "its absence cached")
    testing.expect(t, checknoTM(mt, .TM_INDEX), "checknoTM sees the cache")
    tm := luaT_gettm(mt, .TM_EQ, gtmname(G(L), .TM_EQ)) or_else abort_state("no __eq found")
    testing.expect_eq(t, ivalue(tm), cast[lua_Integer](42), "__eq found")
    testing.expect(t, (mt.flags & (1 << cast[u32](TMS.TM_EQ))) == 0, "a present one isn't cached")
    testing.expect(t, fasttm(L, mt, .TM_INDEX) is_none, "fasttm: none, from the cache")
    testing.expect(t, fasttm(L, mt, .TM_EQ) is_some, "fasttm: __eq")
    testing.expect(t, fasttm(L, null, .TM_EQ) is_none, "fasttm of no metatable")
    return .Ok
}

/** luaT_gettmbyobj finds a table's tag method in its own metatable, and a number's in G(L).mt. */
gettmbyobj_reads_metatables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    mt := luaH_new(L) or_else abort_state("no memory")
    value : TValue
    setivalue(&value, 7)
    set_field_for_tests(L, mt, "__add", &value)
    table := luaH_new(L) or_else abort_state("no memory")
    table.metatable = mt
    v : TValue
    sethvalue(L, &v, table)
    testing.expect_eq(t, ivalue(luaT_gettmbyobj(L, &v, .TM_ADD)), cast[lua_Integer](7), "the table's __add")
    testing.expect(t, notm(luaT_gettmbyobj(L, &v, .TM_SUB)), "no __sub")
    G(L).mt[LUA_TNUMBER] = mt
    setfltvalue(&v, 1.5)
    testing.expect_eq(t, ivalue(luaT_gettmbyobj(L, &v, .TM_ADD)), cast[lua_Integer](7), "numbers' __add")
    G(L).mt[LUA_TNUMBER] = null
    return .Ok
}

/** luaT_objtypename uses a metatable's __name when it's a string, else the type's name. */
objtypename_uses_name_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    mt := luaH_new(L) or_else abort_state("no memory")
    table := luaH_new(L) or_else abort_state("no memory")
    table.metatable = mt
    v : TValue
    sethvalue(L, &v, table)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "table", "a metatable with no __name")
    name : TValue
    setivalue(&name, 3)
    set_field_for_tests(L, mt, "__name", &name)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "table", "a __name that isn't a string")
    setsvalue(L, &name, luaS_new(L, "My.Type") or_else abort_state("no memory"))
    set_field_for_tests(L, mt, "__name", &name)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "My.Type", "a string __name")
    setsvalue(L, &name, luaS_new(L, "") or_else abort_state("no memory"))
    set_field_for_tests(L, mt, "__name", &name)
    testing.expect_eq(t, luaT_objtypename(L, &v) or_else "-", "", "an empty __name is still the name")
    return .Ok
}

/**
 * A vararg call with a vararg table (PF_VATAB): luaT_adjustvarargs builds the table, n and all, into the vararg
 * parameter; luaT_getvarargs reads it back.
 */
vararg_tables_round_trip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    func := L.top.p
    setivalue(s2v(L, func), 100)
    for i in 1..=4 {
        setivalue(s2v(L, func + cast[StkId](i)), cast[lua_Integer](i) * 10)
    }
    L.top.p = func + 5 // 1 fixed parameter, 3 extra arguments
    p := luaF_newproto(L) or_else abort_state("no memory")
    p.numparams = 1
    p.flag = PF_VATAB
    p.maxstacksize = 4
    ci.func.p = func
    ci.top.p = func + 1 + cast[StkId](p.maxstacksize)
    testing.require(t, luaT_adjustvarargs(L, ci, p) is_ok, "adjustvarargs")?
    vatab := s2v(L, func + 2)
    testing.require(t, ttistable(vatab), "the vararg parameter is a table")?
    h := hvalue(vatab)
    res : TValue
    testing.expect_eq(
        t,
        luaH_getshortstr(h, luaS_new(L, "n") or_else abort_state("no memory"), &res),
        LUA_VNUMINT,
        "n is an integer"
    )
    testing.expect_eq(t, ivalue(&res), cast[lua_Integer](3), "3 extra arguments")
    for i in 1..=3 {
        testing.expect_eq(t, luaH_getint(h, cast[lua_Integer](i), &res), LUA_VNUMINT, "an extra argument")
        testing.expect_eq(t, ivalue(&res), cast[lua_Integer](i + 1) * 10, "in order")
    }
    where := func + 10
    testing.require(t, luaT_getvarargs(L, ci, where, -1, 1) is_ok, "all varargs, from the table")?
    testing.expect_eq(t, L.top.p, where + 3, "top after them")
    testing.expect_eq(t, ivalue(s2v(L, where + 2)), cast[lua_Integer](40), "the last")
    return .Ok
}
