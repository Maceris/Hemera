local maxi, mini = 9223372036854775807, -9223372036854775807 - 1
local inf = 1/0
local function p(...) print(...) end
local function e(f, ...) local ok, m = pcall(f, ...) print(ok, m) end
-- integer division and modulo
local vals = {7, -7, 0, 1, -1, maxi, mini, 3, -3}
local function each(t, f) local i = 1 while t[i] ~= nil do f(t[i]) i = i + 1 end end
each(vals, function(a) each({2, -2, 3, -3, 1, -1, maxi, mini, 7}, function(b)
  print(a, b, a // b, a % b)
end) end)
e(function(a, b) return a // b end, 1, 0)
e(function(a, b) return a % b end, 1, 0)
e(function(a, b) return a // b end, mini, 0)
p(mini // -1, mini % -1)
local m1 = -1
p(mini // m1, mini % m1)
-- K variants
local x = 7 p(x // -2, x % -2, x // 2, x % 2, -x // 2, -x % 2)
local y = mini p(y // -1, y % -1)
-- floats
each({5.5, -5.5, 0.0, -0.0, inf, -inf, 1e308}, function(a) each({2, -2, 0.5, inf, -inf, 0}, function(b)
  print(a, b, a // b, a % b)
end) end)
p(5 % inf, -5 % inf, 5 % -inf, -5 % -inf, 0.0 % inf)
p(3 % -0.0, -3 % 0.0)
p(1e300 * 1e10 // 1)
-- shifts
each({0, 1, -1, 63, 64, 65, -63, -64, -65, 1000, -1000, maxi, mini}, function(s)
  print(s, 1 << s, -1 << s, 1 >> s, -1 >> s, maxi >> s, mini >> s)
end)
local s = 3 p(s << 62, s << 63, s >> -62, 5 << -1, 5 >> 1, 1 << 2, 1 >> -2)
p(2.0 << 1, 4.0 >> 1.0, ~5.0)
e(function(a) return a << 1 end, 1.5)
e(function(a) return 1 << a end, 2^64)
e(function(a) return ~a end, 2^63)
e(function(a) return a | 1 end, "3")
-- integer overflow wraps
p(maxi + 1, mini - 1, maxi * 2, mini * -1, -mini, maxi + 1 == mini)
local one = 1 p(maxi + one, mini - one)
-- unary minus
local z = 0 p(-z, -(0.0), -mini, -maxi)
-- pow, div
p(2^-1, 0^0, 2^63, 7 / 2, 7 / 0, -7 / 0, 0/0 ~= 0/0)
-- string coercion
p("10" + 1, "0x10" + 0, " 10 " * 2, "1e2" + 0, "10" // "3", "7" % "-2", "2" ^ "3")
p("9223372036854775807" + 0, "9223372036854775808" + 0, "0x7fffffffffffffff" + 1, "0xffffffffffffffff" + 0)
p("1e500" + 0, "-1e500" + 0, ".5" + 0, "5." + 0, "0x.8" + 0, "0x1p4" + 0)
e(function() return "10\0" + 1 end)
e(function() return "abc" + 1 end)
e(function() return "" + 1 end)
e(function() return "10" | 0 end)
e(function() return "3.5" | 0 end)
p(10 .. 20, 1.5 .. "", -0.0 .. "", 1e100 .. "", 2^63 .. "", mini .. "", 0.1 .. "", 1/3 .. "")
p(inf .. "", -inf .. "", 100 // 1.0 .. "")
