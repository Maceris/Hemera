package lua

import compiler from "base:compiler"
import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"

/*
 * Tests of lstate.hsc: opening and closing a state, threads, CallInfos and warnings, with upstream's behavior as the
 * expectation. Every state is made through a FailingAllocator, whose live count says whether closing freed every block.
 */

/**
 * The tag of the tests that need a whole state. lua_newstate reaches lobject's luaO_codeparam and ltm's luaT_init, and
 * closing a thread lfunc's luaF_closeupval, which other agents port in L1: till they're in, a stub would end the whole
 * run, so these are left out by default. Run them with --test-tags=+state_needs_l1, and drop the tag once those are in.
 */
STATE_NEEDS_L1 :: testing.Tag.{name = "state_needs_l1", by_default = .Excluded}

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
}

/** A new state over a new FailingAllocator that fails its fail_at'th allocation (0: none). */
open_counted :: fn(fail_at : u64) -> CountedState {
    failing := memory.make_failing(fail_at) or_else abort_state("no memory for a FailingAllocator")
    return CountedState.{failing = failing, L = lua_newstate(memory.failing_allocator(failing), TEST_SEED)}
}

/** Closes counted's state, if it has one, and checks every block it took was freed; then frees the allocator. */
close_counted :: fn(t : ptr[mut testing.T], counted : CountedState, location := #caller_location) {
    if counted.L is_some {
        lua_close(bit_cast[ptr[mut lua_State]](counted.L))
    }
    testing.expect_eq(t, counted.failing.live, 0, "closing the state frees every block it allocated", location)
    memory.free_failing(counted.failing)
}

opens_and_closes_freeing_every_block #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
    testing.expect_eq(t, L.stack.count, cast[usize](BASIC_STACK_SIZE + EXTRA_STACK), "the stack's slots")
    testing.expect_eq(t, L.top.p, 1, "the top is past the base CallInfo's function slot")
    testing.expect(t, L.ci == &L.base_ci, "the base CallInfo is current")
    testing.expect_eq(t, L.nci, 0, "no CallInfo past the base one")
    testing.expect(t, ttistable(&g.l_registry), "the registry is a table")
    testing.expect_eq(t, g.strt.size, MINSTRTABSIZE, "the string table starts at MINSTRTABSIZE")
    testing.expect(t, (L.nCcalls & 0xffff0000) != 0, "the main thread is never yieldable (incnny)")
    testing.expect_eq(t, gettotalbytes(g) > cast[l_mem](size_of(global_State)), true, "the state holds more than g")
    testing.expect_gt(t, counted.failing.live, 1, "blocks past the global_State's are live while it's open")
    close_counted(t, counted)
    return .Ok
}

opens_and_closes_through_base_allocators #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
fails_cleanly_at_each_allocation #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    testing.require(t, counted.L is_some, "a state with all the memory it wants")?
    total := counted.failing.allocations // before closing, which allocates nothing
    close_counted(t, counted)
    testing.require_gt(t, total, 10, "opening a state takes many allocations")?
    for fail_at in 1..=total {
        failing := open_counted(fail_at)
        testing.expect(t, failing.L is_none, "lua_newstate gives null when an allocation fails")
        testing.expect(t, failing.failing.failed, "the failing allocation was reached")
        close_counted(t, failing)
    }
    return .Ok
}

makes_a_thread_with_its_own_stack #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
    testing.expect_eq(t, L1.stack.count, cast[usize](BASIC_STACK_SIZE + EXTRA_STACK), "a stack of its own")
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

extends_and_shrinks_the_callinfo_list #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
extendci_reports_no_memory #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    counted.failing.fail_at = counted.failing.allocations + 1
    testing.expect(t, test_ok(luaE_extendCI(L, 0)) is_none, "no CallInfo when there's no memory")
    testing.expect_eq(t, L.nci, 0, "and none counted")
    testing.expect(t, L.base_ci.next is_none, "nor linked")
    close_counted(t, counted)
    return .Ok
}

counts_c_calls #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    L1 := test_ok(lua_newthread(L))
    for i in 0..<LUAI_MAXCCALLS - 1 {
        test_done(luaE_incCstack(L1))
    }
    testing.expect_eq(t, getCcalls(L1), cast[u32](LUAI_MAXCCALLS - 1), "one below the limit raises nothing")
    // Upstream: between LUAI_MAXCCALLS and 10% past it, an overflow is being handled and nothing is raised
    L1.nCcalls = LUAI_MAXCCALLS + 1
    test_done(luaE_checkcstack(L1))
    close_counted(t, counted)
    return .Ok
}

sets_and_caps_the_debt #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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

warns_an_error_in_pieces #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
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
