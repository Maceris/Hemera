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
