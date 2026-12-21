-- 1000 suspended scripts; each frame resumes 50 of them with a small budget of work
local scripts = {}
for i = 1, 1000 do
  scripts[i] = coroutine.create(function(id)
    local acc = 0
    while true do
      for k = 1, 20 do acc = acc + (id * k) % 7 end
      coroutine.yield(acc)
    end
  end)
  coroutine.resume(scripts[i], i)
end
local total = 0
local frames = 20000
local nxt = 1
for f = 1, frames do
  for r = 1, 50 do
    local ok, v = coroutine.resume(scripts[nxt], nxt)
    total = total + v
    nxt = nxt % 1000 + 1
  end
end
print(total)
