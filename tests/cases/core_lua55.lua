-- expect: 42
-- expect: 10	20	30
-- expect: 55
-- expect: ok

local a = 6
local b = 7
print(a * b)

local function pack3(x, ...args)
    return x, args[1], args[2]
end
print(pack3(10, 20, 30))

local sum = 0
for i = 1, 10 do
    sum = sum + i
end
print(sum)

global g_val = "ok"
print(g_val)
