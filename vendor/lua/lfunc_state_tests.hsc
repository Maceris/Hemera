package lua

import testing from "std:testing"

/*
 * Tests of lfunc.hsc that need a running state: to-be-closed variables, whose values must have a __close (a table
 * lookup), and open upvalues across the stack's growth (ldo's luaD_reallocstack); lfunc_tests.hsc has the
 * rest, on a fake state.
 */

/** A new state for a test, from the context's allocator, or null when there isn't the memory; lua_close it after. */
state_for_tests :: fn() -> ptr[mut lua_State]? {
    return lua_newstate(context.allocator, TEST_SEED)
}

/** state_for_tests for tests that make objects through the core's internals, anchored nowhere. */
state_for_internals_tests :: fn() -> ptr[mut lua_State]? {
    L := lua_newstate(context.allocator, TEST_SEED) or_return null
    if LUA_HARDMEMTESTS {
        /*
         * the tests on these states make objects through the core's internals and keep them anchored nowhere, which
         * only a collection between two of their steps would show: under LUA_HARDMEMTESTS, which runs one at each new
         * table key, the collector stays stopped
         */
        G(L).gcstp |= GCSTPGC
    }
    return L
}

/** A table whose metatable has field __close set to true: a value luaF_newtbcupval accepts. */
closable_table :: fn(L : ptr[mut lua_State]) -> ptr[mut Table] {
    // what's made here is anchored nowhere until the caller anchors it: no collection meanwhile (LUA_HARDMEMTESTS')
    oldstp := G(L).gcstp
    G(L).gcstp |= GCSTPGC
    defer G(L).gcstp = oldstp
    t := luaH_new(L) or_else abort_state("no memory")
    mt := luaH_new(L) or_else abort_state("no memory")
    key : TValue
    value : TValue
    setsvalue(L, &key, luaS_new(L, "__close") or_else abort_state("no memory"))
    setbtvalue(&value)
    if luaH_set(L, mt, &key, &value) is_error {
        abort_state("no memory")
    }
    t.metatable = mt
    return t
}

/**
 * luaF_newtbcupval links closable variables into the list by their distance to the one below; poptbclist unlinks
 * them, highest first.
 */
tbc_list_links_variables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    tbcobj := closable_table(L)
    base := L.tbclist.p
    sethvalue2s(L, base + 2, tbcobj)
    sethvalue2s(L, base + 5, tbcobj)
    L.top.p = base + 6
    testing.require(t, luaF_newtbcupval(L, base + 2) is_ok, "a closable table at 2")?
    testing.expect_eq(t, L.tbclist.p, base + 2, "heads the list")
    testing.expect_eq(t, s2tbc(L, base + 2).delta, cast[u16](2), "2 above the base")
    testing.require(t, luaF_newtbcupval(L, base + 5) is_ok, "another at 5")?
    testing.expect_eq(t, L.tbclist.p, base + 5, "heads the list")
    testing.expect_eq(t, s2tbc(L, base + 5).delta, cast[u16](3), "3 above the first")
    testing.expect(t, ttistable(s2v(L, base + 5)), "the delta doesn't touch the value")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, base + 2, "popped to the first")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, base, "and to the base")
    return .Ok
}

/**
 * Variables further apart than MAXDELTA get dummy nodes between them, every MAXDELTA slots, which poptbclist skips.
 * Needs a stack of more than MAXDELTA slots, so the stack grows first.
 */
tbc_list_bridges_long_gaps #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_TESTS {
        return testing.skip(t, "2 * MAXDELTA slots are past the test build's LUAI_MAXSTACK")
    }
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    far := 2 * MAXDELTA + 10
    testing.require(t, luaD_checkstack(L, cast[i32](far) + 10) is_ok, "a stack of over 2 * MAXDELTA slots")?
    tbcobj := closable_table(L)
    sethvalue2s(L, 1, tbcobj)
    sethvalue2s(L, far, tbcobj)
    L.top.p = far + 1
    testing.require(t, luaF_newtbcupval(L, 1) is_ok, "a closable table at 1")?
    testing.require(t, luaF_newtbcupval(L, far) is_ok, "another 2 * MAXDELTA + 9 above")?
    testing.expect_eq(t, s2tbc(L, 1 + MAXDELTA).delta, cast[u16](0), "a dummy node MAXDELTA above the first")
    testing.expect_eq(t, s2tbc(L, 1 + 2 * MAXDELTA).delta, cast[u16](0), "and another")
    testing.expect_eq(t, s2tbc(L, far).delta, cast[u16](far - 1 - 2 * MAXDELTA), "the rest of the distance")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](1), "past both dummies to the first")
    // the first popped too, since lua_close would call its __close, true, which isn't callable
    poptbclist(L)
    return .Ok
}

/**
 * An open upvalue points into the stack, which moves when it grows: after luaD_reallocstack, reading and writing
 * through it still reach its slot (plan.md 2.3: luaD_reallocstack sets each open upvalue's v.p again from its level).
 */
upvalues_follow_the_stack_when_it_grows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := state_for_tests() or_return testing.require(t, false, "a state")
    defer lua_close(L)
    for i in 1..<10 {
        setivalue(s2v(L, cast[StkId](i)), cast[lua_Integer](i) * 11)
    }
    L.top.p = 10
    up3 := luaF_findupval(L, 3) or_else abort_state("no memory")
    up7 := luaF_findupval(L, 7) or_else abort_state("no memory")
    testing.require(t, luaD_reallocstack(L, stacksize(L) * 4, 1) is_ok, "the stack grows")?
    testing.expect(t, bit_cast[rawptr](up3.v.p) == cast[rawptr](s2v(L, 3)), "up3 points at slot 3 of the new stack")
    testing.expect(t, bit_cast[rawptr](up7.v.p) == cast[rawptr](s2v(L, 7)), "up7 at slot 7")
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up3.v.p)), cast[lua_Integer](33), "reading the value")
    setivalue(bit_cast[ptr[mut TValue]](up7.v.p), 700)
    testing.expect_eq(t, ivalue(s2v(L, 7)), cast[lua_Integer](700), "writing reaches the slot")
    luaF_closeupval(L, 1)
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up7.v.p)), cast[lua_Integer](700), "closed with it")
    return .Ok
}
