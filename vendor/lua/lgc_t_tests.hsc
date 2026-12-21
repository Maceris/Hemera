package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lgc.hsc with T (ltests.hsc), which opens in every build: snippets from the L4 review's probes, each run
 * alone in a state on the debug allocator (t_state), with C's ltests lua.exe output for the same snippet as the
 * expectation, T.checkmemory checking the heap at each step.
 */

/**
 * Runs code as "=snippet" in a state with T open (t_state), closes the state, and checks what it printed (lua_close's
 * finalizers included) is expected; a raise adds "ERROR: <message>".
 */
expect_t_snippet :: fn(
    t : ptr[mut testing.T],
    code #escaping : string,
    expected : string[],
    location := #caller_location
) -> testing.Outcome {
    capture, error :: runtime.new_aligned(SnippetCapture, align_of(SnippetCapture), context.allocator)
    testing.require(t, error == null, "memory for the capture", location)?
    defer runtime.free_aligned(capture, align_of(SnippetCapture), context.allocator)
    capture.count = 0
    L := testing.require_some(t, t_state(), "a state", location)?
    lua_setwritef(L, snippet_write, capture)
    lua_setwarnf(L, snippet_warn, capture)
    status := test_ok(luaL_loadbufferx(L, code, code.count, "=snippet", null), location)
    if status == LUA_OK {
        status = test_ok(lua_pcall(L, 0, 0, 0), location)
    }
    if status != LUA_OK {
        snippet_append(capture, "ERROR: ")
        snippet_append(capture, test_ok(lua_tostring(L, -1), location) or_else "(not a string)")
        snippet_append(capture, "\n")
    }
    lua_close(L) // runs the finalizers left, which may print
    testing.expect(t, capture.count < capture.bytes.count, "the output fits the capture", location)
    expect_lines(t, string_of(&capture.bytes[0], capture.count), expected, location)
    return .Ok
}

/*
 * Upstream: an object resurrected by its finalizer is cleared from weak values (atomic's clearbyvalues on origall)
 * but kept as a weak key, in both modes; once dropped again, it and its entries go.
 */
resurrects_objects_through_weak_tables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\for _, mode in ipairs{"incremental", "generational"} do
        \\  collectgarbage(mode)
        \\  R = nil
        \\  local wv = setmetatable({}, {__mode = "v"})
        \\  local wk = setmetatable({}, {__mode = "k"})
        \\  local wkv = setmetatable({}, {__mode = "kv"})
        \\  do
        \\    local x = {}
        \\    local inner = {name = "inner"}
        \\    x.inner = inner
        \\    setmetatable(x, {__gc = function (o) R = o end})
        \\    wv[1] = x; wv[2] = inner; wv.a = x; wv.b = inner
        \\    wk[x] = "kx"; wk[inner] = "kinner"
        \\    wkv[x] = inner; wkv[inner] = "s"; wkv[1] = inner
        \\  end
        \\  collectgarbage()
        \\  T.checkmemory()
        \\  print(mode, wv[1], wv[2], wv.a, wv.b, R ~= nil, wk[R], wk[R.inner], wkv[R], wkv[R.inner], wkv[1])
        \\  R = nil
        \\  collectgarbage(); collectgarbage()
        \\  T.checkmemory()
        \\  local n = 0
        \\  for k in pairs(wk) do n = n + 1 end
        \\  print(n)
        \\end
    expected :: string.[
        "incremental\tnil\tnil\tnil\tnil\ttrue\tkx\tkinner\tnil\ts\tnil",
        "0",
        "generational\tnil\tnil\tnil\tnil\ttrue\tkx\tkinner\tnil\ts\tnil",
        "0"
    ]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: a closure that outlives its coroutine keeps the coroutine's open upvalue's value (remarkupvals), in
 * both modes.
 */
keeps_an_unreachable_threads_open_upvalue_for_a_live_closure #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\for _, mode in ipairs{"incremental", "generational"} do
        \\  collectgarbage(mode)
        \\  local f
        \\  do
        \\    local co = coroutine.wrap(function ()
        \\      local x = {name = "a"}
        \\      f = function () return x end
        \\      coroutine.yield()
        \\    end)
        \\    co()
        \\  end
        \\  collectgarbage()
        \\  T.checkmemory()
        \\  for i = 1, 3 do local _ = {} ; collectgarbage("step") end
        \\  collectgarbage()
        \\  T.checkmemory()
        \\  print(mode, f().name)
        \\end
    expected :: string.["incremental\ta", "generational\ta"]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: in generational mode, objects given a finalizer at each age (new, survival, old1, old) are moved to
 * finobj and their ages kept consistent (correctpointers), and all are finalized.
 */
finalizes_objects_marked_at_each_age #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDMEMTESTS {
        // only the timing of collections differs
        return testing.skip(t, "LUA_HARDMEMTESTS: the ages it pins assume no collection but the ones it makes")
    }
    code : string :
        \\collectgarbage("generational")
        \\collectgarbage("generational")
        \\collectgarbage("stop")
        \\cnt = 0
        \\local objs = {}
        \\for i = 1, 12 do objs[i] = {}; collectgarbage("step"); T.checkmemory() end
        \\local ages = {}
        \\for i = 1, 12 do ages[#ages + 1] = T.gcage(objs[i]) end
        \\print(table and "" or "", ages[1], ages[6], ages[11], ages[12])
        \\for i = 1, 12 do setmetatable(objs[i], {__gc = function () cnt = cnt + 1 end}); T.checkmemory() end
        \\for i = 1, 5 do local _ = {}; collectgarbage("step"); T.checkmemory() end
        \\objs = nil
        \\collectgarbage("step"); T.checkmemory()
        \\collectgarbage(); T.checkmemory()
        \\collectgarbage(); T.checkmemory()
        \\print("finalized", cnt)
        \\collectgarbage("restart")
    expected :: string.["\told\told\told1\tsurvival", "finalized\t12"]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: ages in generational mode through barriers, pinned with T.gcage: a back barrier makes an old table
 * touched1, then touched2, then old; a young object goes survival, old1, old; a forward barrier makes the new object
 * old0 and gray.
 */
ages_objects_through_barriers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDMEMTESTS {
        // only the timing of collections differs
        return testing.skip(t, "LUA_HARDMEMTESTS: the ages it pins assume no collection but the ones it makes")
    }
    code : string :
        \\collectgarbage("generational")
        \\collectgarbage("generational")
        \\collectgarbage("stop")
        \\local old = {}
        \\local up = {}
        \\local function setup (v) up = v end
        \\local ud = T.newuserdata(0, 1)
        \\collectgarbage(); collectgarbage()
        \\print("old", T.gcage(old), T.gcage(setup), T.gcage(ud))
        \\old.x = {}      -- back barrier: old becomes touched1
        \\local t2 = {}
        \\setup(t2)       -- forward barrier on closed upvalue? (upvalue is open here: up is a local of the chunk)
        \\print("after store", T.gcage(old), T.gcage(old.x), T.gcage(t2))
        \\collectgarbage("step"); T.checkmemory()
        \\print("step1", T.gcage(old), T.gcage(old.x), T.gcage(t2))
        \\collectgarbage("step"); T.checkmemory()
        \\print("step2", T.gcage(old), T.gcage(old.x), T.gcage(t2))
        \\collectgarbage("step"); T.checkmemory()
        \\print("step3", T.gcage(old), T.gcage(old.x), T.gcage(t2))
        \\collectgarbage("step"); T.checkmemory()
        \\print("step4", T.gcage(old), T.gcage(old.x), T.gcage(t2))
        \\local mt = {}
        \\setmetatable(old, mt)  -- forward barrier: old black and old, mt new
        \\print("setmt", T.gcage(old), T.gcage(mt), T.gccolor(mt))
        \\collectgarbage("step"); T.checkmemory()
        \\print("step5", T.gcage(old), T.gcage(mt))
        \\collectgarbage("step"); T.checkmemory()
        \\print("step6", T.gcage(old), T.gcage(mt))
        \\collectgarbage("restart")
        \\collectgarbage("incremental")
    expected :: string.[
        "old\told\told\told",
        "after store\ttouched1\tnew\tnew",
        "step1\ttouched2\tsurvival\tsurvival",
        "step2\told\told1\told1",
        "step3\told\told\told",
        "step4\told\told\told",
        "setmt\told\told0\tgray",
        "step5\told\told1",
        "step6\told\told"
    ]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: a finalizer that runs in lua_close and sets another finalizer: the new one never runs (GCSTPCLS).
 */
never_runs_a_finalizer_set_while_closing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if LUA_HARDMEMTESTS {
        // only the timing of collections differs
        return testing.skip(
            t,
            "LUA_HARDMEMTESTS: a full collection at the chunk's next check finalizes the object before \"end\""
        )
    }
    code : string :
        \\collectgarbage("incremental")
        \\setmetatable({}, {__gc = function ()
        \\  setmetatable({}, {__gc = function () print("never") end})
        \\  print("closing")
        \\end})
        \\print("end")
    expected :: string.["end", "closing"]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: luaC_checkfinalizer in the sweep phase, on the object sweepgc points past (sweeptolive moves it) and
 * on a new one: both are finalized, in order, the heap sound at each step.
 */
marks_a_finalizer_during_the_sweep #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\collectgarbage("incremental"); collectgarbage("stop")
        \\local mt = {__gc = function (o) print("fin", o.name) end}
        \\T.gcstate("enteratomic")
        \\local t = {name = "t"}
        \\T.gcstate("sweepallgc")
        \\setmetatable(t, mt)
        \\T.checkmemory()
        \\local t2 = {name = "t2"}
        \\setmetatable(t2, mt)
        \\T.checkmemory()
        \\T.gcstate("callfin"); T.checkmemory()
        \\T.gcstate("pause"); T.checkmemory()
        \\collectgarbage("restart")
        \\t = nil; t2 = nil
        \\collectgarbage(); T.checkmemory()
        \\collectgarbage(); T.checkmemory()
        \\print("after")
    expected :: string.["fin\tt2", "fin\tt", "after"]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: an allocation failing under T.totalmem's limit runs an emergency collection, in incremental and in
 * generational mode, with finalizers pending; it fails as "not enough memory", the heap is sound, and the
 * finalizers run afterwards.
 */
collects_in_an_emergency_in_both_modes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\for _, mode in ipairs{"incremental", "generational"} do
        \\  collectgarbage(mode)
        \\  collectgarbage()
        \\  fins = 0
        \\  for i = 1, 20 do setmetatable({}, {__gc = function () fins = fins + 1 end}) end
        \\  local keep = {}
        \\  for i = 1, 200 do keep[i] = {i} end
        \\  local co = coroutine.create(function () local big = {} ; coroutine.yield() end)
        \\  coroutine.resume(co)
        \\  T.totalmem(T.totalmem() + 30000)
        \\  local ok, e = pcall(function () local t = {} for i = 1, 1e6 do t[i] = {i} end end)
        \\  local infin = fins
        \\  T.totalmem(0)
        \\  T.checkmemory()
        \\  print(mode, ok, e, #keep, keep[200][1], coroutine.status(co))
        \\  collectgarbage(); collectgarbage()
        \\  T.checkmemory()
        \\  print("fins", fins)
        \\end
    expected :: string.[
        "incremental\tfalse\tnot enough memory\t200\t200\tsuspended",
        "fins\t20",
        "generational\tfalse\tnot enough memory\t200\t200\tsuspended",
        "fins\t20"
    ]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: an object marked for finalization whose metatable lost __gc before it ran: GCTM finds no __gc and
 * calls nothing.
 */
skips_a_finalizer_whose_gc_was_removed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\collectgarbage("incremental")
        \\local mt = {__gc = function () print("should not run") end}
        \\setmetatable({}, mt)
        \\mt.__gc = nil
        \\collectgarbage(); collectgarbage()
        \\print("no tm ok")
    expected :: string.["no tm ok"]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: suspended coroutines with deep stacks across full collections (traversethread, luaD_shrinkstack in the
 * atomic phase) and young ones keep their frames and values, in both modes.
 */
keeps_deep_coroutine_stacks_across_collections #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("incremental")
        \\collectgarbage("incremental")
        \\local function deep (n) if n == 0 then coroutine.yield() return 0 end return 1 + deep(n - 1) end
        \\local cos = {}
        \\for i = 1, 10 do
        \\  local co = coroutine.create(function (n) local t = {n} ; deep(n); return t[1] end)
        \\  coroutine.resume(co, 500 * i)
        \\  cos[i] = co
        \\end
        \\collectgarbage(); T.checkmemory()
        \\local sum = 0
        \\for i = 1, 10 do local ok, v = coroutine.resume(cos[i]); sum = sum + v end
        \\collectgarbage(); T.checkmemory()
        \\print("coroutines", sum)
        \\collectgarbage("generational")
        \\for i = 1, 10 do
        \\  local co = coroutine.create(function (n) local t = {n} ; deep(n); return t[1] end)
        \\  coroutine.resume(co, 500 * i)
        \\  cos[i] = co
        \\end
        \\for i = 1, 5 do local _ = {}; collectgarbage("step"); T.checkmemory() end
        \\sum = 0
        \\for i = 1, 10 do local ok, v = coroutine.resume(cos[i]); sum = sum + v end
        \\collectgarbage(); T.checkmemory()
        \\print("coroutines gen", sum)
        \\collectgarbage("incremental")
    expected :: string.["coroutines\t27500", "coroutines gen\t27500"]
    return expect_t_snippet(t, code, expected)
}

/*
 * Upstream: generational mode shifting to major collections (minormajor 1) and back (majorminor 1), and never
 * (minormajor 0), the heap sound throughout.
 */
switches_between_minor_and_major_collections #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\collectgarbage("generational")
        \\collectgarbage("generational")
        \\collectgarbage("param", "minormajor", 1)   -- shift to major almost at once
        \\local kept = {}
        \\for i = 1, 20000 do kept[i % 500 + 1] = {i}; if i % 1000 == 0 then T.checkmemory() end end
        \\collectgarbage("param", "minormajor", 70)
        \\collectgarbage("param", "majorminor", 1)   -- back to minor easily
        \\for i = 1, 20000 do kept[i % 500 + 1] = {i}; if i % 1000 == 0 then T.checkmemory() end end
        \\collectgarbage("param", "majorminor", 50)
        \\collectgarbage("param", "minormajor", 0)   -- never major
        \\for i = 1, 20000 do kept[i % 500 + 1] = {i}; if i % 1000 == 0 then T.checkmemory() end end
        \\collectgarbage("param", "minormajor", 70)
        \\print("switches ok", #kept)
    expected :: string.["switches ok\t500"]
    return expect_t_snippet(t, code, expected)
}
