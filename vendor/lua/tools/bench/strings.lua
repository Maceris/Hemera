-- string building: concatenation with numbers, string.format, rep, upper; a checksum of the bytes made
local byte = string.byte
local n, c = 0, 0
local s, f, u
for i = 1, 200000 do
  s = "item" .. i .. ":" .. (i * 3) .. ";"
  f = string.format("%d-%s", i, s)
  u = string.upper(s)
  n = n + #s + #f + #string.rep("ab", 3) + #u
  c = (c * 31 + byte(f, -3) + byte(u, 2) + byte(s, -2)) % 1000000007
end
print(n, c, s, f, u)
