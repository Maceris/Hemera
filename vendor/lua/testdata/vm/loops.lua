local maxi, mini = 9223372036854775807, -9223372036854775807 - 1
local function run(a, b, c)
  local n, first, last = 0, nil, nil
  local ok, err = pcall(function()
    if c == nil then
      for i = a, b do n = n + 1 if n == 1 then first = i end last = i if n > 20 then break end end
    else
      for i = a, b, c do n = n + 1 if n == 1 then first = i end last = i if n > 20 then break end end
    end
  end)
  local function s(v) if type(v) == "table" then return "table" end return v end
  print(s(a), s(b), s(c), ok, ok and n or err, first, last)
end
run(1, 3) run(3, 1) run(1, 1) run(1, 0)
run(maxi - 2, maxi) run(mini, mini + 2) run(mini + 2, mini, -1) run(maxi, maxi - 2, -1)
run(maxi, mini, -1) run(mini, maxi, maxi) run(mini, maxi, mini) run(maxi, mini, mini) run(mini, maxi)
run(0, maxi, maxi // 3) run(0, mini, mini // 3) run(1, 10, 3) run(10, 1, -3) run(10, 1, -7)
run(1, 3.5) run(1, -3.5, -1) run(1, 2^63) run(1, -2^63) run(1, 2^63, -1) run(1, -2^63, -1)
run(maxi - 1, 2^63) run(mini + 1, -2^63, -1) run(1, 1/0) run(1, -1/0) run(1, 0/0) run(1, 0/0, -1)
run(1, 1e300, maxi // 2) run(-5, -1e300, -1)
run(1, 2, 0) run(1.0, 2, 0) run(1, 2, 0.0) run(1, 2, -0.0)
run(1.0, 3) run(1, 3, 0.5) run(3, 1, -0.5) run(0.1, 1, 0.3) run(1, 0, 0.5) run(1e308, 1/0, 1e308)
run(1, 3, 1/0) run(1, 3, -1/0) run(1/0, 1/0, 1) run(0/0, 1, 1)
run(1, "3") run("1", 3) run(1, 3, "1") run(1.5, "3") run(1, "x") run({}, 1) run(1, nil) run(1, 2, {})
run(1, " 0x10 ") run(1, "3.5") run(1, "1e100") run(1, "-1e100", -1)
run(3, 3, maxi) run(3, 3, mini) run(maxi, maxi, maxi) run(mini, mini, mini)
-- loop variable is a copy; modifying it doesn't affect iterations
local s = 0 for i = 1, 3 do local j = i * 10 s = s + j end print(s)
-- float accumulation
local c = 0 for x = 0, 1, 0.1 do c = c + 1 end print(c)
local c2 = 0 for x = 1, 0, -0.1 do c2 = c2 + 1 end print(c2)
-- generic for
local function iter(st, ctl) if ctl < st then return ctl + 1, ctl * 2 end end
for a, b in iter, 3, 0 do print(a, b) end
for k, v in next, {10, 20} do print(k, v) end
local t = setmetatable({}, {__call = function(self, st, c) if c < 2 then return c + 1 end end})
for v in t, nil, 0 do print("callable", v) end
print(pcall(function() for v in 1 do end end))
print(pcall(function() for v in nil do end end))
-- closing value in generic for
do
  local log = {}
  local closer = setmetatable({}, {__close = function(o, e) log[#log + 1] = "closed:" .. tostring(e) end})
  for v in function(s, c) if c < 2 then return c + 1 end end, nil, 0, closer do log[#log + 1] = v end
  print(log[1], log[2], log[3])
  local log2 = {}
  local closer2 = setmetatable({}, {__close = function(o, e) log2[#log2 + 1] = "closed2" end})
  for v in function(s, c) if c < 5 then return c + 1 end end, nil, 0, closer2 do if v == 2 then break end end
  print(log2[1])
  print(pcall(function() for v in function() end, nil, nil, 42 do end end))
end
-- while/repeat with upvalues and locals in the scope of until
local i = 0 repeat local j = i i = i + 1 until j >= 3 print(i)
-- goto continue
local out = ""
for i = 1, 5 do if i % 2 == 0 then goto cont end out = out .. i ::cont:: end print(out)
