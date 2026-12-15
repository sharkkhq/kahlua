-- expect: ok-basic-roundtrip
-- expect: ok-stripped-dump
-- expect: ok-mode-reject
-- expect: ok-upval-nil-and-set
-- expect: ok-nested-rec-consts
-- expect: ok-invalid-args

-- ============================================================
-- 1. Basic string.dump -> KBC1 header + load("b") round-trip
-- ============================================================
local function basic_fn(a, b, ...)
    -- arithmetic
    local sum = (a + b) * 2 - (b % 3) + (a // 2)
    -- strings
    local msg = "kbc:" .. tostring(sum) .. ":" .. string.upper("ok")
    -- tables + numeric for loop (runs enough iters to trigger JIT too)
    local t = { base = sum }
    local acc = 0
    for i = 1, 200 do
        acc = acc + i
        if i <= 5 then
            t[i] = i * i
        end
    end
    local tbl_sum = t.base + t[1] + t[2] + t[3] + t[4] + t[5]
    -- while loop
    local w = 0
    local k = 1
    while k <= 10 do
        w = w + k
        k = k + 1
    end
    -- varargs
    local nvar = select("#", ...)
    local vsum = 0
    local vargs = { ... }
    for i = 1, nvar do
        vsum = vsum + vargs[i]
    end
    return sum, msg, acc, tbl_sum, w, nvar, vsum
end

local bin = string.dump(basic_fn)
assert(type(bin) == "string")
assert(string.sub(bin, 1, 4) == "KBC1")

local loaded_basic, err_basic = load(bin, "dumped", "b")
assert(type(loaded_basic) == "function" and err_basic == nil)

local e1, e2, e3, e4, e5, e6, e7 = basic_fn(11, 7, 10, 20, 30)
local r1, r2, r3, r4, r5, r6, r7 = loaded_basic(11, 7, 10, 20, 30)
assert(r1 == e1 and r2 == e2 and r3 == e3 and r4 == e4 and r5 == e5 and r6 == e6 and r7 == e7)
assert(r1 == 40)
assert(r2 == "kbc:40:OK")
assert(r3 == 20100)
assert(r4 == 95)
assert(r5 == 55)
assert(r6 == 3 and r7 == 60)

-- Default mode ("bt") also loads KBC1 binary chunks
local loaded_bt = assert(load(bin))
local bt1, bt2, bt3, bt4, bt5, bt6, bt7 = loaded_bt(11, 7, 10, 20, 30)
assert(bt1 == e1 and bt2 == e2 and bt3 == e3 and bt4 == e4 and bt5 == e5 and bt6 == e6 and bt7 == e7)

print("ok-basic-roundtrip")

-- ============================================================
-- 2. Stripped string.dump(fn, true)
-- ============================================================
local function stripped_target(n)
    local function inner_work(m)
        local s = 0
        for i = 1, m do
            s = s + i
        end
        local tb = debug.traceback("inside-stripped")
        return s, tb
    end
    local total = 0
    local last_tb = nil
    for i = 1, 3 do
        local s, tb = inner_work(n + i)
        total = total + s
        last_tb = tb
    end
    return total, last_tb
end

local unstripped = string.dump(stripped_target)
local stripped = string.dump(stripped_target, true)
assert(string.sub(unstripped, 1, 4) == "KBC1")
assert(string.sub(stripped, 1, 4) == "KBC1")
assert(#stripped < #unstripped)

local fn_unstripped = assert(load(unstripped, nil, "b"))
local fn_stripped = assert(load(stripped, nil, "b"))

local ref_tot, ref_tb = stripped_target(20)
local u_tot, u_tb = fn_unstripped(20)
local s_tot, s_tb = fn_stripped(20)

assert(u_tot == ref_tot and s_tot == ref_tot)
assert(type(ref_tb) == "string" and string.find(ref_tb, "inside-stripped", 1, true) ~= nil)
assert(type(u_tb) == "string" and string.find(u_tb, "inside-stripped", 1, true) ~= nil)
assert(type(s_tb) == "string" and string.find(s_tb, "inside-stripped", 1, true) ~= nil)

print("ok-stripped-dump")

-- ============================================================
-- 3. Mode rejection: load(bin, nil, "t") rejects binary KBC1
-- ============================================================
local tf, terr = load(bin, nil, "t")
assert(tf == nil and terr ~= nil)

local bf, berr = load("return 123", nil, "b")
assert(bf == nil and berr ~= nil)

local corrupt_f, corrupt_err = load("KBC1\0\0\0\0", "bad", "b")
assert(corrupt_f == nil and corrupt_err ~= nil)

print("ok-mode-reject")

-- ============================================================
-- 4. Captured upvalues start as nil & can be mutated after load
-- ============================================================
local secret = 42
local f_up = function(x)
    return (secret or 0) + x
end
assert(f_up(10) == 52)

local bin_up = string.dump(f_up)
local loaded_up = assert(load(bin_up, nil, "b"))
assert(loaded_up(10) == 10)
assert(secret == 42)

local u = 123
local function make_upval_pair()
    local function set_u(v)
        u = v
    end
    local function get_u()
        return u
    end
    return set_u, get_u
end

local bin_pair = string.dump(make_upval_pair)
local loaded_make_pair = assert(load(bin_pair, nil, "b"))
local set_u, get_u = loaded_make_pair()
assert(get_u() == nil)
set_u(99)
assert(get_u() == 99)
set_u("updated")
assert(get_u() == "updated")
assert(u == 123)

-- Direct upvalue read/write inside a single loaded closure
local counter = 500
local function step_counter(delta)
    counter = (counter or 0) + delta
    return counter
end
local loaded_step = assert(load(string.dump(step_counter), nil, "b"))
assert(loaded_step(7) == 7)
assert(loaded_step(8) == 15)
assert(counter == 500)

print("ok-upval-nil-and-set")

-- ============================================================
-- 5. Nested closures + recursive inner functions + constants
-- ============================================================
local function complex_fn()
    -- Constants: int, float, bool, nil, string (incl. empty and embedded NUL)
    local c_int0 = 0
    local c_int_pos = 1234567890123
    local c_int_neg = -987654321098
    local c_int_max = 9223372036854775807
    local c_int_min = -9223372036854775807 - 1
    local c_flt_pi = 3.141592653589793
    local c_flt_neg = -1.25e-9
    local c_flt_big = 2.5e18
    local c_flt_zero = 0.0
    local c_true = true
    local c_false = false
    local c_nil = nil
    local c_str_empty = ""
    local c_str_plain = "kahlua-kbc1"
    local c_str_nul = "a\0b\0c"

    -- Multi-level nested closures
    local function make_adder(a)
        local scale = a * 2
        return function(b)
            local offset = scale + b
            return function(c)
                return offset + c
            end
        end
    end

    -- Recursive inner function (factorial + fibonacci)
    local function fact(n)
        if n <= 1 then return 1 end
        return n * fact(n - 1)
    end

    local function fib(n)
        if n < 2 then return n end
        return fib(n - 1) + fib(n - 2)
    end

    local add_chain = make_adder(5)(7)(3) -- 5*2 + 7 + 3 = 20
    local f6 = fact(6)                    -- 720
    local fib10 = fib(10)                 -- 55

    return {
        int0 = c_int0,
        int_pos = c_int_pos,
        int_neg = c_int_neg,
        int_max = c_int_max,
        int_min = c_int_min,
        flt_pi = c_flt_pi,
        flt_neg = c_flt_neg,
        flt_big = c_flt_big,
        flt_zero = c_flt_zero,
        b_true = c_true,
        b_false = c_false,
        v_nil = c_nil,
        s_empty = c_str_empty,
        s_plain = c_str_plain,
        s_nul = c_str_nul,
        s_nul_len = #c_str_nul,
        add_chain = add_chain,
        f6 = f6,
        fib10 = fib10,
    }
end

local bin_complex = string.dump(complex_fn)
local loaded_complex = assert(load(bin_complex, "complex", "b"))
local res = loaded_complex()

assert(res.int0 == 0 and math.type(res.int0) == "integer")
assert(res.int_pos == 1234567890123 and math.type(res.int_pos) == "integer")
assert(res.int_neg == -987654321098 and math.type(res.int_neg) == "integer")
assert(res.int_max == math.maxinteger)
assert(res.int_min == math.mininteger)
assert(res.flt_pi == 3.141592653589793 and math.type(res.flt_pi) == "float")
assert(res.flt_neg == -1.25e-9 and math.type(res.flt_neg) == "float")
assert(res.flt_big == 2.5e18 and math.type(res.flt_big) == "float")
assert(res.flt_zero == 0.0 and math.type(res.flt_zero) == "float")
assert(res.b_true == true)
assert(res.b_false == false)
assert(res.v_nil == nil)
assert(res.s_empty == "")
assert(res.s_plain == "kahlua-kbc1")
assert(res.s_nul == "a\0b\0c" and res.s_nul_len == 5)
assert(res.add_chain == 20)
assert(res.f6 == 720)
assert(res.fib10 == 55)

-- Also verify stripped complex_fn round-trips identically
local loaded_complex_stripped = assert(load(string.dump(complex_fn, true), nil, "b"))
local res2 = loaded_complex_stripped()
assert(res2.int_max == math.maxinteger and res2.int_min == math.mininteger)
assert(res2.flt_pi == 3.141592653589793)
assert(res2.s_nul == "a\0b\0c" and res2.s_nul_len == 5)
assert(res2.add_chain == 20 and res2.f6 == 720 and res2.fib10 == 55)

print("ok-nested-rec-consts")

-- ============================================================
-- 6. Invalid string.dump arguments cleanly return false via pcall
-- ============================================================
local ok1, err1 = pcall(string.dump, print)
assert(ok1 == false and err1 ~= nil)

local ok2, err2 = pcall(string.dump, 123)
assert(ok2 == false and err2 ~= nil)

local ok3, err3 = pcall(string.dump)
assert(ok3 == false and err3 ~= nil)

local ok4, err4 = pcall(string.dump, "not-a-function")
assert(ok4 == false and err4 ~= nil)

local ok5, err5 = pcall(string.dump, {})
assert(ok5 == false and err5 ~= nil)

local ok6, err6 = pcall(string.dump, nil)
assert(ok6 == false and err6 ~= nil)

print("ok-invalid-args")
