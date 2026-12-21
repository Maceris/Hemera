-- The suite driver's stand-ins for the libraries L5 brings, run ahead of each L3 and L4 file (suite_tests.hsc) so that
-- the file runs its L3 and L4 parts rather than stopping at its first 'require'. The port's own, not upstream's.
--
-- Each stand-in is plain Lua over the base, coroutine and string libraries, and only as much of its library as the L3
-- and L4 files need. A name the prelude doesn't stand in for raises "'lib.name' is not in the prelude (milestone)", so
-- a file that reaches one stops there, with the piece and its milestone named, rather than running on with a wrong
-- value. The collector (collectgarbage) and T are the port's own, never stood in for.

-- A table whose missing fields are functions raising that they're not stood in for, naming what brings them.
local function partial (lib, milestone, fields)
  return setmetatable(fields, {__index = function (_, name)
    return function ()
      error("'" .. lib .. "." .. tostring(name) .. "' is not in the prelude (" .. milestone .. ")", 2)
    end
  end})
end

-- table (ltablib, L5)
local function unpack (t, i, j)
  i = i or 1
  j = j or #t
  if i > j then return end
  return t[i], unpack(t, i + 1, j)
end

table = partial("table", "ltablib, L5", {
  unpack = unpack,
  pack = function (...) return {n = select("#", ...), ...} end,
  insert = function (t, v) t[#t + 1] = v end,
  concat = function (t, sep, i, j)
    sep = sep or ""
    local r = ""
    for k = i or 1, j or #t do
      r = r .. (k > (i or 1) and sep or "") .. t[k]
    end
    return r
  end,
})

-- math (lmathlib, L5)
math = partial("math", "lmathlib, L5", {
  maxinteger = 0x7fffffffffffffff,
  mininteger = 0x8000000000000000,
  huge = 1 / 0,
  pi = 3.141592653589793,
  -- a float's tostring always has a '.', an exponent, or "inf"/"nan"; an integer's never does
  type = function (x)
    if type(x) ~= "number" then return nil end
    local s = tostring(x)
    if string.find(s, ".", 1, true) or string.find(s, "e", 1, true) or string.find(s, "n", 1, true) then
      return "float"
    end
    return "integer"
  end,
  abs = function (x) if x < 0 then return -x end return x end,
  -- C's fmod, truncating: the result has a's sign
  fmod = function (a, b)
    if b == 0 and math.type(a) == "integer" and math.type(b) == "integer" then
      error("bad argument #2 to 'fmod' (zero)", 2)
    end
    local r = a % b
    if r ~= 0 and (r < 0) ~= (a < 0) then r = r - b end
    return r
  end,
  -- the C library's, closely enough: the files call them for their calls, not their digits
  sin = function (...)
    local x = ...
    if select("#", ...) == 0 or tonumber(x) == nil then
      error("bad argument #1 to 'sin' (number expected, got " ..
        (select("#", ...) == 0 and "no value" or type(x)) .. ")", 2)
    end
    x = tonumber(x) % (2 * math.pi)
    local term, sum = x, x
    for n = 1, 30 do
      term = -term * x * x / ((2 * n) * (2 * n + 1))
      sum = sum + term
    end
    return sum
  end,
  cos = function (x) return math.sin(x + math.pi / 2) end,
  max = function (m, ...)
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if v > m then m = v end
    end
    return m
  end,
  min = function (m, ...)
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if v < m then m = v end
    end
    return m
  end,
})

-- debug (ldblib, L5): setmetatable on a table, as the base's (which is debug's but for __metatable and other types),
-- for tracegc.lua, which gc.lua and cstack.lua load, and getregistry in the test build; anything else raises
debug = partial("debug", "ldblib, L5", {
  setmetatable = function (t, mt)
    if type(t) ~= "table" or (mt ~= nil and getmetatable(t) ~= nil and rawget(getmetatable(t), "__metatable") ~= nil) then
      error("'debug.setmetatable' on a " .. type(t) .. " is not in the prelude (ldblib, L5)", 2)
    end
    return setmetatable(t, mt)
  end,
  -- the registry, through T's stack interpreter, in the test build only (api.lua)
  getregistry = T and function () return T.testC("pushvalue R; return 1") end or nil,
})

-- os and io (loslib, liolib, L5)
os = partial("os", "loslib, L5", {})
io = partial("io", "liolib, L5", {})

-- require (loadlib, L5): the libraries above and those L3 has, by name, or else the suite's own module <name>.lua
-- from the current folder, run once, as package.path's "./?.lua" finds it
local modules = {
  debug = debug, table = table, math = math, os = os, io = io,
  string = string, coroutine = coroutine, _G = _G,
}
function require (name)
  local m = modules[name]
  if m == nil then
    local loader = loadfile(name .. ".lua")
    if loader == nil then
      error("module '" .. tostring(name) .. "' is not in the prelude (loadlib, L5)", 2)
    end
    m = loader(name)
    if m == nil then m = true end
    modules[name] = m
  end
  return m
end
