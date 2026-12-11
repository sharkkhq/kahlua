-- expect: 100
-- expect: true	true	99
-- expect: true	false	boom
-- expect: false	iter_err
-- expect: false
-- expect: 0
-- expect: 1
-- expect: a-b-c-d

-- 1. Deep recursion > old FRAME_CAP = 64 (100 frames + closures)
local function count_down(n: integer): integer
    if n <= 0 then return 0 end
    return 1 + count_down(n - 1)
end
print(count_down(100))

-- 2. Nested pcall(pcall, ...) success & failure
local ok1, ok2, v = pcall(pcall, function() return 99 end)
print(ok1, ok2, v)
local ok3, ok4, msg = pcall(pcall, function() error("boom") end)
print(ok3, ok4, msg)

-- 3. OP_TFOR_CALL iterator error caught by outer pcall (must not corrupt unwound frame!)
local function bad_iter(s, k)
    error("iter_err")
end
local ok_it, err_it = pcall(function()
    for x in bad_iter, nil, nil do
        print("unreachable")
    end
end)
print(ok_it, err_it)

-- 4. OP_VARARG huge args.n must not smash stack (caught cleanly as stack overflow)
local function bad_vararg(...args)
    args.n = 100000
    return ...
end
local ok_va = pcall(bad_vararg, 1, 2)
print(ok_va)

-- 5. INT64_MIN shift edge case & INT64_MAX numeric for loop wrap guard
local min_i64 = (-9223372036854775807) - 1
print(1 >> min_i64)
local cnt = 0
local max_i64 = 9223372036854775807
for i = max_i64, max_i64, 1 do
    cnt = cnt + 1
end
print(cnt)

-- 6. O(N) 2-pass table.concat
local parts = {"a", "b", "c", "d"}
print(table.concat(parts, "-"))
