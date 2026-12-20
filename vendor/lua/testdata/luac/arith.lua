-- arithmetic and bitwise operators: register, immediate and constant forms, and their metamethod fallbacks
local x, y = ...
local r
r = x + y; r = x - y; r = x * y; r = x / y; r = x % y; r = x ^ y; r = x // y
r = x & y; r = x | y; r = x ~ y; r = x << y; r = x >> y
r = x + 1; r = x - 1; r = 1 + x; r = x + 127; r = x + -128; r = x + 128
r = x << 3; r = x >> 3; r = 3 << x; r = 3 >> x; r = x << -4
r = x + 2.5; r = x - 2.5; r = x * 2.5; r = x / 2.5; r = x % 2.5; r = x ^ 2.5; r = x // 2.5
r = x * 3; r = x % 3; r = x ^ 2; r = x / 4; r = x // 5
r = x & 0xff; r = x | 0xf0; r = x ~ 0x0f
r = 2.5 + x; r = 2.5 * x; r = 2.5 - x; r = 0xff & x
r = x + "s"; r = x .. y; r = x .. y .. r .. "end"
r = -x; r = ~x; r = not x; r = #x
r = 2 + 3 * 4 - 1; r = 7 // 2; r = 7 % -3; r = 2^10; r = 1 / 2; r = 3 & 5; r = ~0; r = -(-9223372036854775807 - 1)
r = 1 // 0; r = 1 % 0; r = 0 / 0; r = "10" + 1; r = 1 << 63; r = 1 >> 1
return r
