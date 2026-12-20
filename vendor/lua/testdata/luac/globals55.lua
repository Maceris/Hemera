-- 5.5's global declarations
global print, x
global y <const>, z = 1, 2
global function gf(a) return a + x end
global <const> *
local r = print(y, z)
do
  global w = 10
  global q <const> = 20
end
local function inner()
  global u
  u = 1
  return function () global function v() return u end end
end
return r, inner
