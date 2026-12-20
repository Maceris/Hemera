-- Metamethods that grow the stack (deep Lua recursion with many locals) before returning; the
-- caller's registers must survive and the result must land in the right register.
local function deep(n, ...)
  local a, b, c, d, e, f, g, h, i, j, k, l, m, o, p, q, r, s = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18
  if n == 0 then return select('#', ...) + a + s - 19 end
  return (deep(n - 1, n, ...))
end
local function boomg(n) if n == 0 then error("deep") end local x = boomg(n - 1) return x end
local function grow() pcall(boomg, 3000) return deep(600) end
local mt = {}
mt.__index = function(t, k) grow() if k == "method" then return function(self) grow() return "m" end end return "idx:" .. tostring(k) end
mt.__newindex = function(t, k, v) grow() rawset(t, k, v) end
mt.__add = function(a, b) grow() return "add" end
mt.__sub = function(a, b) grow() return "sub" end
mt.__mul = function(a, b) grow() return "mul" end
mt.__mod = function(a, b) grow() return "mod" end
mt.__idiv = function(a, b) grow() return "idiv" end
mt.__band = function(a, b) grow() return "band" end
mt.__shl = function(a, b) grow() return "shl" end
mt.__unm = function(a) grow() return "unm" end
mt.__bnot = function(a) grow() return "bnot" end
mt.__len = function(a) grow() return 77 end
mt.__concat = function(a, b) grow() return "cat" end
mt.__lt = function(a, b) grow() return true end
mt.__le = function(a, b) grow() return false end
mt.__eq = function(a, b) grow() return true end
mt.__call = function(self, x) grow() return x, "called" end
mt.__close = function() grow() end
local function check(label, ...) print(label, ...) end
local function body()
  local x1, x2, x3 = 'keep1', 'keep2', 'keep3'
  local t, u = setmetatable({}, mt), setmetatable({}, mt)
  local key = "k"
  local r1 = t.f        check("getfield", r1, x1)
  local r2 = t[key]     check("gettable", r2, x2)
  local r3 = t[3]       check("geti", r3, x3)
  local r4 = t[2.5]     check("gettable float", r4, x1)
  local r5 = t + 1      check("mmbini", r5, x1)
  local r6 = t - 2.5    check("mmbink", r6, x2)
  local r7 = t * u      check("mmbin", r7, x3)
  local r8 = 5 % t      check("mmbin mod", r8, x1)
  local r9 = t // 2     check("idiv", r9, x1)
  local r10 = t & 1     check("band", r10, x2)
  local r11 = 1 << t    check("shl", r11, x3)
  local r12 = -t        check("unm", r12, x1)
  local r13 = ~t        check("bnot", r13, x2)
  local r14 = #t        check("len", r14, x3)
  local r15 = 'a' .. t .. 'b' .. 1 .. t  check("concat", r15, x1)
  local r16 = t < u     check("lt", r16, x2)
  local r17 = t <= u    check("le", r17, x3)
  local r18 = t < 1     check("lti", r18, x1)
  local r19 = 1 <= t    check("lei/gei", r19, x2)
  local r20 = t > 2     check("gti", r20, x3)
  local r21 = t >= 2.5  check("gei float", r21, x1)
  local r22 = t == u    check("eq", r22, x2)
  local r23 = t ~= u    check("ne", r23, x3)
  local r24, r24b = t(5) check("call", r24, r24b, x1)
  t.newf = 9            check("setfield", rawget(t, "newf"), x2)
  t[key .. 2] = 10      check("settable", rawget(t, "k2"), x3)
  t[7] = 11             check("seti", rawget(t, 7), x1)
  local m = t:method()  check("self", m, x2)
  if t < u then check("lt jump", x3) end
  if not (t <= u) then check("le jump", x1) end
  do local c <close> = t end check("close", x2)
  return x1, x2, x3
end
print(body())
-- the same in a coroutine whose stack starts small
local co = coroutine.wrap(body)
print(co())
-- global access through _ENV's __index that grows the stack
local env = setmetatable({print = print}, {__index = function(_, k) grow() return "g:" .. k end})
local f = load("local a = 'a' local v = undefinedvar return a, v, undefined2", "chunk", "t", env)
print(f())
-- iterator that grows the stack
local function it(s, c) grow() if c < 3 then return c + 1, c * 10 end end
local acc = ""
for a, b in it, nil, 0 do local z = 'z' acc = acc .. a .. b .. z end
print(acc)
-- __close growing the stack during a return of several values
local function retclose(...)
  local c <close> = setmetatable({}, {__close = function() grow() end})
  return ...
end
print(retclose(1, 2, 3))
print(select('#', retclose()))
-- a vararg function whose varargs survive a stack growth
local function va(...)
  grow()
  local a, b, c = ...
  return select('#', ...), a, b, c, ...
end
print(va(1, nil, 3, nil))
-- a C function (pcall) that grows the stack, then the caller reads its registers
local function inpcall()
  local q = 'q'
  local ok, v = pcall(grow)
  return q, ok, v
end
print(inpcall())
-- tail call into a C function from a vararg function
local function tailc(...) return select('#', ...) end
local function tailv(a, ...) return select(2, ...) end
print(tailc(1, 2, 3), tailv(1, 2, 3, 4))
local function tailp(...) return pcall(grow) end
print(tailp(1, 2))
-- error in a deep stack, recovered by pcall, then the stack shrinks
local function boom(n) if n == 0 then error("deep") end local x = boom(n - 1) return x end
local r = 'r'
print(pcall(boom, 5000))
print(r, deep(10))
