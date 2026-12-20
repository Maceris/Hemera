-- closures, upvalues at several depths, and closing them
local x = 1
local function get() return x end
local function set(v) x = v end
local function outer()
  local y = 2
  return function()
    local z = 3
    return function() x = x + y + z; y = y + 1; return x, y, z end
  end
end
for i = 1, 3 do
  local j = i
  set(function() return i + j end)
end
do
  local k = 4
  get = function() return k end
  if x then goto skip end
  k = 5
  ::skip::
end
while true do
  local m = x
  local h = function() return m end
  if h() then break end
end
return get, set, outer
