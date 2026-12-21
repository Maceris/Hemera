-- table.insert and table.remove at the end and in the middle, and # on growing and shrinking arrays
local insert, remove = table.insert, table.remove
local sum = 0
for round = 1, 10 do
  local t = {}
  for i = 1, 50000 do insert(t, i) end            -- appends
  for i = 1, 400 do insert(t, 1 + i * 7, -i) end   -- inserts that shift the tail
  for i = 1, 400 do sum = sum + remove(t, 1 + i * 5) end
  while #t > 0 do sum = sum + remove(t) end        -- pops
  sum = sum % 1000000007 + round
end
local s = {}
for i = 1, 200000 do s[#s + 1] = i * 2 end
for i = #s, 1, -2 do s[i] = nil end
-- # of an array with holes is any border (which one isn't fixed), so check it is one rather than print it
local b = #s
local left = 0
for i = 1, 200000 do if s[i] then left = left + s[i] end end
print(sum, b % 2 == 1 and s[b] == b * 2 and s[b + 1] == nil, left)
