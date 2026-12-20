-- every constant kind the listing shows, and how it prints each
local a, b, c = nil, true, false
local i1, i2, i3 = 100000, -100000, 9007199254740993
local mx, mn = math.maxinteger, -9223372036854775807 - 1
local big = 9223372036854775807
local f1, f2, f3, f4 = 1.5, -2.25, 0.1, 3.0
local f5, f6, f7 = 1e100, 1e-300, 123456789012345.0
local f8, f9 = 1e15, 2^53
local inf, ninf = 1e400, -1e400
local huge = 1/0
local s1 = "plain"
local s2 = "quote\" backslash\\ bell\a back\b form\f nl\n cr\r tab\t vt\v"
local s3 = "\0\1\2\31\127\128\200\255 end"
local s4 = 'ä utf8 \u{10FFFF}'
local long = [[
a long string, over forty bytes long so it isn't short, with "quotes" and \ backslashes]]
local empty = ""
t = {nil, true, false, 1.0, -0.0, 0.0}
t.k1 = 1.25; t.k2 = "x"; t.k3 = true; t.k4 = false
return a, b, c, i1, i2, i3, mx, mn, big, f1, f2, f3, f4, f5, f6, f7, f8, f9, inf, ninf, huge, s1, s2, s3, s4, long, empty
