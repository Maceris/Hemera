local s, f = 0, 0.0
for i = 1, 30000000 do s = s + (i % 7) * 3 - (i // 5); f = f + i * 0.5 end
print(s, f)
