local t = {}
local x = 1234567
for i = 1, 4000 do
    x = (x * 16807 + 12345) % 2147483647
    t[i] = x
end
table.sort(t)
local ok = 1
for i = 2, 4000 do
    if t[i - 1] > t[i] then
        ok = 0
    end
end
print(ok, t[1], t[4000])
