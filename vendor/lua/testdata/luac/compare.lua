-- comparisons and tests, as values and as conditions
local a, b = ...
local r
r = a == b; r = a ~= b; r = a < b; r = a <= b; r = a > b; r = a >= b
r = a == 1; r = a ~= 1; r = a < 1; r = a <= 1; r = a > 1; r = a >= 1
r = 1 < a; r = 1 >= a; r = a == -5; r = a == 1.0; r = a < 2.5
r = a == "s"; r = a ~= "s"; r = a == nil; r = a == true; r = a == 1000; r = a < 1000
if a then r = 1 end
if not a then r = 2 end
if a and b then r = 3 elseif a or b then r = 4 else r = 5 end
r = a and b; r = a or b; r = a and 1 or 2; r = not (a == b)
r = a or false; r = b and true
r = (a == b) or (a < b and b <= 10)
while a < b do a = a + 1 end
repeat b = b - 1 until b <= 0
return r
