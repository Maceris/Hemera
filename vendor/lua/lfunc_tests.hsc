package lua

import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"

/*
 * Tests of lfunc.hsc that need no lstate: closures, the open upvalue list, closing upvalues, prototypes and local
 * names, on a thread fake_state builds by hand. What needs a real state (to-be-closed variables, which look up
 * __close, and upvalues across stack growth) is in lfunc_state_tests.hsc.
 */

/**
 * A thread for tests that need no more of a state than memory and a stack: a global state with its allocator, its
 * main thread with nslots nil stack slots, top at 1, its CallInfo the base one over slot 0, the to-be-closed list
 * empty, and not in the twups list. Everything comes from arena, freed with it; nothing is ever collected.
 */
fake_state :: fn(arena #escaping : ptr[mut memory.Arena], nslots : usize) -> ptr[mut lua_State] {
    allocator := memory.arena_allocator(arena)
    g := runtime.new(global_State, allocator)
    g.allocator = allocator
    g.currentwhite = cast[lu_byte](bitmask(WHITE0BIT))
    setnilvalue(&g.nilvalue) // a complete state
    L := &g.mainth.l
    L.l_G = g
    L.tt = LUA_VTHREAD
    L.marked = luaC_white(g)
    L.twups = L // not in the list of threads with upvalues
    stack, error :: runtime.new_array(StackValue, nslots, allocator)
    if error is_some {
        abort_state("no memory for a test's stack")
    }
    L.stack = stack
    for &slot in L.stack {
        setnilvalue(&slot.val)
    }
    L.stack_last.p = cast[StkId](nslots) - EXTRA_STACK
    L.top.p = 1
    L.tbclist.p = 0
    L.ci = &L.base_ci
    L.base_ci.func.p = 0
    L.base_ci.top.p = 1 + LUA_MINSTACK
    L.base_ci.callstatus = CIST_C
    return L
}

/** A new vector of n Ts from a fake_state's memory, zeroed; ends the program when there's no memory. */
test_vector :: fn[T](L : ptr[mut lua_State], n : usize, T : type) -> mut T[] {
    block := luaM_malloc_(L, n * size_of(T), 0) or_else abort_state("no memory for a test's vector")
    return lua_view[T](block, n)
}

/** A fake_state's short string holding text, made by hand as lstring would: only its tag, length and bytes are set. */
fake_string :: fn(L : ptr[mut lua_State], text : string) -> ptr[mut TString] {
    o := (luaC_newobj(L, LUA_VSHRSTR, size_of(TString)) or_else abort_state("a call raised"))
    ts := gco2ts(o)
    bytes := test_vector(L, text.count, u8)
    for b, i in string_bytes(text) {
        if i < bytes.count {
            bytes[i] = b
        }
    }
    ts.contents = bytes
    ts.shrlen = cast[ls_byte](text.count)
    return ts
}

/** An arena for a test's fake_state, or the test's end when there's no memory. */
test_arena :: fn(t : ptr[mut testing.T]) -> Result[ptr[mut memory.Arena], testing.Stopped] {
    arena := memory.make_arena() or_else {
        testing.require(t, false, "memory for the arena")?
        abort_state("unreachable")
    }
    return .Ok(arena)
}

/** A C closure has the room upstream's sizeCclosure gives, its nupvalues upvalues readable and writable. */
c_closures_have_their_upvalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    testing.expect_eq(t, sizeCclosure(0), header_size(size_of(CClosure), align_of(TValue)), "no upvalues: the header")
    testing.expect_eq(t, sizeCclosure(3) - sizeCclosure(2), size_of(TValue), "one TValue per upvalue")
    for n in i32.[0, 1, MAXUPVAL] {
        c := (luaF_newCclosure(L, n) or_else abort_state("a call raised"))
        testing.expect_eq(t, c.tt, LUA_VCCL, "a C closure's tag")
        testing.expect_eq(t, cast[i32](c.nupvalues), n, "its upvalue count")
        upvalues := cclosure_upvalue(c)
        testing.expect_eq(t, upvalues.count, cast[usize](n), "a view of that many upvalues")
        for &uv, i in upvalues {
            setivalue(uv, cast[lua_Integer](i) * 10)
        }
        for &uv, i in cclosure_upvalue(c) {
            testing.expect_eq(t, ivalue(uv), cast[lua_Integer](i) * 10, "each upvalue keeps what was written")
        }
        testing.expect(t, G(L).allgc == obj2gco(c), "the new object heads allgc")
    }
    return .Ok
}

/** A new Lua closure has no prototype and nupvals null upvalues, 0 and MAXUPVAL included. */
lua_closures_start_empty #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    testing.expect_eq(
        t,
        sizeLclosure(2) - sizeLclosure(1),
        size_of(Optional[ptr[mut UpVal]]),
        "one pointer per upvalue"
    )
    for n in i32.[0, 1, 2, MAXUPVAL] {
        cl := (luaF_newLclosure(L, n) or_else abort_state("a call raised"))
        testing.expect_eq(t, cl.tt, LUA_VLCL, "a Lua closure's tag")
        testing.expect(t, cl.p is_none, "no prototype")
        testing.expect_eq(t, lclosure_upvals(cl).count, cast[usize](n), "nupvals upvalues")
        for uv in lclosure_upvals(cl) {
            testing.expect(t, uv is_none, "each null")
        }
    }
    return .Ok
}

/** luaF_initupvals gives each upvalue a closed upvalue of its own, holding nil. */
initupvals_closes_new_upvalues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    cl := (luaF_newLclosure(L, 3) or_else abort_state("a call raised"))
    testing.require(t, luaF_initupvals(L, cl) is_ok, "initupvals")?
    upvals := lclosure_upvals(cl)
    for uv, i in upvals {
        up := uv or_else abort_state("initupvals left an upvalue null")
        testing.expect_eq(t, up.tt, LUA_VUPVAL, "an upvalue's tag")
        testing.expect(t, !upisopen(up), "closed: its value is its own")
        testing.expect(t, ttisstrictnil(&up.u.value), "holding nil")
        for other, j in upvals {
            if j != i {
                testing.expect(t, bit_cast[rawptr](other) != cast[rawptr](up), "not shared with another")
            }
        }
    }
    testing.expect(t, L.openupval is_none, "closed upvalues aren't in the open list")
    return .Ok
}

/**
 * luaF_findupval makes one open upvalue per stack level, reads the slot's value through it, gives the same one when
 * asked again, keeps the list ordered by level from the highest, and puts the thread in the twups list once.
 */
findupval_keeps_one_per_level_in_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    for i in 1..<10 {
        setivalue(s2v(L, cast[StkId](i)), cast[lua_Integer](i) * 100)
    }
    L.top.p = 10
    testing.expect(t, !isintwups(L), "a thread starts out of twups")
    up3 := (luaF_findupval(L, 3) or_else abort_state("a call raised"))
    testing.expect(t, isintwups(L), "an open upvalue puts it in")
    testing.expect(t, G(L).twups == L, "at twups' head")
    up7 := (luaF_findupval(L, 7) or_else abort_state("a call raised"))
    up1 := (luaF_findupval(L, 1) or_else abort_state("a call raised"))
    up5 := (luaF_findupval(L, 5) or_else abort_state("a call raised"))
    testing.expect(t, (luaF_findupval(L, 5) or_else abort_state("a call raised")) == up5, "level 5 again: the same one")
    testing.expect(t, (luaF_findupval(L, 1) or_else abort_state("a call raised")) == up1, "level 1 again: the same one")
    testing.expect(t, bit_cast[rawptr](G(L).twups) == cast[rawptr](L), "and the thread is in twups once")
    testing.expect(t, L.twups is_none, "with nothing after it")
    // the list: 7, 5, 3, 1
    expected := i32.[7, 5, 3, 1]
    pp : ptr[mut Optional[ptr[mut UpVal]]] = &L.openupval
    n : usize = 0
    loop {
        up := pp^ or_break
        testing.require(t, n < expected.count, "no more than four open upvalues")?
        testing.expect(t, upisopen(up), "open")
        testing.expect_eq(t, uplevel(up), cast[StkId](expected[n]), "ordered by level, highest first")
        testing.expect(t, up.u.open.previous == pp, "each one's previous is where it's linked from")
        testing.expect_eq(
            t,
            ivalue(bit_cast[ptr[mut TValue]](up.v.p)),
            cast[lua_Integer](expected[n]) * 100,
            "reading the stack slot's value"
        )
        pp = &up.u.open.next
        n += 1
    }
    testing.expect_eq(t, n, cast[usize](4), "four open upvalues")
    // writing through an open upvalue writes the stack slot
    setivalue(bit_cast[ptr[mut TValue]](up3.v.p), 33)
    testing.expect_eq(t, ivalue(s2v(L, 3)), cast[lua_Integer](33), "an open upvalue is the stack slot")
    testing.expect(t, uplevel(up7) == 7, "up7 at 7")
    return .Ok
}

/**
 * luaF_closeupval closes the open upvalues at the level and above only: each copies the slot's value into itself and
 * no longer sees the slot; the rest stay open and linked.
 */
closeupval_closes_from_the_level_up #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    for i in 1..<10 {
        setivalue(s2v(L, cast[StkId](i)), cast[lua_Integer](i))
    }
    L.top.p = 10
    up2 := (luaF_findupval(L, 2) or_else abort_state("a call raised"))
    up4 := (luaF_findupval(L, 4) or_else abort_state("a call raised"))
    up6 := (luaF_findupval(L, 6) or_else abort_state("a call raised"))
    luaF_closeupval(L, 4)
    testing.expect(t, !upisopen(up6) && !upisopen(up4), "4 and 6 closed")
    testing.expect(t, upisopen(up2), "2 still open")
    testing.expect(t, L.openupval == up2, "2 heads the open list")
    testing.expect(t, up2.u.open.previous == &L.openupval, "linked from L.openupval")
    testing.expect(t, up2.u.open.next is_none, "alone")
    setivalue(s2v(L, 4), 400)
    setivalue(s2v(L, 6), 600)
    setivalue(s2v(L, 2), 200)
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up4.v.p)), cast[lua_Integer](4), "4 kept its value")
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up6.v.p)), cast[lua_Integer](6), "6 kept its value")
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up2.v.p)), cast[lua_Integer](200), "2 sees the slot")
    // closing above every open upvalue changes nothing
    luaF_closeupval(L, 3)
    testing.expect(t, upisopen(up2), "a level above 2 leaves it open")
    // luaF_close with no to-be-closed variables closes the upvalues and gives the level back
    level := (luaF_close(L, 1, LUA_OK, 0) or_else abort_state("a call raised"))
    testing.expect_eq(t, level, cast[StkId](1), "the level, restored")
    testing.expect(t, !upisopen(up2), "2 closed")
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up2.v.p)), cast[lua_Integer](200), "with the slot's value")
    testing.expect(t, L.openupval is_none, "no open upvalues left")
    return .Ok
}

/** luaF_unlinkupval takes an upvalue out of the middle, the head or the tail of the open list, relinking the rest. */
unlinkupval_relinks_the_list #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    L.top.p = 10
    up1 := (luaF_findupval(L, 1) or_else abort_state("a call raised"))
    up2 := (luaF_findupval(L, 2) or_else abort_state("a call raised"))
    up3 := (luaF_findupval(L, 3) or_else abort_state("a call raised"))
    luaF_unlinkupval(up2) // the middle
    testing.expect(t, up3.u.open.next == up1, "3 now leads to 1")
    testing.expect(t, up1.u.open.previous == &up3.u.open.next, "1 is linked from 3")
    luaF_unlinkupval(up3) // the head
    testing.expect(t, L.openupval == up1, "1 heads the list")
    testing.expect(t, up1.u.open.previous == &L.openupval, "linked from L.openupval")
    luaF_unlinkupval(up1) // the last
    testing.expect(t, L.openupval is_none, "empty")
    return .Ok
}

/** A new prototype is empty; luaF_protosize counts its arrays, not code and line information when it's fixed. */
protos_start_empty_and_count_their_arrays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    f := (luaF_newproto(L) or_else abort_state("a call raised"))
    testing.expect_eq(t, f.tt, LUA_VPROTO, "a prototype's tag")
    testing.expect(t, f.k.count == 0 && f.code.count == 0 && f.p.count == 0 && f.locvars.count == 0, "no arrays")
    testing.expect(t, f.sizek == 0 && f.sizecode == 0 && f.sizep == 0 && f.sizelocvars == 0, "sizes 0")
    testing.expect(t, f.source is_none, "no source")
    testing.expect_eq(t, luaF_protosize(f), size_of(Proto), "an empty prototype is its struct")
    f.code = test_vector(L, 10, Instruction)
    f.sizecode = 10
    f.k = test_vector(L, 3, TValue)
    f.sizek = 3
    f.lineinfo = test_vector(L, 10, ls_byte)
    f.sizelineinfo = 10
    whole := size_of(Proto) + 10 * size_of(Instruction) + 3 * size_of(TValue) + 10 * size_of(ls_byte)
    testing.expect_eq(t, luaF_protosize(f), whole, "the struct, its code, constants and line information")
    f.flag |= PF_FIXED
    testing.expect_eq(t, luaF_protosize(f), size_of(Proto) + 3 * size_of(TValue), "fixed: code and lines not its")
    f.flag &= ~cast[lu_byte](PF_FIXED)
    before := G(L).GCdebt
    luaF_freeproto(L, f)
    testing.expect_eq(t, G(L).GCdebt - before, cast[l_mem](whole), "freeing gives back what protosize counts")
    return .Ok
}

/** luaF_getlocalname counts the locals active at pc, in order, from 1; null past them, and for 0. */
getlocalname_counts_active_locals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    f := (luaF_newproto(L) or_else abort_state("a call raised"))
    f.locvars = test_vector(L, 3, LocVar)
    f.sizelocvars = 3
    // a: [0, 10), b: [2, 5), c: [6, 10), as the parser orders them, by startpc
    names := string.["a", "b", "c"]
    starts := i32.[0, 2, 6]
    ends := i32.[10, 5, 10]
    for &lv, i in f.locvars {
        if i < 3 {
            lv.varname = fake_string(L, names[i])
            lv.startpc = starts[i]
            lv.endpc = ends[i]
        }
    }
    testing.expect_eq(t, luaF_getlocalname(f, 1, 3) or_else "-", "a", "at 3, the first is a")
    testing.expect_eq(t, luaF_getlocalname(f, 2, 3) or_else "-", "b", "the second b")
    testing.expect(t, luaF_getlocalname(f, 3, 3) is_none, "no third")
    testing.expect_eq(t, luaF_getlocalname(f, 2, 7) or_else "-", "c", "at 7, b has ended: the second is c")
    testing.expect_eq(t, luaF_getlocalname(f, 1, 1) or_else "-", "a", "at 1, a")
    testing.expect(t, luaF_getlocalname(f, 2, 1) is_none, "b hasn't started")
    testing.expect(t, luaF_getlocalname(f, 1, 10) is_none, "endpc is past the variable's end")
    testing.expect(t, luaF_getlocalname(f, 0, 3) is_none, "there's no 0th")
    return .Ok
}

/** luaF_newtbcupval leaves false and nil off the to-be-closed list, needing no __close. */
newtbcupval_skips_false_and_nil #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    setbfvalue(s2v(L, 3))
    testing.require(t, luaF_newtbcupval(L, 3) is_ok, "false needs no closing")?
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "the list is still empty")
    setnilvalue(s2v(L, 4))
    testing.require(t, luaF_newtbcupval(L, 4) is_ok, "nil needs no closing")?
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "the list is still empty")
    return .Ok
}

/**
 * poptbclist takes the top variable off the list with the dummy nodes under it: a list as luaF_newtbcupval links one,
 * a variable at 2 and another MAXDELTA + 3 above it, which needs a dummy node at 2 + MAXDELTA.
 */
poptbclist_skips_dummy_nodes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    far := 2 + MAXDELTA + 3
    L := fake_state(arena, cast[usize](far) + 16)
    s2tbc(L, 2).delta = 2 // the first variable, 2 above the list's base
    s2tbc(L, 2 + MAXDELTA).delta = 0 // a dummy node
    s2tbc(L, far).delta = 3 // the second, 3 above the dummy
    L.tbclist.p = far
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](2), "past the dummy, to the first variable")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "and then to the base")
    return .Ok
}

/**
 * A fake_state's table whose metatable has __close set to true, a value luaF_newtbcupval accepts: G(L).tmname gets a
 * fake "__close" for the lookup, which needs no string table since luaT_gettmbyobj compares short strings by address.
 */
fake_closable_table :: fn(L : ptr[mut lua_State]) -> ptr[mut Table] {
    // what's made here is anchored nowhere until the caller anchors it: no collection meanwhile (LUA_HARDMEMTESTS')
    oldstp := G(L).gcstp
    G(L).gcstp |= GCSTPGC
    defer G(L).gcstp = oldstp
    closename := fake_string(L, "__close")
    G(L).tmname[cast[usize](TMS.TM_CLOSE)] = closename
    mt := luaH_new(L) or_else abort_state("no memory")
    key : TValue
    value : TValue
    setsvalue(L, &key, closename)
    setbtvalue(&value)
    if luaH_set(L, mt, &key, &value) is_error {
        abort_state("no memory")
    }
    tbl := luaH_new(L) or_else abort_state("no memory")
    tbl.metatable = mt
    return tbl
}

/**
 * luaF_newtbcupval bridges a gap over MAXDELTA with dummy nodes (delta 0) every MAXDELTA slots above the list's head,
 * the last delta being the rest; poptbclist skips them. As upstream's C works it out for a variable at 1 and another
 * 2 * MAXDELTA + 9 above it: dummies at 1 + MAXDELTA and 1 + 2 * MAXDELTA, then a delta of 9. A delta lives beside
 * its slot's value, so a dummy node's value is kept.
 */
newtbcupval_bridges_long_gaps_with_dummy_nodes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    far := 1 + 2 * MAXDELTA + 9
    L := fake_state(arena, cast[usize](far) + 32)
    tbl := fake_closable_table(L)
    sethvalue2s(L, 1, tbl)
    sethvalue2s(L, far, tbl)
    setivalue(s2v(L, 1 + MAXDELTA), 77) // a value where the first dummy node goes
    L.top.p = far + 1
    testing.require(t, luaF_newtbcupval(L, 1) is_ok, "a closable table at 1")?
    testing.expect_eq(t, s2tbc(L, 1).delta, cast[u16](1), "1 above the base")
    testing.require(t, luaF_newtbcupval(L, far) is_ok, "another 2 * MAXDELTA + 9 above it")?
    testing.expect_eq(t, L.tbclist.p, far, "heads the list")
    testing.expect_eq(t, s2tbc(L, 1 + MAXDELTA).delta, cast[u16](0), "a dummy node MAXDELTA above the first")
    testing.expect_eq(t, s2tbc(L, 1 + 2 * MAXDELTA).delta, cast[u16](0), "and another MAXDELTA above that")
    testing.expect_eq(t, s2tbc(L, far).delta, cast[u16](9), "the rest of the distance")
    testing.expect_eq(t, ivalue(s2v(L, 1 + MAXDELTA)), cast[lua_Integer](77), "a dummy node's value is kept")
    testing.expect(t, ttisnil(s2v(L, 1 + 2 * MAXDELTA)), "and nil stays nil")
    testing.expect(t, ttistable(s2v(L, far)), "the variable's value too")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](1), "popped past both dummies, to the first")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "and to the base")
    return .Ok
}

/**
 * The gap's edges: a variable exactly MAXDELTA above the list's head needs no dummy node (its delta is MAXDELTA, the
 * most a delta holds); MAXDELTA + 1 above needs one, MAXDELTA above the head, and a delta of 1.
 */
newtbcupval_dummy_nodes_at_the_edges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, cast[usize](MAXDELTA) + 32)
    tbl := fake_closable_table(L)
    sethvalue2s(L, MAXDELTA, tbl)
    L.top.p = MAXDELTA + 2
    testing.require(t, luaF_newtbcupval(L, MAXDELTA) is_ok, "a variable MAXDELTA above the base")?
    testing.expect_eq(t, s2tbc(L, MAXDELTA).delta, cast[u16](MAXDELTA), "delta MAXDELTA, no dummy")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "popped to the base")
    setnilvalue(s2v(L, MAXDELTA))
    s2tbc(L, MAXDELTA).delta = 7 // stale, as a slot's delta may be
    sethvalue2s(L, MAXDELTA + 1, tbl)
    testing.require(t, luaF_newtbcupval(L, MAXDELTA + 1) is_ok, "a variable MAXDELTA + 1 above the base")?
    testing.expect_eq(t, s2tbc(L, MAXDELTA).delta, cast[u16](0), "a dummy node at MAXDELTA")
    testing.expect_eq(t, s2tbc(L, MAXDELTA + 1).delta, cast[u16](1), "1 above the dummy")
    poptbclist(L)
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "popped past the dummy to the base")
    return .Ok
}

/**
 * luaF_close with to-be-closed variables all below level closes the upvalues from level up and nothing else: no
 * __close is called (a fake_state has no calls), the list is left as it was, and level comes back.
 */
close_leaves_variables_below_the_level #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena := test_arena(t)?
    defer memory.free_arena(arena)
    L := fake_state(arena, 64)
    tbl := fake_closable_table(L)
    sethvalue2s(L, 2, tbl)
    sethvalue2s(L, 4, tbl)
    for i in 5..<10 {
        setivalue(s2v(L, cast[StkId](i)), cast[lua_Integer](i))
    }
    L.top.p = 10
    testing.require(t, luaF_newtbcupval(L, 2) is_ok, "a variable at 2")?
    testing.require(t, luaF_newtbcupval(L, 4) is_ok, "and at 4")?
    up3 := (luaF_findupval(L, 3) or_else abort_state("a call raised"))
    up6 := (luaF_findupval(L, 6) or_else abort_state("a call raised"))
    level := (luaF_close(L, 5, LUA_OK, 0) or_else abort_state("a call raised"))
    testing.expect_eq(t, level, cast[StkId](5), "the level back")
    testing.expect(t, !upisopen(up6), "the upvalue above it closed")
    testing.expect_eq(t, ivalue(bit_cast[ptr[mut TValue]](up6.v.p)), cast[lua_Integer](6), "with its value")
    testing.expect(t, upisopen(up3), "the one below it still open")
    testing.expect_eq(t, L.tbclist.p, cast[StkId](4), "the list as it was")
    testing.expect_eq(t, s2tbc(L, 4).delta, cast[u16](2), "its links too")
    testing.expect_eq(t, L.top.p, cast[StkId](10), "top untouched")
    // with CLOSEKTOP, and a level with no upvalue at or above it: nothing at all
    level = (luaF_close(L, 5, CLOSEKTOP, 0) or_else abort_state("a call raised"))
    testing.expect_eq(t, level, cast[StkId](5), "the level back")
    testing.expect_eq(t, L.tbclist.p, cast[StkId](4), "the list as it was")
    testing.expect(t, upisopen(up3), "3 still open")
    return .Ok
}

/** UpVal is 48 bytes, upstream's 40 and u.open.level (types.hsc): the collector counts this size per upvalue. */
upval_size_is_upstreams_and_a_level #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, size_of(UpVal), cast[usize](48), "48 bytes")
    return .Ok
}
