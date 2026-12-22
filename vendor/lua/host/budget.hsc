package lua_host

import lua from "vendor:lua"

/*
 * Budgets: how many steps the code the host runs may take (plan 3.2, "An instruction budget per frame").
 *
 * The count is the Lua state's one budget (lua_setbudget), which every thread of it charges, a script's coroutines
 * and whatever code they run included:
 * - one step per VM instruction, charged by the VM itself (luaG_traceexec) on every thread with a count hook: a
 *   budget's thread gets budget_hook, and the coroutines it makes inherit it (lua_newthread);
 * - one step per library step (a pattern's item, a byte compared, a sort's comparison, an element table.move,
 *   insert, remove, concat or unpack goes through), and steps for each piece the string library's loops write one at
 *   a time (string.rep's copies, string.char's values, string.format's conversions, string.pack's options...),
 *   charged by luai_budgetcheck and luai_budgetcharge in the library (lua_setbudget lists them);
 * - steps for the work that grows with a string's length or a float's digits, charged before it: two long strings
 *   compared (==, <, rawequal, a long string key found in a table), a string read as a numeral (tonumber, arithmetic,
 *   a library's number argument, a for loop's limit), the utf8 library's bytes, and a float written in decimal
 *   (tostring, concatenation, string.format's %f, %e and %g: lobject.hsc's luaO_floatsteps); a step for each table an
 *   __index or __newindex chain goes on to;
 * - steps for a table's long walks, charged after them: a lookup or insertion that follows a hash part's chain past 8
 *   links (keys chosen to collide: integers and floats hash with no seed), a step per CHAINNODES links, and a `next`
 *   that goes over more than 16 empty entries to the next one (`next(t)` again and again over a big empty part);
 *   the hashes, the nodes' layout and pairs' order stay C Lua's (ltable.hsc's chaincharge and nextcharge);
 * - one step per LUAI_BUDGETBYTES bytes the state allocates (a concatenation, string.rep, a table growing), charged as
 *   they're allocated, and as many for the bytes a full collection goes over (an allocation failing under the memory
 *   cap runs one, collectgarbage another);
 * - for print, one step per LUAI_BUDGETBYTES bytes of the line it logs (the logger's own time is the host's).
 *
 * A budget of `steps` gets a reserve on top (budget_reserve: as big again, at least BUDGET_RESERVE_MIN). Once only the
 * reserve is left, budget_hook yields the thread the budget may yield (a running script's own, start_budget's
 * yielder) at its next count where it can: a run's caller sees it as out of budget, and the next run goes on from
 * the very instruction it stopped at. Where it can't yield (in a coroutine of the script's, a Lua function a library
 * function calls such as table.sort's comparator, a __close run by closing a thread, or with no yielder at all) the
 * code goes on on the reserve. Once the reserve is spent too (the state's budget is 0), the budget is exhausted: the
 * VM raises "budget exceeded" before each instruction any budgeted thread would run, the library raises it at its
 * next check, and no pcall can catch it (lua_pcallk and every coroutine resume give it back raised while the budget
 * is 0). So a run takes at most its budget plus the reserve, and past it only the grain of a single instruction, a
 * library check (LUAI_BUDGETSTEP steps), or what's charged after it's done: one allocation (its bytes allocated and
 * copied, as big as the memory cap lets it be), one full collection (as long as the memory the state holds) or one
 * walk of a table (as long as the table).
 *
 * What escapes a budget, for trusted code only: a thread with no count hook isn't charged for its instructions (a
 * coroutine a trusted script made during a run with no budget, which lcorolib's resume doesn't give a hook; the
 * sandbox's resume gives it the resumer's), and debug.sethook in a trusted script replaces budget_hook on its thread
 * (with a count hook of its own the instructions are still charged; without one they aren't, and the budget can't
 * yield the script). Loading source (load, and the host's own load_text) isn't charged for lexing and parsing it: a
 * huge source, a 10 MB comment, takes about 50 times its steps' time, and a long string constant compared with ==
 * (OP_EQK) isn't charged its bytes; the sandbox has no load, so its sources are the host's. Finalizers (__gc) run with
 * hooks off: the sandbox refuses them. Before L7, collectgarbage was one too (a full collection charged a few steps):
 * it's now charged for the bytes it goes over, and the sandbox doesn't grant it anyway. Before L7's fixes a table's
 * keys chosen to fall in one chain of its hash part escaped it in the sandbox too (each access walked the chain,
 * charged as one instruction: 30,000 such keys took about 1,600 times their budget to insert): those walks are
 * charged now, as above.
 */

/** How many instructions a budget's thread runs between two calls of budget_hook: the grain of a budget's yield. */
BUDGET_SLICE : i32 : 1000

/**
 * The smallest reserve a budget gets: the steps the code may take past its budget where it can't yield before the
 * budget is exhausted ("budget exceeded").
 */
BUDGET_RESERVE_MIN : i64 : 100000

/**
 * The most steps a budget may give (more are clamped to it), so that the budget and its reserve add up to at most
 * half of i64's range, far from overflow.
 */
BUDGET_STEPS_MAX : i64 : 0x1FFF_FFFF_FFFF_FFFF

/** What a Vm keeps for its budgets (HostState.budget). Zero (no budget) until start_budget. */
BudgetState :: struct {
    /** The reserve of the budget in force (budget_reserve): the state's budget at or under it means it's spent. */
    reserve : i64,
    /**
     * The thread budget_hook yields once only the reserve is left, where it can: the running script's own thread.
     * Null for none: then the code runs on the reserve to the budget's exhaustion.
     */
    yielder : ptr[mut lua.lua_State]?,
    /** Set when budget_hook yielded the yielder; take_budget_yield reads and clears it. */
    yielded : bool,
    /** The count start_budget gave the budget's thread's hook: BUDGET_SLICE, or the budget when it's less. */
    slice : i32,
}

/** A budget put aside by pause_budget, for restore_budget. */
SavedBudget :: struct {
    /** The state's budget as it was (lua_getbudget): LUA_NOBUDGET when there was none. */
    budget : i64,
    /** The budget's mark as it was (lua_getbudgetmark). */
    mark : i64,
    state : BudgetState,
}

/** steps clamped to 1..BUDGET_STEPS_MAX. */
clamp_budget_steps :: fn(steps : i64) -> i64 {
    if steps < 1 {
        return 1
    }
    return if steps > BUDGET_STEPS_MAX { BUDGET_STEPS_MAX } else { steps }
}

/** The reserve a budget of steps gets: steps again (clamped as start_budget does), at least BUDGET_RESERVE_MIN. */
budget_reserve :: fn(steps : i64) -> i64 {
    clamped := clamp_budget_steps(steps)
    return if clamped > BUDGET_RESERVE_MIN { clamped } else { BUDGET_RESERVE_MIN }
}

/**
 * Puts vm under a budget of steps for code about to run on thread: the state's budget becomes steps plus its reserve
 * (budget_reserve), and thread gets budget_hook as its count hook (every BUDGET_SLICE instructions, or every `steps`
 * when fewer), replacing any hook it had. With steps null, vm has no budget and thread no hook: for trusted code only.
 *
 * @param thread The thread about to run (a script's, or one whose __close will run); it may be vm's main thread, which
 *     then has the hook until end_budget.
 * @param steps The steps the code may take before it's yielded, 1 or more (less counts as 1, more than
 *     BUDGET_STEPS_MAX as that); null for no budget.
 * @param yielder Whether budget_hook may yield thread once only the reserve is left (thread is a running script's own
 *     thread, resumed by lua_resume); false to run on the reserve to the budget's exhaustion.
 */
start_budget :: fn(vm : ptr[mut Vm], thread #escaping : ptr[mut lua.lua_State], steps : i64?, yielder : bool) {
    state := &vm.host.budget
    state.yielded = false
    if steps is_none {
        state.reserve = 0
        state.slice = 0
        state.yielder = null
        lua.lua_setbudget(vm.L, lua.LUA_NOBUDGET)
        lua.lua_setbudgetmark(vm.L, lua.LUA_NOBUDGET)
        lua.lua_sethook(thread, null, 0, 0)
        return void
    }
    given := clamp_budget_steps(steps or_else 1)
    reserve := budget_reserve(given)
    state.reserve = reserve
    state.yielder = if yielder { thread } else { null }
    lua.lua_setbudget(vm.L, given + reserve)
    lua.lua_setbudgetmark(vm.L, reserve) // budget_hook runs at once, on any thread, when the budget is spent
    slice := if given < cast[i64](BUDGET_SLICE) { cast[i32](given) } else { BUDGET_SLICE }
    state.slice = slice
    lua.lua_sethook(thread, budget_hook, budget_mask(&vm.host.lines), slice)
}

/** The events budget_hook is called for: lines too, with a line hook set. */
budget_mask :: fn(lines : ptr[LineHook]) -> i32 {
    return if lines.run is_some { lua.LUA_MASKCOUNT | lua.LUA_MASKLINE } else { lua.LUA_MASKCOUNT }
}

/**
 * Ends the budget start_budget put vm under: no budget, and thread's hook taken off. Whether budget_hook yielded
 * stays for take_budget_yield.
 *
 * @param thread The thread given to start_budget.
 */
end_budget :: fn(vm : ptr[mut Vm], thread : ptr[mut lua.lua_State]) {
    state := &vm.host.budget
    state.reserve = 0
    state.slice = 0
    state.yielder = null
    lua.lua_setbudget(vm.L, lua.LUA_NOBUDGET)
    lua.lua_setbudgetmark(vm.L, lua.LUA_NOBUDGET)
    lua.lua_sethook(thread, null, 0, 0)
}

/** Whether budget_hook yielded the budget's yielder since the last call (or start_budget); clears it. */
take_budget_yield :: fn(vm : ptr[mut Vm]) -> bool {
    state := &vm.host.budget
    yielded := state.yielded
    state.yielded = false
    return yielded
}

/**
 * The steps left of vm's budget, reserve included (lua_getbudget): 0 once it's exhausted, LUA_NOBUDGET (negative)
 * with no budget.
 */
budget_left :: fn(vm : ptr[mut Vm]) -> i64 {
    return lua.lua_getbudget(vm.L)
}

/**
 * Puts vm's budget aside, leaving no budget, for host code that runs Lua outside it (value.hsc's call, from a host
 * function inside a budgeted run); restore_budget puts it back. Threads keep their hooks, which do nothing with no
 * budget.
 */
pause_budget :: fn(vm : ptr[mut Vm]) -> SavedBudget {
    saved := SavedBudget.{budget = lua.lua_getbudget(vm.L), mark = lua.lua_getbudgetmark(vm.L), state = vm.host.budget}
    vm.host.budget = BudgetState.{reserve = 0, yielder = null, yielded = false, slice = 0}
    lua.lua_setbudget(vm.L, lua.LUA_NOBUDGET)
    lua.lua_setbudgetmark(vm.L, lua.LUA_NOBUDGET)
    return saved
}

/**
 * Puts back the budget pause_budget put aside, as it was then: the steps the code run in between took aren't charged
 * to it.
 */
restore_budget :: fn(vm : ptr[mut Vm], saved #escaping : SavedBudget) {
    vm.host.budget = saved.state
    lua.lua_setbudget(vm.L, saved.budget)
    lua.lua_setbudgetmark(vm.L, saved.mark)
}

/**
 * Closes thread (lua_closethread from vm's main thread: its pending to-be-closed variables' __close run, as
 * coroutine.close) under a budget of steps and its reserve, with no yielder, since a __close run this way can't yield:
 * a __close that runs past budget plus reserve fails with "budget exceeded" (the rest are still closed, each failing
 * as fast while the budget stays exhausted). Whatever budget vm was under is put aside meanwhile and restored after.
 *
 * @param steps The steps the __close methods may take together (and the reserve on top); null for no budget, for
 *     trusted code only.
 * @return lua_closethread's: LUA_OK, or the status of the last error a __close raised (or the one that killed the
 *     thread), its error object on thread's top. Raises only what lua_closethread raises.
 */
close_thread_budgeted :: fn(
    vm : ptr[mut Vm],
    thread #escaping : ptr[mut lua.lua_State],
    steps : i64?
) -> Result[i32, lua.Thrown] {
    saved := pause_budget(vm)
    start_budget(vm, thread, steps, false)
    result := lua.lua_closethread(thread, vm.L)
    end_budget(vm, thread)
    restore_budget(vm, saved)
    return result
}

/**
 * The budget's count hook (LUA_MASKCOUNT, every slice instructions) on a budget's thread and the coroutines it makes
 * (lua_newthread copies the hook). The VM and the library charge the budget themselves; the hook only yields the
 * budget's yielder (BudgetState.yielder) once no more than the reserve is left, where that thread can yield, and
 * marks it (take_budget_yield).
 *
 * start_budget sets the budget's mark (lua_setbudgetmark) at the reserve, so the hook runs at the very instruction
 * the budget is spent at, on whichever thread that is (a coroutine fresh from lua_newthread, which would reach its own
 * count only after a slice, included); it takes the mark away then. On another thread than the yielder (a coroutine
 * of the script's) it sets the yielder's count to 1, so that the yielder's hook runs at its very next instruction,
 * once the coroutine gives control back: a script spending its budget in coroutines, which run between few
 * instructions of its own, is yielded at once. On the yielder where it can't yield (a comparator), it puts its count
 * back to the slice, and tries again at the next. With no budget (LUA_NOBUDGET: a coroutine resumed outside a
 * budgeted run) or no yielder it does nothing more: the VM raises "budget exceeded" once the reserve is spent.
 *
 * With a line hook set (debug.hsc) it's called for lines too, and yields the script at one the hook stops it at.
 */
budget_hook :: fn(L : ptr[mut lua.lua_State], ar : ptr[mut lua.lua_Debug]) -> Result[void, lua.Thrown] {
    if ar.event == lua.LUA_HOOKLINE {
        if stops_at_line(L, ar)? {
            _ = lua.lua_yield(L, 0)?
        }
        return .Ok
    }
    budget := lua.lua_getbudget(L)
    if budget < 0 {
        return .Ok
    }
    state := &host_of(L).budget
    if budget > state.reserve {
        return .Ok
    }
    lua.lua_setbudgetmark(L, lua.LUA_NOBUDGET)
    yielder := state.yielder or_return .Ok
    if yielder != L {
        if lua.lua_gethookcount(yielder) != 1 {
            lua.lua_sethook(yielder, budget_hook, budget_mask(&host_of(L).lines), 1)
        }
        return .Ok
    }
    if lua.lua_isyieldable(L) != 0 {
        state.yielded = true
        _ = lua.lua_yield(L, 0)?
        return .Ok
    }
    if lua.lua_gethookcount(L) != state.slice && state.slice > 0 {
        lua.lua_sethook(L, budget_hook, budget_mask(&host_of(L).lines), state.slice)
    }
    return .Ok
}
