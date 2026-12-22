package lua

import runtime from "base:runtime"
import testing from "std:testing"
import time from "std:time"

/*
 * What lua_host's budgets stand on (plan 3.2, "An instruction budget per frame"): the state's budget (lua_setbudget,
 * lua_getbudget), one count every thread charges, and a count hook that yields the running thread, which the next
 * lua_resume picks up mid-instruction (luaV_finishOp, unroll), inside metamethods, pcall and to-be-closed variables.
 * The scripts' results are C Lua 5.5.1's (lua.exe of the reference build), which runs them with no hook.
 */

/** Marks thread L in its extra space as one budget_yield_hook yields; threads made later copy the main thread's. */
mark_budgeted :: fn(L : ptr[mut lua_State]) {
    cast[ptr[mut u8]](lua_getextraspace(L))^ = 1
}

/**
 * A count hook yielding the thread it runs on when that thread is marked (mark_budgeted) and can yield; elsewhere
 * (another coroutine, a call that can't yield) it does nothing.
 */
budget_yield_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    if cast[ptr[mut u8]](lua_getextraspace(L))^ == 1 && lua_isyieldable(L) != 0 {
        _ = lua_yield(L, 0)?
    }
    return .Ok
}

/** What run_sliced saw: the yields, the final status and the results' count. */
SlicedRun :: struct {
    yields : i32,
    status : i32,
    results : i32,
}

/**
 * Loads text as chunk "=name" on a new thread of L and resumes it till it ends, with a count hook yielding it every
 * count instructions (none when count is 0). The thread is left on L's top, its results or error on its own top.
 */
run_sliced :: fn(L : ptr[mut lua_State], text #escaping : string, name #escaping : string, count : i32) -> SlicedRun {
    co := test_ok(lua_newthread(L))
    run := SlicedRun.{yields = 0, status = api_load(co, text, name), results = 0}
    if run.status != LUA_OK {
        return run
    }
    mark_budgeted(co)
    if count > 0 {
        lua_sethook(co, budget_yield_hook, LUA_MASKCOUNT, count)
    }
    loop {
        nres : i32 = 0
        run.status = test_ok(lua_resume(co, L, 0, &nres))
        run.results = nres
        if run.status != LUA_YIELD {
            break
        }
        testing_assert(nres == 0, "a hook yields no values")
        run.yields += 1
    }
    return run
}

/** testing's abort for a broken invariant of a helper. */
testing_assert :: fn(condition : bool, message : string) {
    if !condition {
        abort_state(message)
    }
}

/** A chunk calling every metamethod, pcall, a to-be-closed variable and a coroutine of its own, as one string. */
METAMETHOD_SCRIPT : string :
    \\local function work(n) local s = 0 for i = 1, n do s = s + i end return s end
    \\local mt = {}
    \\mt.__add = function(a, b) return a.v + b.v + work(10) end
    \\mt.__index = function(t, k) return k .. work(5) end
    \\mt.__newindex = function(t, k, v) rawset(t, k, v * work(3)) end
    \\mt.__concat = function(a, b) return "c" .. work(4) end
    \\mt.__lt = function(a, b) return work(6) > 0 end
    \\mt.__le = function(a, b) return work(6) < 0 end
    \\mt.__eq = function(a, b) return work(7) > 0 end
    \\mt.__len = function(a) return work(8) end
    \\mt.__unm = function(a) return -work(9) end
    \\mt.__call = function(self, x) return x + work(2) end
    \\local a = setmetatable({v = 1}, mt)
    \\local b = setmetatable({v = 2}, mt)
    \\local r = {}
    \\r[#r + 1] = a + b
    \\r[#r + 1] = a.foo
    \\a.bar = 2
    \\r[#r + 1] = rawget(a, "bar")
    \\r[#r + 1] = a .. b
    \\r[#r + 1] = tostring(a < b)
    \\r[#r + 1] = tostring(a <= b)
    \\r[#r + 1] = tostring(a == b)
    \\r[#r + 1] = #a
    \\r[#r + 1] = -a
    \\r[#r + 1] = a(100)
    \\local ok, v = pcall(work, 20)
    \\r[#r + 1] = tostring(ok) .. v
    \\local ok2, e = pcall(function() work(10) error("late") end)
    \\r[#r + 1] = tostring(ok2) .. e
    \\local ok3, e3 = pcall(function() return a + nil end)
    \\r[#r + 1] = tostring(ok3)
    \\local s = 0
    \\for _, x in ipairs({1, 2, 3, 4}) do s = s + x end
    \\r[#r + 1] = s
    \\do
    \\  local closed = 0
    \\  do local x <close> = setmetatable({}, {__close = function() closed = work(3) end}) work(5) end
    \\  r[#r + 1] = closed
    \\end
    \\local co = coroutine.wrap(function() for i = 1, 3 do coroutine.yield(i * work(2)) end end)
    \\r[#r + 1] = co() + co() + co()
    \\r[#r + 1] = select("#", table.unpack({1, 2, 3}))
    \\r[#r + 1] = string.rep("x", 3, work(1) .. "")
    \\return table.concat(r, ",")

/** METAMETHOD_SCRIPT's result in lua.exe, its chunk named "=mm". */
METAMETHOD_RESULT : string : "58,foo15,12,c10,true,false,true,36,-45,103,true210,falsemm:29: late,false,10,6,18,3,x1x1x"

/* A count hook yielding at every instruction, and every few, leaves the script's results as C Lua gives them. */
hook_yields_resume_mid_instruction #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    plain := run_sliced(L, METAMETHOD_SCRIPT, "=mm", 0)
    testing.require_eq(t, plain.status, LUA_OK, "it runs with no hook")?
    co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
    testing.expect_eq(t, api_str(test_ok(lua_tostring(co, -1))), METAMETHOD_RESULT, "C Lua's result")
    testing.expect_eq(t, plain.yields, 0, "no hook, no yields")
    test_done(lua_settop(L, 0))
    counts :: i32.[1, 2, 3, 7, 100]
    for count in counts {
        sliced := run_sliced(L, METAMETHOD_SCRIPT, "=mm", count)
        testing.expect_eq(t, sliced.status, LUA_OK, "it runs to its end, yielding")
        sco := testing.require_some(t, lua_tothread(L, -1), "the thread")?
        testing.expect_eq(t, api_str(test_ok(lua_tostring(sco, -1))), METAMETHOD_RESULT, "the same result")
        testing.expect_gt(t, sliced.yields, 0, "it yielded")
        if count == 1 {
            testing.note(t, "% yields at a count of 1", sliced.yields)
        }
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/*
 * An error after a hook's yield inside pcall is caught by that pcall (precover), and one outside it kills the thread.
 */
hook_yields_keep_errors_where_they_belong #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    code : string :
        \\local n = 0
        \\for i = 1, 3 do
        \\  local ok, e = pcall(function() for j = 1, 10 do n = n + j end error("e" .. i, 0) end)
        \\  n = n + #e
        \\end
        \\for j = 1, 10 do n = n + 1 end
        \\error("end " .. n, 0)
    // lua.exe: the pcalls catch e1, e2, e3; n = 3 * 55 + 3 * 2 + 10
    sliced := run_sliced(L, code, "=pe", 1)
    testing.expect_eq(t, sliced.status, LUA_ERRRUN, "the last error ends it")
    co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
    testing.expect_eq(t, api_str(test_ok(lua_tostring(co, -1))), "end 181", "after the caught ones")
    testing.expect_gt(t, sliced.yields, 100, "yielding at every instruction")
    return .Ok
}

/*
 * A yield the hook can't make (inside a C function's call of Lua with no continuation: table.sort's comparator,
 * gsub's replacement) is skipped, and the thread yields at the first count where it can.
 */
hook_skips_where_the_thread_cannot_yield #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    code : string :
        \\local t = {5, 3, 9, 1, 7}
        \\table.sort(t, function(a, b) local x = 0 for i = 1, 5 do x = x + i end return a < b end)
        \\local g = string.gsub("abc", "%w", function(c) local x = 0 for i = 1, 5 do x = x + i end return c:upper() end)
        \\return table.concat(t, " ") .. " " .. g
    sliced := run_sliced(L, code, "=sg", 1)
    testing.expect_eq(t, sliced.status, LUA_OK, "it ends")
    co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
    testing.expect_eq(t, api_str(test_ok(lua_tostring(co, -1))), "1 3 5 7 9 ABC", "as lua.exe")
    testing.expect_gt(t, sliced.yields, 0, "it yielded outside the comparator")
    return .Ok
}

/* lua_setbudget and lua_getbudget: no budget at first, negative values read back as LUA_NOBUDGET. */
sets_and_reads_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "a state starts with no budget")
    lua_setbudget(L, 5000)
    testing.expect_eq(t, lua_getbudget(L), 5000, "set")
    lua_setbudget(L, 0)
    testing.expect_eq(t, lua_getbudget(L), 0, "spent")
    lua_setbudget(L, -42)
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "any negative value is no budget")
    co := test_ok(lua_newthread(L))
    lua_setbudget(co, 77)
    testing.expect_eq(t, lua_getbudget(L), 77, "one budget for all the state's threads")
    return .Ok
}

/*
 * A coroutine's library work charges the state's one budget: a coroutine is no way out of it. Once string.find has
 * spent the budget, its "budget exceeded" goes through the pcall and the coroutine's resume uncaught (lua_setbudget).
 */
coroutines_charge_the_one_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    code : string :
        \\local s = string.rep(("a"):rep(1000), 100) -- 100 copies: string.rep charges each (LIBCOPY_STEPS)
        \\local co = coroutine.wrap(function() return pcall(string.find, s, ".-b") end)
        \\local ok, e = co()
        \\local t = {} for i = 1, 5000 do t[i] = -i end
        \\local ok2, e2 = pcall(table.sort, t)
        \\return tostring(ok) .. " " .. tostring(e) .. " " .. tostring(ok2) .. " " .. tostring(e2)
    lua_setbudget(L, 50000)
    testing.require_eq(t, api_run(L, code, "=cb"), LUA_ERRRUN, "it fails")?
    testing.expect_eq(t, api_top_text(L), "cb:3: budget exceeded", "raised through pcall and wrap")
    testing.expect_eq(t, lua_getbudget(L), 0, "and the budget is spent")
    return .Ok
}

/**
 * Starts n threads of L, each running a function that yields from a C function (as lua_host's await does) with a few
 * locals live, and gives the bytes the collector counts after they're all suspended, less the bytes before.
 */
suspended_threads_bytes :: fn(L : ptr[mut lua_State], n : i32) -> i64 {
    code : string :
        \\local yield = ...
        \\return function(a)
        \\  local b, c = a + 1, {a}
        \\  local v = yield(b)
        \\  return v + b + #c
        \\end
    testing_assert(api_load(L, code, "=th") == LUA_OK, "the chunk loads")
    lua_pushcfunction(L, yield_from_c)
    test_done(lua_call(L, 1, 1))
    test_done(lua_createtable(L, n, 0))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    before := gc_bytes(L)
    for i in 1..=n {
        co := test_ok(lua_newthread(L))
        lua_pushvalue(L, -3)
        lua_xmove(L, co, 1)
        lua_pushinteger(co, cast[lua_Integer](i))
        nres : i32 = 0
        testing_assert(test_ok(lua_resume(co, L, 1, &nres)) == LUA_YIELD, "it suspends")
        test_done(lua_pop(co, nres))
        test_done(lua_rawseti(L, -2, cast[lua_Integer](i)))
    }
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    return gc_bytes(L) - before
}

/** A C function yielding its arguments, as lua_host's await yields. */
yield_from_c :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return lua_yield(L, lua_gettop(L))
}

/** The bytes L's collector counts. */
gc_bytes :: fn(L : ptr[mut lua_State]) -> i64 {
    kb := test_ok(lua_gc(L, LUA_GCCOUNT))
    b := test_ok(lua_gc(L, LUA_GCCOUNTB))
    return cast[i64](kb) * 1024 + cast[i64](b)
}

/* A thread suspended in a C function's yield costs its stack and CallInfos: about a kilobyte, as in C (plan 3.2). */
measures_a_suspended_thread #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    n :: 10000
    bytes := suspended_threads_bytes(L, n)
    each := bytes / n
    testing.note(t, "% suspended threads: % bytes, % each", n, bytes, each)
    testing.expect_lt(t, each, 2048, "about a kilobyte each")
    return .Ok
}

/*
 * A count hook of N, set again before each resume and yielding at every event, yields every N instructions
 * (luaG_traceexec, an `// Upstream` change): upstream kept the hook-yield mark past the resumed instruction when
 * lua_sethook reset the count, and skipped every other event.
 */
hook_yields_at_every_count_event #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    // 100000 iterations of ADD and FORLOOP: 200000 instructions (lua.exe: a count hook of 1000 runs 200 times)
    sliced := run_sliced(L, "local s = 0 for i = 1, 100000 do s = s + i end return s", "=loop", 1000)
    testing.expect_eq(t, sliced.status, LUA_OK, "it ends")
    testing.expect_ge(t, sliced.yields, 199, "a yield every 1000 instructions")
    testing.expect_le(t, sliced.yields, 201, "a yield every 1000 instructions")
    return .Ok
}

/** A count hook that does nothing: with it a thread's instructions charge the state's budget (luaG_traceexec). */
noop_count_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    return .Ok
}

/**
 * Loads text as chunk "=name" on a new thread of L and resumes it till it ends under a budget of budget steps (set
 * before the first resume), with a count hook of count: budget_yield_hook when yielding (yielding the thread every
 * count instructions, as lua_host's runs are sliced), noop_count_hook otherwise. The thread is left on L's top, its
 * results or error on its own top; the budget is LUA_NOBUDGET again.
 */
run_budgeted :: fn(
    L : ptr[mut lua_State],
    text #escaping : string,
    name #escaping : string,
    budget : i64,
    count : i32,
    yielding : bool
) -> SlicedRun {
    co := test_ok(lua_newthread(L))
    run := SlicedRun.{yields = 0, status = api_load(co, text, name), results = 0}
    if run.status != LUA_OK {
        return run
    }
    if yielding {
        mark_budgeted(co)
        lua_sethook(co, budget_yield_hook, LUA_MASKCOUNT, count)
    }
    else {
        lua_sethook(co, noop_count_hook, LUA_MASKCOUNT, count)
    }
    lua_setbudget(L, budget)
    loop {
        nres : i32 = 0
        run.status = test_ok(lua_resume(co, L, 0, &nres))
        run.results = nres
        if run.status != LUA_YIELD {
            break
        }
        run.yields += 1
    }
    lua_setbudget(L, LUA_NOBUDGET)
    return run
}

/** The integer global name of L's state (0 when it isn't one). */
global_integer :: fn(L : ptr[mut lua_State], name : string) -> lua_Integer {
    _ = test_ok(lua_getglobal(L, name))
    n := lua_tointeger(L, -1)
    test_done(lua_pop(L, 1))
    return n
}

/** The string on thread co's top, "(not a string)" when it isn't one. */
thread_top_text :: fn(co : ptr[mut lua_State]) -> string {
    if lua_type(co, -1) != LUA_TSTRING {
        return "(not a string)"
    }
    return api_str(test_ok(lua_tostring(co, -1)))
}

/** Whether text ends with suffix. */
text_ends_with :: fn(text : string, suffix : string) -> bool {
    a := string_bytes(text)
    b := string_bytes(suffix)
    if b.count > a.count {
        return false
    }
    for i in 0..<b.count {
        j := a.count - b.count + i
        if j >= a.count || a[j] != b[i] {
            return false
        }
    }
    return true
}

/**
 * Scripts that catch errors in a loop, each bounded (200 catches) so that it ends either way: with the budget
 * exhausted nothing catches "budget exceeded", so each fails at its first catch, n (the catches) staying 0. xpcall's
 * handler can't run either (its first instruction raises), so it fails with "error in error handling" (LUA_ERRERR).
 */
CATCHING_SCRIPTS :: string.[
    "n = 0 for k = 1, 200 do pcall(function() while true do end end) n = n + 1 end",
    "n = 0 for k = 1, 200 do xpcall(function() while true do end end, function(m) return m end) n = n + 1 end",
    "n = 0 coroutine.wrap(function() for k = 1, 200 do pcall(function() while true do end end) n = n + 1 end end)()",
    "n = 0 for k = 1, 200 do coroutine.resume(coroutine.create(function() while true do end end)) n = n + 1 end",
    "n = 0 table.sort({2, 1}, function(a, b) for k = 1, 200 do pcall(function() while true do end end) n = n + 1 end return a < b end)",
    "n = 0 for k = 1, 200 do local co = coroutine.create(function() local x <close> = setmetatable({}, {__close = function() while true do end end}) coroutine.yield() end) coroutine.resume(co) coroutine.close(co) n = n + 1 end",
    "n = 0 for k = 1, 200 do pcall(function() local x <close> = setmetatable({}, {__close = function() while true do end end}) while true do end end) n = n + 1 end"
]

/*
 * Once the budget is exhausted no protected call catches an error (lua_setbudget): pcall, xpcall, a coroutine's
 * resume and close, a pcall inside a coroutine, in a comparator, or one whose __close spins. Each script spins inside
 * the protected call until the budget is spent; the first catch then fails the script. Before the fix each pcall
 * caught "budget exceeded" and the loop went on, unbounded but for the 200 here.
 */
exhausted_budget_is_uncatchable #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    for code, i in CATCHING_SCRIPTS {
        run := run_budgeted(L, code, "=catch", 20000, 1000, false)
        co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
        message := thread_top_text(co)
        if i == 1 {
            testing.expect_eq(t, run.status, LUA_ERRERR, "xpcall's handler fails too")
            testing.expect_eq(t, message, "error in error handling", "the handler's error")
        }
        else {
            testing.expect_eq(t, run.status, LUA_ERRRUN, "the script fails")
            testing.expect(t, text_ends_with(message, "budget exceeded"), "the budget's error")
        }
        testing.expect_eq(t, global_integer(L, "n"), 0, "nothing caught it")
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/*
 * A pcall interrupted by a hook's yield, as in lua_host's sliced runs, recovers from an error through precover; with
 * the budget exhausted it doesn't, and the error ends the thread.
 */
exhausted_budget_is_uncatchable_across_yields #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    run := run_budgeted(L, CATCHING_SCRIPTS[0], "=catch", 20000, 100, true)
    co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
    testing.expect_eq(t, run.status, LUA_ERRRUN, "it fails")
    testing.expect_eq(t, thread_top_text(co), "catch:1: budget exceeded", "the budget's")
    testing.expect_gt(t, run.yields, 100, "yielding inside the pcall")
    testing.expect_eq(t, global_integer(L, "n"), 0, "nothing caught it")
    return .Ok
}

/* With no protected call on the thread to raise to, a host's own lua_pcall still gives the status, budget spent. */
exhausted_budget_leaves_the_hosts_pcall_a_status #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    lua_setbudget(L, 0)
    testing.expect(t, lua_budgetspent(L), "spent")
    testing.expect_eq(t, api_run(L, "error('x', 0)", "=base"), LUA_ERRRUN, "a status, not a raise")
    testing.expect_eq(t, api_top_text(L), "x", "its error")
    lua_setbudget(L, LUA_NOBUDGET)
    testing.expect(t, !lua_budgetspent(L), "no budget")
    return .Ok
}

/*
 * Every instruction of a hooked thread is charged, a coroutine's too however short it runs: a new coroutine's count
 * starts afresh (lua_newthread), and before the fix each one ran up to a count's worth (999 here) uncharged, nested
 * ones multiplying it. Each increment of total is 4 instructions or more, so a budget of 20000 buys fewer than 5000.
 */
coroutines_charge_every_instruction #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    scripts :: string.[
        "total = 0 for i = 1, 1000 do coroutine.wrap(function() for j = 1, 200 do total = total + 1 end end)() end",
        "total = 0 local wrap = coroutine.wrap for i = 1, 100 do wrap(function() for k = 1, 100 do wrap(function() for j = 1, 200 do total = total + 1 end end)() end end)() end"
    ]
    for code, i in scripts {
        run := run_budgeted(L, code, "=co", 20000, 1000, false)
        co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
        testing.expect_eq(t, run.status, LUA_ERRRUN, "it runs out")
        testing.expect(t, text_ends_with(thread_top_text(co), "budget exceeded"), "the budget's")
        total := global_integer(L, "total")
        testing.expect_lt(t, total, 5000, "at most what the budget buys")
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/*
 * Allocating charges the budget a step per LUAI_BUDGETBYTES bytes: one string.rep of 4 MB is 262144 steps, past a
 * budget of 100000, though it's a few instructions. Before the fix it ran, and the concatenations after it too.
 */
allocations_charge_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    // 4 MB in 1024 copies of 4 KB, so the copies (LIBCOPY_STEPS) charge little and the bytes most
    code :: "made = 0 local s = string.rep(('x'):rep(4096), 1 << 10) made = 1 for i = 1, 100 do local u = s .. s end"
    run := run_budgeted(L, code, "=bytes", 100000, 1000, false)
    co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
    testing.expect_eq(t, run.status, LUA_ERRRUN, "it runs out")
    testing.expect_eq(t, thread_top_text(co), "bytes:1: budget exceeded", "at the instruction after string.rep")
    testing.expect_eq(t, global_integer(L, "made"), 0, "string.rep's result isn't stored")
    test_done(lua_settop(L, 0))
    // with room, the bytes are charged: 4 MB, a step per LUAI_BUDGETBYTES
    lua_setbudget(L, 10000000)
    testing.require_eq(t, api_run(L, "local s = string.rep('x', 1 << 22) return #s", "=rep"), LUA_OK, "it runs")?
    spent := 10000000 - lua_getbudget(L)
    testing.note(t, "string.rep of 4 MB charged % steps", spent)
    testing.expect_ge(t, spent, cast[i64]((1 << 22) / LUAI_BUDGETBYTES), "a step per LUAI_BUDGETBYTES bytes")
    lua_setbudget(L, LUA_NOBUDGET)
    return .Ok
}

/*
 * table.move, insert, remove, concat and unpack charge a step per element, before the work: a huge range raises at
 * once, with no hook (one instruction, a C loop). Before the fix table.move over 2^50 empty slots never ended.
 */
table_functions_charge_their_elements #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    scripts :: string.[
        "table.move({}, 1, 1 << 50, 2)",
        "table.move({}, 1, 1 << 50, 1, {})",
        "local t = setmetatable({}, {__len = function() return 1 << 40 end}) table.insert(t, 1, 0)",
        "local t = setmetatable({}, {__len = function() return 1 << 40 end}) table.remove(t, 1)",
        "local t = setmetatable({}, {__index = function() return 'x' end}) return table.concat(t, '', 1, 1 << 40)",
        "return table.unpack({}, 1, 5000)"
    ]
    for code, i in scripts {
        lua_setbudget(L, 1000)
        testing.expect_eq(t, api_run(L, code, "=tab"), LUA_ERRRUN, "it runs out")
        testing.expect_eq(t, api_top_text(L), "budget exceeded", "the budget's, raised in the library")
        testing.expect_eq(t, lua_getbudget(L), 0, "spent")
        test_done(lua_settop(L, 0))
    }
    lua_setbudget(L, 1000)
    testing.require_eq(t, api_run(L, "local t = table.move({1, 2, 3}, 1, 3, 2) return #t", "=small"), LUA_OK, "fits")?
    testing.expect_eq(t, lua_tointeger(L, -1), 4, "moved")
    testing.expect_le(t, lua_getbudget(L), 1000 - 3, "a step per element")
    lua_setbudget(L, LUA_NOBUDGET)
    return .Ok
}

/**
 * What L's state's budget spent running code (as chunk "=lib") from a budget of 100000000, which code must not
 * exhaust; -1 if code raised.
 */
spent_on :: fn(L : ptr[mut lua_State], code #escaping : string) -> i64 {
    lua_setbudget(L, 100000000)
    status := api_run(L, code, "=lib")
    spent := 100000000 - lua_getbudget(L)
    lua_setbudget(L, LUA_NOBUDGET)
    test_done(lua_settop(L, 0))
    return if status == LUA_OK { spent } else { -1 }
}

/*
 * The string library's loops that write a byte or a value at a time charge a step for each (LIBCOPY_STEPS), more for
 * %q's bytes, string.format's conversions and utf8.char's arguments, before the work, beside what their allocations
 * charge: string.rep of one byte took 3.2 ns a copy, and was charged 1/8 of a step (about 0.3 ns) by its bytes alone.
 */
string_functions_charge_their_loops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    testing.expect_ge(t, spent_on(L, "string.rep('x', 1000000)"), 1000000, "string.rep: a step per copy")
    testing.expect_ge(t, spent_on(L, "string.rep('x', 500000, ',')"), 1000000, "and per separator")
    big :: spent_on(L, "string.rep(('x'):rep(1000), 1000)")
    testing.expect_lt(t, big, 1000000, "fewer for long copies, which mem_copy makes fast")
    testing.expect_ge(t, big, 1000000 / cast[i64](LUAI_BUDGETBYTES), "their bytes still charged")
    // no collection from here, which would shrink the stack the unpacked values grew, and charge its regrowth again
    s :: "S = ('ab'):rep(5000) T = {} for i = 1, 5000 do T[i] = 65 end collectgarbage('stop')"
    testing.require_eq(t, api_run(L, s, "=setup"), LUA_OK, "the setup")?
    test_done(lua_settop(L, 0))
    // table.unpack's own steps, apart: its first runs grow the stack (which charges its bytes), later ones don't
    unpacked := spent_on(L, "table.unpack(T)")
    for i in 0..<3 {
        unpacked = min(unpacked, spent_on(L, "table.unpack(T)"))
    }
    testing.expect_ge(t, spent_on(L, "string.char(table.unpack(T))") - unpacked, 5000, "string.char: a step per value")
    testing.expect_ge(t, spent_on(L, "string.byte(S, 1, -1)"), 10000, "string.byte: a step per value")
    testing.expect_ge(t, spent_on(L, "utf8.char(table.unpack(T))") - unpacked, 5000 * 10, "utf8.char: UTFCHAR_STEPS")
    testing.expect_ge(t, spent_on(L, "string.format('%q', S)"), 10000 * 2, "%q: QUOTE_STEPS a byte")
    testing.expect_ge(t, spent_on(L, "string.format(S)"), 10000, "a format's bytes")
    items :: spent_on(L, "string.format(('%d'):rep(1000), table.unpack(T, 1, 1000))")
    testing.expect_ge(t, items, 1000 * cast[i64](FORMAT_ITEM_STEPS), "a format's conversions")
    packing :: spent_on(L, "string.pack(('i4'):rep(1000), table.unpack(T, 1, 1000))")
    testing.expect_ge(t, packing, 1000 * cast[i64](PACK_ITEM_STEPS), "string.pack: PACK_ITEM_STEPS an option")
    unpacking :: spent_on(L, "string.unpack(('i4'):rep(1000), ('x'):rep(4000))")
    testing.expect_ge(t, unpacking, 1000 * cast[i64](PACK_ITEM_STEPS), "string.unpack: PACK_ITEM_STEPS an option")
    tried :: spent_on(L, "string.gsub(S, 'c', 'x')")
    testing.expect_ge(t, tried, 10000 * cast[i64](GSUB_STEPS), "string.gsub: GSUB_STEPS a position")
    replaced :: spent_on(L, "string.gsub(S, 'a', 'x')")
    testing.expect_ge(t, replaced - tried / 2, 5000 * cast[i64](GSUB_MATCH_STEPS), "and GSUB_MATCH_STEPS a match")
    testing.expect_ge(t, spent_on(L, "table.concat(T)"), 5000 * cast[i64](CONCAT_STEPS), "table.concat")
    // charged before the work: a budget short of it raises in the library, before the copies
    lua_setbudget(L, 100000)
    testing.expect_eq(t, api_run(L, "made = 0 local s = string.rep('x', 1 << 20) made = 1", "=rep"), LUA_ERRRUN, "out")
    testing.expect_eq(t, api_top_text(L), "budget exceeded", "the budget's, raised in string.rep")
    testing.expect_eq(t, global_integer(L, "made"), 0, "no result")
    lua_setbudget(L, LUA_NOBUDGET)
    return .Ok
}

/* lua_sethostdata and lua_gethostdata: one pointer for the whole state, null at first, the same from every thread. */
sets_and_reads_the_host_data #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    testing.expect(t, lua_gethostdata(L) == null, "none at first")
    co := test_ok(lua_newthread(L))
    anchor := runtime.new(i32)
    defer runtime.free(anchor)
    lua_sethostdata(co, cast[rawptr](anchor))
    testing.expect(t, lua_gethostdata(L) == cast[rawptr](anchor), "the same from the main thread")
    lua_sethostdata(L, null)
    testing.expect(t, lua_gethostdata(co) == null, "cleared")
    return .Ok
}

/*
 * L7's charges for work that grows with its input (plan 9.5): each script below takes far more than a budget of 100000
 * steps on the setup's 10 MB strings, its __index chain or its small inputs called many times, and is charged for it,
 * before the work where the work is one loop (a full collection is charged as allocations are, after it: the next
 * instruction raises). Before the fixes each ran to its end on that budget, its instructions charged too (utf8.len of
 * 10 MB was charged nothing, a float's conversion 16 steps whatever its digits, a call's first LUAI_BUDGETSTEP pattern
 * steps were free...).
 */
GROWING_SETUP : string :
    \\S = ('a'):rep(10000000) T = ('a'):rep(9999999) .. 'a' U = ('a'):rep(9999999) .. 'b'
    \\C = ('\x80'):rep(10000000) D = ('0'):rep(10000000) .. '1'
    \\t1 = {[S] = 1}
    \\local c = {} for i = 1, 1999 do c = setmetatable({}, {__index = c, __newindex = c}) end c0 = c
    \\F = ('a'):rep(1000) T20 = {} for i = 1, 20 do T20[i] = 21 - i end

/** Scripts of GROWING_SETUP's that each take more than 100000 steps, and what's charged in each. */
GROWING_SCRIPTS :: string.[
    "utf8.len(S)",
    "utf8.offset(S, 9999999)",
    "utf8.offset(S, -9999999)",
    "utf8.offset(C, 0, #C)",
    "utf8.codepoint(S, 1, 900000)",
    "local f = utf8.codes('a') f(C, 0)",
    "local f = utf8.codes('a') f('a', D)",
    "local b = (S == T)",
    "local b = (S < U)",
    "local b = (S <= U)",
    "rawequal(S, T)",
    "local x = t1[T]",
    "rawget(t1, T)",
    "t1[T] = 2",
    "rawset(t1, T, 2)",
    "next(t1, T)",
    "tonumber(D)",
    "tonumber(D, 10)",
    "math.floor(D)",
    "math.tointeger(D)",
    "local x = D + 1",
    "for i = 1, D do break end",
    "string.unpack('z', S)",
    "for i = 1, 100 do string.format('%.99f', 1e308) end",
    "for i = 1, 1000 do string.format('%.17g', 1e-300) end",
    "for i = 1, 1000 do tostring(1e300) end",
    "for i = 1, 1000 do local s = 1e-300 .. '' end",
    "for i = 1, 100 do local x = c0.zz end",
    "for i = 1, 100 do c0.zz = i end",
    "for i = 1, 1000 do string.find(F, 'b') end",
    "for i = 1, 1000 do string.find(F, 'b', 1, true) end",
    "for i = 1, 1000 do for x in string.gmatch(F, 'b') do end end",
    "for i = 1, 1000 do string.gsub(F, 'b', '') end",
    "for i = 1, 1000 do table.sort(T20) end",
    "collectgarbage()"
]

growing_work_charges_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    testing.require_eq(t, api_run(L, GROWING_SETUP, "=setup"), LUA_OK, "the setup")?
    test_done(lua_settop(L, 0))
    for code in GROWING_SCRIPTS {
        run := run_budgeted(L, code, "=grow", 100000, 1000000, false)
        co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
        testing.expect_eq(t, run.status, LUA_ERRRUN, code)
        testing.expect(t, text_ends_with(thread_top_text(co), "budget exceeded"), code)
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/*
 * A failed allocation under the memory cap runs a full collection, charged for the bytes it goes over: before the fix
 * a loop of failing concatenations under a cap ran one each time for a few steps (53 ms each over 76 MB of small
 * tables), and all 100 ran on a budget of 100000. Now the first spends it, and the memory error that follows isn't
 * caught.
 */
failed_allocations_charge_their_collections #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    // 200000 small tables for each collection to go over, about 15 MB
    setup :: "B = {} for i = 1, 200000 do B[i] = {i} end S = ('a'):rep(10000000)"
    testing.require_eq(t, api_run(L, setup, "=setup"), LUA_OK, "the setup")?
    test_done(lua_settop(L, 0))
    lua_setmemlimit(L, lua_memusage(L) + 5000000)
    code :: "n = 0 for i = 1, 100 do n = n + 1 pcall(function() return S .. S end) end"
    run := run_budgeted(L, code, "=cap", 100000, 1000000, false)
    testing.expect_ne(t, run.status, LUA_OK, "out of budget")
    testing.expect_lt(t, global_integer(L, "n"), 3, "stopped at the first failure, or the second")
    lua_setmemlimit(L, 0)
    return .Ok
}

/*
 * Keys that all fall in one chain of a hash part: integer and float keys hash with no seed (ltable.hsc's hashint and
 * l_hashfloat), so a script can choose them. In a hash part of 32768 nodes the integers j * M and the floats
 * (2^30 + j * M) / 2^31 (whose hash is 2^30 + j * M) all have one main position each; P and PF are the same in 4096
 * nodes. Each lookup or insertion of such a key walks the chain, and `next` walks it to find its key. E's array part
 * and EH's hash part are 100000 empty entries, which `next(E)` goes over each time.
 */
FLOOD_SETUP : string :
    \\M = 32767
    \\local function ints(n, m) local t = {} for j = 1, n do t[j * m] = true end return t end
    \\local function floats(n, m) local t = {} for j = 1, n do t[(2^30 + j * m) / 2^31] = true end return t end
    \\I = ints(20000, M) I2 = ints(20000, M) F = floats(20000, M) F2 = floats(20000, M)
    \\P = ints(3000, 4095) PF = floats(3000, 4095)
    \\E = {} for i = 1, 100000 do E[i] = true end for i = 1, 100000 do E[i] = nil end
    \\EH = {} for i = 1, 100000 do EH[i + 0.5] = true end for i = 1, 100000 do EH[i + 0.5] = nil end

/** Scripts on FLOOD_SETUP's tables, each walking its chain far more than a budget of 100000 steps pays for. */
FLOOD_SCRIPTS :: string.[
    "for j = 20001, 21000 do I2[j * M] = true end",
    "for j = 20001, 21000 do F2[(2^30 + j * M) / 2^31] = true end",
    "for j = 1, 1000 do local x = I[30001 * M] end",
    "for j = 1, 1000 do local x = F[(2^30 + 30001 * M) / 2^31] end",
    "for j = 1, 1000 do local x = rawget(I, 30001 * M) end",
    "for j = 1, 1000 do local n = #F end",
    "for k in pairs(P) do end",
    "for k in pairs(PF) do end",
    "for j = 1, 1000 do next(E) end",
    "for j = 1, 100 do next(EH) end"
]

/*
 * A walk of a hash part's chain past ltable.hsc's CHAINFREE links, and a `next` over more than NEXTFREE empty
 * entries, are charged to the budget: before the fix each of FLOOD_SCRIPTS ran to its end on a budget of 100000 steps,
 * charged only its few thousand instructions (FLOOD_TIMED_SCRIPTS took 420 to 3,200 times a plain loop's time for
 * each step; now 0.8 to 1).
 */
colliding_keys_charge_their_chains #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    testing.require_eq(t, api_run(L, FLOOD_SETUP, "=setup"), LUA_OK, "the setup")?
    test_done(lua_settop(L, 0))
    for code in FLOOD_SCRIPTS {
        run := run_budgeted(L, code, "=flood", 100000, 1000000, false)
        co := testing.require_some(t, lua_tothread(L, -1), "the thread")?
        testing.expect_eq(t, run.status, LUA_ERRRUN, code)
        if run.status == LUA_ERRRUN {
            testing.expect(t, text_ends_with(thread_top_text(co), "budget exceeded"), code)
        }
        test_done(lua_settop(L, 0))
    }
    return .Ok
}

/*
 * Ordinary tables' walks are never charged: lookups, which allocate nothing, in an array part and in full hash parts
 * of 2^17 nodes (random integers, floats or strings), hits and misses, and traversals of them, run with no count hook
 * (so their instructions aren't charged), spend nothing at all.
 */
ordinary_tables_charge_no_chains #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    setup ::
        \\math.randomseed(42) A = {} R = {} RK = {} FR = {} FK = {} S = {} SK = {}
        \\for i = 1, 1 << 17 do
        \\  A[i] = i
        \\  local k = math.random(1, 1 << 40) R[k] = i RK[i] = k
        \\  local f = math.random() * 1e6 FR[f] = i FK[i] = f
        \\  local s = 'k' .. i S[s] = i SK[i] = s
        \\end
        \\X = {
        \\  function() for i = 1, 1 << 17 do local x = A[A[i]] end end,
        \\  function() for i = 1, 1 << 17 do local x = R[RK[i]] end end,
        \\  function() for i = 1, 1 << 17 do local x = R[RK[i] + 1] end end,
        \\  function() for i = 1, 1 << 17 do local x = FR[FK[i]] end end,
        \\  function() for i = 1, 1 << 17 do local x = FR[FK[i] + 0.5] end end,
        \\  function() for i = 1, 1 << 17 do local x = S[SK[i]] end end,
        \\  function() for k in pairs(R) do end end,
        \\  function() for k in pairs(FR) do end end,
        \\  function() for k in pairs(S) do end end,
        \\  function() for k in pairs(G) do end end}
        \\G = {} for i = 1, 1000 do G[i] = i end for i = 1, 1000 do if i % 100 ~= 0 then G[i] = nil end end
    testing.require_eq(t, api_run(L, setup, "=setup"), LUA_OK, "the setup")?
    test_done(lua_settop(L, 0))
    // X's functions, in order
    names :: string.[
        "array part hits",
        "random integer hits",
        "random integer misses",
        "random float hits",
        "random float misses",
        "string hits",
        "pairs over random integers",
        "pairs over random floats",
        "pairs over strings"
    ]
    for name, i in names {
        testing.expect_eq(t, spent_calling(L, cast[lua_Integer](i) + 1), 0, name)
    }
    /*
     * An array part of 1024 with every hundredth entry set: each `next` skips 99, charged 99 / NEXTTAGS steps, and the
     * last goes over the array's 24 last entries; before a fix of the charge's own, the first `next` found in the
     * array part was charged 2^32 nodes, spending the whole budget.
     */
    sparse :: spent_calling(L, 10)
    testing.expect_ge(t, sparse, 10 * (99 / cast[i64](NEXTTAGS)), "pairs over a sparse array part")
    testing.expect_le(t, sparse, 10 * (99 / cast[i64](NEXTTAGS)) + 2, "pairs over a sparse array part")
    return .Ok
}

/**
 * What L's state's budget spent calling X[i] from a budget of 100000000, which it must not exhaust; -1 if it raised.
 */
spent_calling :: fn(L : ptr[mut lua_State], i : lua_Integer) -> i64 {
    _ = test_ok(lua_getglobal(L, "X"))
    _ = test_ok(lua_geti(L, -1, i))
    lua_setbudget(L, 100000000)
    status := test_ok(lua_pcall(L, 0, 0, 0))
    spent := 100000000 - lua_getbudget(L)
    lua_setbudget(L, LUA_NOBUDGET)
    test_done(lua_settop(L, 0))
    return if status == LUA_OK { spent } else { -1 }
}

/**
 * The time code took for each budget step it spent, in ns: the least of 3 runs, each on a new thread with a count hook
 * (so its instructions are charged too) and a budget too big to run out.
 */
ns_per_step :: fn(L : ptr[mut lua_State], code #escaping : string) -> f64 {
    best : f64 = 1.0e300
    for run in 0..<3 {
        co := test_ok(lua_newthread(L))
        testing_assert(api_load(co, code, "=ratio") == LUA_OK, "the code loads")
        lua_sethook(co, noop_count_hook, LUA_MASKCOUNT, 1000000000)
        budget : i64 = 1 << 50
        lua_setbudget(L, budget)
        start := time.monotonic()
        nres : i32 = 0
        status := test_ok(lua_resume(co, L, 0, &nres))
        d := time.since(start)
        spent := budget - lua_getbudget(L)
        lua_setbudget(L, LUA_NOBUDGET)
        testing_assert(status == LUA_OK, "the code runs")
        ns := cast[f64](d.seconds) * 1.0e9 + cast[f64](d.nanos)
        best = min(best, ns / cast[f64](max(spent, 1)))
        test_done(lua_settop(L, 0))
    }
    return best
}

/** Code of GROWING_SETUP's each taking tens of milliseconds, for steps_take_about_an_instructions_time. */
TIMED_SCRIPTS :: string.[
    "for i = 1, 3 do utf8.len(S) end",
    "for i = 1, 3 do utf8.offset(S, 9999999) end",
    "for i = 1, 3 do local b = (S == T) end",
    "for i = 1, 3 do local b = (S < U) end",
    "for i = 1, 3 do local b = t1[T] end",
    "for i = 1, 3 do tonumber(D) end",
    "for i = 1, 1000 do string.format('%.99f', 1e308) end",
    "for i = 1, 10000 do string.format('%.17g', 0.1) end",
    "for i = 1, 10000 do tostring(1e300) end",
    "for i = 1, 10000 do local s = 1e-300 .. '' end",
    "for i = 1, 100 do local x = c0.zz end",
    "for i = 1, 10000 do string.find(F, 'b') end",
    "for i = 1, 1000 do table.sort(T20) end"
]

/*
 * Each step of the budget stands for about an instruction's time (plan 9.5): the time each of TIMED_SCRIPTS takes for
 * each step it's charged is compared with a plain loop's in the same run, so a busy machine slows both. The bound is
 * loose (25 times; measured within 2): it's there to catch a charge that's gone, or fallen far below its work's cost,
 * as each of these was before L7 (100 to 600,000 times).
 */
steps_take_about_an_instructions_time #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    testing.require_eq(t, api_run(L, GROWING_SETUP, "=setup"), LUA_OK, "the setup")?
    test_done(lua_settop(L, 0))
    plain :: ns_per_step(L, "local x = 0 for i = 1, 3000000 do x = x + 1 end")
    testing.note(t, "a plain loop: % ns a step", plain)
    for code in TIMED_SCRIPTS {
        ns :: ns_per_step(L, code)
        testing.note(t, "%: % ns a step, % times the loop's", code, ns, ns / plain)
        testing.expect_lt(t, ns, 25.0 * plain, code)
    }
    testing.require_eq(t, api_run(L, FLOOD_SETUP, "=flood"), LUA_OK, "the flood's setup")?
    test_done(lua_settop(L, 0))
    for code in FLOOD_TIMED_SCRIPTS {
        ns :: ns_per_step(L, code)
        testing.note(t, "%: % ns a step, % times the loop's", code, ns, ns / plain)
        testing.expect_lt(t, ns, 25.0 * plain, code)
    }
    return .Ok
}

/** Code of FLOOD_SETUP's each taking tens of milliseconds, for steps_take_about_an_instructions_time. */
FLOOD_TIMED_SCRIPTS :: string.[
    "local t = {} for j = 1, 20000 do t[j * M] = true end",
    "local t = {} for j = 1, 20000 do t[(2^30 + j * M) / 2^31] = true end",
    "for j = 1, 100 do local x = I[30001 * M] end",
    "for j = 1, 100 do local x = F[(2^30 + 30001 * M) / 2^31] end",
    "for j = 1, 100 do local x = rawget(I, 30001 * M) end",
    "for j = 1, 100 do local n = #F end",
    "for k in pairs(P) do end",
    "for k in pairs(PF) do end",
    "for j = 1, 100 do next(E) end",
    "for j = 1, 10 do next(EH) end"
]
