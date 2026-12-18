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

    -- (f) Wave 2 JIT: math.floor/sin/cos (incl. recursion), OP_LEN, table.insert/remove, OP_GET_GLOBAL
    local floor, sin, cos, abs = math.floor, math.sin, math.cos, math.abs
    local function w2_trig(n)
        local s = 0.0
        for i = 1, n do
            assert(floor(-1.5) == -2 and math.type(floor(-1.5)) == "integer")
            assert(floor(-0.0) == 0 and math.type(floor(-0.0)) == "integer")
            assert(floor(7) == 7 and math.type(floor(7)) == "integer")
            s = s + sin(i) + cos(i * 0.5)
        end
        local big = floor(9223372036854775808.0)
        assert(math.type(big) == "float" and big == 9223372036854775808.0)
        return s
    end
    local function w2_rec_trig(k)
        if k <= 0 then return 0.0 end
        return sin(k * 0.1) + cos(k * 0.2) + w2_rec_trig(k - 1)
    end
    local function w2_tbl(n)
        local t = {}
        for i = 1, n do table.insert(t, i) end
        assert(#t == n)
        local r = table.insert(t, "gc_str")
        assert(r == nil and #t == n + 1 and t[n + 1] == "gc_str")
        table.insert(t, nil)
        assert(#t == n + 1)
        table.remove(t)
        assert(#t == n)
        local sum = 0
        for i = 1, n do sum = sum + table.remove(t) end
        assert(#t == 0 and table.remove(t) == nil)
        for i = 1, n do t[#t + 1] = i end
        assert(#t == n and #"abcde" == 5)
        return sum
    end
    -- (g) Wave 2 Pinned Float Loop: int-init accumulator, var_reg in FP, sqrt, UNM -0.0, a==c DIV aliasing
    local function w2_pin_flt(n)
        local sqrt = math.sqrt
        local sum = 0 -- KVAL_INT initial accumulator!
        local x = 2.0
        for i = 1, n do
            local t = i * 0.5
            local d = sqrt(t + 1.0)
            x = 1.0 / x + 0.5
            sum = sum + (-(-d)) + x
        end
        return sum
    end
    for r = 1, 6 do
        assert(abs(w2_trig(15) - w2_trig(15)) == 0.0)
        assert(abs(w2_rec_trig(8) - w2_rec_trig(8)) == 0.0)
        assert(w2_tbl(30) == 465)
        assert(abs(w2_pin_flt(20) - w2_pin_flt(20)) == 0.0)
    end
    -- (h) NATIVE_NEXT soft-delete & revive during pairs() iteration
    local pt = { a = 1, b = 2, c = 3, d = 4 }
    local psum = 0
    for k, v in pairs(pt) do
        psum = psum + v
        pt[k] = nil
    end
    assert(psum == 10 and next(pt) == nil)

    -- (i) Wave 2 adversarial audit regressions (hot functions free of assert so JIT actually runs!)
    -- 1. AArch64 math.floor |x| >= 2^63, NaN, Inf
    local function hot_floor(v)
        return math.floor(v)
    end
    for r = 1, 6 do
        local b = hot_floor(9223372036854775808.0)
        assert(math.type(b) == "float" and b == 9223372036854775808.0)
        local nf = hot_floor(0.0 / 0.0)
        assert(nf ~= nf)
        assert(hot_floor(math.huge) == math.huge)
        assert(hot_floor(-1.5) == -2 and math.type(hot_floor(-1.5)) == "integer")
    end

    -- 2. OP_GET_GLOBAL "_ENV" inside custom-env closure
    local custom_env = { x = 42 }
    local get_env_fn = assert(load("return function() return _ENV end", "t", "t", custom_env))()
    for r = 1, 6 do
        assert(get_env_fn() == custom_env)
    end

    -- 3. Non-function call (sqrt(1.0))(4.0) must raise error (never compile as second sqrt)
    local function bad_sqrt_call(n)
        local sqrt = math.sqrt
        local s = 0.0
        for i = 1, n do s = s + (sqrt(1.0))(4.0) end
        return s
    end
    for r = 1, 6 do bad_sqrt_call(0) end
    local ok_bad_sq = pcall(bad_sqrt_call, 5)
    assert(not ok_bad_sq)

    -- 4. Integer variable + float variable in same loop must preserve KVAL_INT type/precision
    local function mixed_int_flt(n)
        local k = 0
        local x = 0.0
        for i = 1, n do k = k + i; x = x + 0.5 end
        return k
    end
    local function move_var_reg(n)
        local last = 0
        local x = 0.0
        for i = 1, n do last = i; x = x + 0.5 end
        return last
    end
    local function unm_int_zero(n)
        local a = 0
        for i = 1, n do a = -a + (-0.0) end
        return 1.0 / a
    end
    for r = 1, 6 do
        local mk = mixed_int_flt(10)
        assert(mk == 55 and math.type(mk) == "integer")
        local ml = move_var_reg(10)
        assert(ml == 10 and math.type(ml) == "integer")
        assert(unm_int_zero(1) == math.huge)
    end

    -- (j) Wave 3 adversarial audit regressions: tonumber double-sign, overflow w/ neg exp, DBL_MAX, escaped \r\n & raw \r
    assert(tonumber("+-42") == nil and tonumber("++42") == nil and tonumber("+-1.5") == nil and tonumber("++.5") == nil)
    assert(tonumber("1" .. string.rep("0", 310) .. "e-1") == math.huge)
    assert(tonumber("-1" .. string.rep("0", 310) .. "e-1") == -math.huge)
    assert(tonumber("0e999999999") == 0.0 and 1.0 / tonumber("0e999999999") == math.huge)
    local dbl_max = tonumber("1.7976931348623157e+308")
    assert(dbl_max < math.huge and string.unpack("<I8", string.pack("<d", dbl_max)) == 0x7FEFFFFFFFFFFFFF)
    local dbl_m1 = tonumber("1.7976931348623155e+308")
    assert(dbl_m1 < math.huge and dbl_m1 > 1.7976931348623e+308)
    assert(tonumber("\v 42 \f") == 42 and math.type(tonumber("\v 42 \f")) == "integer")
    local s_crlf = assert(load('return "a\\\r\nb"'))()
    assert(#s_crlf == 3 and string.byte(s_crlf, 1, 3) == 97 and select(2, string.byte(s_crlf, 1, 3)) == 10)
    local s_cr = assert(load('return "a\\\rb"'))()
    assert(#s_cr == 3 and select(2, string.byte(s_cr, 1, 3)) == 10)
    assert(load('return "a\rb"') == nil)

    -- (k) Milestone 1B compiler MOVE/OP_CLOSE elision edge cases:
    -- 1. Multi-assignment aliasing must still snapshot local table/key
    local mt1 = { 10, 20 }
    local mi1 = 1
    mt1[mi1], mi1 = 99, 2
    assert(mt1[1] == 99 and mt1[2] == 20 and mi1 == 2)
    local mt2 = { a = 1 }
    local old_mt2 = mt2
    mt2.a, mt2 = 42, { a = 7 }
    assert(old_mt2.a == 42 and mt2.a == 7)
    -- 2. Multi-instruction RHS with short-circuit and/or must NOT fold dst across branch
    local sc_x = false
    local sc_a = false
    local sc_b = 5
    sc_x = sc_a and (sc_b + 1)
    assert(sc_x == false)
    sc_x = true
    sc_x = sc_a and (sc_b + 1)
    assert(sc_x == false)
    sc_x = 10
    sc_x = (sc_x == 10) or (sc_b + 1)
    assert(sc_x == true)
    -- 3. Captured loop-body local MUST still emit OP_CLOSE per iteration
    local fns = {}
    for k = 1, 5 do
        local cap = k * 10
        fns[k] = function() return cap end
    end
    assert(fns[1]() == 10 and fns[3]() == 30 and fns[5]() == 50)

    -- (l) Milestone 2A pinned bitwise + dynamic shifts + array-LICM mid-loop bailout
    local function test_bw(sh)
        local x = 0x12345678
        for i = 1, 200 do
            x = ((x << 5) ~ (x >> 3) ~ (i << sh) ~ (~i)) & 0xFFFFFFFF
        end
        return x
    end
    local bw_p = test_bw(2)
    local bw_n = test_bw(-2)
    local bw_z = test_bw(64)
    for r = 1, 5 do
        assert(test_bw(2) == bw_p and test_bw(-2) == bw_n and test_bw(64) == bw_z)
    end
    local function test_arr_bail(t)
        local s = 0
        local last = 0
        for i = 1, #t do
            local v = t[i]
            t[i] = v + 1
            s = s + v
            last = v
        end
        return s, last
    end
    local ta = {}
    for i = 1, 100 do ta[i] = i end
    for r = 1, 5 do
        local s, l = test_arr_bail(ta)
        assert(l == 100 + r - 1)
    end
    ta[50] = 0.5 -- force mid-loop non-int bailout while `last` is live!
    local sb, lb = test_arr_bail(ta)
    assert(lb == 105 and math.type(sb) == "float" and ta[50] == 1.5 and ta[49] == 55 and ta[51] == 57)

    -- (m) Milestone 2B LICM hash-field pinned loop + non-int / missing / metatable fallbacks
    local function test_hash_licm(h, n)
        local s = 0
        for i = 1, n do
            s = s + h.a + h.b
            h.c = i
            h.d = h.c + 1
            s = s + h.d
        end
        return s
    end
    local h1 = { a = 1, b = 2, c = 0, d = 0 }
    for r = 1, 5 do assert(test_hash_licm(h1, 20) == 20 * 3 + 20 * 21 / 2 + 20 and h1.c == 20 and h1.d == 21) end
    local h_flt = { a = 1.5, b = 2, c = 0, d = 0 } -- non-int field forces clean preheader deopt!
    assert(test_hash_licm(h_flt, 10) == 10 * 3.5 + 55 + 10 and h_flt.d == 11)
    local h_miss = { a = 1, b = 2 } -- missing c/d fields force clean preheader deopt + insert!
    assert(test_hash_licm(h_miss, 10) == 10 * 3 + 55 + 10 and h_miss.c == 10 and h_miss.d == 11)
    local h_mt = setmetatable({ a = 1, b = 2, c = 0, d = 0 }, { __index = function() return 0 end })
    assert(test_hash_licm(h_mt, 10) == 10 * 3 + 55 + 10)

    -- (n) Milestone 2C unboxed pure-int self-recursive kernel + upval rebind / float / deep recursion fallbacks
    local function rfib(n)
        if n < 2 then return n end
        return rfib(n - 1) + rfib(n - 2)
    end
    for r = 1, 5 do assert(rfib(20) == 6765 and rfib(-3) == -3) end
    assert(rfib(4.0) == 3.0) -- float arg must fall through cleanly!
    local function rsum(n)
        if n < 1 then return 0 end
        return n + rsum(n - 1)
    end
    assert(rsum(100) == 5050 and rsum(700) == 245350) -- > 512 depth exercises clean native->interp bailout!
    local saved_rfib = rfib
    rfib = function(k) return k * 100 end
    assert(saved_rfib(5) == 700) -- upvalue mutated: must fail self_closure guard and call new rfib!

    -- (o) Milestone 3A pinned ipairs/pairs TFOR_CALL loops + mid-loop non-int bailout + soft-delete skip
    local function sum_ip(t)
        local s = 0
        for i, v in ipairs(t) do s = s + v + i end
        return s
    end
    local function sum_pa(t)
        local s = 0
        for k, v in pairs(t) do s = s + v end
        return s
    end
    local tip = { 10, 20, 30, 40 }
    for r = 1, 5 do assert(sum_ip(tip) == 110) end
    tip[3] = 2.5 -- mid-loop non-int bailout on ipairs!
    assert(sum_ip(tip) == 82.5)
    local tpa = { a = 1, b = 2, c = 3, d = 4 }
    tpa.b = nil -- soft-deleted slot must be skipped cleanly!
    for r = 1, 5 do assert(sum_pa(tpa) == 8) end
    tpa.c = 1.5 -- mid-loop non-int bailout on pairs with prev_key reconstruction!
    assert(sum_pa(tpa) == 6.5)

    -- (p) Milestone 3B guarded leaf-callee inlining (varargs, upval mut, method self, pcall error fallback)
    local up_acc = 0
    local function up_step(n) up_acc = up_acc + n; return up_acc end
    local us = 0
    for i = 1, 20 do us = up_step(i) end
    assert(us == 210 and up_acc == 210)
    assert(up_step(0.5) == 210.5) -- non-int arg must cleanly fall through to standard call!
    local function va_sum3(...) local a, b, c = ...; return a + b + c end
    local vs = 0
    for i = 1, 20 do vs = vs + va_sum3(i, i + 1, i + 2) end
    assert(vs == 690)
    assert(va_sum3(1.5, 2.5, 3) == 7.0)
    local function pc_add1(x) return x + 1 end
    local ps = 0
    for i = 1, 20 do
        local ok, v = pcall(pc_add1, i)
        assert(ok == true)
        ps = ps + v
    end
    assert(ps == 230)
    local ok_err, msg_err = pcall(pc_add1, "bad") -- must cleanly deopt so pcall catches real error!
    assert(ok_err == false and type(msg_err) == "string")

    -- (q) Wave 4 Carbon adversarial audit regressions (1.2, 2.1, 3.1, 4.1-4.6)
    -- 1.2 Extra comma-separated RHS evaluated BEFORE single-LHS field store
    local tb12 = { x = 1 }; local seen12 = -1
    tb12.x = 2, (function() seen12 = tb12.x end)()
    assert(seen12 == 1 and tb12.x == 2)
    -- 2.1 holds_uv must NOT be cleared across OP_JMP in jit_can_int_rec
    local function f21(n)
        local fn = f21
        if n < 1 then return fn end
        return f21(n - 1) + 0
    end
    local r21
    for i = 1, 10 do r21 = f21(0) end
    assert(type(r21) == "function" and r21 == f21)
    -- 3.1 OP_SET_FIELD in leaf inliner must reject reassigned table param
    local function run31()
        local tbl = { x = 10 }
        local function f(t) local v = t.x; t = 123; t.x = v + 1; return t end
        local w = 0; for j = 1, 3 do w = w + j end
        return f(tbl)
    end
    local ok31 = pcall(run31)
    assert(ok31 == false)
    -- 4.1 rsi_alias/mut_alias must spill prior upval snapshot before mutating in place
    local function run41()
        local x = 10
        local function f(a) local old = x; x = old + a; return old end
        local s = 0; for i = 1, 5 do s = s + f(i) end
        return s, x
    end
    local s41, x41 = run41()
    assert(s41 == 70 and x41 == 25)
    -- 4.2 Read-only upval must still alias-guard against outer-loop writes to same local
    local function run42()
        local x = 0
        local function getx() return x end
        local s = 0; for i = 1, 10 do x = x + 1; s = s + getx() end
        return s
    end
    assert(run42() == 55)
    -- 4.3 has_self must reject method using `self` as integer
    local mt43 = {}; mt43.__index = mt43
    local obj43 = setmetatable({}, mt43)
    local function run43(o, m, n)
        if n == 0 then m.bad = function(self) return self + 1 end; return 0 end
        local s = 0; for i = 1, n do s = s + o:bad() end; return s
    end
    for i = 1, 5 do run43(obj43, mt43, 0) end
    assert(pcall(run43, obj43, mt43, 5) == false)
    -- 4.4 self_obj non-interned method override ("in".."c") must NOT be bypassed
    local ov44 = function(self, x) return x + 100 end
    local function run44(n)
        local mt = {}; mt.__index = mt
        function mt:inc(x) return x + 1 end
        local obj = setmetatable({}, mt)
        obj["in" .. "c"] = ov44
        local s = 0; for i = 1, n do s = s + obj:inc(i) end; return s
    end
    assert(run44(5) == 515)
    -- 4.5 Custom _ENV.pcall must NOT be bypassed by vm.env
    local calls45 = 0
    local env45 = { pcall = function(fn, x) calls45 = calls45 + 1; return true, x + 100 end }
    local ch45 = assert(load([[
        local function f(x) return x + 1 end
        local s = 0; for i = 1, 5 do local ok, v = pcall(f, i); s = s + v end; return s
    ]], "t45", "t", env45))
    assert(ch45() == 515 and calls45 == 5)
    -- 4.6 Reading boolean `ok` from pcall as integer must raise error
    local function run46(n)
        local function f(x) return x + 1 end
        local s = 0; for w = 1, 3 do s = s + w end; s = 0
        do local a, b, c, d, e, g, h, j, k = 1, 2, 3, 4, 5, 6, 7, 8, 9; s = a - a end
        for i = 1, n do local ok, v = pcall(f, i); s = s + ok end
        return s
    end
    assert(pcall(run46, 5) == false)

    -- (r) Wave 5 swarm cross-review regressions (lazy KStr.hash next(), floor/abs int precision, A64 LR in self-rec, SHLI/SHRI/BANDK, mm_binop, coro_pp, tbl_mut)
    -- 1. Lazy KStr.hash == 0 passed directly to next() (hash-seed independent full walk)
    do
        local nt = { a = 1, b = 2, key7 = 77, key8 = 88 }
        local k, v = next(nt)
        local cnt, sum = 0, 0
        while k ~= nil do
            cnt = cnt + 1
            sum = sum + v
            local fresh = string.sub(k .. "X", 1, #k) -- fresh unhashed KStr (hash == 0)
            k, v = next(nt, fresh)
        end
        assert(cnt == 4 and sum == 168)
    end
    -- 2. math.floor / math.abs integer subtype & >2^53 precision in hot loops (must NOT coerce to float!)
    local function w5_floor_int(n)
        local fl = math.floor
        local s = 0
        for i = 1, n do s = s + fl(i + 0.5) end
        return math.type(s), s
    end
    local function w5_abs_big()
        local ab = math.abs
        local s = 0
        for i = 9007199254740993, 9007199254740996 do s = s + ab(i) end
        return math.type(s), s
    end
    local function w5_floor_flt(n)
        local fl, ab, sn, cs = math.floor, math.abs, math.sin, math.cos
        local s = 0.0
        for i = 1, n do
            local x = i * 0.01
            s = s + fl(ab(sn(x) + cs(x)) * 10.0)
        end
        return math.type(s), s
    end
    for r = 1, 6 do
        local tf, sf = w5_floor_int(4)
        assert(tf == "integer" and sf == 10)
        local ta, sa = w5_abs_big()
        assert(ta == "integer" and sa == 36028797018963978)
        local tm, sm = w5_floor_flt(20)
        assert(tm == "float" and sm > 0.0)
    end
    -- 3. Self-recursion containing a pinned trig loop (AArch64 LR x30 preservation across blr!)
    local function w5_rec_pin_trig(depth)
        if depth <= 0 then return 0.0 end
        local sn, cs = math.sin, math.cos
        local s = 0.0
        for i = 1, 10 do s = s + sn(i * 0.1) + cs(i * 0.1) end
        return s + w5_rec_pin_trig(depth - 1)
    end
    for r = 1, 6 do
        local v = w5_rec_pin_trig(4)
        assert(v > 40.0 and v < 60.0)
    end
    -- 4. OP_SHLI / OP_SHRI / OP_BANDK edge cases + non-int metamethods
    local function w5_bitops(n)
        local x = 0x12345678
        for i = 1, n do
            x = ((x << 5) ~ (x >> 3) ~ (x << 0) ~ (x >> 0) ~ i) & 0xFFFFFFFF
        end
        return x
    end
    for r = 1, 6 do assert(w5_bitops(50) == w5_bitops(50)) end
    assert((1 << 63) == -9223372036854775808 and (1 << 64) == 0 and ((-1) >> 63) == 1)
    local bmt = { __shl = function(a, b) return a.v * (1 << b) end, __band = function(a, b) return a.v + b end }
    local bo = setmetatable({ v = 3 }, bmt)
    assert((bo << 4) == 48 and (bo & 7) == 10)
    -- 5. Allocation-sunk 2-field metamethod loop (int, float, and self-add a=a+a safety)
    do
        local V = {}
        V.__index = V
        function V.new(x, y) return setmetatable({ x = x, y = y }, V) end
        function V:__add(o) return V.new(self.x + o.x, self.y + o.y) end
        local a, b = V.new(1, 2), V.new(3, 4)
        for i = 1, 200 do a = a + b end
        assert(a.x == 601 and a.y == 802 and b.x == 3 and b.y == 4)
        local fa, fb = V.new(1.5, 2.5), V.new(0.5, 0.25)
        for i = 1, 100 do fa = fa + fb end
        assert(fa.x == 51.5 and fa.y == 27.5)
        local d = V.new(1, 2)
        for i = 1, 5 do d = d + d end
        assert(d.x == 32 and d.y == 64)
    end
    -- 6. Fused coroutine ping-pong loop: exact termination when main runs past coroutine's loop
    do
        local co = coroutine.create(function()
            local s = 0
            for i = 1, 150 do s = s + coroutine.yield(s) end
            return s + 1000
        end)
        local acc = 0
        for i = 1, 150 do
            local ok, v = coroutine.resume(co, i)
            assert(ok)
            acc = acc + v
        end
        local ok_fin, v_fin = coroutine.resume(co, 5)
        assert(ok_fin and v_fin == (150 * 151 // 2 - 1) + 5 + 1000 and coroutine.status(co) == "dead")
    end
end

print("ok-self-assign")
