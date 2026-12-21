package lua

import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"

/*
 * ltests.hsc's heap checker, debug allocator and T library. Its code compiles in every build, so these run in the
 * default one: a state made with debug_newstate runs on the debug allocator there too, and T opens on it. Only the
 * lock checks, the limits and luaL_newstate's choice of allocator need the test build (--setting=lua_tests=on).
 */

/** A state on the debug allocator with the standard libraries and T open, as tools/lua makes one in the test build. */
t_state :: fn() -> ptr[mut lua_State]? {
    L := debug_newstate(context.allocator, TEST_SEED) or_return null
    test_done(luaL_openlibs(L))
    test_done(luaL_requiref(L, "T", luaB_opentests, 1))
    test_done(lua_pop(L, 1))
    return L
}

/**
 * Runs chunk on L, expecting no error; a failure names the error message, or says the error object isn't a string (an
 * assert's number message, say).
 */
expect_chunk_ok :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], chunk #escaping : string, why : string) {
    status := run_chunk(L, chunk, 0)
    if status != LUA_OK {
        message := top_string(L)
        if message == "" {
            message = "(an error object that isn't a nonempty string)"
        }
        testing.expect_eq(t, message, "", why)
        test_done(lua_pop(L, 1))
    }
}

/** Lua code making garbage of every kind: tables, strings, closures, coroutines, userdata-free cycles. */
CHURN_CHUNK : string :
    \\local keep = {}
    \\for i = 1, 400 do
    \\  local t = {i, tostring(i), {}, k = 'v' .. i}
    \\  t.self = t
    \\  local f = function() return t, i end
    \\  local co = coroutine.wrap(function(a) coroutine.yield(a .. 'x') return f end)
    \\  co('c' .. i)
    \\  if i % 7 == 0 then keep[#keep + 1] = {t, f, co} end
    \\  if i % 50 == 0 then keep = {keep[#keep]} end
    \\end
    \\setmetatable(keep, {__mode = 'k'})
    \\KEEP = keep

/* The checker finds nothing wrong with a live heap, at every step of incremental and generational collections. */
checker_passes_on_a_live_heap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "a new state")
    for round in 0..<3 {
        expect_chunk_ok(t, L, CHURN_CHUNK, "the churn runs")
        for i in 0..<40 {
            _ = test_ok(lua_gc(L, LUA_GCSTEP, 0))
            testing.expect_eq(t, lua_checkmemory_failures(L), 0, "after each incremental step")
        }
    }
    _ = test_ok(lua_gc(L, LUA_GCGEN))
    for round in 0..<3 {
        expect_chunk_ok(t, L, CHURN_CHUNK, "the churn runs, generational")
        for i in 0..<10 {
            _ = test_ok(lua_gc(L, LUA_GCSTEP, 0))
            testing.expect_eq(t, lua_checkmemory_failures(L), 0, "after each generational step")
        }
    }
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "after a full collection")
    expect_chunk_ok(t, L, "T.checkmemory()", "T.checkmemory passes too")
    return .Ok
}

/*
 * A black object pointing to a white one, the incremental invariant broken: a table blackened by hand in the
 * propagation phase gets a new (white) string with no barrier. The checker counts that; the barrier the core would
 * have run makes the heap sound again.
 */
checker_fails_on_a_black_object_pointing_to_a_white_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    _ = test_ok(lua_gc(L, LUA_GCSTOP)) // no collection but the ones made here
    test_done(lua_createtable(L, 0, 0)) // kept on the stack
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT)) // everything white, the collector paused
    test_done(luaC_runtilstate(L, GCSpropagate, 0)) // a new cycle: the roots marked, the table still white
    h := hvalue(s2v(L, L.top.p - 1))
    testing.expect(t, iswhite(obj2gco(h)), "the table isn't reached yet")
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "the heap is sound in the propagation phase")
    set2black(obj2gco(h)) // as if traversed
    v : TValue
    setsvalue(L, &v, test_ok(luaS_new(L, "a white string made after the table was blackened")))
    test_done(luaH_setint(L, h, 1, &v)) // no barrier
    testing.expect(t, iswhite(gcvalue(&v)), "the new string is white")
    testing.expect(t, lua_checkmemory_failures(L) > 0, "a black table pointing to a white string fails the checker")
    luaC_barrierback(L, obj2gco(h), &v) // what lua_rawseti does after the store
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "the barrier makes the table gray again")
    return .Ok
}

/*
 * The generational invariants: a really old (black) object points to no young one, and old1 and touched2 objects to
 * no new one, though to survivals; threads and the like stay out of it, being gray. testobjref1 checks each pair.
 */
checker_keeps_the_generational_invariants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    _ = test_ok(lua_gc(L, LUA_GCGEN))
    _ = test_ok(lua_gc(L, LUA_GCSTOP)) // no collection but the ones made here
    g := G(L)
    testing.require_eq(t, g.gckind, KGC_GENMINOR, "the generational mode")?
    f := obj2gco(test_ok(luaH_new(L))) // unanchored: nothing collects while it's stopped
    o := obj2gco(test_ok(luaH_new(L)))
    set2black(f)
    for age in i32.[G_NEW, G_SURVIVAL] {
        setage(f, G_OLD)
        setage(o, age)
        testing.expect(t, !testobjref1(g, f, o), "an old black object can't point to a young one")
    }
    for age in i32.[G_OLD0, G_OLD1, G_OLD, G_TOUCHED1, G_TOUCHED2] {
        setage(o, age)
        testing.expect(t, testobjref1(g, f, o), "an old object may point to an old one")
    }
    for fage in i32.[G_OLD1, G_TOUCHED2] {
        setage(f, fage)
        setage(o, G_NEW)
        testing.expect(t, !testobjref1(g, f, o), "old1 and touched2 can't point to a new object")
        setage(o, G_SURVIVAL)
        testing.expect(t, testobjref1(g, f, o), "but can to a survival")
    }
    for fage in i32.[G_NEW, G_SURVIVAL, G_OLD0, G_TOUCHED1] {
        setage(f, fage)
        setage(o, G_NEW)
        testing.expect(t, testobjref1(g, f, o), "young, old0 and touched1 objects may point to new ones")
    }
    // gray, as a thread or open upvalue is: no invariant on what it points to
    set2gray(f)
    setage(f, G_OLD)
    testing.expect(t, testobjref1(g, f, o), "an old gray object may point to a new one")
    return .Ok
}

/*
 * The old -> new invariant through the whole checker: a table aged old and blackened by hand gets a new string with
 * no barrier; the barrier back makes it touched1 and gray, in grayagain, which is sound again.
 */
checker_fails_on_an_old_object_pointing_to_a_new_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    _ = test_ok(lua_gc(L, LUA_GCGEN))
    _ = test_ok(lua_gc(L, LUA_GCSTOP))
    testing.require_eq(t, G(L).gckind, KGC_GENMINOR, "the generational mode")?
    h := test_ok(luaH_new(L))
    hgc := obj2gco(h)
    testing.expect_eq(t, getage(hgc), G_NEW, "a new table")
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "the heap is sound between minor collections")
    set2black(hgc)
    setage(hgc, G_OLD)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "an old black table pointing to nothing is sound")
    v : TValue
    setsvalue(L, &v, test_ok(luaS_new(L, "a new string for an old table")))
    test_done(luaH_setint(L, h, 1, &v)) // no barrier
    testing.expect_eq(t, getage(gcvalue(&v)), G_NEW, "the string is new")
    testing.expect_eq(t, lua_checkmemory_failures(L), 1, "old -> new fails the checker once")
    luaC_barrierback(L, hgc, &v)
    testing.expect_eq(t, getage(hgc), G_TOUCHED1, "the barrier touches the table")
    testing.expect(t, isgray(hgc), "and grays it")
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "a touched table may point to a new string")
    /*
     * touched2 -> new: what the touched table becomes after the next minor collection (black, still in grayagain),
     * the first string having survived it
     */
    setage(gcvalue(&v), G_SURVIVAL)
    setage(hgc, G_TOUCHED2)
    set2black(hgc)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "touched2 -> survival is sound")
    v2 : TValue
    setsvalue(L, &v2, test_ok(luaS_new(L, "another new string")))
    test_done(luaH_setint(L, h, 2, &v2)) // no barrier
    testing.expect_eq(t, lua_checkmemory_failures(L), 1, "touched2 -> new fails the checker once")
    setage(gcvalue(&v2), G_SURVIVAL)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "sound again once it's a survival")
    return .Ok
}

/*
 * The gray lists: in the propagation phase every gray object must be on one. A table grayed by hand and linked to
 * none fails twice: its TESTBIT isn't set, and the lists hold one object fewer than should be there.
 */
checker_fails_on_a_gray_object_missing_from_the_gray_lists #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    _ = test_ok(lua_gc(L, LUA_GCSTOP))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    test_done(luaC_runtilstate(L, GCSpropagate, 0))
    o := obj2gco(test_ok(luaH_new(L))) // new, white, and unanchored
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "the heap is sound")
    set2gray(o)
    testing.expect_eq(t, lua_checkmemory_failures(L), 2, "a gray table on no gray list fails the checker")
    makewhite(G(L), o)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "white again, it's sound")
    return .Ok
}

/* A dead object (the other white) is only allowed in allgc while it's swept; in the propagation phase it fails. */
checker_fails_on_a_dead_object_outside_a_sweep #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    _ = test_ok(lua_gc(L, LUA_GCSTOP))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    test_done(luaC_runtilstate(L, GCSpropagate, 0))
    g := G(L)
    o := obj2gco(test_ok(luaH_new(L))) // unanchored, so nothing refers to it
    testing.expect(t, !issweepphase(g), "not a sweep phase")
    changewhite(o) // the other white: dead
    testing.expect(t, isdead(g, o), "the table reads as dead")
    testing.expect_eq(t, lua_checkmemory_failures(L), 1, "a dead object outside a sweep fails the checker once")
    changewhite(o)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "alive again, it's sound")
    return .Ok
}

/* fixedgc holds the strings the state never collects (the reserved words, the metamethods' names): gray and old. */
checker_checks_the_fixed_objects #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    _ = test_ok(lua_gc(L, LUA_GCSTOP))
    o := testing.require_some(t, G(L).fixedgc, "fixed objects")?
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "the fixed objects are sound")
    setage(o, G_NEW)
    testing.expect_eq(t, lua_checkmemory_failures(L), 1, "a fixed string that isn't old fails the checker")
    setage(o, G_OLD)
    set2black(o)
    testing.expect_eq(t, lua_checkmemory_failures(L), 1, "nor one that isn't gray")
    set2gray(o)
    testing.expect_eq(t, lua_checkmemory_failures(L), 0, "gray and old again, it's sound")
    return .Ok
}

/* Every block a state on the debug allocator takes is counted, by type, and given back when it closes. */
debug_allocator_counts_blocks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    mc := getmemcontrol(L)
    testing.expect(t, mc.numblocks > 0 && mc.total > 0, "the open state's blocks")
    testing.expect(t, mc.maxmem >= mc.total, "the most ever in use")
    testing.expect(t, mc.objcount[LUA_TTABLE] > 0, "tables counted by type")
    testing.expect(t, mc.objcount[LUA_TSTRING] > 0, "strings")
    testing.expect_eq(t, mc.objcount[LUA_TTHREAD], cast[u64](1), "the main thread, through lua_newstate's type")
    blocks := mc.numblocks
    tables := mc.objcount[LUA_TTABLE]
    test_done(lua_createtable(L, 4, 4))
    testing.expect(t, mc.numblocks > blocks, "a table's blocks")
    testing.expect_eq(t, mc.objcount[LUA_TTABLE], tables + 1, "one more table")
    test_done(lua_pop(L, 1))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    testing.expect_eq(t, mc.objcount[LUA_TTABLE], tables, "the table collected")
    return .Ok
}

/*
 * A Memcontrol with no state, held (nstates 1) so releasememcontrol checks and frees it, its checks counted in
 * report.
 */
held_memcontrol :: fn(inner : runtime.Allocator, report #escaping : ptr[mut DebugReport]) -> ptr[mut Memcontrol] {
    mc := newmemcontrol(inner) or_else abort_state("no memory for a Memcontrol")
    mc.nstates = 1
    mc.report = report
    return mc
}

/* A write past a block's end, into the marks after it, is caught when the block is freed (freeblock). */
debug_allocator_checks_the_marks_after_a_block #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    mc := held_memcontrol(context.allocator, report)
    ud := cast[rawptr](mc)
    good := debug_realloc(ud, null, 0, 10)
    bad := debug_realloc(ud, null, 0, 10)
    testing.require(t, good != null && bad != null, "two blocks")?
    view_of(cast[ptr[mut u8]](good), 10)[9] = 0xFF // the last byte, inside the block
    cast[ptr[mut u8]](bad + 10)^ = 0 // one past the end
    _ = debug_realloc(ud, good, 10, 0)
    testing.expect_eq(t, report.badmarks, 0, "a write inside the block leaves the marks")
    _ = debug_realloc(ud, bad, 10, 0)
    testing.expect_eq(t, report.badmarks, 1, "a write past the end breaks one")
    releasememcontrol(mc)
    testing.expect(t, report.finalchecked && report.leakedblocks == 0, "and every block was freed")
    return .Ok
}

/** An allocator that sees each block freed through it, counting those every byte of which is 0xAB. */
FreeWatch :: struct {
    inner : runtime.Allocator,
    /** Blocks freed. */
    freed : int,
    /** Of them, those filled with 0xAB (-MARK), as freeblock erases a block. */
    filled : int,
}

/** FreeWatch's allocator function: watches a free, then passes the request on. */
freewatch_fn :: fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    w := cast[ptr[mut FreeWatch]](allocator_data)
    if size == 0 && old_memory != null {
        bytes := view_of(cast[ptr[mut u8]](old_memory), old_size)
        filled := true
        for i in 0..<bytes.count {
            filled = filled && bytes[i] == 0xAB
        }
        w.freed += 1
        if filled {
            w.filled += 1
        }
    }
    return w.inner.function(w.inner.data, size, alignment, old_memory, old_size, location)
}

/* A freed block, header and marks too, is filled with 0xAB before it goes back (fillmem), and so is a moved one. */
debug_allocator_fills_a_freed_block #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    watch := runtime.new(FreeWatch)
    defer runtime.free(watch)
    watch.inner = context.allocator
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    mc := held_memcontrol(runtime.Allocator.{function = freewatch_fn, data = cast[rawptr](watch)}, report)
    ud := cast[rawptr](mc)
    p := debug_realloc(ud, null, 0, 32)
    testing.require(t, p != null, "a block")?
    bytes := view_of(cast[ptr[mut u8]](p), 32)
    for i in 0..<bytes.count {
        bytes[i] = cast[u8](i)
    }
    q := debug_realloc(ud, p, 32, 48) // always moves
    testing.require(t, q != null && q != p, "a resized block, moved")?
    testing.expect_eq(t, watch.freed, 1, "the old copy freed")
    testing.expect_eq(t, watch.filled, 1, "filled with 0xAB")
    testing.expect_eq(t, view_of(cast[ptr[mut u8]](q), 48)[31], cast[u8](31), "the contents moved")
    testing.expect_eq(t, view_of(cast[ptr[mut u8]](q), 48)[47], cast[u8](0), "the new part zeroed")
    _ = debug_realloc(ud, q, 48, 0)
    testing.expect_eq(t, watch.freed, 2, "the block freed")
    testing.expect_eq(t, watch.filled, 2, "filled with 0xAB")
    releasememcontrol(mc)
    testing.expect_eq(t, watch.freed, 3, "the Memcontrol freed last")
    testing.expect(t, report.finalchecked && report.leakedblocks == 0, "no block left")
    return .Ok
}

/* failnext fails the next allocation, and only it; a free in between leaves it set. */
debug_allocator_failnext_fails_one_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    mc := held_memcontrol(context.allocator, report)
    ud := cast[rawptr](mc)
    p := debug_realloc(ud, null, 0, 8)
    testing.require(t, p != null, "a block")?
    mc.failnext = 1
    _ = debug_realloc(ud, p, 8, 0) // a free isn't an allocation
    testing.expect_eq(t, mc.failnext, 1, "a free doesn't take the failure")
    testing.expect(t, debug_realloc(ud, null, 0, 8) == null, "the next allocation fails")
    testing.expect_eq(t, mc.failnext, 0, "and clears it")
    q := debug_realloc(ud, null, 0, 8)
    testing.expect(t, q != null, "the one after succeeds")
    r := debug_realloc(ud, q, 8, 16)
    testing.expect(t, r != null, "as does a resize")
    _ = debug_realloc(ud, r, 16, 0)
    releasememcontrol(mc)
    testing.expect(t, report.finalchecked && report.leakedblocks == 0, "no block left")
    return .Ok
}

/* countlimit counts allocations that change a size: a resize to the same size neither counts nor fails. */
debug_allocator_countlimit_ignores_same_size_reallocations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    mc := held_memcontrol(context.allocator, report)
    ud := cast[rawptr](mc)
    p := debug_realloc(ud, null, 0, 16)
    testing.require(t, p != null, "a block")?
    mc.countlimit = 1
    p = debug_realloc(ud, p, 16, 16)
    testing.expect(t, p != null, "a same-size resize succeeds")
    testing.expect_eq(t, mc.countlimit, cast[u64](1), "and isn't counted")
    q := debug_realloc(ud, null, 0, 16)
    testing.expect(t, q != null, "one allocation within the limit")
    testing.expect_eq(t, mc.countlimit, cast[u64](0), "counted")
    testing.expect(t, debug_realloc(ud, null, 0, 16) == null, "the next past the limit fails")
    testing.expect(t, debug_realloc(ud, p, 16, 32) == null, "a growth too")
    p = debug_realloc(ud, p, 16, 16)
    testing.expect(t, p != null, "a same-size resize still succeeds at 0")
    mc.countlimit = MEMCONTROL_NOLIMIT
    _ = debug_realloc(ud, p, 16, 0)
    _ = debug_realloc(ud, q, 16, 0)
    releasememcontrol(mc)
    testing.expect(t, report.finalchecked && report.leakedblocks == 0, "no block left")
    return .Ok
}

/*
 * A block still out when the last state on the debug allocator closes is reported (checkfinalmem, upstream's atexit
 * check), and the Memcontrol freed all the same.
 */
debug_allocator_reports_a_leaked_block #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    failing := testing.require_some(t, memory.make_failing(0), "a FailingAllocator")?
    defer memory.free_failing(failing)
    L := testing.require_some(t, debug_newstate(memory.failing_allocator(failing), TEST_SEED), "a state")?
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    mc := getmemcontrol(L)
    mc.report = report
    leaked := debug_realloc(cast[rawptr](mc), null, LUA_TSTRING, 24) // never given back
    testing.require(t, leaked != null, "a block")?
    lua_close(L)
    testing.expect(t, report.finalchecked, "checkfinalmem ran as the state closed")
    testing.expect_eq(t, report.leakedblocks, cast[u64](1), "one block leaked")
    testing.expect_eq(t, report.leakedbytes, cast[u64](24), "of 24 bytes")
    testing.expect_eq(t, failing.live, 1, "nothing but the leaked block is left: the Memcontrol was freed")
    inner := memory.failing_allocator(failing)
    inner.function(inner.data, 0, DEBUG_ALIGN, leaked - size_of(memHeader), size_of(memHeader) + 24 + MARKSIZE)
    testing.expect_eq(t, failing.live, 0, "the leaked block given back by hand")
    return .Ok
}

/*
 * States sharing a Memcontrol (T.newstate's) are each counted on it: the check and the free wait for the last to
 * close, whichever it is.
 */
debug_allocator_checks_after_the_last_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    failing := testing.require_some(t, memory.make_failing(0), "a FailingAllocator")?
    defer memory.free_failing(failing)
    L := testing.require_some(t, debug_newstate(memory.failing_allocator(failing), TEST_SEED), "a state")?
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    mc := getmemcontrol(L)
    mc.report = report
    testing.expect_eq(t, mc.nstates, cast[u64](1), "one state on it")
    L1 := testing.require_some(t, lua_newstate(G(L).allocator, 0), "a second state on it")?
    testing.expect_eq(t, mc.nstates, cast[u64](2), "two")
    lua_close(L)
    testing.expect(t, !report.finalchecked, "not checked while a state is open")
    test_done(lua_createtable(L1, 0, 0))
    lua_close(L1)
    testing.expect(t, report.finalchecked, "checked as the last closes")
    testing.expect_eq(t, report.leakedblocks, cast[u64](0), "nothing leaked")
    testing.expect_eq(t, failing.live, 0, "every block, the Memcontrol's too, freed")
    return .Ok
}

/*
 * debug_newstate gives null when any allocation fails, the Memcontrol's own (the first) and lua_newstate's, and frees
 * every block exactly once: a failure inside f_luaopen closes the partial state, which counts its state out while
 * debug_newstate still holds the Memcontrol.
 */
debug_newstate_fails_cleanly_at_each_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counting := testing.require_some(t, memory.make_failing(0), "a FailingAllocator")?
    L := testing.require_some(t, debug_newstate(memory.failing_allocator(counting), TEST_SEED), "a state")?
    growths := strt_doublings(G(L).strt.size)
    total := counting.allocations
    lua_close(L)
    testing.expect_eq(t, counting.live, 0, "a closed state gives every block back")
    memory.free_failing(counting)
    testing.require_gt(t, total, 10, "opening a state takes many allocations")?
    unseen := 0
    for fail_at in 1..=total {
        failing := testing.require_some(t, memory.make_failing(fail_at), "a FailingAllocator")?
        made := debug_newstate(memory.failing_allocator(failing), TEST_SEED)
        match made {
            case Some(Lf) => {
                unseen += 1 // a string table growth, whose failure luaS_resize ignores
                lua_close(Lf)
            }
            case None => {}
        }
        testing.expect(t, failing.failed, "the failing allocation was reached")
        testing.expect_eq(t, failing.live, 0, "every block, the Memcontrol's too, freed once")
        memory.free_failing(failing)
    }
    testing.expect_eq(t, unseen, growths, "no state when an allocation fails, but the string table's growth's")
    return .Ok
}

/* T's memory functions: the counts, a memory limit, an allocation count limit; each failure a memory error. */
t_memory_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    counts : string :
        \\local total, blocks, max = T.totalmem()
        \\assert(total > 0 and blocks > 0 and max >= total)
        \\assert(T.totalmem('table') > 0 and T.totalmem('thread') >= 1)
        \\assert(not pcall(T.totalmem, 'nosuchtype'))
    expect_chunk_ok(t, L, counts, "the counts")
    limit : string :
        \\T.totalmem(T.totalmem() + 2000)
        \\local ok, msg = pcall(function () local t = {} for i = 1, 100000 do t[i] = i end end)
        \\T.totalmem(0)
        \\assert(not ok and msg == 'not enough memory', msg)
        \\local t = {} for i = 1, 1000 do t[i] = i end
    expect_chunk_ok(t, L, limit, "the memory limit, then none")
    count : string :
        \\local f = function (n) return string.rep('x', n) .. n end
        \\T.alloccount(0)
        \\local ok, msg = pcall(f, 100)
        \\T.alloccount()
        \\assert(not ok and msg == 'not enough memory', msg)
        \\assert(f(100) == string.rep('x', 100) .. '100')
    expect_chunk_ok(t, L, count, "the allocation count limit")
    return .Ok
}

/* T.totalmem(0) lifts the memory limit: none at all, not a limit of 0 bytes. */
t_totalmem_0_means_no_limit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    mc := getmemcontrol(L)
    expect_chunk_ok(t, L, "T.totalmem(T.totalmem() + 100000)", "a limit")
    testing.expect(t, mc.memlimit != MEMCONTROL_NOLIMIT && mc.memlimit > mc.total, "set")
    expect_chunk_ok(t, L, "assert(not pcall(string.rep, 'x', 4000000))", "a big string past the limit fails")
    expect_chunk_ok(t, L, "T.totalmem(0)", "no limit")
    testing.expect_eq(t, mc.memlimit, MEMCONTROL_NOLIMIT, "lifted")
    expect_chunk_ok(t, L, "local s = string.rep('x', 4000000) assert(#s == 4000000)", "a big string with no limit")
    return .Ok
}

/*
 * T.externKstr's string uses its argument's own bytes, with the '\0' every string has after them; T.externstr's a
 * copy in a block of the state's allocator, freed with the string. Both equal the interned string of their bytes.
 */
t_external_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    kstr : string :
        \\local long = string.rep('x', 100)
        \\assert(T.externKstr('hello') == 'hello' and #T.externKstr('hello') == 5)
        \\assert(T.externKstr('') == '')
        \\assert(T.externKstr(long) == long)
        \\assert(T.externKstr(12) == '12')
        \\local t = {} t[T.externKstr('key')] = 1 assert(t.key == 1)
    expect_chunk_ok(t, L, kstr, "T.externKstr")
    str : string :
        \\local long = string.rep('y', 100)
        \\assert(T.externstr('abc') == 'abc' and T.externstr('') == '')
        \\assert(T.externstr(long) == long)
        \\local t = {} t[T.externstr('key')] = 2 assert(t.key == 2)
        \\collectgarbage('stop') -- no collection between the counts (under LUA_HARDMEMTESTS, at every check)
        \\local blocks = select(2, T.totalmem())
        \\local s = T.externstr(long)
        \\assert(select(2, T.totalmem()) > blocks)
        \\s = nil collectgarbage() collectgarbage()
        \\assert(select(2, T.totalmem()) <= blocks)
        \\collectgarbage('restart')
    expect_chunk_ok(t, L, str, "T.externstr")
    return .Ok
}

/*
 * The disassembler and the other T queries, read from Lua as the suite reads them: listcode's lines are C's, byte for
 * byte. (The test build's MAXIWTHABS of 3 makes the RETURN0's line absolute there, "(__", as in C's.)
 */
t_queries #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    listing : string :
        \\local code = T.listcode(function (a) return a + 1 end)
        \\assert(code.maxstack == 2 and code.numparams == 1)
        \\assert(#code == 4, #code)
        \\assert(code[1] == '( 0 -    1)    0 - ADDI           1    0  128', code[1])
        \\assert(code[2] == '( 0 -    1)    1 - MMBINI         0  128    6', code[2])
        \\assert(code[3] == '( 0 -    1)    2 - RETURN1        1    2    0', code[3])
        \\assert(code[4] == (ABS3 and '(__' or '( 0') .. ' -    1)    3 - RETURN0        1    1    0', code[4])
        \\local k = T.listk(function () return 'str', 1.5 end)
        \\assert(#k == 2 and k[1] == 'str' and k[2] == 1.5)
        \\local l1, l2 = T.listlocals(function (x) local y = 1 return x + y end, 2)
        \\assert(l1 == 'x' and l2 == 'y', tostring(l1) .. tostring(l2))
    /*
     * pc 3's line is absolute (ltests' "(__") when MAXIWTHABS, the instructions between two such, is 3: the test
     * build's
     */
    lua_pushboolean(L, if MAXIWTHABS <= 3 { 1 } else { 0 })
    test_done(lua_setglobal(L, "ABS3"))
    expect_chunk_ok(t, L, listing, "listcode, listk, listlocals")
    numbers : string :
        \\assert(T.s2d(T.d2s(1.5)) == 1.5)
        \\assert(T.s2d(T.d2s(-0.0)) == 0.0)
        \\local r = T.ref({x = 1})
        \\assert(T.getref(r).x == 1)
        \\T.unref(r)
        \\assert(T.log2(1024) == 10)
        \\assert(T.num2int(3.0) == 3)
    expect_chunk_ok(t, L, numbers, "d2s, s2d, ref, log2, num2int")
    colors : string :
        \\assert(T.gccolor({}) == 'white')
        \\assert(T.gccolor(1) == 'no collectable')
        \\collectgarbage('stop')
        \\local t = {}
        \\collectgarbage()
        \\assert(T.gcstate() == 'pause' and T.gccolor(t) == 'white', T.gcstate())
        \\T.gcstate('sweepallgc')
        \\assert(T.gccolor(string) == 'black', T.gccolor(string))
        \\assert(T.gccolor({}) == 'white')
        \\T.gcstate('propagate')
        \\assert(T.gccolor(t) == 'white' and T.gccolor(coroutine.running()) == 'gray')
        \\collectgarbage('restart')
        \\assert(select('#', T.stacklevel()) == 5 and type(T.stacklevel()) == 'number')
    expect_chunk_ok(t, L, colors, "gccolor, gcstate, stacklevel")
    return .Ok
}

/* A state on the debug allocator gives every block back when it closes: checkfinalmem passes, then it's freed. */
debug_state_closes_clean #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    report := runtime.new(DebugReport)
    defer runtime.free(report)
    getmemcontrol(L).report = report
    expect_chunk_ok(t, L, CHURN_CHUNK, "the churn runs")
    lua_close(L)
    testing.expect(t, report.finalchecked, "checkfinalmem ran")
    testing.expect_eq(t, report.leakedblocks, cast[u64](0), "every block came back")
    testing.expect_eq(t, report.leakedbytes, cast[u64](0), "every byte")
    testing.expect_eq(t, report.badmarks, 0, "no mark broken")
    return .Ok
}

/*
 * debug_newstatelimit: with a limit too small for a state, as tools/lua's MEMLIMIT=100, no state, and every block
 * given back; with one large enough, a state that can't grow past it; with 0, no limit, as debug_newstate.
 */
debug_newstatelimit_sets_the_limit_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    failing := testing.require_some(t, memory.make_failing(0), "a FailingAllocator")?
    testing.expect(
        t,
        debug_newstatelimit(memory.failing_allocator(failing), TEST_SEED, 100) is_none,
        "no state in 100 bytes"
    )
    testing.expect_eq(t, failing.live, 0, "every block, the Memcontrol's too, freed")
    memory.free_failing(failing)
    L := testing.require_some(t, debug_newstatelimit(context.allocator, TEST_SEED, 1_000_000), "a state in 1 MB")?
    test_done(luaL_openlibs(L))
    expect_chunk_ok(t, L, "assert(not pcall(string.rep, 'x', 2000000))", "a string past the limit fails")
    expect_chunk_ok(t, L, "assert(#string.rep('x', 1000) == 1000)", "one within it doesn't")
    lua_close(L)
    unlimited := testing.require_some(t, debug_newstatelimit(context.allocator, TEST_SEED, 0), "a state")?
    lua_close(unlimited)
    return .Ok
}
