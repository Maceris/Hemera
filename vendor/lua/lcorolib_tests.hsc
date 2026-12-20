package lua

import testing from "std:testing"

/*
 * Tests of lcorolib.hsc: the coroutine library through Lua snippets (expect_snippet, lbaselib_tests.hsc), with C
 * lua.exe's output for the same snippets as the expectation.
 */

/**
 * create, resume and yield: values in and out, statuses, a dead coroutine, errors as false plus the object, and
 * argument errors named 'coroutine.*'.
 */
resume_and_yield_pass_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local co = coroutine.create(function(a, b)
        \\  print("started", a, b)
        \\  local c, d = coroutine.yield(a + b)
        \\  print("resumed", c, d)
        \\  local e = coroutine.yield()
        \\  return "end", e
        \\end)
        \\print(type(co), coroutine.status(co))
        \\print(coroutine.resume(co, 1, 2))
        \\print(coroutine.status(co))
        \\print(coroutine.resume(co, "x", "y"))
        \\print(coroutine.resume(co, "last"))
        \\print(coroutine.status(co))
        \\print(coroutine.resume(co))
        \\print(coroutine.resume(coroutine.create(function() error("oops") end)))
        \\print(type(select(2, coroutine.resume(coroutine.create(function() error({}) end)))))
        \\local errco = coroutine.create(function() error("dead now") end)
        \\coroutine.resume(errco)
        \\print(coroutine.status(errco), coroutine.resume(errco))
        \\print(pcall(coroutine.resume, 1))
        \\print(pcall(coroutine.create, 1))
        \\print(pcall(coroutine.status, nil))
        \\print(coroutine.resume(coroutine.create(function(...) return select('#', ...) end)))
        \\print(coroutine.resume(coroutine.create(function() return end)))
    expected :: string.[
        "thread\tsuspended",
        "started\t1\t2",
        "true\t3",
        "suspended",
        "resumed\tx\ty",
        "true",
        "true\tend\tlast",
        "dead",
        "false\tcannot resume dead coroutine",
        "false\tsnippet:15: oops",
        "table",
        "dead\tfalse\tcannot resume dead coroutine",
        "false\tbad argument #1 to 'coroutine.resume' (thread expected, got number)",
        "false\tbad argument #1 to 'coroutine.create' (function expected, got number)",
        "false\tbad argument #1 to 'coroutine.status' (thread expected, got nil)",
        "true\t0",
        "true"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * status as seen from each thread (running, normal, dead), running's main flag, isyieldable, and yield and close
 * outside a coroutine.
 */
status_running_and_isyieldable #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local main, ismain = coroutine.running()
        \\print(type(main), ismain, coroutine.status(main))
        \\local outer
        \\outer = coroutine.create(function()
        \\  local inner = coroutine.create(function()
        \\    print("outer from inner:", coroutine.status(outer))
        \\    print("inner from inner:", coroutine.status(coroutine.running()))
        \\    local _, im = coroutine.running()
        \\    print("inner is main:", im)
        \\    print("close normal:", pcall(coroutine.close, outer))
        \\  end)
        \\  coroutine.resume(inner)
        \\  print("inner after:", coroutine.status(inner))
        \\end)
        \\coroutine.resume(outer)
        \\print(coroutine.isyieldable(), coroutine.isyieldable(main))
        \\print(coroutine.resume(coroutine.create(function() return coroutine.isyieldable() end)))
        \\local sus = coroutine.create(function() coroutine.yield() end)
        \\print(coroutine.isyieldable(sus))
        \\print(pcall(coroutine.isyieldable, 1))
        \\print(pcall(coroutine.yield, 1))
        \\print(pcall(coroutine.close))
        \\print(select('#', coroutine.running()))
    expected :: string.[
        "thread\ttrue\trunning",
        "outer from inner:\tnormal",
        "inner from inner:\trunning",
        "inner is main:\tfalse",
        "close normal:\tfalse\tcannot close a normal coroutine",
        "inner after:\tdead",
        "false\tfalse",
        "true\ttrue",
        "true",
        "false\tbad argument #1 to 'coroutine.isyieldable' (thread expected, got number)",
        "false\tattempt to yield from outside a coroutine",
        "false\tcannot close main thread",
        "2"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * wrap: a generator, a dead one, string errors given the caller's position (luaL_where at level 1), other values and
 * level-0 messages untouched.
 */
wrap_resumes_and_positions_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local gen = coroutine.wrap(function(n) for i = 1, n do coroutine.yield(i) end return "fin" end)
        \\print(gen(3), gen(), gen(), gen())
        \\print(pcall(gen))
        \\local bad = coroutine.wrap(function() error("wrapped error") end)
        \\print(pcall(bad))
        \\local bad2 = coroutine.wrap(function() error({code = 7}) end)
        \\local ok, e = pcall(bad2) print(ok, type(e), e.code)
        \\local bad3 = coroutine.wrap(function() error("lvl0", 0) end)
        \\print(pcall(bad3))
        \\print(pcall(function() local w = coroutine.wrap(function() error("inner") end); w() end))
        \\print(pcall(coroutine.wrap, 1))
        \\local w2 = coroutine.wrap(function() local x = nil; return x.y end)
        \\print(pcall(w2))
        \\print(select('#', coroutine.wrap(function() return 1, nil, nil end)()))
    expected :: string.[
        "1\t2\t3\tfin",
        "false\tcannot resume dead coroutine",
        "false\tsnippet:4: wrapped error",
        "false\ttable\t7",
        "false\tlvl0",
        "false\tsnippet:10: snippet:10: inner",
        "false\tbad argument #1 to 'coroutine.wrap' (function expected, got number)",
        "false\tsnippet:12: attempt to index a nil value (local 'x')",
        "3"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * close: pending to-be-closed variables closed with nil, an error in one returned, a dead coroutine's error, wrap
 * closing on error, and a coroutine closing itself.
 */
close_runs_pending_closes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local co = coroutine.create(function()
        \\  local x <close> = setmetatable({}, {__close = function(_, e) print("closing x", e) end})
        \\  coroutine.yield(1)
        \\  print("never")
        \\end)
        \\print(coroutine.resume(co))
        \\print(coroutine.close(co), coroutine.status(co))
        \\print(coroutine.close(co))
        \\print(coroutine.close(coroutine.create(print)))
        \\local co2 = coroutine.create(function()
        \\  local y <close> = setmetatable({}, {__close = function() error("close error") end})
        \\  coroutine.yield()
        \\end)
        \\coroutine.resume(co2)
        \\print(coroutine.close(co2))
        \\print(coroutine.status(co2))
        \\local co3 = coroutine.create(function() error("died") end)
        \\print(coroutine.resume(co3))
        \\print(coroutine.close(co3))
        \\print(pcall(coroutine.close, 1))
        \\local co4 = coroutine.wrap(function()
        \\  local z <close> = setmetatable({}, {__close = function(_, e) print("closing z", e) end})
        \\  error("err in wrap")
        \\end)
        \\print(pcall(co4))
        \\local co5
        \\co5 = coroutine.create(function()
        \\  local w <close> = setmetatable({}, {__close = function() print("closing w") end})
        \\  coroutine.close(co5)
        \\  print("never")
        \\end)
        \\print(coroutine.resume(co5))
        \\print(coroutine.status(co5))
        \\local co6 = coroutine.create(function()
        \\  local w <close> = setmetatable({}, {__close = function() error("in self close", 0) end})
        \\  coroutine.close()
        \\end)
        \\print(coroutine.resume(co6))
    expected :: string.[
        "true\t1",
        "closing x\tnil",
        "true\tdead",
        "true",
        "true",
        "false\tsnippet:11: close error",
        "dead",
        "false\tsnippet:17: died",
        "false\tsnippet:17: died",
        "false\tbad argument #1 to 'coroutine.close' (thread expected, got number)",
        "closing z\tsnippet:23: err in wrap",
        "false\tsnippet:23: err in wrap",
        "closing w",
        "true",
        "dead",
        "false\tin self close"
    ]
    return expect_snippet(t, code, expected)
}

/**
 * The review's sweep of the library (l3_review libs 17): closing a normal coroutine and the main thread, a coroutine
 * closing itself (through wrap too, with an erroring __close), wrap's errors and positions, resuming a running or
 * normal one, and yields across pcall, xpcall, __index, __pairs and a load reader (which can't).
 */
runs_the_review_s_coroutine_sweep #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function P(...) print(select('#', ...), ...) end
        \\local function E(f, ...) P(pcall(f, ...)) end
        \\
        \\P(type(coroutine.running()), select(2, coroutine.running()))
        \\P(select(2, coroutine.running()))
        \\P(coroutine.isyieldable())
        \\E(coroutine.close)
        \\E(coroutine.close, coroutine.running())
        \\E(coroutine.status)
        \\E(coroutine.status, 12)
        \\E(coroutine.resume, 12)
        \\E(coroutine.create, 12)
        \\E(coroutine.wrap, nil)
        \\E(coroutine.yield, 1)
        \\E(coroutine.isyieldable, 12)
        \\
        \\local main = coroutine.running()
        \\local co
        \\co = coroutine.create(function(a, b)
        \\  P("in", a, b, coroutine.status(co), coroutine.status(main), coroutine.isyieldable())
        \\  P(select(2, coroutine.running()))
        \\  E(coroutine.close, main)
        \\  local inner = coroutine.create(function()
        \\    P("inner sees outer as", coroutine.status(co))
        \\    E(coroutine.close, co)
        \\    coroutine.yield()
        \\  end)
        \\  coroutine.resume(inner)
        \\  P(coroutine.status(inner))
        \\  P(coroutine.close(inner), coroutine.status(inner))
        \\  local x, y = coroutine.yield(a + b)
        \\  P("got", x, y)
        \\  return "done", 1, 2
        \\end)
        \\P(coroutine.status(co))
        \\P(coroutine.resume(co, 1, 2))
        \\P(coroutine.status(co))
        \\P(coroutine.resume(co, "x", "y"))
        \\P(coroutine.status(co))
        \\P(coroutine.resume(co))
        \\P(coroutine.close(co))
        \\P(coroutine.status(co))
        \\
        \\-- error inside
        \\local ce = coroutine.create(function() error("oops") end)
        \\P(coroutine.resume(ce))
        \\P(coroutine.status(ce))
        \\P(coroutine.close(ce))
        \\P(coroutine.status(ce))
        \\P(coroutine.close(ce))
        \\local ce2 = coroutine.create(function() error({}) end)
        \\P(select("#", coroutine.resume(ce2)))
        \\P(type(select(2, coroutine.close(ce2))))
        \\
        \\-- close suspended with tbc
        \\local log = {}
        \\local ct = coroutine.create(function()
        \\  local x <close> = setmetatable({}, {__close = function(_, e) P("closing x", e) end})
        \\  local y <close> = setmetatable({}, {__close = function(_, e) error("in close") end})
        \\  coroutine.yield(1)
        \\end)
        \\P(coroutine.resume(ct))
        \\P(coroutine.close(ct))
        \\P(coroutine.status(ct))
        \\P(coroutine.resume(ct))
        \\
        \\-- close a not-started one
        \\local ns = coroutine.create(print)
        \\P(coroutine.status(ns))
        \\P(coroutine.close(ns))
        \\P(coroutine.status(ns))
        \\P(coroutine.resume(ns))
        \\
        \\-- running coroutine closes itself
        \\local self_close = coroutine.create(function()
        \\  local z <close> = setmetatable({}, {__close = function(_, e) P("z closed", e) end})
        \\  coroutine.close()
        \\  P("not reached")
        \\end)
        \\P(coroutine.resume(self_close))
        \\P(coroutine.status(self_close))
        \\local self_close2 = coroutine.wrap(function()
        \\  local z <close> = setmetatable({}, {__close = function(_, e) error("zz") end})
        \\  coroutine.close(coroutine.running())
        \\end)
        \\E(self_close2)
        \\
        \\-- wrap errors and positions
        \\local w = coroutine.wrap(function() error("werr") end)
        \\E(w)
        \\local w2 = coroutine.wrap(function() error("werr", 0) end)
        \\E(w2)
        \\local w3 = coroutine.wrap(function() error({code = 1}) end)
        \\P(type(select(2, pcall(w3))))
        \\local w4 = coroutine.wrap(function() return 1 end)
        \\P(w4())
        \\E(w4)
        \\local w5 = coroutine.wrap(function() local t = nil; return t.x end)
        \\E(w5)
        \\local w6 = coroutine.wrap(function() coroutine.yield(1, 2) return 3 end)
        \\P(w6())
        \\P(w6())
        \\E(w6)
        \\local w7 = coroutine.wrap(function()
        \\  local z <close> = setmetatable({}, {__close = function(_, e) P("w7 close", e) end})
        \\  error("w7")
        \\end)
        \\E(w7)
        \\local w8 = coroutine.wrap(function()
        \\  local z <close> = setmetatable({}, {__close = function(_, e) error("w8 close") end})
        \\  error("w8")
        \\end)
        \\E(w8)
        \\local function wrapper() local f = coroutine.wrap(function() error("lvl") end) f() end
        \\E(wrapper)
        \\-- resume running / normal
        \\local r
        \\r = coroutine.create(function() return coroutine.resume(r) end)
        \\P(coroutine.resume(r))
        \\local outer
        \\outer = coroutine.create(function()
        \\  local inner = coroutine.create(function() return coroutine.resume(outer) end)
        \\  return coroutine.resume(inner)
        \\end)
        \\P(coroutine.resume(outer))
        \\P(coroutine.resume(coroutine.running()))
        \\-- many args/results
        \\local big = coroutine.create(function(...) return select("#", ...) end)
        \\P(coroutine.resume(big, string.byte(string.rep("a", 200), 1, -1)))
        \\-- yield across pcall
        \\local yp = coroutine.create(function() return pcall(function() coroutine.yield("from pcall") return "after" end) end)
        \\P(coroutine.resume(yp))
        \\P(coroutine.resume(yp))
        \\-- yield from metamethod / load reader
        \\local ym = coroutine.wrap(function()
        \\  local t = setmetatable({}, {__index = function(t, k) return coroutine.yield(k) end})
        \\  return t.foo
        \\end)
        \\P(ym())
        \\P(ym("bar"))
        \\local yr = coroutine.wrap(function()
        \\  return load(function() return coroutine.yield("r") end)
        \\end)
        \\P(pcall(yr))
        \\-- yield across pairs' __pairs
        \\local yp2 = coroutine.wrap(function()
        \\  for k, v in pairs(setmetatable({}, {__pairs = function(t) coroutine.yield("in __pairs") return next, {5}, nil end})) do return k, v end
        \\end)
        \\P(yp2())
        \\P(yp2())
        \\-- isyieldable of other
        \\local iy = coroutine.create(function() coroutine.yield() end)
        \\P(coroutine.isyieldable(iy))
        \\coroutine.resume(iy)
        \\P(coroutine.isyieldable(iy))
        \\P(coroutine.isyieldable(main))
        \\-- error with non-string in wrap gets no position
        \\local wn = coroutine.wrap(function() error(42) end)
        \\P(pcall(wn))
        \\-- dead wrap
        \\local wd = coroutine.wrap(function() end)
        \\wd()
        \\P(pcall(wd))
        \\-- table.unpack absent; xpcall in coroutine with yield
        \\local xy = coroutine.create(function() return xpcall(function() coroutine.yield(1) error("x") end, function(m) return "h:" .. m end) end)
        \\P(coroutine.resume(xy))
        \\P(coroutine.resume(xy))
    expected :: string.[
        "2\tthread\ttrue",
        "1\ttrue",
        "1\tfalse",
        "2\tfalse\tcannot close main thread",
        "2\tfalse\tcannot close main thread",
        "2\tfalse\tbad argument #1 to 'coroutine.status' (thread expected, got no value)",
        "2\tfalse\tbad argument #1 to 'coroutine.status' (thread expected, got number)",
        "2\tfalse\tbad argument #1 to 'coroutine.resume' (thread expected, got number)",
        "2\tfalse\tbad argument #1 to 'coroutine.create' (function expected, got number)",
        "2\tfalse\tbad argument #1 to 'coroutine.wrap' (function expected, got nil)",
        "2\tfalse\tattempt to yield from outside a coroutine",
        "2\tfalse\tbad argument #1 to 'coroutine.isyieldable' (thread expected, got number)",
        "1\tsuspended",
        "6\tin\t1\t2\trunning\tnormal\ttrue",
        "1\tfalse",
        "2\tfalse\tcannot close a normal coroutine",
        "2\tinner sees outer as\tnormal",
        "2\tfalse\tcannot close a normal coroutine",
        "1\tsuspended",
        "2\ttrue\tdead",
        "2\ttrue\t3",
        "1\tsuspended",
        "3\tgot\tx\ty",
        "4\ttrue\tdone\t1\t2",
        "1\tdead",
        "2\tfalse\tcannot resume dead coroutine",
        "1\ttrue",
        "1\tdead",
        "2\tfalse\tsnippet:45: oops",
        "1\tdead",
        "2\tfalse\tsnippet:45: oops",
        "1\tdead",
        "1\ttrue",
        "1\t2",
        "1\ttable",
        "2\ttrue\t1",
        "2\tclosing x\tsnippet:59: in close",
        "2\tfalse\tsnippet:59: in close",
        "1\tdead",
        "2\tfalse\tcannot resume dead coroutine",
        "1\tsuspended",
        "1\ttrue",
        "1\tdead",
        "2\tfalse\tcannot resume dead coroutine",
        "2\tz closed\tnil",
        "1\ttrue",
        "1\tdead",
        "2\tfalse\tsnippet:83: zz",
        "2\tfalse\tsnippet:89: werr",
        "2\tfalse\twerr",
        "1\ttable",
        "1\t1",
        "2\tfalse\tcannot resume dead coroutine",
        "2\tfalse\tsnippet:98: attempt to index a nil value (local 't')",
        "2\t1\t2",
        "1\t3",
        "2\tfalse\tcannot resume dead coroutine",
        "2\tw7 close\tsnippet:106: w7",
        "2\tfalse\tsnippet:106: w7",
        "2\tfalse\tsnippet:110: w8 close",
        "2\tfalse\tsnippet:114: snippet:114: lvl",
        "3\ttrue\tfalse\tcannot resume non-suspended coroutine",
        "4\ttrue\ttrue\tfalse\tcannot resume non-suspended coroutine",
        "2\tfalse\tcannot resume non-suspended coroutine",
        "2\ttrue\t200",
        "2\ttrue\tfrom pcall",
        "3\ttrue\ttrue\tafter",
        "1\tfoo",
        "1\tbar",
        "3\ttrue\tnil\tattempt to yield across a C-call boundary",
        "1\tin __pairs",
        "2\t1\t5",
        "1\ttrue",
        "1\ttrue",
        "1\tfalse",
        "2\tfalse\t42",
        "2\tfalse\tcannot resume dead coroutine",
        "2\ttrue\t1",
        "3\ttrue\tfalse\th:snippet:165: x"
    ]
    return expect_snippet(t, code, expected)
}
