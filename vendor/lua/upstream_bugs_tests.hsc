package lua

import testing from "std:testing"

/*
 * Regressions for the bugs lua.org lists against 5.5.1, each fixed here as upstream fixed it (the commits are named at
 * each test and in the code, marked `// Upstream: 5.5.1 bug N`). Each runs the Lua test upstream's commit added to its
 * suite (its testes folder), or the bug's example, on a state with T open (t_state). C Lua 5.5.1, the reference build,
 * still has the bugs: each test says how it differs there.
 */

/*
 * Bug 1 (commit 0b29f40843, gengc.lua): deciding whether to go back from a major collection to minor ones applied the
 * majorminor parameter to a negative byte count, left-shifting a negative value. Shrinking a big table in generational
 * mode made that count negative. C Lua 5.5.1 runs it (the shift is undefined behaviour there, harmless in practice),
 * but fails luaO_applyparam's new assertion in an assertion build.
 */
bug1_majorminor_with_negative_added_bytes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\collectgarbage("generational")
        \\local lim = 1e6
        \\local oldsm = collectgarbage("param", "stepmul", 0)
        \\local oldmm = collectgarbage("param", "majorminor", 2000)
        \\collectgarbage(); collectgarbage()
        \\assert(T.gcquery() == "genminor")
        \\local M = collectgarbage"count" * 1024
        \\local t = {}
        \\for i = 1, lim do t[i] = true end
        \\assert(collectgarbage"count" * 1024 > M + lim * string.packsize"j")
        \\collectgarbage"step"; collectgarbage"step"; collectgarbage"step"
        \\assert(T.gcquery() == "genmajor")
        \\for i = 1, lim do t[i] = nil end
        \\t[2 * lim] = true
        \\assert(collectgarbage"count" < M * 5/4)
        \\collectgarbage"step"
        \\collectgarbage("param", "stepmul", oldsm)
        \\collectgarbage("param", "majorminor", oldmm)
        \\collectgarbage("incremental")
    expect_chunk_ok(t, L, code, "back from genmajor after the table shrank")
    return .Ok
}

/* luaO_applyparam still applies a parameter to a non-negative count as before (bug 1's assertion holds for them). */
bug1_applyparam_on_counts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    p := luaO_codeparam(2000)
    testing.expect_eq(t, luaO_applyparam(p, 0), cast[l_mem](0), "0")
    testing.expect_eq(t, luaO_applyparam(p, 1000), cast[l_mem](20000), "1000 at 2000%")
    testing.expect_eq(t, luaO_applyparam(luaO_codeparam(50), 1000), cast[l_mem](500), "1000 at 50%")
    return .Ok
}

/*
 * Bug 2 (commit e8533201cd, nextvar.lua): a numeric for loop with a NaN initial value, limit or step ran (a NaN limit
 * counted as below the minimum integer; the float loop's skip test was false for NaN). C Lua 5.5.1 runs the second
 * loop here, and the others whose limit or initial value is NaN with a negative step.
 */
bug2_nan_in_numeric_for #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local NaN = 0/0
        \\for i = 1, NaN, 1 do error("should not run the loop") end
        \\for i = 1, NaN, -1 do error("should not run the loop") end
        \\for i = 1.0, NaN do error("should not run the loop") end
        \\for i = 1.0, NaN, -1 do error("should not run the loop") end
        \\for i = NaN, 1 do error("should not run the loop") end
        \\for i = NaN, 1, -1 do error("should not run the loop") end
        \\-- NaN is not negative, so the loop must be ascending (that's somewhat arbitrary)
        \\for i = 2, 1, NaN do error("should not run the loop") end
        \\local s = 0; for i = 1, 5, NaN do s = s + 1 end; assert(s == 1)
        \\-- the limits it truncates are as before
        \\s = 0; for i = 1, math.huge do s = s + 1; if s == 3 then break end end; assert(s == 3)
        \\s = 0; for i = -1, -math.huge, -1 do s = s + 1; if s == 3 then break end end; assert(s == 3)
        \\for i = 1, -math.huge do error("should not run the loop") end
        \\for i = 1, math.huge, -1 do error("should not run the loop") end
    expect_chunk_ok(t, L, code, "no loop runs with a NaN")
    return .Ok
}

/*
 * Bug 3 (commit b35736b9d7, math.lua): '(exp - 0)' was compiled as an addition of -0, and -0.0 + 0 is +0.0 where
 * -0.0 - 0 is -0.0. C Lua 5.5.1 gives +0.0 for the constant.
 */
bug3_minus_zero_minus_constant_zero #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local mz = -0.0
        \\local zi = 0
        \\assert(1/(mz - 0) == 1/(mz - zi))
        \\assert(1/(mz - 0) == -math.huge)
        \\assert(1/(mz + 0) == math.huge)
        \\-- other small constants still use the immediate forms
        \\local x = 10
        \\assert(x - 1 == 9 and x - -1 == 11 and x + 0 == 10)
    expect_chunk_ok(t, L, code, "-0.0 - 0 keeps its sign")
    return .Ok
}

/*
 * Bugs 4 and 6 (commits 15b2a78106 and 4f620271f6, coroutine.lua): a coroutine closing itself from inside its own
 * closing, or where it can't yield, left the interpreter inconsistent; coroutine.close of a coroutine in error by
 * wrap gave an error with no message. Upstream's fix for 6 replaced its fix for 4: a coroutine closes itself only
 * where it can yield, else "cannot close self when non-yieldable". C Lua 5.5.1 closes it in every case: the first
 * close gives true, the wrap's pcall false and no error object, the non-yieldable close true.
 */
bugs4_6_coroutine_closing_itself #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local function func2close (f) return setmetatable({}, {__close = f}) end
        \\do   -- cannot close a coroutine while closing it
        \\  local co
        \\  co = coroutine.create(function()
        \\    local x <close> = func2close(function() coroutine.close(co) end)
        \\    coroutine.yield(20)
        \\  end)
        \\  local st, msg = coroutine.resume(co)
        \\  assert(st and msg == 20)
        \\  st, msg = coroutine.close(co)
        \\  assert(not st and string.find(msg, "cannot close self"))
        \\end
        \\do   -- again, with the coroutine in error mode
        \\  local co = coroutine.wrap(function()
        \\    local a <close> = func2close(function() coroutine.close() end)
        \\    error("y")
        \\  end)
        \\  local st, msg = pcall(co)
        \\  assert(not st and string.find(msg, "cannot close self"))
        \\end
        \\do   -- normal ends, errors and yields in a __close at a coroutine's end
        \\  local X = nil
        \\  local function new ()
        \\    return coroutine.create(function (what)
        \\      local <close>var = func2close(function (t, err)
        \\        if what == "yield" then coroutine.yield()
        \\        elseif what == "error" then error(200)
        \\        else X = "Ok"; return X end
        \\      end)
        \\      string.gsub("a", "a", function () assert(not coroutine.isyieldable()) end)
        \\    end)
        \\  end
        \\  local co = new()
        \\  local st, msg = coroutine.resume(co, "ret")
        \\  assert(st and msg == nil and coroutine.status(co) == "dead")
        \\  assert(X == "Ok")
        \\  co = new()
        \\  st, msg = coroutine.resume(co, "error")
        \\  assert(not st and msg == 200 and coroutine.status(co) == "dead")
        \\  co = new()
        \\  st, msg = coroutine.resume(co, "yield")
        \\  assert(st and msg == nil and coroutine.status(co) == "suspended")
        \\end
        \\do   -- closing itself where it can't yield is an error; where it can, it ends the resume
        \\  local co = coroutine.create(function ()
        \\    string.gsub("a", "a", function () coroutine.close() end)
        \\  end)
        \\  local st, msg = coroutine.resume(co)
        \\  assert(not st and string.find(msg, "cannot close self when non%-yieldable"))
        \\  assert(coroutine.status(co) == "dead")
        \\  local log = ""
        \\  co = coroutine.create(function ()
        \\    local v <close> = func2close(function () log = log .. "v" end)
        \\    pcall(pcall, coroutine.close)
        \\    log = log .. "not reached"
        \\  end)
        \\  st, msg = coroutine.resume(co)
        \\  assert(st and msg == nil and log == "v" and coroutine.status(co) == "dead")
        \\  co = coroutine.create(function ()
        \\    local v <close> = func2close(function () error("verr", 0) end)
        \\    coroutine.close()
        \\  end)
        \\  st, msg = coroutine.resume(co)
        \\  assert(not st and msg == "verr" and coroutine.status(co) == "dead")
        \\end
    expect_chunk_ok(t, L, code, "coroutines closing themselves")
    return .Ok
}

/*
 * Bug 7 (commit edb82e92e0, calls.lua): a tail call kept the count of extra arguments its caller's __call chain had
 * added (debug.getinfo's extraargs). C Lua 5.5.1 gives 1 for f2() and 0 for f5() here.
 */
bug7_tail_calls_update_extraargs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local function f1 ()
        \\  return debug.getinfo(1, "t").extraargs
        \\end
        \\-- tail-call f1, with no extra args
        \\local f2 = setmetatable({}, {__call = function () return f1() end})
        \\assert(f2() == 0)
        \\local f3 = setmetatable({}, {__call = f1})
        \\local f4 = setmetatable({}, {__call = f3})
        \\local function f5() return f4() end
        \\assert(f5() == 2)
        \\assert(f4() == 2 and f3() == 1 and f1() == 0)
    expect_chunk_ok(t, L, code, "extraargs after tail calls")
    return .Ok
}

/*
 * Bug 5 (commit 65c3845d78 and its follow-ups, memerr.lua): an emergency collection while a weak table's resize
 * allocated its new array part could fail to remove a dead entry, which the resize had already copied aside. C Lua
 * 5.5.1's test build fails an assertion in ltable.c here.
 */
bug5_emergency_collection_resizing_a_weak_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\collectgarbage('stop')
        \\local t = setmetatable(table.create(128), {__mode = 'v'})
        \\t[1], t[2], t[128] = true, true, {}
        \\-- Allow allocation of the new hash, but force the subsequent
        \\-- replacement-array allocation to fail and trigger emergency GC.
        \\local hashbytes = 2 * T.sizes().Node   -- size for the new hash
        \\T.totalmem(T.totalmem() + hashbytes)
        \\t[129] = true   -- rehash
        \\T.totalmem(0)
        \\assert(rawget(t, 128) == nil)    -- table at t[128] properly collected
        \\assert(t[1] and t[2] and t[129])
        \\collectgarbage('restart')
    expect_chunk_ok(t, L, code, "the dead entry collected")
    return .Ok
}

/*
 * Tables still grow and shrink through every path of the new resize: array to hash and back, a hash part emptied, the
 * array part dropped, and resizes that fail for memory leave the table whole.
 */
bug5_resize_keeps_every_entry #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local t = {}
        \\for i = 1, 1000 do t[i] = i; t["k" .. i] = -i end
        \\for i = 1, 1000 do assert(t[i] == i and t["k" .. i] == -i) end
        \\for i = 1, 1000 do t["k" .. i] = nil end
        \\for i = 1001, 1100 do t[i] = i end   -- rehash with an empty hash part
        \\for i = 1, 1100 do assert(t[i] == i) end
        \\for i = 1, 1100 do t[i] = nil end
        \\t.x = 1; t.y = 2; t.z = 3; t.w = 4   -- array part dropped
        \\assert(t.x + t.y + t.z + t.w == 10 and #t == 0)
        \\local u = table.create(64)
        \\for i = 1, 64 do u[i] = i * 2 end
        \\u.a = "a"; u[200] = 200
        \\for i = 1, 64 do assert(u[i] == i * 2) end
        \\assert(u.a == "a" and u[200] == 200)
        \\-- resizes that fail for memory leave the table whole
        \\local v = {}
        \\for i = 1, 10 do v[i] = i; v["s" .. i] = i end
        \\local f = function () for i = 11, 200 do v[i] = i; v["s" .. i] = i end end
        \\collectgarbage()
        \\local fails, done = 0, false
        \\for n = 0, 2000 do
        \\  T.totalmem(T.totalmem() + n * 32)
        \\  local ok = pcall(f)
        \\  T.totalmem(0)
        \\  for i = 1, 10 do assert(v[i] == i and v["s" .. i] == i) end
        \\  for i = 11, 200 do assert(v[i] == nil or v[i] == i) end
        \\  if ok then done = true; break end
        \\  fails = fails + 1
        \\end
        \\assert(done and fails > 0)
        \\for i = 1, 200 do assert(v[i] == i and v["s" .. i] == i) end
        \\assert(not pcall(table.create, 1 << 31))
    expect_chunk_ok(t, L, code, "entries kept")
    return .Ok
}

/*
 * Bug 8 (commit 7e5df65b1e, memerr.lua): luaG_runerror ran a collection step before it built its message, so a
 * finalizer could erase a __name from a metatable, and then an emergency collection while the message grew could free
 * that name before it was copied in. C Lua 5.5.1's test library has no T.allocfailhist to run this. Upstream's single
 * history "gf." (a step, the next allocation failing) doesn't reach the name's moment in the port, which allocates in
 * another order, so this tries "g", then k allocations that succeed (k 0 to 8), then a failure: in the test build,
 * without the fix, one of them frees the name before it's copied (the message comes out without it). The history
 * string is kept in a local until the call is done, so the collection can't free it while T reads it.
 */
bug8_type_name_kept_while_formatting_an_error #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local function deep (n) if n > 0 then deep(n - 1) end end
        \\local function foo(a, b) return a < b end
        \\-- stop-the-world collection
        \\local oldstm = collectgarbage("param", "stepmul", 0)
        \\local oldmode = collectgarbage("incremental")
        \\for k = 0, 8 do
        \\  local a = {__name = string.rep("a", 300)}
        \\  local t1 = setmetatable({}, a)
        \\  -- when collected, it will erase __name from t1's metatable
        \\  local t = setmetatable({}, {__gc = function () a.__name = nil end})
        \\  -- collect all garbage and finalize it, and preallocate some stack frames
        \\  collectgarbage(); collectgarbage(); deep(10)
        \\  t = nil     -- allow it to be finalized
        \\  -- force a GC cycle on the next check, then k allocations, then a failure while the message is built
        \\  local h = "g" .. string.rep(".", k) .. "f."
        \\  T.allocfailhist(h)
        \\  local st, msg = pcall(foo, t1, 0)
        \\  T.allocfailhist(""); h = nil
        \\  assert(not st and (msg == "not enough memory" or string.find(msg, string.rep('a', 200))), "k = " .. k .. ": " .. tostring(msg))
        \\end
        \\collectgarbage("param", "stepmul", oldstm)
        \\collectgarbage(oldmode)
    expect_chunk_ok(t, L, code, "the name in the message")
    return .Ok
}

/*
 * Bug 9 (commit cd5e9cb4bc, memerr.lua): lua_pushvfstring gave NULL for a memory error without pushing the error
 * message, so luaL_error went on with the stack one value short. Every failure while building an argument error's
 * message must give "not enough memory" or the whole message. (Upstream's test opens a file with io.input, which this
 * package's states don't have; an argument error with a long type name formats as long a message.) C Lua 5.5.1's test
 * library has no T.allocfailhist to run this.
 */
bug9_pushvfstring_pushes_its_memory_error #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local fname = string.rep("a", 300)  -- long enough to need extra buffer
        \\local obj = setmetatable({}, {__name = fname})
        \\local exp = "^bad argument #1 to 'string.rep' %(string expected, got " .. fname .. "%)"
        \\local hist = "ff"    -- history of failures
        \\local tries = 0
        \\while true do
        \\  T.allocfailhist(hist)
        \\  local st, msg = pcall(string.rep, obj)
        \\  tries = tries + 1
        \\  -- all errors must be either a memory error...
        \\  if msg ~= "not enough memory" then
        \\    T.allocfailhist("")
        \\    -- ...or the expected error message
        \\    assert(type(msg) == "string" and string.find(msg, exp), msg)
        \\    break
        \\  end
        \\  hist = "." .. hist   -- allow one more allocation before failure
        \\end
        \\assert(tries > 1)
    expect_chunk_ok(t, L, code, "a memory error or the message")
    return .Ok
}

/*
 * Bug 10 (commit 0accc32969, cstack.lua): a stack overflow while a vararg function's frame was built let the message
 * handler read the extra arguments before they were in place (debug.getlocal with a negative index). The overflow must
 * come at one exact point, found by a binary search for the stack's size, so the test is as fragile as upstream says
 * it is. C Lua 5.5.1 reads past the varargs here (it crashed or gave garbage in the reference build).
 */
bug10_varargs_hidden_from_a_stack_overflow_handler #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local debug = require "debug"
        \\-- binary search to find stack "size"
        \\local i, j = 1, (1 << 22)
        \\while j - i > 1 do
        \\  local m = (i + j) // 2
        \\  if pcall(table.unpack, {}, 1, m) then  -- no stack overflow?
        \\    i = m
        \\  else
        \\    j = m
        \\  end
        \\end
        \\-- Will raise an overflow when copying its fixed parameters
        \\local function foo (_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _,
        \\                    _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _,
        \\                    ...)
        \\end
        \\-- message handler
        \\local function err (msg)
        \\  -- stack overflow entering 'foo'
        \\  assert(string.find(msg, "stack overflow") and
        \\         debug.getinfo(2, "n").name == "foo")
        \\  -- varargs not set yet: Access should return nil
        \\  return debug.getlocal(2, -10000) or 2001
        \\end
        \\local st, msg = xpcall(function () foo(table.unpack({}, 1, i - 40)) end, err)
        \\assert(not st and msg == 2001, msg)
    expect_chunk_ok(t, L, code, "no varargs while the frame is built")
    return .Ok
}

/*
 * Bug 11 (commit 750892d825, math.lua): reading a hexadecimal float's exponent overflowed an int. (C Lua uses strtod
 * there, where this port, like upstream built without C99, uses lua_strx2number for every hexadecimal numeral.) The
 * same commit refuses numerals longer than L_MAXLENNUM (now 1024 bytes) outright. C Lua 5.5.1 (Windows' strtod) fails
 * the first assertion, and converts the 1101-digit numeral.
 */
bug11_hex_float_exponent_overflow #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\assert(0x1p99999999999999999999999999999999999999 == math.huge)
        \\assert(tonumber("-0x1p99999999999999999999999999999999999999") == -math.huge)
        \\assert(0x1p-99999999999999999999999999999999999999 == 0)
        \\assert(0x10000000000000000000000000000000000p2147483629 == math.huge)
        \\assert(0x0.00000000000000000000000000000000001p-2147483629 == 0)
        \\assert(0x1p4294967296 == math.huge and 0x1p-4294967296 == 0)
        \\assert(tonumber("0x1p2147483647") == math.huge and tonumber("0x1p-2147483648") == 0)
        \\assert(tonumber("0x8p-1") == 4.0 and 0x.1p4 == 1.0 and 0xA.8p0 == 10.5)
        \\-- numerals up to 1024 bytes convert; longer ones don't
        \\local long = "0x" .. string.rep("0", 1020) .. "10"
        \\assert(#long == 1024 and tonumber(long) == 16)
        \\assert(tonumber("1" .. string.rep("0", 1100)) == nil)
        \\assert(tonumber("1" .. string.rep("0", 300)) == 1e300)
    expect_chunk_ok(t, L, code, "exponents past an int")
    return .Ok
}

/*
 * Fixes upstream made after 5.5.1 to bugs lua.org doesn't list (yet), each marked `// Upstream: from upstream SHA
 * (after 5.5.1)` where it's ported, with the test its commit added to the suite.
 */

/*
 * Upstream 8ce98dd536 (locals.lua): a to-be-closed value whose metatable lost its __close before the close was called
 * with the absent key's LUA_VEMPTY copied onto the stack: an assertion's abort in the port's default build (setobj's
 * check), a call of a non-value without asserts. Now the call is of nil: "attempt to call a nil value". Also closed
 * by coroutine.close of a suspended coroutine and of one an error ended (the L7 review's vempty.lua).
 */
upstream_8ce98dd536_closing_a_value_that_lost_its_close_method #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local function foo ()
        \\  local x<close> = setmetatable({}, {__close = 0})
        \\  setmetatable(x, {})
        \\  -- when closing, 'callclosemethod' was using the special nil value
        \\  -- LUA_VEMPTY straight from the empty table
        \\end
        \\local stat, msg = pcall(foo)
        \\assert(not stat and string.find(msg, "attempt to call a nil value"))
        \\local co = coroutine.create(function ()
        \\  local x<close> = setmetatable({}, {__close = 0})
        \\  setmetatable(x, {})
        \\  coroutine.yield()
        \\end)
        \\assert(coroutine.resume(co))
        \\stat, msg = coroutine.close(co)
        \\assert(not stat and string.find(msg, "attempt to call a nil value"))
        \\co = coroutine.create(function ()
        \\  local x<close> = setmetatable({}, {__close = 0})
        \\  setmetatable(x, {})
        \\  error("boom")
        \\end)
        \\stat, msg = coroutine.resume(co)
        \\assert(not stat and string.find(msg, "boom"))
        \\stat, msg = coroutine.close(co)
        \\assert(not stat and string.find(msg, "attempt to call a nil value"))
    expect_chunk_ok(t, L, code, "a call error, no abort")
    return .Ok
}

/*
 * Upstream 8bbc486334 (db.lua, memerr.lua): the debug library inspecting another thread (getinfo, getlocal, sethook,
 * traceback...) could run a collection whose finalizer changed that thread, closing it under getinfo (lua_xmove's
 * assertion: the L7 review's dbthread2.lua). getthread now stops the collector while another thread is inspected,
 * restarting it when the function returns (a to-be-closed table in the thread's argument slot), and leaves it stopped
 * when it was. Upstream's db.lua tests, and dbthread2.lua (which aborts without the fix): the finalizer runs before
 * getinfo looks (in getthread's own table's allocation) or after it, never inside. (Upstream's memerr.lua test, a
 * collection forced at T.allocfailhist("..g"), counts on getinfo's allocations, which differ on this test's state;
 * it passes in the suite's interpreter.)
 */
upstream_8bbc486334_no_collection_while_inspecting_another_thread #test :: fn(
    t : ptr[mut testing.T]
) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\do  -- testing debug library when the collector is already stopped
        \\  local co = coroutine.create(function (a,b) coroutine.yield(a) end)
        \\  assert(coroutine.resume(co))
        \\  assert(collectgarbage("isrunning"))
        \\  collectgarbage("stop")
        \\  debug.sethook(co, print, "l")
        \\  assert(debug.gethook(co) == print and debug.gethook() == nil
        \\         and debug.gethook(coroutine.running()) == nil)
        \\  assert(not collectgarbage("isrunning"))
        \\  collectgarbage("restart")
        \\  debug.sethook(co)
        \\end
        \\do  -- operations on main coroutine
        \\  local info = debug.getinfo(coroutine.running(), 1)
        \\  assert(info.what == "main")
        \\end
        \\do  -- the collector runs again once the function returns, and after an error
        \\  local co = coroutine.create(function (a) coroutine.yield(a) end)
        \\  coroutine.resume(co)
        \\  assert(debug.getinfo(co, 1).what == "Lua" and collectgarbage("isrunning"))
        \\  assert(debug.traceback(co) and collectgarbage("isrunning"))
        \\  assert(not pcall(debug.getlocal, co, 1, {}) and collectgarbage("isrunning"))
        \\end
        \\do  -- a finalizer closing the thread (dbthread2.lua)
        \\  for _, opts in ipairs{"f", "L", "flnSrtu"} do
        \\    local co = coroutine.create(function ()
        \\      local f = load("local a, b, c = 1, 2, 3; coroutine.yield(); return a", "=" .. string.rep("S", 400))
        \\      f()
        \\    end)
        \\    assert(coroutine.resume(co))
        \\    collectgarbage("incremental")
        \\    local oldstm = collectgarbage("param", "stepmul", 0)
        \\    local oldpause = collectgarbage("param", "pause", 0)
        \\    collectgarbage()
        \\    setmetatable({}, {__gc = function () coroutine.close(co) end})
        \\    local ok, r = pcall(debug.getinfo, co, 1, opts)
        \\    collectgarbage("param", "pause", oldpause)
        \\    collectgarbage("param", "stepmul", oldstm)
        \\    assert(ok and collectgarbage("isrunning"))
        \\    assert(r == nil and coroutine.status(co) == "dead" or type(r) == "table", opts)
        \\    collectgarbage()
        \\  end
        \\end
    expect_chunk_ok(t, L, code, "the collector stopped while another thread is inspected")
    return .Ok
}

/*
 * Upstream 3fb640072f (no test of its own): debug.sethook made the hook table with luaL_getsubtable, which stores it in
 * the registry before setting its __mode and metatable, so a memory error there left a table that isn't weak, which
 * every later sethook then used (keeping each hooked thread alive). The first sethook runs out of memory at each
 * limit in turn here (T.totalmem), with the collector stopped so that the stack's growth takes none of them;
 * afterwards the hook table is weak-keyed. Without the fix, 24 of the 201 limits leave one that isn't.
 */
upstream_3fb640072f_hook_table_made_whole #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\local reg = debug.getregistry()
        \\local hook = function () end
        \\local failed, bad = 0, 0
        \\local function deep (k) if k > 0 then return deep(k - 1) + 1 end return string.format("%d", k) + 0 end
        \\collectgarbage()
        \\collectgarbage("stop")  -- keeps the stack and CallInfo list deep's call grew, so no limit falls on their growth
        \\deep(30)
        \\for n = 0, 200 do  -- the first sethook with n more bytes allowed
        \\  reg._HOOKKEY = nil
        \\  T.totalmem(T.totalmem() + n)
        \\  local ok = pcall(debug.sethook, hook, "", 1000000)
        \\  T.totalmem(0)
        \\  if not ok then failed = failed + 1 end
        \\  debug.sethook()
        \\  local ht = reg._HOOKKEY
        \\  if not (getmetatable(ht) == ht and ht.__mode == "k") then bad = bad + 1 end
        \\end
        \\collectgarbage("restart")
        \\assert(failed > 0 and bad == 0, "failed " .. failed .. ", not weak " .. bad)
    expect_chunk_ok(t, L, code, "the hook table is weak")
    return .Ok
}

/*
 * Upstream bd1578bdc5's T.closeerror (ltests.c): with no argument, the message a handle it changed fails to close with;
 * with one that isn't a file handle, an argument error. (Its use with a file is os_lib's
 * lines_iterator_raises_its_close_error, with io.)
 */
upstream_bd1578bdc5_t_closeerror #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, t_state(), "a state")?
    defer lua_close(L)
    code : string :
        \\assert(T.closeerror() == "Numerical argument out of domain")
        \\local ok, msg = pcall(T.closeerror, {})
        \\assert(not ok and string.find(msg, "FILE%* expected"), msg)
    expect_chunk_ok(t, L, code, "the message, and the argument check")
    return .Ok
}
