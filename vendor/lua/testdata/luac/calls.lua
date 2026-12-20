-- calls, returns, varargs and tail calls
local function f0() end
local function f1(a) return a end
local function f2(a, b) return a, b end
local function fv(...) return ... end
local function fva(a, ...) local x, y = ...; return select('#', ...), x, y end
local function fvt(...) local t = {...}; return #t end
local function tail(x) return f1(x) end
local function tailm(o) return o:m(1) end
f0(); f1(1); f2(1, 2); fv(1, 2, 3)
local a = f1(1)
local b, c = f2(1, 2)
local d = {fv(1, 2)}
print(fv(...))
print((fv(1, 2)))
print(fv(1), fv(2))
return fv(f2(1, 2))
