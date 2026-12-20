-- table construction, indexing and method calls
local t = {}
local u = {1, 2, 3; x = 1, ["y"] = 2, [3] = 3, [t] = 4}
local v = {f(), g()}
local w = {..., n = 1}
local k = "key"
local i = 300
t[1] = 1; t[255] = 2; t[256] = 3; t[k] = 4; t.name = t; t[t] = t; t[i] = "s"; t[1.5] = true
t.x = 1.5; t.y = "str"; t.z = nil; t[k] = nil
local r = t[1] + t[256] + t.name + t[k] + t[i] + t[2.5]
r = t:m(); r = t:m(1, 2); r = t.a.b.c:d(...)
gx = 1; gy = gx; gz.w = gy; _ENV.q = 2
local s = {[1] = 1, [2] = 2, x = {y = {z = {}}}}
return t, u, v, w, r, s
