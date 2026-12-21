-- every part a binary chunk carries: constants of each type, short, long and
-- repeated strings, upvalues in and out of the stack, nested functions,
-- varargs, locals, and absolute line information
local t = {}
t[true] = false
t[false] = true
t.n = nil
t[1] = 42
t[2] = -7
t[3] = 9007199254740993
t[4] = -9223372036854775807 - 1
t[5] = 1.5
t[6] = -0.0
t[7] = 1e300
t[8] = "short"
t[9] = "a long string, longer than forty bytes, so it isn't interned"
t[10] = "a long string, longer than forty bytes, so it isn't interned"
t[11] = "short"
t[12] = ""
t[13] = "with\0a zero"

local function counter(start)
  local n = start
  return function(step)
    n = n + (step or 1)
    return function() return n end
  end
end

local function va(a, ...)
  local s = a
  for i = 1, select("#", ...) do s = s + (select(i, ...)) end
  return s, ...
end

local function vt(...)
  local args <const> = {...}
  return #args
end

local c = counter(10)
local get = c(5)
print(get(), va(1, 2, 3), vt(1, nil, 3))
print(t[true], t[false], t.n, t[1], t[2], t[3], t[4], t[5], t[6], t[7])
print(t[8], #t[9], t[9] == t[10], t[11], #t[12], #t[13])










































































































































print("after a gap of lines")
local ok, err = pcall(function() local x = nil; return x.y end)
print(ok, err)
