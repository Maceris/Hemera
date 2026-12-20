-- __index chains through non-tables
print(type(("abc").len), ("abc"):len(), ("x"):rep(3))
print(pcall(function() local t = setmetatable({}, {__index = 5}) return t.x end))
print(pcall(function() local t = setmetatable({}, {__newindex = 5}) t.x = 1 end))
print(pcall(function() local t = setmetatable({}, {__index = "str"}) return type(t.len) end))
-- C stack overflow through metamethods
local r = setmetatable({}, {})
getmetatable(r).__index = function(t, k) return t[k] end
local ok, m = pcall(function() return r.x end) print(ok, m)
local q = setmetatable({}, {})
getmetatable(q).__add = function(a, b) return a + b end
ok, m = pcall(function() return q + 1 end) print(ok, m)
-- big constructors: NEWTABLE and SETLIST with an extra argument
local function join(n, f)
  local function rec(lo, hi) if lo == hi then return f(lo) .. "," end local mid = (lo + hi) // 2 return rec(lo, mid) .. rec(mid + 1, hi) end
  return rec(1, n)
end
local src = "return {" .. join(3000, function(i) return tostring(i) end) .. "}"
local big = load(src)()
print(#big, big[1], big[1024], big[1025], big[3000])
local src2 = "local function f(...) return {...} end local t = f(" .. join(240, function(i) return tostring(i) end) .. "0) return #t, t[240]"
print(load(src2)())
local src3 = "return {" .. join(1100, function(i) return "k" .. i .. "=" .. i end) .. "}"
local bt = load(src3)() print(bt.k1, bt.k1100)
-- LOADKX: more than 2^17 constants
local src4 = "local t = {" .. join(132000, function(i) return i .. ".5" end) .. "} return #t, t[1], t[131071], t[131072], t[132000]"
print(load(src4)())
-- 5.5 vararg tables
local f = load("local function f(...t) return t[1], t.n, #t, t[3] end return f(1, nil, 3)")
if f then print(f()) else print("no vararg tables") end
local g = load("local function g(...t) t[1] = 'x' return t[1], ... end return g(1, 2)")
if g then print(g()) end
local h = load("local function h(...t) local k = 'n' return t[k], t[2], t[2.0], t['2'] end return h(5, 6)")
if h then print(h()) end
-- global declarations (ERRNNIL)
local gsrc = "global x global function gf() return 1 end return gf()"
print(type(load(gsrc)))
local gsrc2 = "global <const> print; global gv = 10 return gv"
local gf2, ge = load(gsrc2) print(gf2 and gf2() or ge)
local gsrc3 = "gv2 = 1 global gv2 = 10 return gv2"
local gf3, ge3 = load(gsrc3) print(ge3, pcall(gf3))
-- integer keys normalization
local t = {} t[1.0] = "a" t[2^53] = "b" t[-0.0] = "z"
print(t[1], t[2^53], t[0], next({[3.0] = 1}))
print(pcall(function() local t = {} t[0/0] = 1 end))
print(pcall(function() local t = {} t[nil] = 1 end))
print(({})[0/0], ({})[nil])
-- self with a long-string method name is OP_SELF with a register key? (method names are short)
local o = {x = 3} function o.method_name_that_is_quite_long_but_still_short(s) return s.x end
print(o:method_name_that_is_quite_long_but_still_short())
-- upvalues shared and closed
local fs = {}
for i = 1, 3 do local j = i * 2 fs[i] = function(d) j = j + (d or 0) return j end end
print(fs[1](1), fs[1](), fs[2](), fs[3](10))
local function counter() local c = 0 return function() c = c + 1 return c end, function() return c end end
local inc, get = counter() inc() inc() print(get())
-- multiple assignment order and swaps
local a, b, c = 1, 2, 3 a, b, c = c, a, b print(a, b, c)
local tt = {} local i = 1 i, tt[i] = i + 1, 20 print(i, tt[1], tt[2])
-- TESTSET / and-or
print(nil or false, false or nil, 1 and 2, nil and 1, false or 'x', 0 or 1, '' and 'y')
local x = nil local y = x or 5 local z = x and 5 print(y, z)
-- integer for loop with float-convertible step from string? (step must be number)
print(pcall(function() for i = 1, 3, "1" do end end))
