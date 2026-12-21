package lua

import compiler from "base:compiler"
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
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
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
 * luaT_gettm_ finds a fast event's tag method; when there's none it gives null and sets the event's bit in the flags,
 * which checknoTM and fasttm then read without a lookup.
 */
gettm_caches_absence #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    mt := luaH_new(L) or_else abort_state("no memory")
    value : TValue
    setivalue(&value, 42)
    set_field_for_tests(L, mt, "__eq", &value)
    mt.flags = 0 // a table that changed has its cache cleared, as luaH_set's callers do (invalidateTMcache)
    testing.expect(t, luaT_gettm_(mt, .TM_INDEX, gtmname(G(L), .TM_INDEX)) is_none, "no __index")
    testing.expect(t, (mt.flags & (1 << cast[u32](TMS.TM_INDEX))) != 0, "its absence cached")
    testing.expect(t, checknoTM(mt, .TM_INDEX), "checknoTM sees the cache")
    tm := luaT_gettm_(mt, .TM_EQ, gtmname(G(L), .TM_EQ)) or_else abort_state("no __eq found")
    testing.expect_eq(t, ivalue(tm), cast[lua_Integer](42), "__eq found")
    testing.expect(t, (mt.flags & (1 << cast[u32](TMS.TM_EQ))) == 0, "a present one isn't cached")
    testing.expect(t, fasttm(L, mt, .TM_INDEX) is_none, "fasttm: none, from the cache")
    testing.expect(t, fasttm(L, mt, .TM_EQ) is_some, "fasttm: __eq")
    testing.expect(t, fasttm(L, null, .TM_EQ) is_none, "fasttm of no metatable")
    return .Ok
}

/** luaT_gettmbyobj finds a table's tag method in its own metatable, and a number's in G(L).mt. */
gettmbyobj_reads_metatables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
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
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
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
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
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

/**
 * luaT_gettmbyobj on a full userdata reads its own metatable, never G(L).mt[LUA_TUSERDATA]: one with no metatable has
 * no tag methods (G(L).nilvalue) even when that is set. A light userdata reads G(L).mt[LUA_TLIGHTUSERDATA].
 */
gettmbyobj_reads_a_full_userdatas_own_metatable #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    mt := luaH_new(L) or_else abort_state("no memory")
    value : TValue
    setivalue(&value, 5)
    set_field_for_tests(L, mt, "__close", &value)
    other := luaH_new(L) or_else abort_state("no memory")
    setivalue(&value, 9)
    set_field_for_tests(L, other, "__close", &value)
    u := luaS_newudata(L, 16, 1) or_else abort_state("no memory")
    v : TValue
    setuvalue(L, &v, u)
    testing.expect(t, luaT_gettmbyobj(L, &v, .TM_CLOSE) == &G(L).nilvalue, "no metatable: the nil value")
    G(L).mt[LUA_TUSERDATA] = other
    testing.expect(t, luaT_gettmbyobj(L, &v, .TM_CLOSE) == &G(L).nilvalue, "the type's metatable isn't read")
    u.metatable = mt
    testing.expect_eq(t, ivalue(luaT_gettmbyobj(L, &v, .TM_CLOSE)), cast[lua_Integer](5), "its own metatable's")
    testing.expect(t, notm(luaT_gettmbyobj(L, &v, .TM_GC)), "a field it lacks: absent")
    G(L).mt[LUA_TUSERDATA] = null
    setpvalue(&v, cast[rawptr](u))
    testing.expect(t, luaT_gettmbyobj(L, &v, .TM_CLOSE) == &G(L).nilvalue, "light: no type metatable, the nil value")
    G(L).mt[LUA_TLIGHTUSERDATA] = other
    testing.expect_eq(t, ivalue(luaT_gettmbyobj(L, &v, .TM_CLOSE)), cast[lua_Integer](9), "light: its type's")
    G(L).mt[LUA_TLIGHTUSERDATA] = null
    return .Ok
}

/**
 * Makes a vararg call's frame at L's top for a function with one fixed parameter and a vararg table (PF_VATAB): the
 * function and nargs integer arguments (10, 20...) pushed, then luaT_adjustvarargs builds the table into the vararg
 * parameter. Gives the function's slot; the table is hvalue(s2v(L, func + 2)).
 */
vararg_table_frame :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], nargs : i32) -> StkId {
    func := L.top.p
    setivalue(s2v(L, func), 100)
    for i in 1..=nargs {
        setivalue(s2v(L, func + cast[StkId](i)), cast[lua_Integer](i) * 10)
    }
    L.top.p = func + 1 + cast[StkId](nargs)
    p := luaF_newproto(L) or_else abort_state("no memory")
    p.numparams = 1
    p.flag = PF_VATAB
    p.maxstacksize = 4
    ci.func.p = func
    ci.top.p = func + 1 + cast[StkId](p.maxstacksize)
    if luaT_adjustvarargs(L, ci, p) is_error {
        abort_state("adjustvarargs raised")
    }
    return func
}

/**
 * luaT_getvarargs from a vararg table reads t[1] to t[n] whatever they hold now: a hole gives nil. With wanted over n,
 * the slots past n get nil; with wanted under n, only wanted are read; -1 gives all n and sets top after them.
 */
vararg_tables_with_holes_and_more_wanted #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    func := vararg_table_frame(L, ci, 4) // 1 fixed, 3 extra: 20, 30, 40
    h := hvalue(s2v(L, func + 2))
    nilv : TValue
    setnilvalue(&nilv)
    if luaH_setint(L, h, 2, &nilv) is_error {
        abort_state("no memory")
    }
    where := func + 10
    for i in 0..<6 {
        setivalue(s2v(L, where + cast[StkId](i)), -1) // stale values, to see what's written
    }
    L.top.p = func + 6
    testing.require(t, luaT_getvarargs(L, ci, where, 5, 1) is_ok, "5 of the table's 3")?
    testing.expect_eq(t, ivalue(s2v(L, where)), cast[lua_Integer](20), "t[1]")
    testing.expect(t, ttisnil(s2v(L, where + 1)), "the hole, nil")
    testing.expect_eq(t, ivalue(s2v(L, where + 2)), cast[lua_Integer](40), "t[3]")
    testing.expect(t, ttisnil(s2v(L, where + 3)) && ttisnil(s2v(L, where + 4)), "past n, nil")
    testing.expect_eq(t, ivalue(s2v(L, where + 5)), cast[lua_Integer](-1), "nothing past wanted")
    testing.expect_eq(t, L.top.p, func + 6, "a count wanted leaves top")
    setivalue(s2v(L, where + 1), -1)
    testing.require(t, luaT_getvarargs(L, ci, where, 1, 1) is_ok, "1 of 3")?
    testing.expect_eq(t, ivalue(s2v(L, where)), cast[lua_Integer](20), "t[1]")
    testing.expect_eq(t, ivalue(s2v(L, where + 1)), cast[lua_Integer](-1), "only one written")
    // n changed to 4, past the table's elements: all four, the last absent
    four : TValue
    setivalue(&four, 4)
    set_field_for_tests(L, h, "n", &four)
    testing.require(t, luaT_getvarargs(L, ci, where, -1, 1) is_ok, "all, by n")?
    testing.expect_eq(t, L.top.p, where + 4, "top after n of them")
    testing.expect(t, ttisnil(s2v(L, where + 1)) && ttisnil(s2v(L, where + 3)), "the hole and t[4], nil")
    testing.expect_eq(t, ivalue(s2v(L, where + 2)), cast[lua_Integer](40), "t[3]")
    return .Ok
}

/**
 * getnumargs (through luaT_getvarargs) raises "vararg table has no proper 'n'" for an n that isn't an integer (2.0, a
 * string, absent), is negative, or is over INT_MAX / 2 (0x40000000, as an unsigned compare against 0x3FFFFFFF);
 * 0x3FFFFFFF itself and 0 are accepted.
 */
vararg_table_n_must_be_proper #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_internals_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    func := vararg_table_frame(L, ci, 3)
    h := hvalue(s2v(L, func + 2))
    L.top.p = func + 6
    for bad in 0..<5 {
        v : TValue
        if bad == 0 {
            setfltvalue(&v, 2.0)
        }
        else if bad == 1 {
            setivalue(&v, -1)
        }
        else if bad == 2 {
            setivalue(&v, 0x4000_0000)
        }
        else if bad == 3 {
            setsvalue(L, &v, luaS_new(L, "2") or_else abort_state("no memory"))
        }
        else {
            setnilvalue(&v)
        }
        set_field_for_tests(L, h, "n", &v)
        top := L.top.p
        // Upstream: a raise longjmps to its handler; here luaD_throw records the status in a protected call's place
        L.nerrorJmp = 1
        result := luaT_getvarargs(L, ci, func + 10, 0, 1)
        L.nerrorJmp = 0
        match compiler.take(&result) {
            case Ok => testing.fail(t, "an improper n raises")
            case Error(thrown) => {
                Thrown_release(thrown)
                testing.expect_eq(t, L.errorstatus, LUA_ERRRUN, "a run-time error")
                testing.expect_eq(t, L.top.p, top + 1, "its message pushed")
                msg := bytes_string(getstr(tsvalue(s2v(L, L.top.p - 1))))
                testing.expect_eq(t, msg, "vararg table has no proper 'n'", "the message")
                L.top.p = top
                L.errorstatus = LUA_OK
            }
        }
    }
    for good in i64.[0x3FFF_FFFF, 0] {
        v : TValue
        setivalue(&v, good)
        set_field_for_tests(L, h, "n", &v)
        testing.expect(t, luaT_getvarargs(L, ci, func + 10, 0, 1) is_ok, "a proper n, up to INT_MAX / 2")
    }
    return .Ok
}
