local maxi, mini = 9223372036854775807, -9223372036854775807 - 1
local nan = 0/0
local function each(t, f) local i = 1 while t[i] ~= nil do f(t[i]) i = i + 1 end end
local nums = {maxi, mini, maxi - 1, mini + 1, 2^63, -2^63, 2^53, 2^53 + 1, 9007199254740993, 9007199254740992,
  1, 1.0, 1.5, -1.5, 0, -0.0, 1/0, -1/0, 9.2233720368547748e18, -9.2233720368547748e18, 2^64, -2^64}
each(nums, function(a) each(nums, function(b)
  print(a, b, a < b, a <= b, a == b, a > b, a >= b)
end) end)
each(nums, function(a) print(a, a < nan, a <= nan, nan < a, nan <= a, a == nan) end)
-- immediates
each(nums, function(a) print(a, a < 1, a <= 1, a > 1, a >= 1, a == 1, 1 < a, a < -5, a >= 127, a == 0) end)
-- K constants
each(nums, function(a) print(a, a == 1.5, a == "1", a == 2^53, a ~= maxi) end)
-- strings
local strs = {"", "\0", "a", "a\0", "a\0\0", "a\0b", "a\0a", "ab", "b", "\255", "\128", "z", "Z", "aa", "a\1", "\0a", "\0\0"}
each(strs, function(a) each(strs, function(b)
  print(string.format("%q", a), string.format("%q", b), a < b, a <= b, a == b)
end) end)
print(pcall(function() return 1 < "2" end))
print(pcall(function() return "1" < 2 end))
print(pcall(function() return {} <= {} end))
print(pcall(function() return nil < 1 end))
print(pcall(function() return true >= false end))
print(pcall(function() local a = {} return a > 1 end))
print(pcall(function() local a = {} return 1.5 >= a end))
