-- string.gsub with patterns, captures, a function and a table as the replacement, and string.find/gmatch
local words = {}
for i = 1, 400 do words[i] = "word" .. i .. (i % 3 == 0 and "_x" or "") end
local text = table.concat(words, " ")
local map = {}
for i = 1, 400, 2 do map["word" .. i] = "W" .. i end
local total = 0
for round = 1, 3000 do
  local a, n1 = text:gsub("(%a+)(%d+)", "%2%1")
  local b, n2 = text:gsub("%w+", map)
  local c, n3 = text:gsub("(%d+)", function(d) return #d end)
  local n4 = 0
  for w in a:gmatch("%d+_?x?") do n4 = n4 + #w end
  local p = text:find("word399", 1, true)
  total = total + #a + #b + #c + n1 + n2 + n3 + n4 + p
end
print(total)
