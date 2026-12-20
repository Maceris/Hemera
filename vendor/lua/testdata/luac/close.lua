-- to-be-closed and const variables
local c <const> = 10
local s <const> = "const string"
local f <const> = 2.5
do
  local x <close> = setmetatable({}, {__close = print})
  local y <close> = nil
  print(x, c, s, f)
end
local function g()
  local z <close> = newclosable()
  return z, 1
end
local function h()
  local z <close> = newclosable()
  return g()
end
for k, v in pairs({}) do
  local w <close> = v
  if k then break end
end
return g, h
