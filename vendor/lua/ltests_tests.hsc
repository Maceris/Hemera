package lua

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

/** Runs chunk on L, expecting no error; a failure names the error message. */
expect_chunk_ok :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], chunk #escaping : string, why : string) {
    status := run_chunk(L, chunk, 0)
    if status != LUA_OK {
        testing.expect_eq(t, top_string(L), "", why)
        test_done(lua_pop(L, 1))
    }
}

/** Lua code making garbage of every kind: tables, strings, closures, coroutines, userdata-free cycles. */
CHURN_CHUNK :: "local keep = {}\nfor i = 1, 400 do\n  local t = {i, tostring(i), {}, k = 'v' .. i}\n  t.self = t\n  local f = function() return t, i end\n  local co = coroutine.wrap(function(a) coroutine.yield(a .. 'x') return f end)\n  co('c' .. i)\n  if i % 7 == 0 then keep[#keep + 1] = {t, f, co} end\n  if i % 50 == 0 then keep = {keep[#keep]} end\nend\nsetmetatable(keep, {__mode = 'k'})\nKEEP = keep"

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

/* T's memory functions: the counts, a memory limit, an allocation count limit; each failure a memory error. */
t_memory_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    expect_chunk_ok(
        t,
        L,
        "local total, blocks, max = T.totalmem()\nassert(total > 0 and blocks > 0 and max >= total)\nassert(T.totalmem('table') > 0 and T.totalmem('thread') >= 1)\nassert(not pcall(T.totalmem, 'nosuchtype'))",
        "the counts"
    )
    expect_chunk_ok(
        t,
        L,
        "T.totalmem(T.totalmem() + 2000)\nlocal ok, msg = pcall(function () local t = {} for i = 1, 100000 do t[i] = i end end)\nT.totalmem(0)\nassert(not ok and msg == 'not enough memory', msg)\nlocal t = {} for i = 1, 1000 do t[i] = i end",
        "the memory limit, then none"
    )
    expect_chunk_ok(
        t,
        L,
        "local f = function (n) return string.rep('x', n) .. n end\nT.alloccount(0)\nlocal ok, msg = pcall(f, 100)\nT.alloccount()\nassert(not ok and msg == 'not enough memory', msg)\nassert(f(100) == string.rep('x', 100) .. '100')",
        "the allocation count limit"
    )
    return .Ok
}

/* The disassembler and the other T queries, read from Lua as the suite reads them. */
t_queries #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    expect_chunk_ok(
        t,
        L,
        "local code = T.listcode(function (a) return a + 1 end)\nlocal text = '' for i = 1, #code do text = text .. code[i] .. ' ' end\nassert(code.maxstack and code.numparams == 1, text)\nassert(text:find('RETURN'), text)\nlocal k = T.listk(function () return 'str', 1.5 end)\nassert(k[1] == 'str' and k[2] == 1.5)\nlocal l1, l2 = T.listlocals(function (x) local y = 1 return x + y end, 2)\nassert(l1 == 'x' and l2 == 'y', tostring(l1) .. tostring(l2))",
        "listcode, listk, listlocals"
    )
    expect_chunk_ok(
        t,
        L,
        "assert(T.s2d(T.d2s(1.5)) == 1.5)\nassert(T.s2d(T.d2s(-0.0)) == 0.0)\nlocal r = T.ref({x = 1})\nassert(T.getref(r).x == 1)\nT.unref(r)\nassert(T.log2(1024) == 10)\nassert(T.num2int(3.0) == 3)",
        "d2s, s2d, ref, log2, num2int"
    )
    expect_chunk_ok(
        t,
        L,
        "local c = T.gccolor({})\nassert(c == 'white' or c == 'black' or c == 'gray', c)\nassert(T.gccolor(1) == 'no collectable')\nassert(type(T.gcstate()) == 'string')\nlocal s = T.stacklevel()\nassert(type(s) == 'number')",
        "gccolor, gcstate, stacklevel"
    )
    return .Ok
}

/* A state on the debug allocator gives every block back when it closes: debug_closed's check passes, then frees. */
debug_state_closes_clean #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    expect_chunk_ok(t, L, CHURN_CHUNK, "the churn runs")
    lua_close(L) // checkfinalmem asserts every block back
    return .Ok
}
