-- expect-exit: 0
-- expect-stdout:
-- 12502500
-- true
-- true
-- ok-pcall-tail
-- TAIL
-- ok-escapes

-- 1. Deep tail recursion (5000 > MAX_FRAME_CAP=512 -> proves O(1) CallFrame reuse!)
local function sum_tail(n: number, acc: number): number
    if n == 0 then return acc end
    return sum_tail(n - 1, acc + n)
end
print(sum_tail(5000, 0))

-- 2. Mutual tail recursion
local is_even, is_odd
is_even = function(n)
    if n == 0 then return true end
    return is_odd(n - 1)
end
is_odd = function(n)
    if n == 0 then return false end
    return is_even(n - 1)
end
print(is_even(2000))
print(is_odd(2001))

-- 3. Tail call inside pcall (success + error propagation)
local ok1, v1 = pcall(sum_tail, 1000, 0)
assert(ok1 == true and v1 == 500500)
local function fail_tail(n)
    if n == 0 then error("tail-boom") end
    return fail_tail(n - 1)
end
local ok2, e2 = pcall(fail_tail, 100)
assert(ok2 == false and e2 == "tail-boom")
print("ok-pcall-tail")

-- 4. Tail call to native function
local function up(s)
    return string.upper(s)
end
print(up("tail"))

-- 5. Lua 5.5 string escapes: \z and \u{XXXX}
local s_z = "hello\z   
   world"
assert(s_z == "helloworld")
assert("\u{41}" == "A")
local u2 = "\u{E9}"       -- é: C3 A9
assert(#u2 == 2 and string.byte(u2, 1) == 0xC3 and string.byte(u2, 2) == 0xA9)
local u3 = "\u{20AC}"     -- €: E2 82 AC
assert(#u3 == 3 and string.byte(u3, 1) == 0xE2 and string.byte(u3, 2) == 0x82 and string.byte(u3, 3) == 0xAC)
local u4 = "\u{1F600}"    -- 😀: F0 9F 98 80
assert(#u4 == 4 and string.byte(u4, 1) == 0xF0 and string.byte(u4, 4) == 0x80)
print("ok-escapes")
