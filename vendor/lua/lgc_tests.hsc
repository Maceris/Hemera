package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lgc.hsc, the collector, with upstream's behavior as the expectation: C lua.exe's output for the same
 * snippets (run after collectgarbage("incremental"), as lua.exe starts generational), and upstream's states and lists
 * where the tests step the collector themselves. Every state is made through a counting allocator, so closing it
 * shows every block came back.
 */

/** Checks output, line by line, is expected: as many lines, each equal, the last ending with a newline. */
expect_lines :: fn(t : ptr[mut testing.T], output : string, expected : string[], location := #caller_location) {
    line_start : usize = 0
    line : usize = 0
    for i in 0..<output.count {
        if output[i] == '\n' && line_start <= i {
            // Bounds: line_start is past an earlier newline, so at most i
            got := output[line_start..<i]
            if line < expected.count {
                testing.expect_eq(t, got, expected[line], "an output line", location)
            }
            else {
                testing.expect_eq(t, got, "", "no more lines than expected", location)
            }
            line += 1
            line_start = i + 1
        }
    }
    testing.expect_eq(t, line_start, output.count, "the output ends with a newline", location)
    testing.expect_eq(t, line, expected.count, "as many lines as expected", location)
}

/**
 * Runs code as the chunk "=snippet" through lua_pcall in a new counted state with the ported libraries open, closes
 * the state, and checks what it printed and warned (lbaselib_tests' capture: warnings as "[piece|tocont]"), the
 * finalizers lua_close runs included, is expected; a raise out of it adds "ERROR: <message>". Closing must free every
 * block.
 */
expect_gc_snippet :: fn(
    t : ptr[mut testing.T],
    code #escaping : string,
    expected : string[],
    location := #caller_location
) -> testing.Outcome {
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture", location)?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state", location)?
    lua_setwritef(L, snippet_write, capture)
    lua_setwarnf(L, snippet_warn, capture)
    test_done(luaL_openlibs(L), location)
    status := test_ok(luaL_loadbufferx(L, code, code.count, "=snippet", null), location)
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 0, 0), location)
    }
    if status != LUA_OK {
        snippet_append(capture, "ERROR: ")
        snippet_append(capture, test_ok(lua_tostring(L, -1), location) or_else "(not a string)")
        snippet_append(capture, "\n")
    }
    close_counted(t, counted, location) // runs the finalizers left, which may print
    testing.expect(t, capture.count < capture.bytes.count, "the output fits the capture", location)
    expect_lines(t, string_of(&capture.bytes[0], capture.count), expected, location)
    return .Ok
}

/** Runs code as "=chunk" on L's stack, under lua_pcall, expecting no error: the status. */
gc_run :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code #escaping : string,
    location := #caller_location
) -> i32 {
    status := test_ok(luaL_loadbufferx(L, code, code.count, "=chunk", null), location)
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 0, 0), location)
    }
    if status != LUA_OK {
        testing.note(t, "%", test_ok(lua_tostring(L, -1), location) or_else "(not a string)")
        testing.expect_eq(t, status, LUA_OK, "the chunk runs", location)
        testing.end_note(t)
        test_done(lua_settop(L, 0))
    }
    return status
}

/* Upstream: collectgarbage's options, through lbaselib's luaB_collectgarbage and lapi's lua_gc. */
collectgarbage_answers_every_option #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\print(pcall(collectgarbage))
        \\print(pcall(collectgarbage, "collect"))
        \\print(collectgarbage("incremental"))
        \\print(collectgarbage("generational"))
        \\print(collectgarbage("generational"))
        \\print(collectgarbage("incremental"))
        \\print(type(collectgarbage("count")), collectgarbage("isrunning"))
        \\collectgarbage("stop")
        \\print(collectgarbage("isrunning"))
        \\collectgarbage("restart")
        \\print(collectgarbage("isrunning"))
        \\print(collectgarbage("param", "pause"), collectgarbage("param", "stepmul"), collectgarbage("param", "stepsize"))
        \\print(collectgarbage("param", "minormul"), collectgarbage("param", "majorminor"), collectgarbage("param", "minormajor"))
        \\print(collectgarbage("param", "pause", 100), collectgarbage("param", "pause"))
        \\print(pcall(collectgarbage, "param", "bogus"))
        \\print(pcall(collectgarbage, "bogus"))
        \\print(collectgarbage("step", 0) == true or collectgarbage("step", 0) == false)
        \\local done = false
        \\for i = 1, 1000 do if collectgarbage("step") then done = true break end end
        \\print(done)
        \\print(select("#", collectgarbage("collect")), collectgarbage("collect"))
        \\local co = coroutine.wrap(function() return collectgarbage() end)
        \\print(pcall(co))
        \\print(collectgarbage("count") > 0, collectgarbage("count") % 1 ~= 0 or collectgarbage("count") == 0)
    expected :: string.[
        "true\t0",
        "true\t0",
        "incremental",
        "incremental",
        "generational",
        "generational",
        "number\ttrue",
        "false",
        "true",
        "250\t200\t9600",
        "20\t50\t68",
        "250\t100",
        "false\tbad argument #2 to 'collectgarbage' (invalid option 'bogus')",
        "false\tbad argument #1 to 'collectgarbage' (invalid option 'bogus')",
        "true",
        "true",
        "1\t0",
        "true\t0",
        "true\ttrue"
    ]
    return expect_gc_snippet(t, code, expected)
}

/*
 * Upstream: weak values, weak keys, ephemerons (a value that refers only to its key doesn't keep it; a chain kept
 * through its first key), and all-weak tables, in both modes. Strings and numbers are never weak.
 */
clears_weak_tables_and_ephemerons_in_both_modes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\for _, mode in ipairs{"incremental", "generational"} do
        \\  collectgarbage(mode)
        \\  local keep = {}
        \\  local v = setmetatable({}, {__mode = "v"})
        \\  v[1] = {}; v[2] = "a string"; v[3] = 10; v[4] = keep; v.x = function () end; v.y = keep
        \\  collectgarbage()
        \\  print(mode, v[1], v[2], v[3], v[4] == keep, v.x, v.y == keep)
        \\  local k = setmetatable({}, {__mode = "k"})
        \\  k[{}] = 1; k[keep] = 2; k["s"] = 3; k[1] = {}
        \\  collectgarbage()
        \\  local n = 0
        \\  for key, val in pairs(k) do n = n + 1 end
        \\  print(n, k[keep], k.s, type(k[1]))
        \\  local e = setmetatable({}, {__mode = "k"})
        \\  do local a = {}; e[a] = {a} end
        \\  local b = {}; e[b] = {b}
        \\  local c = {}; local d = {}; local e2 = {}
        \\  e[c] = d; e[d] = e2; e[e2] = "end"
        \\  d = nil; e2 = nil
        \\  collectgarbage()
        \\  n = 0
        \\  for key in pairs(e) do n = n + 1 end
        \\  print(n, e[b][1] == b, e[e[c]] ~= nil, e[e[e[c]]])
        \\  c = nil
        \\  collectgarbage()
        \\  n = 0
        \\  for key in pairs(e) do n = n + 1 end
        \\  print(n)
        \\  local w = setmetatable({}, {__mode = "kv"})
        \\  w[keep] = {}; w[1] = keep; w[{}] = keep
        \\  collectgarbage()
        \\  n = 0
        \\  for key in pairs(w) do n = n + 1 end
        \\  print(n, w[1] == keep)
        \\end
    expected :: string.[
        "incremental\tnil\ta string\t10\ttrue\tnil\ttrue",
        "3\t2\t3\ttable",
        "4\ttrue\ttrue\tend",
        "1",
        "1\ttrue",
        "generational\tnil\ta string\t10\ttrue\tnil\ttrue",
        "3\t2\t3\ttable",
        "4\ttrue\ttrue\tend",
        "1",
        "1\ttrue"
    ]
    return expect_gc_snippet(t, code, expected)
}

/*
 * Upstream: finalizers run in the reverse order objects were marked for them; a __gc set after setmetatable marks
 * nothing; a resurrected object is collected, unfinalized, once dropped; a finalizer's error is a warning ("error in
 * __gc (...)"); finalizers may allocate; generational mode finalizes too; and lua_close runs those left, newest first.
 */
runs_finalizers_in_order_with_resurrection_and_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDMEMTESTS {
        // only the timing of collections differs
        return testing.skip(
            t,
            "LUA_HARDMEMTESTS: full collections at every check run finalizers earlier, so in another order"
        )
    }
    code : string :
        \\collectgarbage("incremental")
        \\local log = ""
        \\for i = 1, 3 do setmetatable({}, {__gc = function () log = log .. i end}) end
        \\collectgarbage()
        \\print(log)
        \\log = ""
        \\local mt = {}
        \\setmetatable({}, mt)
        \\mt.__gc = function () log = log .. "late" end
        \\collectgarbage()
        \\print(#log)
        \\local saved
        \\setmetatable({name = "r"}, {__gc = function (o) saved = o end})
        \\collectgarbage()
        \\print(saved and saved.name)
        \\local weak = setmetatable({saved}, {__mode = "v"})
        \\saved = nil
        \\collectgarbage()
        \\print(weak[1] and weak[1].name)
        \\setmetatable({}, {__gc = function () error("boom") end})
        \\collectgarbage()
        \\setmetatable({}, {__gc = function () error({}) end})
        \\collectgarbage()
        \\print("after errors")
        \\local made
        \\setmetatable({}, {__gc = function () local t = {} for i = 1, 100 do t[i] = {} end made = #t end})
        \\collectgarbage()
        \\print(made)
        \\collectgarbage("generational")
        \\log = ""
        \\for i = 1, 3 do setmetatable({}, {__gc = function () log = log .. i end}) end
        \\collectgarbage()
        \\print(log)
        \\collectgarbage("incremental")
        \\setmetatable({}, {__gc = function () print("closing") end})
        \\local keepme = setmetatable({}, {__gc = function () print("closing kept") end})
        \\print("end")
    expected :: string.[
        "321",
        "0",
        "r",
        "nil",
        "[error in |1][__gc|1][ (|1][snippet:20: boom|1][)|0][error in |1][__gc|1][ (|1][error object is not a string|1][)|0]after errors",
        "100",
        "321",
        "end",
        "closing kept",
        "closing"
    ]
    return expect_gc_snippet(t, code, expected)
}

/*
 * Upstream: a parse and a run while every check does a full collection (pause 0 makes each cycle's debt 0, stepsize 0
 * makes each step a whole cycle): what the parser makes is anchored throughout (luaY_parser's closure, the scanner's
 * strings, close_func's constants), and a finalizer that re-arms itself counts the cycles. Then again in generational
 * mode, collecting at every minor step.
 */
parses_and_runs_under_a_collection_at_every_check #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\local parts = {}
        \\for i = 1, 40 do
        \\  parts[#parts + 1] = "local function f" .. i .. "(a, ...) local s = 'k" .. i .. "' .. a; local t = {s, " .. i .. ".5, n = '" .. string.rep("x", i) .. "', ...} return function () return t, s end end"
        \\end
        \\parts[#parts + 1] = "local acc = 0"
        \\for i = 1, 40 do
        \\  parts[#parts + 1] = "do local t, s = f" .. i .. "('v', " .. i .. ")() acc = acc + #s + #t.n + t[3] end"
        \\end
        \\parts[#parts + 1] = "return acc"
        \\local src = ""
        \\for i = 1, #parts do src = src .. parts[i] .. "\n" end
        \\collectgarbage("param", "pause", 0)
        \\collectgarbage("param", "stepsize", 0)
        \\cycles = 0
        \\local function mark () setmetatable({}, {__gc = function () cycles = cycles + 1; mark() end}) end
        \\mark()
        \\local f = assert(load(src, "=stressed"))
        \\print(f(), cycles > 100)
        \\collectgarbage("generational")
        \\collectgarbage("param", "minormul", 0)
        \\local g = assert(load(src, "=stressed"))
        \\print(g())
        \\collectgarbage("incremental")
        \\collectgarbage("param", "pause", 250)
        \\collectgarbage("param", "stepsize", 9600)
    expected :: string.["1791\ttrue", "1791"]
    return expect_gc_snippet(t, code, expected)
}

/*
 * Upstream: in generational mode an old table made to point at a young one (a back barrier) keeps it through minor
 * collections.
 */
keeps_what_old_objects_point_to_in_generational_mode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("generational")
        \\local old = {}
        \\local up = {}
        \\local function setup (v) up = v end
        \\collectgarbage(); collectgarbage()
        \\old.x = {name = "young"}
        \\setup({name = "upvalue"})
        \\local o2 = setmetatable({}, {__index = {name = "metatable"}})
        \\for i = 1, 30000 do local _ = {i, tostring(i)} end
        \\print(old.x.name, up.name, o2.name)
        \\collectgarbage("incremental")
        \\for i = 1, 30000 do local _ = {i} end
        \\print(old.x.name, up.name, o2.name)
    expected :: string.["young\tupvalue\tmetatable", "young\tupvalue\tmetatable"]
    return expect_gc_snippet(t, code, expected)
}

/** Advances L's collector to state through luaC_runtilstate, as T.gcstate does: one step at a time (fast 0). */
gc_runtil :: fn(L : ptr[mut lua_State], state : i32) {
    test_done(luaC_runtilstate(L, state, 0))
}

/*
 * Upstream: an incremental cycle goes pause, propagate, enteratomic, sweeps, callfin, pause; marking leaves the
 * reachable black and the rest white; a black table made to point to a new white table is grayed again
 * (luaC_barrierback_), and a black closed upvalue, or a table given a new metatable, marks the new object
 * (luaC_barrier_), so after the cycle each survives.
 */
steps_through_each_state_keeping_the_invariant #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    gc_run(t, L, "t = {} local u = {} function setu (v) u = v end function getu () return u end")
    _ = test_ok(lua_gc(L, LUA_GCSTOP)) // only the test steps it
    gc_runtil(L, GCSpause)
    testing.expect_eq(t, g.gcstate, GCSpause, "paused")
    gc_runtil(L, GCSpropagate)
    testing.expect(t, g.gray is_some, "restartcollection grays the roots")
    testing.expect(t, isgray(obj2gco(mainthread(g))), "the main thread among them")
    gc_runtil(L, GCSenteratomic)
    testing.expect(t, g.gray is_none, "propagation empties the gray list")
    testing.expect(t, keepinvariant(g), "the invariant holds until the atomic phase")
    _ = test_ok(lua_getglobal(L, "t"))
    tt := hvalue(s2v(L, L.top.p - 1))
    test_done(lua_settop(L, 0))
    testing.expect(t, isblack(obj2gco(tt)), "the global table t is black")
    // new objects are white; storing them in black ones fires the barriers
    gc_run(t, L, "t.x = {name = 'back'} setu({name = 'forward'}) setmetatable(t, {__index = {name = 'mt'}})")
    testing.expect(t, isgray(obj2gco(tt)), "the back barrier grays t again")
    gc_runtil(L, GCSswpallgc)
    testing.expect(t, issweepphase(g), "the atomic phase enters the sweep")
    testing.expect(t, !keepinvariant(g), "where the invariant is off")
    gc_runtil(L, GCScallfin)
    gc_runtil(L, GCSpause)
    testing.expect(t, iswhite(obj2gco(tt)), "after the sweep, survivors are white again")
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture")?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    lua_setwritef(L, snippet_write, capture)
    gc_run(t, L, "print(t.x.name, getu().name, t.name)")
    expect_lines(t, string_of(&capture.bytes[0], capture.count), string.["back\tforward\tmt"])
    lua_setwritef(L, null, null)
    close_counted(t, counted)
    return .Ok
}

/* Upstream: entering generational mode makes everything alive old; new objects are G_NEW, survivors age. */
ages_objects_in_generational_mode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDMEMTESTS {
        // only the timing of collections differs
        return testing.skip(t, "LUA_HARDMEMTESTS: the ages it pins assume no collection but the ones it makes")
    }
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    gc_run(t, L, "t = {} collectgarbage('generational')")
    testing.expect_eq(t, g.gckind, KGC_GENMINOR, "minor collections")
    _ = test_ok(lua_getglobal(L, "t"))
    old := hvalue(s2v(L, L.top.p - 1))
    test_done(lua_settop(L, 0))
    testing.expect_eq(t, getage(obj2gco(old)), G_OLD, "what lived when the mode changed is old")
    testing.expect(t, isblack(obj2gco(old)), "and black")
    gc_run(t, L, "n = {}")
    _ = test_ok(lua_getglobal(L, "n"))
    young := hvalue(s2v(L, L.top.p - 1))
    test_done(lua_settop(L, 0))
    testing.expect_eq(t, getage(obj2gco(young)), G_NEW, "a new object is new")
    test_done(luaC_step(L)) // one minor collection
    testing.expect_eq(t, getage(obj2gco(young)), G_SURVIVAL, "it survives one")
    test_done(luaC_step(L))
    testing.expect_eq(t, getage(obj2gco(young)), G_OLD1, "and is old1 after another")
    test_done(luaC_step(L))
    testing.expect_eq(t, getage(obj2gco(young)), G_OLD, "then old")
    test_done(luaC_changemode(L, KGC_INC))
    testing.expect_eq(t, g.gckind, KGC_INC, "back to incremental")
    testing.expect_eq(t, g.gcstate, GCSswpallgc, "which starts by sweeping everything")
    close_counted(t, counted)
    return .Ok
}

/**
 * The bytes L's state holds after six full collections: each shrinks the string table by half at most (checkSizes),
 * so a table grown for many strings takes a few to come back, as upstream's.
 */
collected_bytes :: fn(L : ptr[mut lua_State]) -> l_mem {
    for i in 0..<6 {
        _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    }
    return gettotalbytes(G(L))
}

/* Upstream: memory comes back: what's dropped is freed by full collections, in both modes. */
gives_memory_back_after_garbage_is_dropped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    test_done(luaL_openlibs(L))
    for mode in 0..<2 {
        if mode == 1 {
            gc_run(t, L, "collectgarbage('generational')")
        }
        before := collected_bytes(L)
        gc_run(t, L, "big = {} for i = 1, 20000 do big[i] = {i, 'x' .. i} end")
        grown := gettotalbytes(G(L))
        testing.expect_gt(t, grown, before + 1000000, "20000 tables and strings take over a megabyte")
        gc_run(t, L, "big = nil")
        after := collected_bytes(L)
        testing.expect_lt(t, after, before + 4096, "dropped, they're freed")
    }
    close_counted(t, counted)
    return .Ok
}

/*
 * Upstream: a long loop making garbage stays bounded, in both modes. Uncapped, the collector's steps alone keep it so:
 * the most the allocator ever holds is a few times what's live (the pause is 250%), where 200000 tables and strings
 * are tens of megabytes in all; this fails if luaC_step does nothing. Under a 2 MB cap (global_State.memlimit), it
 * fits too, and with the collector stopped, the cap's emergency collections alone keep it there.
 */
keeps_a_long_allocating_loop_bounded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(ByteCounter)
    defer runtime.free(counter)
    counter^ = ByteCounter.{inner = context.allocator}
    L := testing.require_some(
        t,
        lua_newstate(runtime.Allocator.{byte_counter_function, cast[rawptr](counter)}, TEST_SEED),
        "a state"
    )?
    test_done(luaL_openlibs(L))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    baseline := counter.bytes
    counter.peak = counter.bytes
    gc_run(t, L, "for i = 1, 200000 do local t = {i, 'garbage ' .. i} end")
    testing.expect_lt(t, counter.peak, baseline * 4, "incremental: the collector's steps keep up")
    _ = test_ok(lua_gc(L, LUA_GCGEN))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    counter.peak = counter.bytes
    gc_run(t, L, "for i = 1, 200000 do local t = {i, 'garbage ' .. i} end")
    testing.expect_lt(t, counter.peak, baseline * 4, "generational: so do young collections")
    _ = test_ok(lua_gc(L, LUA_GCINC))
    G(L).memlimit = 2 * 1024 * 1024
    gc_run(t, L, "for i = 1, 200000 do local t = {i, 'garbage ' .. i} end")
    gc_run(t, L, "collectgarbage('generational') for i = 1, 200000 do local t = {i, 'garbage ' .. i} end")
    testing.expect_lt(t, gettotalbytes(G(L)), 2 * 1024 * 1024, "under the cap")
    counter.peak = counter.bytes
    gc_run(t, L, "collectgarbage('stop') for i = 1, 200000 do local t = {i, 'garbage ' .. i} end")
    testing.expect_le(t, counter.peak, 2 * 1024 * 1024, "with the collector stopped, the cap's emergencies")
    G(L).memlimit = 0
    lua_close(L)
    testing.expect_eq(t, counter.bytes, 0, "closing gives everything back")
    return .Ok
}

/*
 * README, Memory: past the cap (global_State.memlimit), an allocation first runs an emergency collection (lmem's
 * tryagain), which frees what's dropped, so it then succeeds; with nothing to free it fails as "not enough memory",
 * which pcall catches, and the state goes on.
 */
collects_in_an_emergency_then_fails_as_not_enough_memory #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture")?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    lua_setwritef(L, snippet_write, capture)
    // garbage the stopped collector leaves, then a cap just over what's held
    gc_run(t, L, "collectgarbage('stop') local g = {} for i = 1, 5000 do g[i] = {i} end g = nil")
    held := gettotalbytes(g)
    g.memlimit = held + 20000
    gc_run(t, L, "local t = {} for i = 1, 1000 do t[i] = {i} end print('made', #t)")
    testing.expect_lt(t, gettotalbytes(g), held, "the emergency collection freed the garbage")
    gc_run(t, L, "local ok, e = pcall(function () local t = {} for i = 1, 1e7 do t[i] = {} end end) print(ok, e)")
    gc_run(t, L, "print(collectgarbage('count') > 0, 'goes on')")
    g.memlimit = 0
    gc_run(t, L, "collectgarbage('restart')")
    lua_setwritef(L, null, null)
    expect_lines(
        t,
        string_of(&capture.bytes[0], capture.count),
        string.["made\t1000", "false\tnot enough memory", "true\tgoes on"]
    )
    close_counted(t, counted)
    return .Ok
}

/* Upstream: luaC_fullgc in an emergency runs no finalizer, and the one after it runs those pending. */
runs_no_finalizer_in_an_emergency #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    gc_run(t, L, "ran = 0 setmetatable({}, {__gc = function () ran = ran + 1 end})")
    test_done(luaC_fullgc(L, 1))
    testing.expect(t, g.tobefnz is_some, "the object waits to be finalized")
    testing.expect_eq(t, g.gcemergency, 0, "and the flag is down again")
    test_done(luaC_fullgc(L, 0))
    testing.expect(t, g.tobefnz is_none, "a normal collection runs it")
    _ = test_ok(lua_getglobal(L, "ran"))
    testing.expect_eq(t, lua_tointegerx(L, -1, null), 1, "once")
    test_done(lua_settop(L, 0))
    close_counted(t, counted)
    return .Ok
}

/** The collector's kinds seen while running chunk n times, each run followed by a step: a bit per KGC_ kind. */
kinds_seen :: fn(t : ptr[mut testing.T], L : ptr[mut lua_State], chunk #escaping : string, n : int) -> u32 {
    seen : u32 = 0
    for i in 0..<n {
        gc_run(t, L, chunk)
        seen |= 1 << cast[u32](G(L).gckind)
    }
    return seen
}

/** Makes garbage, and live tables that replace each other: young collections find work, and old objects pile up. */
SWITCH_CHUNK :: "K = K or {} for i = 1, 2000 do K[i % 500 + 1] = {i} end"

/*
 * Upstream: in generational mode, minor collections shift to major ones (checkminormajor) once enough is marked old,
 * minormajor percent of what lived after the last major collection, and back (checkmajorminor) when a major one
 * collects majorminor percent of what was added; minormajor 0 means never major.
 */
switches_between_minor_and_major_by_the_parameters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDMEMTESTS {
        // only the timing of collections differs
        return testing.skip(t, "LUA_HARDMEMTESTS: the collections it counts assume no collection but the ones it makes")
    }
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    test_done(luaL_openlibs(L))
    gc_run(t, L, "collectgarbage('generational') collectgarbage('param', 'minormajor', 1)")
    /*
     * majorminor high, so a major collection, once one comes, lasts till kinds_seen looks: with the default, each
     * collects enough of SWITCH_CHUNK's garbage to go back to minor ones at once, and whether a look catches one
     * depends on how the build's sizes pace the collector (the test build's don't)
     */
    gc_run(t, L, "collectgarbage('param', 'majorminor', 1000)")
    seen := kinds_seen(t, L, SWITCH_CHUNK, 100)
    testing.expect_ne(t, seen & (1 << cast[u32](KGC_GENMAJOR)), 0, "minormajor 1: a major collection comes")
    gc_run(t, L, "collectgarbage('param', 'minormajor', 70) collectgarbage('param', 'majorminor', 1)")
    seen = kinds_seen(t, L, SWITCH_CHUNK, 100)
    testing.expect_ne(t, seen & (1 << cast[u32](KGC_GENMINOR)), 0, "majorminor 1: back to minor collections")
    gc_run(t, L, "collectgarbage('param', 'minormajor', 0)")
    seen = kinds_seen(t, L, SWITCH_CHUNK, 100)
    testing.expect_eq(t, seen, 1 << cast[u32](KGC_GENMINOR), "minormajor 0: never a major collection")
    close_counted(t, counted)
    return .Ok
}

/*
 * Upstream: a suspended coroutine whose stack grew deep and is now shallow has it shrunk in the atomic phase
 * (traversethread's luaD_shrinkstack), not in an emergency collection; it resumes as before.
 */
shrinks_a_suspended_coroutines_stack_in_the_atomic_phase #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    test_done(luaL_openlibs(L))
    gc_run(
        t,
        L,
        "local function deep (n) if n == 0 then return 0 end return 1 + deep(n - 1) end CO = coroutine.create(function () local d = deep(5000) coroutine.yield() return d end) coroutine.resume(CO)"
    )
    _ = test_ok(lua_getglobal(L, "CO"))
    co := thvalue(s2v(L, L.top.p - 1))
    grown := stacksize(co)
    testing.expect_gt(t, grown, 5000, "the recursion grew the stack")
    test_done(luaC_fullgc(L, 1))
    testing.expect_eq(t, stacksize(co), grown, "an emergency collection leaves it")
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    testing.expect_lt(t, stacksize(co), grown / 10, "a normal one shrinks it")
    test_done(lua_settop(L, 0))
    gc_run(t, L, "local ok, d = coroutine.resume(CO) assert(ok and d == 5000)")
    close_counted(t, counted)
    return .Ok
}

/** The collectable object in global name, which must be one. */
global_object :: fn(L : ptr[mut lua_State], name : string) -> ptr[mut GCObject] {
    _ = test_ok(lua_getglobal(L, name))
    o := gcvalue(s2v(L, L.top.p - 1))
    test_done(lua_pop(L, 1))
    return o
}

/** The first upvalue of the Lua closure o, which must have one. */
first_upvalue :: fn(o : ptr[mut GCObject]) -> ptr[mut GCObject] {
    upvals := lclosure_upvals(gco2lcl(o))
    if upvals.count == 0 || upvals[0] is_none {
        abort_state("first_upvalue: a closure with no upvalue")
    }
    return obj2gco(bit_cast[ptr[mut UpVal]](upvals[0]))
}

/** A new table pushed on L's stack: white, made after any marking. */
push_white_table :: fn(L : ptr[mut lua_State]) -> ptr[mut GCObject] {
    test_done(lua_createtable(L, 0, 0))
    return gcvalue(s2v(L, L.top.p - 1))
}

/** Stops L's collector and runs a full collection, then a new cycle's marking to its atomic phase: the live black. */
mark_all_live :: fn(L : ptr[mut lua_State]) {
    _ = test_ok(lua_gc(L, LUA_GCSTOP))
    _ = test_ok(lua_gc(L, LUA_GCCOLLECT))
    gc_runtil(L, GCSenteratomic)
}

/*
 * Upstream: lua_setiuservalue's back barrier: a black userdata given a white user value turns gray again (in
 * grayagain), so the atomic phase traverses it and the value lives.
 */
lua_setiuservalue_grays_a_black_userdata #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    _ = test_ok(lua_newuserdatauv(L, 8, 1))
    test_done(lua_setglobal(L, "U"))
    mark_all_live(L)
    u := global_object(L, "U")
    testing.require(t, isblack(u), "the userdata is black")?
    _ = test_ok(lua_getglobal(L, "U"))
    v := push_white_table(L)
    testing.expect(t, iswhite(v), "the new table is white")
    testing.expect_eq(t, lua_setiuservalue(L, -2, 1), 1, "set")
    testing.expect(t, isgray(u), "the back barrier grays the userdata")
    testing.expect(t, iswhite(v), "and leaves the value white")
    test_done(lua_settop(L, 0))
    gc_runtil(L, GCSpause)
    testing.expect(t, !isdead(g, v), "the value lives through the cycle")
    _ = test_ok(lua_getglobal(L, "U"))
    testing.expect_eq(t, lua_getiuservalue(L, -1, 1), LUA_TTABLE, "and is the user value")
    testing.expect(t, gcvalue(s2v(L, L.top.p - 1)) == v, "the same table")
    test_done(lua_settop(L, 0))
    _ = test_ok(lua_gc(L, LUA_GCRESTART))
    close_counted(t, counted)
    return .Ok
}

/** A C function for a C closure with one upvalue. */
one_upvalue_function :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return .Ok(0)
}

/*
 * Upstream: lua_setupvalue's forward barrier: a black closed upvalue (a Lua closure's) given a white value marks the
 * value while marking (keepinvariant), and in the sweep phase whitens the owner instead. (Upstream sets a black C
 * closure's upvalue too, with the same barrier; the port refuses a C closure's upvalues, an addition for memory
 * safety.)
 */
lua_setupvalue_marks_or_whitens #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    gc_run(t, L, "local function mk () local u = {} return function () return u end end F = mk() F2 = mk()")
    _ = test_ok(lua_pushstring(L, "first"))
    test_done(lua_pushcclosure(L, one_upvalue_function, 1))
    test_done(lua_setglobal(L, "C"))
    mark_all_live(L)
    f := global_object(L, "F")
    up := first_upvalue(f)
    c := global_object(L, "C")
    testing.require(t, isblack(up) && isblack(c), "the closed upvalue and the C closure are black")?
    // marking: the value is marked
    _ = test_ok(lua_getglobal(L, "F"))
    v := push_white_table(L)
    testing.expect_eq(t, lua_setupvalue(L, -2, 1) or_else "(none)", "u", "the Lua closure's upvalue set")
    testing.expect(t, !iswhite(v), "the barrier marks the value")
    testing.expect(t, isblack(up), "the upvalue stays black")
    _ = test_ok(lua_getglobal(L, "C"))
    _ = push_white_table(L)
    testing.expect(t, lua_setupvalue(L, -2, 1) is_none, "the C closure's upvalue isn't set")
    test_done(lua_settop(L, 0))
    gc_runtil(L, GCSpause)
    testing.expect(t, !isdead(g, v), "the value lives through the cycle")
    // the sweep phase: the owner is whitened
    gc_runtil(L, GCSenteratomic)
    gc_runtil(L, GCSswpallgc)
    f2 := global_object(L, "F2")
    up2 := first_upvalue(f2)
    testing.require(t, isblack(up2), "F2's upvalue isn't swept yet")?
    _ = test_ok(lua_getglobal(L, "F2"))
    x := push_white_table(L)
    testing.expect_eq(t, lua_setupvalue(L, -2, 1) or_else "(none)", "u", "set in the sweep phase")
    testing.expect(t, iswhite(up2), "the barrier whitens the upvalue")
    test_done(lua_settop(L, 0))
    gc_runtil(L, GCSpause)
    testing.expect(t, !isdead(g, x), "the value lives")
    gc_run(t, L, "assert(F2() ~= nil) assert(F() ~= nil)")
    _ = test_ok(lua_gc(L, LUA_GCRESTART))
    close_counted(t, counted)
    return .Ok
}

/*
 * Upstream: lua_upvaluejoin's forward barrier: a black Lua closure made to share a white upvalue (a new closure's)
 * marks the upvalue, which then lives through the cycle with its value.
 */
lua_upvaluejoin_marks_the_upvalue #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    g := G(L)
    test_done(luaL_openlibs(L))
    gc_run(t, L, "function mk (v) local u = v return function () return u end end F1 = mk('old')")
    mark_all_live(L)
    f1 := global_object(L, "F1")
    testing.require(t, isblack(f1), "F1 is black")?
    _ = test_ok(lua_getglobal(L, "F1"))
    // F2, a new closure, only on the stack: once it's popped, F1 alone holds its upvalue
    _ = test_ok(lua_getglobal(L, "mk"))
    test_done(lua_createtable(L, 0, 1))
    _ = test_ok(lua_pushstring(L, "new"))
    test_done(lua_setfield(L, -2, "name"))
    test_done(lua_call(L, 1, 1))
    f2 := gcvalue(s2v(L, L.top.p - 1))
    up2 := first_upvalue(f2)
    testing.require(t, iswhite(up2), "F2's upvalue is white")?
    lua_upvaluejoin(L, 1, 1, 2, 1)
    testing.expect(t, !iswhite(up2), "the barrier marks the shared upvalue")
    test_done(lua_settop(L, 0))
    gc_runtil(L, GCSpause)
    testing.expect(t, !isdead(g, up2), "it lives through the cycle")
    gc_run(t, L, "assert(F1().name == 'new')")
    _ = test_ok(lua_gc(L, LUA_GCRESTART))
    close_counted(t, counted)
    return .Ok
}
