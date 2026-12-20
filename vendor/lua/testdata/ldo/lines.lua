-- Line numbers in error messages far into a chunk: gaps of more than 127 lines between instructions and runs of
-- more than 128 instructions (MAXIWTHABS) put absolute entries in the line information, which luaG_getfuncline
-- searches before counting the relative ones.
local body = "local x = ...\n"
for i = 1, 400 do
  body = body .. "if x == " .. i .. " then error('at " .. i .. "') end\n" .. string.rep("\n", i % 7 == 0 and 1200 or 3)
end
local f = load(body, "=lines")
for _, k in ipairs({1, 6, 7, 8, 128, 129, 200, 399, 400}) do print(pcall(f, k)) end
print(pcall(load(string.rep("\n", 70000) .. "local t = nil; return t.x", "=far")))
local g = load("local a = 0\n" .. string.rep("a = a + 1\n", 300) .. string.rep("\n", 5000) .. "return a + nil", "=long")
print(pcall(g))
