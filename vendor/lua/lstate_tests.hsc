package lua

import compiler from "base:compiler"
import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"

/*
 * Tests of lstate.hsc: opening and closing a state, threads, CallInfos and warnings, with upstream's behavior as the
 * expectation. Every state is made through a FailingAllocator, whose live count says whether closing freed every block.
 */

/** The seed the tests' states hash strings with. */
TEST_SEED :: 0x5EED_1234

/** The value of a call that mustn't raise: a raise ends the program, since nothing in these tests may raise. */
test_ok :: fn[V](result #escaping : Result[V, Thrown], location := #caller_location) -> V {
    r := result
    match compiler.take(&r) {
        case Ok(value) => return value
        case Error(thrown) => {
            Thrown_release(thrown)
            abort_state("a test's call raised", location)
        }
    }
}

/** test_ok for a call that gives nothing. */
test_done :: fn(result : Result[void, Thrown], location := #caller_location) {
    r := result
    match compiler.take(&r) {
        case Ok => {}
        case Error(thrown) => {
            Thrown_release(thrown)
            abort_state("a test's call raised", location)
        }
    }
}

/** A state over a counting FailingAllocator (fail_at 0): the allocator, and the state, which may be null. */
CountedState :: struct {
    failing : ptr[mut memory.FailingAllocator],
    L : ptr[mut lua_State]?,
    /** Whether the test is inside the core (open_counted_in_core), which close_counted leaves before closing. */
    in_core : bool,
}

/** A new state over a new FailingAllocator that fails its fail_at'th allocation (0: none). */
open_counted :: fn(fail_at : u64) -> CountedState {
    failing := memory.make_failing(fail_at) or_else abort_state("no memory for a FailingAllocator")
    return CountedState.{failing = failing, L = lua_newstate(memory.failing_allocator(failing), TEST_SEED)}
}

/**
 * open_counted for a test that calls the core's own functions (luaD_call, luaD_pcall...) as the API does: the state,
 * when there is one, is entered (lua_lock), so the test runs where upstream's API would, and a C function the core
 * calls leaves it and comes back, which the test build checks (ltests.hsc). The test calls the API (lua_*) only
 * between lua_unlock and lua_lock; close_counted leaves the core before closing.
 */
open_counted_in_core :: fn(fail_at : u64) -> CountedState {
    counted := open_counted(fail_at)
    if counted.L is_some {
        lua_lock(bit_cast[ptr[mut lua_State]](counted.L))
        counted.in_core = true
    }
    return counted
}

/**
 * Stops L's state's emergency collections and collector steps (gcstopem, and GCSTPGC in gcstp), for a test of what a
 * failed allocation does: lmem's tryagain would otherwise collect and try again, and the FailingAllocator's one
 * failure would be made good. The state still closes as usual.
 */
stop_emergency_gc :: fn(L : ptr[mut lua_State]) {
    g := G(L)
    g.gcstopem = 1
    g.gcstp |= GCSTPGC
}

/**
 * How many times a string table of size buckets has doubled from MINSTRTABSIZE: what lua_newstate grows it by while it
 * makes the state's first strings, 0 but in the test build, whose MINSTRTABSIZE is 2. Each growth's allocation may
 * fail unseen, as luaS_resize keeps the old table when it does.
 */
strt_doublings :: fn(size : i32) -> i32 {
    n : i32 = 0
    s := MINSTRTABSIZE
    loop {
        s *= 2
        n += 1
    }
    while s < size
    return n
}

/** Closes counted's state, if it has one, and checks every block it took was freed; then frees the allocator. */
close_counted :: fn(t : ptr[mut testing.T], counted : CountedState, location := #caller_location) {
    if counted.L is_some {
        if counted.in_core {
            lua_unlock(bit_cast[ptr[mut lua_State]](counted.L))
        }
        lua_close(bit_cast[ptr[mut lua_State]](counted.L))
    }
    testing.expect_eq(t, counted.failing.live, 0, "closing the state frees every block it allocated", location)
    memory.free_failing(counted.failing)
}

opens_and_closes_freeing_every_block #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state with all the memory it wants")?
    g := G(L)
    // lua_newstate's state: complete, the main thread first, everything that's built while building it in place
    testing.expect(t, completestate(g), "nilvalue is nil once the state is built")
    testing.expect(t, L == mainthread(g), "lua_newstate gives the main thread")
    testing.expect_eq(t, g.seed, TEST_SEED, "the seed is taken as given")
    testing.expect_eq(t, g.memlimit, 0, "no memory limit to start with")
    testing.expect_eq(t, g.gcstp, 0, "the collector may run once the state is built")
    testing.expect_eq(t, stacksize(L), BASIC_STACK_SIZE, "the main thread's stack")
    testing.expect_eq(t, L.stack.count, stackslots(BASIC_STACK_SIZE), "the stack's slots, EXTRA_STACK included")
    testing.expect_eq(t, L.top.p, 1, "the top is past the base CallInfo's function slot")
    testing.expect(t, L.ci == &L.base_ci, "the base CallInfo is current")
    testing.expect_eq(t, L.nci, 0, "no CallInfo past the base one")
    testing.expect(t, ttistable(&g.l_registry), "the registry is a table")
    if LUA_TESTS {
        // the test build's MINSTRTABSIZE, 2, has doubled while the state's first strings were made
        doubled := MINSTRTABSIZE << cast[u32](strt_doublings(g.strt.size))
        testing.expect_eq(t, g.strt.size, doubled, "the string table is MINSTRTABSIZE, doubled")
    }
    else {
        testing.expect_eq(t, g.strt.size, MINSTRTABSIZE, "the string table starts at MINSTRTABSIZE")
    }
    testing.expect(t, (L.nCcalls & 0xffff0000) != 0, "the main thread is never yieldable (incnny)")
    testing.expect_eq(t, gettotalbytes(g) > cast[l_mem](size_of(global_State)), true, "the state holds more than g")
    testing.expect_gt(t, counted.failing.live, 1, "blocks past the global_State's are live while it's open")
    close_counted(t, counted)
    return .Ok
}

opens_and_closes_through_base_allocators #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // the context's allocator, with nothing counting in between
    L := testing.require_some(t, lua_newstate(context.allocator, 0), "a state from the context's allocator")?
    testing.expect(t, completestate(G(L)), "a complete state")
    lua_close(L)
    return .Ok
}

/*
 * Upstream: every allocation lua_newstate makes can fail, and it then frees what it took and gives NULL. The first is
 * the global_State's own block; each after it is raised as LUA_ERRMEM in f_luaopen and caught by luaD_rawrunprotected.
 */
fails_cleanly_at_each_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state with all the memory it wants")?
    growths := strt_doublings(G(L).strt.size)
    total := counted.failing.allocations // before closing, which allocates nothing
    close_counted(t, counted)
    testing.require_gt(t, total, 10, "opening a state takes many allocations")?
    unseen := 0
    for fail_at in 1..=total {
        failing := open_counted(fail_at)
        if failing.L is_some {
            unseen += 1 // a string table growth, whose failure luaS_resize ignores
        }
        testing.expect(t, failing.failing.failed, "the failing allocation was reached")
        close_counted(t, failing)
    }
    testing.expect_eq(t, unseen, growths, "lua_newstate gives null when an allocation fails, but the string table's")
    return .Ok
}

makes_a_thread_with_its_own_stack #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    fromstate(L).extra_[0] = 0x5A // the main thread's extra space, which a new thread copies
    top := L.top.p
    before := gettotalbytes(G(L))
    L1 := test_ok(lua_newthread(L))
    testing.expect_eq(t, L.top.p, top + 1, "the new thread is pushed on L's stack")
    testing.expect(t, ttisthread(s2v(L, top)), "the slot holds a thread")
    testing.expect(t, thvalue(s2v(L, top)) == L1, "the new thread")
    testing.expect(t, G(L1) == G(L), "of the same state")
    testing.expect(t, L1 != L, "not the main thread")
    testing.expect_eq(t, L1.stack.count, stackslots(BASIC_STACK_SIZE), "a stack of its own, EXTRA_STACK included")
    testing.expect_eq(t, L1.top.p, 1, "its top past its function slot")
    testing.expect(t, L1.ci == &L1.base_ci, "its base CallInfo current")
    testing.expect_eq(t, L1.nCcalls, 0, "yieldable, unlike the main thread")
    testing.expect_eq(t, fromstate(L1).extra_[0], 0x5A, "the main thread's extra space copied")
    for &slot in L1.stack {
        testing.expect(t, ttisnil(&slot.val), "every slot of a new stack is nil")
    }
    testing.expect_eq(
        t,
        gettotalbytes(G(L)) - before,
        cast[l_mem](luaE_threadsize(L1)),
        "the state holds the thread's size more"
    )
    testing.expect(t, G(L).allgc == obj2gco(L1), "the thread is the newest object")
    close_counted(t, counted)
    return .Ok
}

extends_and_shrinks_the_callinfo_list #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    base := &L.base_ci
    ci1 := testing.require_some(t, test_ok(luaE_extendCI(L, 1)), "a CallInfo")?
    testing.expect_eq(t, L.nci, 1, "one CallInfo past the base one")
    testing.expect(t, base.next == ci1 && ci1.previous == base, "linked after the current one")
    testing.expect(t, ci1.next is_none, "the last")
    // extendCI links the new one right after L's current CallInfo, before what followed it
    ci2 := testing.require_some(t, test_ok(luaE_extendCI(L, 1)), "a second CallInfo")?
    testing.expect(t, base.next == ci2 && ci2.next == ci1 && ci1.previous == ci2, "between base and the first")
    ci3 := testing.require_some(t, test_ok(luaE_extendCI(L, 1)), "a third CallInfo")?
    testing.expect_eq(t, L.nci, 3, "three past the base one")
    // shrinkCI keeps the first free one and frees every other after it: of ci3, ci2, ci1, ci2 goes
    luaE_shrinkCI(L)
    testing.expect_eq(t, L.nci, 2, "half the free CallInfos go")
    testing.expect(t, base.next == ci3 && ci3.next == ci1 && ci1.previous == ci3, "the second one freed")
    luaE_shrinkCI(L)
    testing.expect_eq(t, L.nci, 1, "and half again")
    testing.expect(t, ci3.next is_none, "ci3 is the only one left")
    luaE_shrinkCI(L)
    testing.expect_eq(t, L.nci, 1, "one free CallInfo is kept")
    close_counted(t, counted)
    return .Ok
}

/* Upstream: luaE_extendCI with err 0 reports a failed allocation as NULL, without raising. */
extendci_reports_no_memory #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    stop_emergency_gc(L) // the one failure is final
    counted.failing.fail_at = counted.failing.allocations + 1
    testing.expect(t, test_ok(luaE_extendCI(L, 0)) is_none, "no CallInfo when there's no memory")
    testing.expect_eq(t, L.nci, 0, "and none counted")
    testing.expect(t, L.base_ci.next is_none, "nor linked")
    close_counted(t, counted)
    return .Ok
}

/** Counts one more C call on L (luaE_incCstack), under luaD_rawrunprotected. */
inc_c_calls :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    luaE_incCstack(L)?
    return .Ok
}

/*
 * Upstream's luaE_incCstack: up to LUAI_MAXCCALLS - 1 C calls raise nothing, the LUAI_MAXCCALLS'th raises "C stack
 * overflow", and between LUAI_MAXCCALLS and 10% past it, an overflow is being handled and nothing is raised.
 */
counts_c_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    L1 := test_ok(lua_newthread(L))
    for i in 0..<LUAI_MAXCCALLS - 1 {
        test_done(luaE_incCstack(L1))
    }
    testing.expect_eq(t, getCcalls(L1), cast[u32](LUAI_MAXCCALLS - 1), "one below the limit raises nothing")
    top := L1.top.p
    testing.expect_eq(t, luaD_rawrunprotected(L1, inc_c_calls, null), LUA_ERRRUN, "the limit's call raises")
    testing.expect_eq(t, getCcalls(L1), cast[u32](LUAI_MAXCCALLS - 1), "the protected call restores the count")
    testing.require_eq(t, L1.top.p, top + 1, "the message pushed")?
    errobj := s2v(L1, L1.top.p - 1)
    testing.require(t, ttisstring(errobj), "a string")?
    testing.expect_eq(t, getstring(tsvalue(errobj)), "C stack overflow", "upstream's message")
    L1.top.p = top
    L1.nCcalls = LUAI_MAXCCALLS + 1
    test_done(luaE_checkcstack(L1))
    L1.nCcalls = LUAI_MAXCCALLS / 10 * 11 - 1
    test_done(luaE_checkcstack(L1))
    close_counted(t, counted)
    return .Ok
}

/** Makes a thread on L, under luaD_rawrunprotected. */
new_thread_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    _ = lua_newthread(L)?
    return .Ok
}

/*
 * Upstream: lua_newthread takes two blocks, the LX and the stack, and either can fail as LUA_ERRMEM; the state then
 * still closes, freeing all it took (a thread whose stack failed has none to free).
 */
newthread_fails_cleanly_at_each_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        // condmovestack's reallocations are allocations too, and their failures are ignored, as upstream's
        return testing.skip(t, "LUA_HARDSTACKTESTS: the stack's moves add allocations whose failure is ignored")
    }
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    first := counted.failing.allocations
    _ = test_ok(lua_newthread(L))
    testing.require_eq(t, counted.failing.allocations - first, 2, "the LX and the stack")?
    close_counted(t, counted)
    for k in 1..=2 {
        failing := open_counted(0)
        Lk := testing.require_some(t, failing.L, "a state")?
        top := Lk.top.p
        stop_emergency_gc(Lk) // the one failure is final
        failing.failing.fail_at = failing.failing.allocations + cast[u64](k)
        testing.expect_eq(t, luaD_rawrunprotected(Lk, new_thread_protected, null), LUA_ERRMEM, "a memory error")
        /*
         * lua_newthread's raise left the core locked, as upstream's longjmp out of its lock does; the protected call
         * catching it is the test's, outside the core, so the test leaves it (the test build counts the lock)
         */
        lua_unlock(Lk)
        testing.expect(t, failing.failing.failed, "the failing allocation was reached")
        // the LX, made before the stack failed, is anchored on the stack
        testing.expect_eq(t, Lk.top.p, top + cast[StkId](k - 1), "a thread pushed only once its LX is made")
        Lk.top.p = top
        close_counted(t, failing)
    }
    return .Ok
}

/** Makes a 70-byte long string, under luaD_rawrunprotected. */
new_long_string_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    _ = luaS_newlstr(L, "0123456789012345678901234567890123456789012345678901234567890123456789", 70)?
    return .Ok
}

/* README, Memory: an allocation past global_State.memlimit fails as one with no memory, counting nothing. */
fails_past_the_memory_limit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    before := gettotalbytes(g)
    allocations := counted.failing.allocations
    g.memlimit = before + 50
    testing.expect_eq(t, luaD_rawrunprotected(L, new_long_string_protected, null), LUA_ERRMEM, "past the limit")
    testing.expect_eq(t, gettotalbytes(g), before, "nothing counted")
    testing.expect_eq(t, counted.failing.allocations, allocations, "the allocator not even called")
    g.memlimit = before + 1000
    testing.expect_eq(t, luaD_rawrunprotected(L, new_long_string_protected, null), LUA_OK, "under the limit")
    testing.expect_gt(t, gettotalbytes(g), before, "the string counted")
    g.memlimit = 0
    close_counted(t, counted)
    return .Ok
}

/** Runs new_long_string_protected under a protected call of its own, putting its status where ud points. */
nested_protected :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    cast[ptr[mut TStatus]](ud)^ = luaD_rawrunprotected(L, new_long_string_protected, null)
    return .Ok
}

/* Upstream: a raise ends at the innermost protected call; the outer one, around it, sees LUA_OK. */
nests_protected_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    inner : TStatus = LUA_OK
    nCcalls := L.nCcalls
    stop_emergency_gc(L) // the one failure is final
    counted.failing.fail_at = counted.failing.allocations + 1
    testing.expect_eq(t, luaD_rawrunprotected(L, nested_protected, cast[rawptr](&inner)), LUA_OK, "outer sees OK")
    testing.expect_eq(t, inner, LUA_ERRMEM, "the inner one caught the memory error")
    testing.expect_eq(t, L.nerrorJmp, 0, "no protected call left running")
    testing.expect_eq(t, L.errorstatus, LUA_OK, "and no status left behind")
    testing.expect_eq(t, L.nCcalls, nCcalls, "the C calls as they were")
    close_counted(t, counted)
    return .Ok
}

sets_and_caps_the_debt #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    total := gettotalbytes(g)
    luaE_setdebt(g, 1000)
    testing.expect_eq(t, g.GCdebt, 1000, "the debt as given")
    testing.expect_eq(t, gettotalbytes(g), total, "the bytes held don't change")
    luaE_setdebt(g, MAX_LMEM)
    testing.expect_eq(t, g.GCtotalbytes, MAX_LMEM, "a debt past MAX_LMEM is capped")
    testing.expect_eq(t, gettotalbytes(g), total, "still the same bytes held")
    luaE_setdebt(g, 0)
    close_counted(t, counted)
    return .Ok
}

/** What a test's warning function was given: the pieces joined, and the last tocont. */
Warnings :: struct {
    text        : u8[128],
    count       : usize,
    calls       : i32,
    last_tocont : i32,
}

/** A lua_WarnFunction recording into the Warnings ud points to. */
record_warning :: fn(ud : rawptr, msg : string, tocont : i32) {
    warnings := cast[ptr[mut Warnings]](ud)
    for c in string_bytes(msg) {
        if warnings.count < warnings.text.count {
            warnings.text[warnings.count] = c
            warnings.count += 1
        }
    }
    warnings.calls += 1
    warnings.last_tocont = tocont
}

warns_an_error_in_pieces #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    warnings := runtime.new(Warnings)
    defer runtime.free(warnings)
    // no warning function: nothing happens
    luaE_warning(L, "unheard", 0)
    G(L).warnf = record_warning
    G(L).ud_warn = cast[rawptr](warnings)
    msg := test_ok(luaS_new(L, "boom"))
    setsvalue2s(L, L.top.p, msg)
    L.top.p += 1
    luaE_warnerror(L, "__gc")
    text := string_of(&warnings.text[0], warnings.count)
    testing.expect_eq(t, text, "error in __gc (boom)", "upstream's message, from the error object on the top")
    testing.expect_eq(t, warnings.calls, 5, "in five pieces")
    testing.expect_eq(t, warnings.last_tocont, 0, "the last ends the message")
    // an error object that isn't a string
    warnings.count = 0
    setbtvalue(s2v(L, L.top.p - 1))
    luaE_warnerror(L, "x")
    text = string_of(&warnings.text[0], warnings.count)
    testing.expect_eq(t, text, "error in x (error object is not a string)", "the note for a non-string")
    close_counted(t, counted)
    return .Ok
}

/* Upstream's close_state: the main thread's open upvalues are closed, taking their values, before objects are freed. */
closes_open_upvalues_when_closing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    level := L.top.p
    setivalue(s2v(L, level), 42)
    L.top.p += 1
    uv := test_ok(luaF_findupval(L, level))
    testing.require(t, L.openupval is_some, "an open upvalue on the main thread")?
    testing.expect(t, upisopen(uv), "open")
    close_counted(t, counted)
    return .Ok
}
