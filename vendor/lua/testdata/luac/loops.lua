-- numeric and generic for, while, repeat, break and goto
local s = 0
for i = 1, 10 do s = s + i end
for i = 10, 1, -1 do s = s + i end
for i = 1.0, 2.0, 0.5 do s = s + i end
for i = s, s * 2, s // 3 do s = s + 1 end
for k, v in pairs(t) do s = s + v end
for k, v, w, z in next, t, nil, nil do s = k end
for _ in ipairs(t) do break end
while s > 0 do
  s = s - 1
  if s == 5 then break end
  if s == 7 then goto continue end
  s = s - 1
  ::continue::
end
repeat local q = s; s = s + 1 until q > 10
do goto e end
s = 0
::e::
::top:: s = s + 1
if s < 100 then goto top end
return s
