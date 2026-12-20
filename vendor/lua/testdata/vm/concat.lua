local e = ""
local long = string.rep("L", 50)
print("a" .. e .. "b", e .. e, e .. "x" .. e, #(long .. e), #(e .. long), #(long .. long .. e .. long))
print(#("x" .. e .. "y" .. "z" .. e .. e .. "w"), "x" .. e .. "y" .. "z" .. e .. e .. "w")
print(1 .. 2 .. 3, 1.0 .. e, e .. 2^53, -0.0 .. e .. 1/0)
local s40 = string.rep("s", 40)
print(#(s40 .. ""), #(s40 .. "1"), #("1" .. s40), #(s40 .. s40))
print(("a\0b" .. "\0c") == "a\0b\0c", #("a\0" .. "\0"))
local mt = {__concat = function(a, b)
  local ta, tb = type(a) == "table" and "T" or a, type(b) == "table" and "T" or b
  return "(" .. ta .. "+" .. tb .. ")"
end}
local t = setmetatable({}, mt)
print(t .. "a", "a" .. t, t .. t, 1 .. t, t .. 1.5, "a" .. "b" .. t .. "c" .. "d", t .. "a" .. "b" .. t)
print(pcall(function() return "a" .. {} end))
print(pcall(function() return {} .. "a" .. "b" end))
print(pcall(function() return "a" .. nil end))
print(pcall(function() local x return x .. "a" end))
print(pcall(function() return "a" .. true .. "b" end))
-- length
print(#"", #"abc", #long, #{1, 2, 3}, #setmetatable({1}, {__len = function() return "len" end}))
print(pcall(function() return #5 end))
print(pcall(function() local n = nil return #n end))
