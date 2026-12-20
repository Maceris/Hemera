-- unusual operand forms and folds
local x, t, obj, a, b, c = ...
local r
t.a_long_field_name_that_is_not_short_at_all_x = 1
r = t.a_long_field_name_that_is_not_short_at_all_x
r = obj:a_long_method_name_that_is_not_short_at_all_x(1)
r = t[1.0]; r = t[-1]; r = t[255]; r = t[256]; r = t[0]; r = t[true]; r = t[nil]
r = x - -127; r = x - -128; r = x - 128; r = x - 127; r = x + -127; r = x + -128
r = x << -127; r = x << -128; r = x << 127; r = x << 128; r = 128 << x; r = -127 << x; r = -128 << x
r = x >> 128; r = x >> -127; r = x >> -128
r = x > 3.0; r = 3.5 < x; r = x == 2^53; r = x == 0.0; r = x < 128; r = x <= -127; r = x >= 129; r = 200 < x
r = x == -127; r = x == 128; r = x == 129; r = 128 == x; r = nil == x; r = "a" == x; r = true == x; r = 1.5 == x
r = 1 < 2; r = 1 == 1; r = "a" < "b"; r = 1.5 <= 2.5
r = not not x; r = not (a == b); r = (a and b) or c; r = a == b; r = not a; r = a and 1 or 2; r = (a or nil)
r = a and b and c; r = a or b or c; r = (a and nil) or false; r = not nil; r = not 0; r = not "s"
r = "a" .. 1 .. 2.5; r = #"abc"; r = -"2"; r = -{}; r = ~1.5; r = ~2.0; r = -(1 // 0); r = 2 ^ 1024; r = -(2 ^ 1024)
r = 0.0 * -1; r = 1e308 + 1e308; r = 5 // 0.0; r = 5 % 0.0; r = 0/0; r = -(0/0)
r = 9223372036854775807 + 1; r = -9223372036854775808; r = 7 // -2; r = 7 % -2; r = -7 // 2.0; r = 7.0 % -3
r = 1 << 62 << 1; r = 3 | 1.0; r = 2^63 & 1; r = 1e100 // 1; r = 0x7fffffffffffffff; r = 0xffffffffffffffff
r = 65535.0; r = 65536.0; r = 65537.0; r = -65535.0; r = -65536.0; r = -65537.0
r = 65535; r = 65536; r = 65537; r = -65535; r = -65536; r = -65537
r = 1e15; r = -0.5 * 2; r = 3 // 0.5; r = -(-(-1)); r = ~~5; r = - - 2.5
r = (-9223372036854775807 - 1) // -1; r = (-9223372036854775807 - 1) % -1; r = (-9223372036854775807 - 1) * -1
r = 2^0.5; r = 10^-2; r = 5 % 1e400; r = -5 % 1e400; r = 5 % -1e400; r = 1e400 % 2
local k <const> = 1 + 2
local s <const> = "str"
local n <const> = nil
local bt <const> = true
local f <const> = 2.5
r = k * 3; r = t[s]; r = t[n]; r = bt and 1; r = f + k; r = -k; r = not k; r = s .. s; r = t[k]; r = x + k; r = k - x
r = (f()); r = (...); r = x == k; r = x < f
local l = 1; l = x > 1; l = l or x; l = (a and b)
return r
