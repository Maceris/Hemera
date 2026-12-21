package lua

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"

/*
 * Allocation failures through the public API, as memerr.lua tests them with T's memory limit: a state and its
 * libraries opening, a lua_load, and a table growing in a Lua function under pcall, each run once failing every one of
 * its allocations in turn. Every failure is upstream's: "not enough memory" (LUA_ERRMEM with its preallocated
 * message), caught by the innermost protected call, Lua's pcall included, after which the state goes on working; and
 * closing the state frees every block it took (open_counted's live count).
 *
 * A failed allocation in a complete state first runs an emergency collection and tries again (lmem's tryagain), which
 * makes a FailingAllocator's single failure good. So the runs that test the error stop the emergency collection
 * (stop_emergency_gc, the counting run too, so both allocate alike), and grows_a_table_failing_each_allocation also
 * runs each with it, checking the failure is made good. StickyFailing fails every allocation from one on, so the
 * emergency collection runs and can't help, and the error comes as it does with memory really gone.
 */

/** What stop_emergency_gc changed in a state, for restart_emergency_gc. */
EmergencyGc :: struct {
    gcstopem : u8,
    gcstp : u8,
}

/** Stops L's emergency collections and collector steps (stop_emergency_gc), giving what they were. */
pause_emergency_gc :: fn(L : ptr[mut lua_State]) -> EmergencyGc {
    g := G(L)
    saved := EmergencyGc.{gcstopem = g.gcstopem, gcstp = g.gcstp}
    stop_emergency_gc(L)
    return saved
}

/** Puts back what pause_emergency_gc stopped, so the state collects as before. */
restart_emergency_gc :: fn(L : ptr[mut lua_State], saved : EmergencyGc) {
    g := G(L)
    g.gcstopem = saved.gcstopem
    g.gcstp = saved.gcstp
}

/** The string at idx, or "(not a string)": a result or an error message read back. */
text_at :: fn(L : ptr[mut lua_State], idx : i32) -> string {
    if lua_type(L, idx) != LUA_TSTRING {
        return "(not a string)"
    }
    return test_ok(lua_tostring(L, idx)) or_else ""
}

/** Opens the standard libraries, as a lua_CFunction for lua_pcall. */
me_openlibs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_openlibs(L)?
    return .Ok(0)
}

/** A chunk with something of everything the parser allocates: constants, nested functions, upvalues, a table. */
ME_LOAD_CHUNK :: "local a, b = 1, 'two'\nlocal function f(x, ...) local t = {x, ..., k = 'v'} return function() return t, a, b end end\nreturn #f(1, 2, 3)() + 1"

/** A Lua function under pcall growing a table's array and hash parts, giving pcall's results. */
ME_GROW_CHUNK :: "local ok, e = pcall(function () local t = {} for i = 1, 300 do t[i] = i; t['k' .. i] = i end return #t end)\nreturn ok, e"

/*
 * lua_newstate, then luaL_openlibs under lua_pcall, failing each allocation in turn: newstate gives null for one of its
 * own (lstate_tests has those), and a failure while opening the libraries is a memory error from lua_pcall, but for
 * the string table's growths, whose failure growstrtab ignores, as upstream does: the counting run records which
 * allocations those are (StrtWatch), and the runs that open the libraries as if nothing failed must be exactly they.
 */
opens_a_state_and_its_libraries_failing_each_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        // condmovestack's reallocations are allocations too, and their failures are ignored, as upstream's
        return testing.skip(t, "LUA_HARDSTACKTESTS: the stack's moves add allocations whose failure is ignored")
    }
    watch := runtime.new(StrtWatch)
    defer runtime.free(watch)
    failing0 := memory.make_failing(0) or_else abort_state("no memory for a FailingAllocator")
    watch^ = StrtWatch.{failing = failing0}
    counted := CountedState.{
        failing = failing0,
        L = lua_newstate(runtime.Allocator.{strt_watch_function, cast[rawptr](watch)}, TEST_SEED),
    }
    L := testing.require_some(t, counted.L, "a state with all the memory it wants")?
    watch.g = G(L)
    watch.size = G(L).strt.size
    // the string table's growths inside lua_newstate, which the watch can't see: the test build's MINSTRTABSIZE's
    newstate_growths := strt_doublings(watch.size)
    newstate_allocations := counted.failing.allocations
    _ = pause_emergency_gc(L)
    lua_pushcfunction(L, me_openlibs)
    testing.require_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_OK, "the libraries open")?
    total := counted.failing.allocations
    strt_watch_see(watch)
    watch.g = null
    close_counted(t, counted)
    failed_in_newstate := 0
    failed_in_libraries := 0
    failed_growths := 0
    failed_newstate_growths : i32 = 0
    for fail_at in 1..=total {
        failing := open_counted(fail_at)
        match failing.L {
            case None => {
                testing.expect(t, failing.failing.failed, "lua_newstate gives null only when an allocation fails")
                failed_in_newstate += 1
            }
            case Some(Lf) => {
                _ = pause_emergency_gc(Lf) // the one failure is final
                lua_pushcfunction(Lf, me_openlibs)
                status := test_ok(lua_pcall(Lf, 0, 0, 0))
                if status != LUA_OK {
                    testing.note(t, "allocation %", fail_at)
                    testing.expect_eq(t, status, LUA_ERRMEM, "a memory error")
                    testing.expect_eq(t, text_at(Lf, -1), MEMERRMSG, "upstream's message")
                    testing.end_note(t)
                    failed_in_libraries += 1
                }
                else {
                    // a failure the code allows for, the string table's growth (luaS_resize keeps the old one)
                    growth := false
                    for i in 0..<watch.growths.count {
                        growth = growth || (i < watch.count && watch.growths[i] == fail_at)
                    }
                    if fail_at <= newstate_allocations {
                        growth = true // counted against newstate_growths below
                        failed_newstate_growths += 1
                    }
                    testing.note(t, "allocation %", fail_at)
                    testing.expect(t, growth, "only a string table growth fails unseen")
                    testing.end_note(t)
                    failed_growths += 1
                }
            }
        }
        close_counted(t, failing)
    }
    testing.expect_gt(t, failed_in_newstate, 0, "some allocations are lua_newstate's")
    testing.expect_eq(t, failed_newstate_growths, newstate_growths, "lua_newstate's own unseen are its table's growths")
    testing.expect_eq(t, failed_in_newstate + failed_in_libraries + failed_growths, cast[int](total), "every one fails")
    return .Ok
}

/*
 * luaL_loadbufferx (lua_load) failing each of its allocations, with no emergency collection: the status is LUA_ERRMEM
 * with the message on the top; then, the collector back, the state loads and runs the chunk.
 */
loads_failing_each_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        // condmovestack's reallocations are allocations too, and their failures are ignored, as upstream's
        return testing.skip(t, "LUA_HARDSTACKTESTS: the stack's moves add allocations whose failure is ignored")
    }
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    _ = pause_emergency_gc(L)
    opened := counted.failing.allocations
    testing.require_eq(
        t,
        test_ok(luaL_loadbufferx(L, ME_LOAD_CHUNK, ME_LOAD_CHUNK.count, "=chunk", null)),
        LUA_OK,
        "it loads"
    )?
    total := counted.failing.allocations
    close_counted(t, counted)
    testing.require_gt(t, total, opened + 20, "the load allocates")?
    errors := 0
    for fail_at in (opened + 1)..=total {
        failing := open_counted(fail_at)
        Lf := testing.require_some(t, failing.L, "a state, its allocations all before the failing one")?
        testing.note(t, "allocation %", fail_at)
        saved := pause_emergency_gc(Lf) // the one failure is final
        status := test_ok(luaL_loadbufferx(Lf, ME_LOAD_CHUNK, ME_LOAD_CHUNK.count, "=chunk", null))
        restart_emergency_gc(Lf, saved)
        testing.expect_eq(t, status, LUA_ERRMEM, "a memory error")
        testing.expect_eq(t, text_at(Lf, -1), MEMERRMSG, "upstream's message")
        if status == LUA_ERRMEM {
            errors += 1
        }
        test_done(lua_settop(Lf, 0))
        // The state goes on: the same chunk loads and runs
        testing.expect_eq(
            t,
            test_ok(luaL_loadbufferx(Lf, ME_LOAD_CHUNK, ME_LOAD_CHUNK.count, "=chunk", null)),
            LUA_OK,
            "it loads after"
        )
        testing.expect_eq(t, test_ok(lua_pcall(Lf, 0, 1, 0)), LUA_OK, "and runs")
        testing.expect_eq(
            t,
            lua_tointeger(Lf, -1),
            3,
            "#{1, 2} + 1: a vararg not last in a constructor gives one value"
        )
        testing.end_note(t)
        close_counted(t, failing)
    }
    testing.expect_eq(t, errors, cast[int](total - opened), "every one fails")
    return .Ok
}

/** A state over failing's allocator (from open_counted) with its libraries open and ME_GROW_CHUNK loaded. */
open_grow_chunk :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State]) -> testing.Outcome {
    lua_pushcfunction(L, me_openlibs)
    testing.require_eq(t, test_ok(lua_pcall(L, 0, 0, 0)), LUA_OK, "the libraries open")?
    status := test_ok(luaL_loadbufferx(L, ME_GROW_CHUNK, ME_GROW_CHUNK.count, "=grow", null))
    testing.require_eq(t, status, LUA_OK, "the chunk loads")?
    return .Ok
}

/** How a run of ME_GROW_CHUNK under a failing allocation ended (check_grow_run). */
GrowRun :: enum {
    /** lua_pcall gave the memory error: the failure came outside Lua's pcall (making the function's closure). */
    Outside,
    /** Lua's pcall caught "not enough memory". */
    Caught,
    /** The function ran to its end (true, 300): the failure was one the code allows for. */
    Ran,
}

/**
 * Checks a run of ME_GROW_CHUNK, whose lua_pcall gave status with pcall's two results on the stack when it's LUA_OK:
 * either the function ran (true, 300), or pcall caught "not enough memory", or the failure came outside pcall (making
 * the function's closure) and lua_pcall gives it.
 */
check_grow_run :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], status : i32) -> GrowRun {
    if status != LUA_OK {
        testing.expect_eq(t, status, LUA_ERRMEM, "a memory error outside pcall")
        testing.expect_eq(t, text_at(L, -1), MEMERRMSG, "upstream's message")
        return .Outside
    }
    if lua_toboolean(L, 1) != 0 {
        testing.expect_eq(t, lua_tointeger(L, 2), 300, "the table grew whole")
        return .Ran
    }
    testing.expect_eq(t, text_at(L, 2), MEMERRMSG, "pcall gives upstream's message")
    return .Caught
}

/** The most string table growths StrtWatch records. */
STRT_WATCH_MAX :: 16

/**
 * An allocator over a FailingAllocator's that records which of its allocations grew a state's string table: luaS_resize
 * sets strt.size right after its one allocation, so a size changed by the next request means the allocation before it
 * was the growth.
 */
StrtWatch :: struct {
    /** The FailingAllocator every request is passed on to, whose count numbers the allocations. */
    failing : ptr[mut memory.FailingAllocator],
    /** The state watched; null until it's set, and while it's being made. */
    g : ptr[global_State]?,
    /** The string table's size when last seen. */
    size : i32,
    /** The allocations, numbered as failing counts them, that grew the table, in order. */
    growths : u64[STRT_WATCH_MAX],
    /** How many of growths are set. */
    count : usize,
}

/** Records, if g's string table changed size since watch last saw it, the allocation before now as its growth. */
strt_watch_see :: fn(watch : ptr[mut StrtWatch]) {
    g := watch.g or_return void
    if g.strt.size != watch.size {
        n := watch.count
        if g.strt.size > watch.size && n < watch.growths.count {
            watch.growths[n] = watch.failing.allocations
            watch.count = n + 1
        }
        watch.size = g.strt.size
    }
}

/** StrtWatch's allocator function: runtime.AllocatorFn, seeing the string table, then passing the call on. */
strt_watch_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    watch :: cast[ptr[mut StrtWatch]](allocator_data)
    strt_watch_see(watch)
    return memory.failing_function(cast[rawptr](watch.failing), size, alignment, old_memory, old_size, location)
}

/*
 * A table growing in a Lua function under pcall, failing each allocation of the run in turn. With no emergency
 * collection, each is caught, by Lua's pcall or by lua_pcall, as "not enough memory", but for the string table's
 * growths: growstrtab ignores a failed luaS_resize (the old table is kept and grown later), as upstream does. The
 * counting run records which allocations those are (StrtWatch), and the runs that end as if nothing failed must be
 * exactly they, so no other failure can be swallowed unseen. The state, its collector back, then runs the chunk again
 * to its end. With the emergency collection, as upstream runs, each failure is made good: the run ends as if nothing
 * failed.
 */
grows_a_table_failing_each_allocation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDSTACKTESTS {
        // condmovestack's reallocations are allocations too, and their failures are ignored, as upstream's
        return testing.skip(t, "LUA_HARDSTACKTESTS: the stack's moves add allocations whose failure is ignored")
    }
    grow_failing_each(t, true)?
    grow_failing_each(t, false)?
    return .Ok
}

/** grows_a_table_failing_each_allocation's runs, with the emergency collection stopped (stopped) or as upstream's. */
grow_failing_each :: fn(t : ptr[mut testing.T], stopped : bool) -> testing.Outcome {
    watch := runtime.new(StrtWatch)
    defer runtime.free(watch)
    failing0 := memory.make_failing(0) or_else abort_state("no memory for a FailingAllocator")
    watch^ = StrtWatch.{failing = failing0}
    counted := CountedState.{
        failing = failing0,
        L = lua_newstate(runtime.Allocator.{strt_watch_function, cast[rawptr](watch)}, TEST_SEED),
    }
    L := testing.require_some(t, counted.L, "a state")?
    open_grow_chunk(t, L)?
    if stopped {
        _ = pause_emergency_gc(L)
    }
    loaded := counted.failing.allocations
    watch.g = G(L)
    watch.size = G(L).strt.size
    testing.require_eq(t, test_ok(lua_pcall(L, 0, 2, 0)), LUA_OK, "it runs")?
    testing.require_eq(t, lua_toboolean(L, 1), 1, "the function ran")?
    testing.require_eq(t, lua_tointeger(L, 2), 300, "300 entries")?
    total := counted.failing.allocations
    strt_watch_see(watch)
    watch.g = null
    close_counted(t, counted)
    testing.require_gt(t, total, loaded + 10, "the growth allocates")?
    caught := 0
    ran := 0
    for fail_at in (loaded + 1)..=total {
        failing := open_counted(fail_at)
        Lf := testing.require_some(t, failing.L, "a state")?
        testing.note(t, "allocation %, emergency collection stopped: %", fail_at, stopped)
        open_grow_chunk(t, Lf)?
        if stopped {
            saved := pause_emergency_gc(Lf)
            status := test_ok(lua_pcall(Lf, 0, 2, 0))
            restart_emergency_gc(Lf, saved)
            run := check_grow_run(t, Lf, status)
            switch run {
                case .Caught: caught += 1
                case .Ran:
                    // a failure the code allows for, the string table's growth (luaS_resize keeps the old one)
                    ran += 1
                    growth := false
                    for i in 0..<watch.growths.count {
                        growth = growth || (i < watch.count && watch.growths[i] == fail_at)
                    }
                    testing.expect(t, growth, "only a string table growth fails unseen")
                case .Outside: {}
            }
        }
        else {
            testing.expect_eq(t, test_ok(lua_pcall(Lf, 0, 2, 0)), LUA_OK, "it runs")
            testing.expect_eq(t, lua_toboolean(Lf, 1), 1, "the failure made good: the function ran")
            testing.expect_eq(t, lua_tointeger(Lf, 2), 300, "and the table grew whole")
            testing.expect(t, failing.failing.failed, "the failing allocation was reached")
        }
        // The state goes on
        test_done(lua_settop(Lf, 0))
        testing.expect_eq(
            t,
            test_ok(luaL_loadbufferx(Lf, ME_GROW_CHUNK, ME_GROW_CHUNK.count, "=grow", null)),
            LUA_OK,
            "it loads after"
        )
        testing.expect_eq(t, test_ok(lua_pcall(Lf, 0, 2, 0)), LUA_OK, "and runs")
        testing.expect_eq(t, lua_tointeger(Lf, 2), 300, "to its end")
        testing.end_note(t)
        close_counted(t, failing)
    }
    if stopped {
        testing.expect_gt(t, caught, 0, "Lua's pcall catches it, for the failures inside the function")
        testing.expect_gt(t, watch.count, 0, "the run grows the string table")
        testing.expect_lt(t, watch.count, STRT_WATCH_MAX, "and the watch saw every growth")
        testing.expect_eq(t, cast[usize](ran), watch.count, "every growth, failing, ends the run as if nothing failed")
    }
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * StickyFailing: every allocation from one on fails, until it's turned off
 */

/** An allocator failing every allocation from fail_from on while failing is on: memory that has run out. */
StickyFailing :: struct {
    /** The allocator every request is passed on to that doesn't fail. */
    inner : runtime.Allocator,
    /** The first allocation that fails, counting from 1; 0 fails none. */
    fail_from : u64,
    /** Whether allocations from fail_from on fail; turned off to let the state go on. */
    on : bool,
    /** Allocations asked for so far, the failed ones among them. */
    allocations : u64,
    /** Blocks given out and not yet freed. */
    live : i64,
}

/** StickyFailing's allocator function: runtime.AllocatorFn, failing as StickyFailing says. */
sticky_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    sticky :: cast[ptr[mut StickyFailing]](allocator_data)
    if size > 0 {
        sticky.allocations += 1
        if sticky.on && sticky.fail_from != 0 && sticky.allocations >= sticky.fail_from {
            empty : mut u8[]
            return empty, runtime.AllocatorError.OutOfMemory
        }
    }
    result, error :: sticky.inner.function(sticky.inner.data, size, alignment, old_memory, old_size, location)
    if error == null {
        if old_memory == null && size > 0 {
            sticky.live += 1
        }
        else if old_memory != null && size == 0 {
            sticky.live -= 1
        }
    }
    return result, error
}

/*
 * Memory running out for good while a table grows under pcall, from each allocation of the run on: the emergency
 * collection can't help, so pcall (or lua_pcall, outside it) gets "not enough memory"; with memory back, the state
 * runs the chunk to its end, and closing it frees every block.
 */
grows_a_table_until_memory_runs_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counting := runtime.new(StickyFailing)
    defer runtime.free(counting)
    counting^ = StickyFailing.{inner = context.allocator}
    L := testing.require_some(
        t,
        lua_newstate(runtime.Allocator.{sticky_function, cast[rawptr](counting)}, TEST_SEED),
        "a state"
    )?
    open_grow_chunk(t, L)?
    loaded := counting.allocations
    testing.require_eq(t, test_ok(lua_pcall(L, 0, 2, 0)), LUA_OK, "it runs")?
    total := counting.allocations
    lua_close(L)
    testing.expect_eq(t, counting.live, 0, "closing frees every block")
    caught := 0
    for fail_from in (loaded + 1)..=total {
        sticky := runtime.new(StickyFailing)
        defer runtime.free(sticky)
        sticky^ = StickyFailing.{inner = context.allocator, fail_from = fail_from}
        made := lua_newstate(runtime.Allocator.{sticky_function, cast[rawptr](sticky)}, TEST_SEED)
        Ls := testing.require_some(t, made, "a state")?
        testing.note(t, "from allocation %", fail_from)
        open_grow_chunk(t, Ls)?
        sticky.on = true
        status := test_ok(lua_pcall(Ls, 0, 2, 0))
        sticky.on = false
        testing.expect(t, sticky.allocations >= fail_from, "memory ran out during the run")
        if status == LUA_OK {
            testing.expect_eq(t, lua_toboolean(Ls, 1), 0, "pcall fails: nothing can be freed to make room")
        }
        if check_grow_run(t, Ls, status) == .Caught {
            caught += 1
        }
        test_done(lua_settop(Ls, 0))
        testing.expect_eq(
            t,
            test_ok(luaL_loadbufferx(Ls, ME_GROW_CHUNK, ME_GROW_CHUNK.count, "=grow", null)),
            LUA_OK,
            "with memory back, it loads"
        )
        testing.expect_eq(t, test_ok(lua_pcall(Ls, 0, 2, 0)), LUA_OK, "and runs")
        testing.expect_eq(t, lua_tointeger(Ls, 2), 300, "to its end")
        testing.end_note(t)
        lua_close(Ls)
        testing.expect_eq(t, sticky.live, 0, "closing frees every block")
    }
    testing.expect_gt(t, caught, 0, "Lua's pcall catches it")
    return .Ok
}
