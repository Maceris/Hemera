local n = 0
for i = 1, 200000 do
  local s = "item" .. i .. ":" .. (i * 3) .. ";"
  n = n + #s + #string.format("%d-%s", i, s) + #string.rep("ab", 3) + #string.upper(s)
end
print(n)
