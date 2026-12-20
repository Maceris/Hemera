-- 5.5's named varargs: the vararg table, its reads and its uses
local function named(...t) return t[1], t.n, #t end
local function named2(a, ...args) return a, args[2] end
local function escapes(...t) return function() return t end end
local function write(...t) t[1] = 0; return ... end
local function both(...t) local x = ...; return t.n, x end
local function plain(...) local x <const> = ...; return x end
return named(1, 2), named2(1, 2, 3), escapes(), write(1), both(4), plain(5)
