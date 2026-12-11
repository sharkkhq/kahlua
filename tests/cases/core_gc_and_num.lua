-- expect: 500
-- expect: false
-- expect: true
-- expect: 2000

-- 1. Deeply nested table chain (500 deep) + GC churn: iterative gray-list mark must not overflow stack
local root = { depth = 0 }
local cur = root
for i = 1, 500 do
    local nxt = { depth = i }
    cur.next = nxt
    cur = nxt
end
-- Trigger GC sweeps while deep chain is live
for i = 1, 1000 do
    local tmp = { a = i, b = "garbage_" .. tostring(i) }
end
local walk = root
while walk.next ~= nil do
    walk = walk.next
end
print(walk.depth)

-- 2. Exact int/float equality for |i| > 2^53 (must not lose precision)
local big_i = (1 << 53) + 1
local big_f = (1 << 53) + 0.0
print(big_i == big_f)
local exact_i = (1 << 53)
print(exact_i == big_f)

-- 3. O(log N) #t on 2000-element array
local arr = table.create(2000)
for i = 1, 2000 do
    arr[i] = i
end
print(#arr)
