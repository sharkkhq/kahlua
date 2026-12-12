-- expect-exit: 0
-- expect-stdout:
-- ok-raw
-- ok-table
-- ok-string
-- ok-math

-- 1. rawget / rawset / rawequal / rawlen
local rt = { 10, 20, 30 }
rawset(rt, "k", 99)
assert(rawget(rt, "k") == 99)
assert(rawlen(rt) == 3)
assert(rawlen("hello") == 5)
assert(rawequal(42, 42) == true)
assert(rawequal(42, 42.0) == true)
assert(rawequal(42, "42") == false)
print("ok-raw")

-- 2. table.pack / table.unpack / table.move / table.sort
local pk = table.pack(10, nil, 30, 40)
assert(pk.n == 4 and pk[1] == 10 and pk[2] == nil and pk[3] == 30 and pk[4] == 40)
local u1, u2, u3 = table.unpack({ 7, 8, 9, 10 }, 2, 4)
assert(u1 == 8 and u2 == 9 and u3 == 10)

local mv = { 1, 2, 3, 4, 5 }
table.move(mv, 1, 3, 2) -- overlapping forward shift
assert(mv[1] == 1 and mv[2] == 1 and mv[3] == 2 and mv[4] == 3 and mv[5] == 5)
local mv2 = {}
local ret_mv = table.move(mv, 2, 4, 1, mv2)
assert(ret_mv == mv2 and mv2[1] == 1 and mv2[2] == 2 and mv2[3] == 3)

local arr = { 9, 1, 5, 3, 8, 2, 7, 4, 6, 0 }
table.sort(arr)
for i = 1, #arr do
    assert(arr[i] == i - 1)
end
local strs = { "delta", "alpha", "charlie", "bravo" }
table.sort(strs)
assert(table.concat(strs, ",") == "alpha,bravo,charlie,delta")
print("ok-table")

-- 3. string.byte / char / rep / reverse / format
local b1, b2, b3 = string.byte("ABC", 1, 3)
assert(b1 == 65 and b2 == 66 and b3 == 67)
assert(string.byte("ABC", -1) == 67)
assert(string.char(72, 105, 33) == "Hi!")
assert(string.rep("ab", 3) == "ababab")
assert(string.rep("x", 3, "-") == "x-x-x")
assert(string.rep("x", 0) == "")
assert(string.reverse("kahlua") == "aulhak")
assert(string.format("%s=%d (0x%04X) %% %c", "v", -42, 255, 65) == "v=-42 (0x00FF) % A")
assert(string.format("%-5s|%5d", "hi", 7) == "hi   |    7")
print("ok-string")

-- 4. math constants & functions
assert(math.huge > 1e300)
assert(math.pi > 3.14159 and math.pi < 3.14160)
assert(math.maxinteger == 9223372036854775807)
assert(math.mininteger == -9223372036854775807 - 1)
assert(math.type(5) == "integer")
assert(math.type(5.5) == "float")
assert(math.type("5") == false)
assert(math.tointeger(5.0) == 5)
assert(math.tointeger(5.5) == nil)
assert(math.ult(1, 2) == true)
assert(math.ult(1, -1) == true)
assert(math.ult(-1, 1) == false)
assert(math.sqrt(9) == 3.0)
assert(math.sqrt(2.25) == 1.5)
assert(math.fmod(7, 3) == 1)
assert(math.fmod(-7, 3) == -1)
print("ok-math")
