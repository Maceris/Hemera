local Point = {}
Point.__index = Point
function Point.new(x, y) return setmetatable({x = x, y = y}, Point) end
function Point:add(o) self.x = self.x + o.x; self.y = self.y + o.y; return self end
function Point:len2() return self.x * self.x + self.y * self.y end
local a, b = Point.new(0, 0), Point.new(1, 2)
local s = 0
for i = 1, 10000000 do a:add(b); s = s + a:len2() % 3 end
print(s, a.x, a.y)
