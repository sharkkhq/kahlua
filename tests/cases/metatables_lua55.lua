-- expect: ok-mt-basic
-- expect: ok-sdk-proxy
-- expect: ok-index-newindex
-- expect: ok-call-tostring
-- expect: ok-ops-cmp

-- 1. setmetatable / getmetatable / __metatable protection / GC survival
assert(getmetatable(nil) == nil)
assert(getmetatable(42) == nil)
assert(getmetatable(true) == nil)
assert(getmetatable("abc").__index == string)
assert(getmetatable({}) == nil)
local ok_bad1 = pcall(setmetatable, 123, {})
assert(not ok_bad1)
local ok_bad2 = pcall(setmetatable, {}, 123)
assert(not ok_bad2)
local ok_bad3 = pcall(setmetatable, {})
assert(not ok_bad3)

local t0 = {}
local mt0 = { tag = "m0" }
assert(setmetatable(t0, mt0) == t0)
assert(getmetatable(t0) == mt0)
assert(setmetatable(t0, nil) == t0)
assert(getmetatable(t0) == nil)

-- __metatable protection
local locked = setmetatable({}, { __metatable = "sealed", __index = { x = 7 } })
assert(getmetatable(locked) == "sealed")
assert(locked.x == 7)
local ok_unlock = pcall(setmetatable, locked, {})
assert(not ok_unlock)
local ok_clear = pcall(setmetatable, locked, nil)
assert(not ok_clear)

-- GC survival: unreferenced metatable reachable only through instance.metatable
local gc_obj = setmetatable({ base = 5 }, { __index = { extra = 9 } })
for i = 1, 2000 do
    local junk = { a = i, b = "mt_gc_" .. tostring(i) }
end
assert(gc_obj.base == 5 and gc_obj.extra == 9)
print("ok-mt-basic")

-- 2. Issue #6 SDK pattern: lightweight { _id = n } proxy objects sharing one method table + hot JIT loop
local WidgetMethods = {}
function WidgetMethods:id()
    return self._id
end
function WidgetMethods:text(suffix)
    return "w" .. tostring(self._id) .. ":" .. suffix
end
function WidgetMethods:add_id(n)
    return self._id + n
end
local WidgetMT = { __index = WidgetMethods, __metatable = false }
local function make_widget(id)
    return setmetatable({ _id = id }, WidgetMT)
end

local w1 = make_widget(10)
local w2 = make_widget(25)
assert(getmetatable(w1) == false)
assert(w1:id() == 10 and w2:id() == 25)
assert(w1:text("ok") == "w10:ok")

-- Hot loop verifying JIT does NOT blacklist methods reading self._id on metatable-bearing proxies
local acc = 0
for i = 1, 50 do
    acc = acc + w1:add_id(i)
end
assert(acc == 50 * 10 + (50 * 51) // 2)
print("ok-sdk-proxy")

-- 3. __index & __newindex: multi-hop chains, functions, deleted keys, array holes, _G, rawget/rawset, cycles
local root_proto = { inherited = 100 }
local mid_proto = setmetatable({ mid = 20 }, { __index = root_proto })
local leaf = setmetatable({ own = 3 }, { __index = mid_proto })
assert(leaf.own == 3 and leaf.mid == 20 and leaf.inherited == 100 and leaf.missing == nil)
assert(rawget(leaf, "inherited") == nil)

-- Deleted key & sparse array hole must fall back to __index (in both interpreter and JIT!)
local del_t = setmetatable({ k = 1, 10, nil, 30 }, {
    __index = function(self, k)
        if k == "k" then return 999 end
        if k == 2 then return 200 end
        return -1
    end
})
local function read_del(tbl)
    return tbl.k, tbl[1], tbl[2], tbl[3]
end
for i = 1, 8 do
    local a, b, c, d = read_del(del_t)
    assert(a == 1 and b == 10 and c == 200 and d == 30)
end
del_t.k = nil
for i = 1, 8 do
    local a, b, c, d = read_del(del_t)
    assert(a == 999 and b == 10 and c == 200 and d == 30)
end

-- Function __index with OP_SELF (obj:method())
local dyn = setmetatable({ val = 7 }, {
    __index = function(self, key)
        if key == "mul" then
            return function(s, k) return s.val * k end
        end
        return nil
    end
})
assert(dyn:mul(6) == 42)

-- __index cycle detection caught by pcall
local cyc = {}
setmetatable(cyc, { __index = cyc })
local ok_cyc = pcall(function() return cyc.nope end)
assert(not ok_cyc)

-- __newindex: table delegation & function interceptor & nil overwrite on existing key
local backing = {}
local proxy = setmetatable({ existing = 1 }, { __newindex = backing })
proxy.existing = 2
proxy.fresh = 55
assert(rawget(proxy, "existing") == 2)
assert(rawget(proxy, "fresh") == nil)
assert(backing.fresh == 55)
rawset(proxy, "bypass", 77)
assert(rawget(proxy, "bypass") == 77 and backing.bypass == nil)

local log_k, log_v
local guarded = setmetatable({ a = 10, 5 }, {
    __newindex = function(self, k, v)
        log_k = k
        log_v = v
    end
})
local function write_field(t, v) t.a = v end
local function write_arr(t, idx, v) t[idx] = v end
for i = 1, 8 do write_field(guarded, i) end
assert(rawget(guarded, "a") == 8 and log_k == nil)
guarded.a = nil -- existing key -> rawset nil, must NOT trigger __newindex
assert(rawget(guarded, "a") == nil and log_k == nil)
for i = 1, 6 do write_field(guarded, 123) end -- now absent/dead key -> MUST trigger __newindex!
assert(rawget(guarded, "a") == nil and log_k == "a" and log_v == 123)
for i = 1, 6 do write_arr(guarded, 2, 888) end -- array hole -> MUST trigger __newindex!
assert(rawget(guarded, 2) == nil and log_k == 2 and log_v == 888)

-- _G metatable (__index & __newindex on globals)
local g_store = {}
setmetatable(_G, {
    __index = function(_, k)
        if k == "magic_global_read" then return 4242 end
        return g_store[k]
    end,
    __newindex = function(_, k, v)
        g_store[k] = v
    end
})
assert(magic_global_read == 4242)
magic_global_written = 777
assert(rawget(_G, "magic_global_written") == nil)
assert(g_store.magic_global_written == 777)
assert(magic_global_written == 777)
setmetatable(_G, nil)
print("ok-index-newindex")

-- 4. __call (direct, chained, multi-return, pcall) & __tostring (tostring, pcall, non-string error)
local adder = setmetatable({ bias = 10 }, {
    __call = function(self, a, b)
        return self.bias + a + b, a - b
    end
})
local s1, s2 = adder(3, 4)
assert(s1 == 17 and s2 == -1)
local ok_c, cs1, cs2 = pcall(adder, 5, 2)
assert(ok_c and cs1 == 17 and cs2 == 3)

-- Chained __call
local inner_c = setmetatable({ k = 3 }, { __call = function(self, parent, x) return self.k * x + parent.off end })
local outer_c = setmetatable({ off = 1 }, { __call = inner_c })
assert(outer_c(10) == 31)

-- __tostring
local pt_mt = {
    __tostring = function(self)
        return "(" .. tostring(self.x) .. "," .. tostring(self.y) .. ")"
    end
}
local pt = setmetatable({ x = 3, y = 4 }, pt_mt)
assert(tostring(pt) == "(3,4)")
local ok_ts, ts_val = pcall(tostring, pt)
assert(ok_ts and ts_val == "(3,4)")

-- __tostring error caught by pcall(tostring, bad)
local bad_ts = setmetatable({}, { __tostring = function() error("ts_boom") end })
local ok_bad_ts, err_bad_ts = pcall(tostring, bad_ts)
assert(not ok_bad_ts and err_bad_ts == "ts_boom")

-- __tostring returning non-string/non-number must error
local nonstr_ts = setmetatable({}, { __tostring = function() return {} end })
local ok_nonstr = pcall(tostring, nonstr_ts)
assert(not ok_nonstr)
local empty_ts = setmetatable({}, { __tostring = function() end })
local ok_empty = pcall(tostring, empty_ts)
assert(not ok_empty)
print("ok-call-tostring")

-- 5. __len, __concat, arithmetic, bitwise, unary & comparison metamethods (strict Lua 5.5)
local VecMT = {}
local function vec(v) return setmetatable({ v = v }, VecMT) end
VecMT.__add    = function(a, b) return vec((type(a) == "table" and a.v or a) + (type(b) == "table" and b.v or b)) end
VecMT.__sub    = function(a, b) return vec(a.v - b.v) end
VecMT.__mul    = function(a, b) return vec(a.v * b.v) end
VecMT.__div    = function(a, b) return vec(a.v / b.v) end
VecMT.__idiv   = function(a, b) return vec(a.v // b.v) end
VecMT.__mod    = function(a, b) return vec(a.v % b.v) end
VecMT.__pow    = function(a, b) return vec(a.v ^ b.v) end
VecMT.__unm    = function(a) return vec(-a.v) end
VecMT.__band   = function(a, b) return vec(a.v & b.v) end
VecMT.__bor    = function(a, b) return vec(a.v | b.v) end
VecMT.__bxor   = function(a, b) return vec(a.v ~ b.v) end
VecMT.__bnot   = function(a) return vec(~a.v) end
VecMT.__shl    = function(a, b) return vec(a.v << b.v) end
VecMT.__shr    = function(a, b) return vec(a.v >> b.v) end
VecMT.__len    = function(a) return a.v * 10 end
VecMT.__concat = function(a, b) return tostring(type(a) == "table" and a.v or a) .. "+" .. tostring(type(b) == "table" and b.v or b) end
VecMT.__eq     = function(a, b) return a.v == b.v end
VecMT.__lt     = function(a, b) return (type(a) == "table" and a.v or a) < (type(b) == "table" and b.v or b) end
VecMT.__le     = function(a, b) return a.v <= b.v end

local a = vec(10)
local b = vec(3)
assert((a + b).v == 13)
assert((a + 5).v == 15)   -- exercises OP_ADDI metamethod!
assert((5 + a).v == 15)   -- right-hand metatable!
assert((a - b).v == 7)
assert((a * b).v == 30)
assert((a / vec(4)).v == 2.5)
assert((a // b).v == 3)
assert((a % b).v == 1)
assert((vec(2) ^ b).v == 8.0)
assert((-a).v == -10)
assert((a & b).v == (10 & 3))
assert((a | b).v == (10 | 3))
assert((a ~ b).v == (10 ~ 3))
assert((~a).v == (~10))
assert((b << vec(2)).v == 12)
assert((vec(16) >> vec(2)).v == 4)
assert(#a == 100 and rawlen(a) == 0)
assert((a .. b) == "10+3")
assert((a .. "!") == "10+!")
-- N-ary OP_CONCAT_N right-associative __concat, >16 numeric operands & KBC1 roundtrip
do
    local log = {}
    local cmt = {
        __concat = function(x, y)
            local sx = type(x) == "table" and x.v or tostring(x)
            local sy = type(y) == "table" and y.v or tostring(y)
            log[#log + 1] = sx .. "+" .. sy
            return setmetatable({ v = "(" .. sx .. sy .. ")" }, getmetatable(type(x) == "table" and x or y))
        end
    }
    local A = setmetatable({ v = "A" }, cmt)
    local B = setmetatable({ v = "B" }, cmt)
    local C = setmetatable({ v = "C" }, cmt)
    local R = "x" .. A .. B .. C .. 9
    assert(R.v == "(x(A(B(C9))))")
    assert(log[1] == "C+9" and log[2] == "B+(C9)" and log[3] == "A+(B(C9))" and log[4] == "x+(A(B(C9)))")
    local s20 = 1 .. 2 .. 3 .. 4 .. 5 .. 6 .. 7 .. 8 .. 9 .. 10 .. 11 .. 12 .. 13 .. 14 .. 15 .. 16 .. 17 .. 18 .. 19 .. 20
    assert(s20 == "1234567891011121314151617181920")
    local fn = function(p, q, r) return "P:" .. p .. ":" .. q .. ":" .. r .. ":S" end
    assert(load(string.dump(fn), "kbc", "b")(10, "hi", 20) == "P:10:hi:20:S")
end
assert(vec(10) == a and not (a == b) and (a ~= b))
assert(not rawequal(vec(10), a))
assert(b < a and not (a < b))
assert(b <= a and vec(10) <= a and not (a <= b))

-- OP_TEST_LTI with table having __lt
local function test_lti_vec(x)
    if x < 5 then return 1 end
    return 0
end
assert(test_lti_vec(b) == 1 and test_lti_vec(a) == 0)

-- Strict Lua 5.5: <= MUST NOT fall back to `not (b < a)` when __le is absent
local LtOnlyMT = { __lt = function(x, y) return x.v < y.v end }
local lo1 = setmetatable({ v = 1 }, LtOnlyMT)
local lo2 = setmetatable({ v = 2 }, LtOnlyMT)
assert(lo1 < lo2)
local ok_le = pcall(function() return lo1 <= lo2 end)
assert(not ok_le)

-- Error inside metamethod caught by outer pcall
local ErrMT = { __add = function() error("add_boom") end }
local ok_em, em_msg = pcall(function() return setmetatable({}, ErrMT) + 1 end)
assert(not ok_em and em_msg == "add_boom")
print("ok-ops-cmp")
