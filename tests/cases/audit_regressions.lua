-- expect: ok-jit-rec
-- expect: ok-jit-uninit
-- expect: ok-pairs-del
-- expect: ok-num-float
-- expect: ok-std
-- expect: ok-for-limit
-- expect: ok-jit-ext
-- expect: ok-self-assign

-- 1. JIT Bug J1: OSR deopt inside nested native self-recursion (native_depth > 0)
local function rec_deopt_tbl(n)
    if n == 0 then
        local t = { v = 1 } -- OP_NEW_TABLE deopts at native_depth > 0
        return t.v
    end
    return rec_deopt_tbl(n - 1) + 1
end
for i = 1, 6 do
    assert(rec_deopt_tbl(1) == 2)
end
assert(rec_deopt_tbl(10) == 11)

local function rec_deopt_type(n)
    if n == 0 then
        return 1.5 -- float forces OP_ADD guard deopt during unwind
    end
    return rec_deopt_type(n - 1) + 1
end
for i = 1, 6 do
    assert(rec_deopt_type(1) == 2.5)
end
assert(rec_deopt_type(8) == 9.5)
print("ok-jit-rec")

-- 2. JIT Bug J2: uninitialized locals across native self-tailcall & self-call
local function tail_uninit(n)
    local x
    if n == 2 then
        x = 42
    end
    if n == 1 then
        return x
    end
    return tail_uninit(n - 1)
end
for i = 1, 6 do
    assert(tail_uninit(1) == nil)
end
assert(tail_uninit(2) == nil)

local function rec_uninit(n, flag)
    local y
    if flag == 1 then
        y = 777
    end
    if n == 0 then
        return y
    end
    local a = rec_uninit(n - 1, 1)
    local b = rec_uninit(n - 1, 0)
    if a == 777 and b == nil then
        return y
    end
    return -1
end
for i = 1, 6 do
    assert(rec_uninit(0, 0) == nil)
end
assert(rec_uninit(1, 0) == nil)
assert(rec_uninit(1, 1) == 777)
print("ok-jit-uninit")

-- 3. Core: delete during pairs(t) traversal (array + hash + GC pressure)
local dt = { 10, 20, 30, a = 1, b = 2, c = 3, d = 4 }
local seen = 0
for k, v in pairs(dt) do
    seen = seen + 1
    dt[k] = nil
    local junk = { x = seen, s = "tmp_" .. tostring(seen) }
end
assert(seen == 7)
local rem = 0
for k, v in pairs(dt) do
    rem = rem + 1
end
assert(rem == 0)
dt.a = 99
assert(dt.a == 99)
print("ok-pairs-del")

-- 4. Core + Comp: fmt_f64 |x|>=2^63, tonumber huge exp & overflow, int/float <, -0.0
local big_s = tostring(1e20)
assert(tonumber(big_s) == 1e20)
assert(tonumber("1e999999999") == math.huge)
assert(tonumber("-1e999999999") == -math.huge)
assert(tonumber("1e-999999999") == 0.0)
assert(tonumber("9223372036854775808") == 9223372036854775808.0)
assert(math.type(tonumber("9223372036854775808")) == "float")
assert(math.maxinteger < 9223372036854775808.0)
assert(math.maxinteger <= 9223372036854775808.0)
assert(not (9223372036854775808.0 < math.maxinteger))
local pos0 = 0.0
local neg0 = -0.0
assert(1.0 / pos0 == math.huge)
assert(1.0 / neg0 == -math.huge)
assert(1.0 / ((-0.0) // 1.0) == -math.huge)
print("ok-num-float")

-- 5. Stdlib: negative zero-padding, huge format width, fmod edge cases, floor(2^63), unpack wrap
assert(string.format("%05d", -42) == "-0042")
assert(string.format("%05s", "hi") == "   hi")
local ok_fmt = pcall(string.format, "%10000000000000000000d", 1)
assert(not ok_fmt)
assert(math.fmod(math.mininteger, -1) == 0)
assert(math.fmod(5.0, math.huge) == 5.0)
assert(math.type(math.floor(9223372036854775808.0)) == "float")
local ok_unp = pcall(table.unpack, { 1, 2 }, math.mininteger, math.maxinteger - 2)
assert(not ok_unp)
print("ok-std")

-- 6. VM OP_FOR_PREP cross-arch float limits (math.huge, -math.huge, NaN)
local c1 = 0
for i = 1, math.huge do
    c1 = c1 + 1
    if c1 == 3 then break end
end
assert(c1 == 3)
local c2 = 0
for i = 1, -math.huge do
    c2 = c2 + 1
end
assert(c2 == 0)
local c3 = 0
for i = -5, 0.0 / 0.0 do
    c3 = c3 + 1
end
assert(c3 == 0)
print("ok-for-limit")

-- 7. JIT Commit 4b: SSE2 f64 ops, NaN compare, OP_MOD/IDIV, OP_GET/SET_FIELD, cross-proto JIT OP_CALL + callee deopt
local function jit_f64_ops(n)
    local acc = 0.0
    for i = 1, n do
        local x = i / 2
        acc = acc + x * 1.5 - 0.25
    end
    local nan = 0.0 / 0.0
    assert(not (nan < 1.0))
    assert(not (nan <= 1.0))
    assert(not (1.0 < nan))
    assert(not (1.0 <= nan))
    assert(1.5 < 2.5 and 2.5 <= 2.5 and not (2.5 < 1.5))
    return acc
end
for k = 1, 6 do
    assert(jit_f64_ops(10) == 38.75)
end

local function jit_mod_idiv(a, b)
    return (a // b) * 100 + (a % b)
end
for k = 1, 6 do
    assert(jit_mod_idiv(17, 5) == 302)
    assert(jit_mod_idiv(-7, 3) == -298)
end

local function jit_callee(obj, delta)
    if delta < 0 then
        local tmp = { z = 1 } -- force callee deopt inside cross-proto JIT call
        return obj.x + tmp.z
    end
    obj.x = obj.x + delta
    return obj.x
end
local function jit_caller(obj, n)
    local s = 0
    for i = 1, n do
        s = s + jit_callee(obj, 2)
    end
    return s + jit_callee(obj, -1)
end
local o = { x = 10 }
for k = 1, 6 do
    o.x = 10
    assert(jit_caller(o, 3) == (12 + 14 + 16) + 17)
end
print("ok-jit-ext")

-- 8. Single local assignment must not clobber R(lhs) before reading lhs in RHS
local F_sa = {}
function F_sa.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
local function test_self_assign(x, s)
    x = F_sa.clamp(x, 1, 3)
    assert(x == 2)
    x = math.floor(x / 2)
    assert(x == 1)
    local t = { 100, 200, 300 }
    x = t[x]
    assert(x == 100)
    local nilv = nil
    x = nilv or x
    assert(x == 100)
    local truv = true
    x = truv and x
    assert(x == 100)
    x = (1 + 2) + x
    assert(x == 103)
    x = { x }
    assert(type(x) == "table" and x[1] == 103)
    s = string.sub(s, 1, 3)
    assert(s == "hel")
    local sum = 0
    for i = 1, 10 do
        sum = sum + i
    end
    assert(sum == 55)
end
for k = 1, 6 do
    test_self_assign(2, "hello")
end

-- 9. Adversarial audit regressions: OP_CONCAT_N pcall/local safety, gsub GC rooting,
--    JIT+GC p.consts canonicalization safety, and long-needle plain find
do
    -- (a) OP_CONCAT_N error inside pcall must stop on first caught error (no pcall escape / stack clobber)
    local ok1 = pcall(function() return nil .. nil .. nil end)
    assert(not ok1)
    local ok2 = pcall(function() return "a" .. "b" .. nil end)
    assert(not ok2)

    -- (b) OP_CONCAT_N __concat fallback must NOT mutate live local variable in base+b
    local cmt = {}
    cmt.__concat = function(a, b) return setmetatable({ v = tostring(a) .. "+" .. tostring(b) }, cmt) end
    local ct = setmetatable({}, cmt)
    local res
    local x = "ORIG"
    res = x .. ct .. "END"
    assert(x == "ORIG", "OP_CONCAT_N mutated local x!")
    assert(type(res) == "table")

    -- (c) gsub callback returning fresh >300B string under GC pressure (rooting across gsub_buf_append)
    local gres, gn = string.gsub("a1 b2 c3 d4 e5", "(%a)(%d)", function(ch, d)
        return string.rep(ch, 320) .. d
    end)
    assert(gn == 5 and #gres == 5 * 321 + 4 and string.sub(gres, 1, 4) == "aaaa")

    -- (d) Soft-deleted table key + GC + JIT OP_SET_FIELD must not UAF p.consts string
    local function f_canon(t1, t2)
        local v = t1.foo_canon_key
        t2.foo_canon_key = 42
        return v
    end
    local kt = {}
    for i = 1, 6 do f_canon(kt, {}) end -- compile f_canon to JIT
    local dyn_t = {}
    dyn_t["foo_canon" .. "_key"] = 99
    dyn_t["foo_canon" .. "_key"] = nil -- soft-delete dynamic heap key
    collectgarbage("collect")
    local dst_t = {}
    assert(f_canon(dyn_t, dst_t) == nil and dst_t.foo_canon_key == 42)
    collectgarbage("collect")
    local seen_k = nil
    for k, v in pairs(dst_t) do seen_k = k; assert(v == 42) end
    assert(seen_k == "foo_canon_key")

    -- (e) Long needle (>64B) plain string.find
    local long_n = string.rep("Q", 80) .. "Z"
    local long_h = string.rep("Q", 200) .. long_n .. "end"
    local fa, fb = string.find(long_h, long_n, 1, true)
    assert(fa == 201 and fb == 281)
end

print("ok-self-assign")
