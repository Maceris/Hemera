package lua

import testing from "std:testing"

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

/* A coroutine's library work charges the state's one budget: a coroutine is no way out of it. */
coroutines_charge_the_one_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, state_for_tests(), "a state")?
    defer lua_close(L)
    test_done(luaL_openlibs(L))
    code : string :
        \\local s = string.rep("a", 100000)
        \\local co = coroutine.wrap(function() return pcall(string.find, s, ".-b") end)
        \\local ok, e = co()
        \\local t = {} for i = 1, 5000 do t[i] = -i end
        \\local ok2, e2 = pcall(table.sort, t)
        \\return tostring(ok) .. " " .. tostring(e) .. " " .. tostring(ok2) .. " " .. tostring(e2)
    lua_setbudget(L, 50000)
    testing.require_eq(t, api_run(L, code, "=cb"), LUA_OK, "it runs")?
    testing.expect_eq(t, api_top_text(L), "false budget exceeded false budget exceeded", "both raise")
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
