-- Every metamethod kind yields; the resumed value becomes its result. Each comparison is run with a
-- true and a false answer, so luaV_finishOp's jump is taken both ways.
local y = coroutine.yield
local function deep(n) local a, b, c, d, e, f, g, h = 1, 2, 3, 4, 5, 6, 7, 8 if n == 0 then return 0 end return (deep(n - 1)) + a - 1 end
local mt = {}
for _, ev in ipairs({"__add", "__sub", "__mul", "__div", "__mod", "__pow", "__idiv", "__band", "__bor", "__bxor",
  "__shl", "__shr", "__concat", "__lt", "__le", "__eq"}) do
  mt[ev] = function(a, b) return y(ev) end
end
mt.__unm = function(a) return y("__unm") end
mt.__bnot = function(a) return y("__bnot") end
mt.__len = function(a) return y("__len") end
mt.__index = function(t, k) return y("__index") end
mt.__newindex = function(t, k, v) rawset(t, k, y("__newindex")) end
mt.__call = function(self, ...) return y("__call") end
mt.__close = function() y("__close") end

local function driver(name, f, answers)
  local co = coroutine.create(f)
  local log = {}
  local res = {coroutine.resume(co)}
  local i = 1
  while coroutine.status(co) ~= "dead" do
    log[#log + 1] = tostring(res[2])
    local ans = answers[i] if ans == nil then ans = "r" .. i end
    i = i + 1
    deep(300) -- grow the main stack in between
    res = {coroutine.resume(co, ans)}
  end
  local out = {}
  for k = 1, #log do out[#out + 1] = log[k] end
  print(name, #log, out[1], out[2], out[3], out[4], res[1], res[2], res[3], res[4], res[5], res[6])
end

local function mk() return setmetatable({}, mt), setmetatable({}, mt) end
-- comparisons, true then false, in conditional jumps and as values
for _, ans in ipairs({true, false, 0, nil}) do
  local A = {ans, ans, ans, ans, ans, ans, ans, ans, ans, ans, ans, ans, ans, ans}
  driver("cmp " .. tostring(ans), function()
    local t, u = mk()
    local r = {}
    r[1] = t < u
    r[2] = t <= u
    r[3] = t < 1      -- LTI
    r[4] = t <= 1     -- LEI
    r[5] = t > 1      -- GTI
    r[6] = t >= 1     -- GEI
    r[7] = t == u     -- EQ
    r[8] = t ~= u
    r[9] = 1.5 < t    -- GTI float? (immediate float)
    r[10] = t < 2.5
    local s = ""
    for k = 1, 10 do s = s .. tostring(r[k]) .. "," end
    if t < u then s = s .. "j1" end
    if not (t <= u) then s = s .. "j2" end
    if t == u then s = s .. "j3" end
    if 3 > t then s = s .. "j4" end
    return s
  end, A)
end
-- arithmetic and other kinds
driver("arith", function()
  local t, u = mk()
  local k = "key"
  return t + u, t - 1, t * 2.5, 5 / t, t % 3, t ^ u, t // 1, t & u, 3 | t, t ~ 1.0, t << 1, 2 >> t, -t, ~t
end, {})
driver("more", function()
  local t, u = mk()
  local k = "key"
  local a = #t
  local b = t[k]
  local c = t[1]
  local d = t.field
  local e = t:meth2()
  t[k] = 1
  t[2] = 2
  t.f = 3
  local g = t(1, 2)
  return a, b, c, d, rawget(t, "key"), rawget(t, 2), rawget(t, "f"), g
end, {"L", "B", "C", "D", function() return "meth" end, "E", "S1", "S2", "S3", "call"})
driver("concat", function()
  local t, u = mk()
  local x = "x"
  return x .. t .. u .. x .. 1 .. t, t .. 2
end, {"A", "B", "C", "D"})
driver("global", function()
  local f = load("return gx, gy", "g", "t", setmetatable({}, mt))
  return f()
end, {"GX", "GY"})
driver("setglobal", function()
  local f = load("gz = 1 gw = 2 return rawget(_ENV, 'gz'), rawget(_ENV, 'gw')", "s", "t", setmetatable({rawget = rawget}, mt))
  return f()
end, {"SZ", "SW"})
driver("close", function(...)
  local t = mk()
  do local c1 <close> = t local c2 <close> = t end
  local c3 <close> = t
  return 1, 2, 3
end, {})
driver("tforcall", function()
  local s = ""
  for a, b in function(st, c) if c < 3 then y("it" .. c) return c + 1, "v" end end, nil, 0 do s = s .. a .. b end
  return s
end, {})
-- a pcall inside a coroutine with a yield in a metamethod
driver("pcall", function()
  local t, u = mk()
  local ok, v = pcall(function() return t + u end)
  return ok, v
end, {"P"})
-- yield across a metamethod called from a C function: not allowed
print(coroutine.resume(coroutine.create(function()
  local t = mk()
  return pcall(tostring, setmetatable({}, {__tostring = function() return y("no") end}))
end)))
