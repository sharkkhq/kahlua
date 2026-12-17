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

-- Custom comparators, records, callable tables, pcall & invalid order guard (Issue #8)
local desc = { 3, 1, 4, 1, 5, 9, 2, 6, 5, 3, 5 }
table.sort(desc, function(a, b) return a > b end)
assert(table.concat(desc, ",") == "9,6,5,5,5,4,3,3,2,1,1")

local recs = { { k = "c", v = 3 }, { k = "a", v = 1 }, { k = "b", v = 2 } }
table.sort(recs, function(a, b) return a.v < b.v end)
assert(recs[1].k == "a" and recs[2].k == "b" and recs[3].k == "c")

local call_cmp = setmetatable({}, { __call = function(_, a, b) return a > b end })
local ct = { 1, 5, 3, 2, 4 }
table.sort(ct, call_cmp)
assert(table.concat(ct, ",") == "5,4,3,2,1")

local ok_bad_ord, err_bad_ord = pcall(table.sort, { 1, 1, 1, 1, 1 }, function(a, b) return a <= b end)
assert(not ok_bad_ord and err_bad_ord == "invalid order function for sorting")
local ok_bad_ord2, err_bad_ord2 = pcall(table.sort, { 1, 2, 3, 4, 5 }, function() return true end)
assert(not ok_bad_ord2 and err_bad_ord2 == "invalid order function for sorting")
local ok_cmp_err, err_cmp_msg = pcall(table.sort, { 3, 1, 2 }, function() error("cmp_boom") end)
assert(not ok_cmp_err and err_cmp_msg == "cmp_boom")
local ok_bad_fn = pcall(table.sort, { 1 }, 123)
assert(not ok_bad_fn)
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

-- string.format .precision, flags & %q/%o/%e/%E/%G (Issue #8)
assert(string.format("%.2f", 3.14159) == "3.14")
assert(string.format("%.2f", 3.146) == "3.15")
assert(string.format("%.0f", 3.7) == "4")
assert(string.format("%#.0f", 3.0) == "3.")
assert(string.format("%.2f", 9.999) == "10.00")
assert(string.format("%.2f", 0.0) == "0.00")
assert(string.format("%+.2f|% .2f", 1.5, 1.5) == "+1.50| 1.50")
assert(string.format("%.3s", "hello") == "hel")
assert(string.format("%5.3s", "hello") == "  hel")
assert(string.format("%o|%#o|%#x|%#X", 255, 255, 255, 255) == "377|0377|0xff|0XFF")
assert(string.format("%.4d|%.0d", 42, 0) == "0042|")
assert(string.format("%.2e", 1234.5) == "1.23e+03")
assert(string.format("%.2E", 0.00123) == "1.23E-03")
assert(string.format("%.4g", 123.456) == "123.5")
assert(string.format("%.4g", 0.000012345) == "1.234e-05")
assert(string.format("%.4G", 1.500) == "1.5")
assert(string.format("%#.4g", 1.500) == "1.500")
assert(string.format("%q", "a\"b\\c\nd") == "\"a\\\"b\\\\c\\\nd\"")
assert(string.format("%q|%q|%q|%q", nil, true, false, 42) == "nil|true|false|42")
assert(string.format("%q", math.mininteger) == "(-9223372036854775807-1)")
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
