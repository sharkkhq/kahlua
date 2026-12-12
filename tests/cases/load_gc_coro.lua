-- expect-exit: 0
-- expect-stdout:
-- ok-load
-- ok-gc
-- ok-coro-basic
-- ok-coro-wrap
-- ok-coro-upval
-- ok-coro-nested
-- ok-coro-gc
-- ok-coro-errors

-- ============================================================
-- 1. load(chunk [, chunkname [, mode [, env]]])
-- ============================================================

local f1, e1 = load("return 6 * 7")
assert(type(f1) == "function" and e1 == nil)
assert(f1() == 42)

-- Multi-statement chunk with locals and varargs
local f2 = assert(load("local a, b = ...; return a + b, a * b"))
local s2, p2 = f2(5, 9)
assert(s2 == 14 and p2 == 45)

-- Custom chunkname appears in debug.traceback
local f3 = assert(load([[
    local function inner()
        return debug.traceback("here")
    end
    return inner()
]], "my_custom_chunk.lua"))
local tb = f3()
assert(string.find(tb, "my_custom_chunk.lua", 1, true) ~= nil)

-- Syntax error returns (nil, err) without raising
local bad_f, bad_e = load("local x = 1 + * 2")
assert(bad_f == nil and type(bad_e) == "string")

-- Binary mode rejected cleanly
local bin_f, bin_e = load("return 1", "binchunk", "b")
assert(bin_f == nil and bin_e == "binary chunks are not supported")

-- Mode "t" and "bt" accepted
assert(assert(load("return 99", "tchunk", "t"))() == 99)
assert(assert(load("return 100", "btchunk", "bt"))() == 100)

-- Custom _ENV sandbox + inner closure retaining sandboxed _ENV
local sandbox = { x = 40, base = 2 }
local mk_adder = assert(load([[
    y = x + _ENV.base
    return function(delta)
        y = y + delta
        return y, _ENV.x
    end
]], "sandbox.lua", "t", sandbox))
local adder = mk_adder()
assert(sandbox.y == 42)
assert(y == nil) -- did not leak to global _G
local r1, rx1 = adder(8)
assert(r1 == 50 and rx1 == 40 and sandbox.y == 50)
local r2, rx2 = adder(5)
assert(r2 == 55 and rx2 == 40 and sandbox.y == 55)

-- pcall(load, ...)
local pok, pf = pcall(load, "return 123")
assert(pok == true and type(pf) == "function" and pf() == 123)

print("ok-load")

-- ============================================================
-- 2. collectgarbage("collect" | "count")
-- ============================================================

collectgarbage()
collectgarbage("collect")
local before = collectgarbage("count")
assert(type(before) == "number" and before > 0)

local function make_garbage()
    local tmp = {}
    for i = 1, 200 do
        tmp[i] = { a = i, b = "str_" .. tostring(i) }
    end
    local peak = collectgarbage("count")
    assert(peak > before)
    return peak
end
local peak = make_garbage()
collectgarbage("collect")
local after = collectgarbage("count")
assert(after < peak)

print("ok-gc")

-- ============================================================
-- 3. coroutine basic lifecycle, status, running, isyieldable
-- ============================================================

local main_co, main_is_main = coroutine.running()
assert(type(main_co) == "thread" and main_is_main == true)
assert(tostring(main_co) == "thread")
assert(coroutine.isyieldable() == false)
assert(coroutine.status(main_co) == "running")

local co1
co1 = coroutine.create(function(a, b)
    local cur, is_m = coroutine.running()
    assert(cur == co1 and is_m == false)
    assert(coroutine.isyieldable() == true)
    assert(coroutine.status(cur) == "running")
    local x, y = coroutine.yield(a + b, a * b)
    local p_ok, p_v = pcall(coroutine.yield, x - y)
    assert(p_ok == true)
    return p_v * 2, p_v * 3
end)
assert(type(co1) == "thread" and tostring(co1) == "thread")
assert(coroutine.status(co1) == "suspended")

local ok1, v1, v2 = coroutine.resume(co1, 3, 4)
assert(ok1 == true and v1 == 7 and v2 == 12)
assert(coroutine.status(co1) == "suspended")

local ok2, v3 = coroutine.resume(co1, 10, 3)
assert(ok2 == true and v3 == 7)
assert(coroutine.status(co1) == "suspended")

local ok3, v4, v5 = coroutine.resume(co1, 11)
assert(ok3 == true and v4 == 22 and v5 == 33)
assert(coroutine.status(co1) == "dead")

-- Tailcall yield: return coroutine.yield(...)
local co_tail = coroutine.create(function(v)
    return coroutine.yield(v + 1)
end)
local tok1, tv1 = coroutine.resume(co_tail, 9)
assert(tok1 == true and tv1 == 10)
local tok2, tv2, tv3 = coroutine.resume(co_tail, 100, 200)
assert(tok2 == true and tv2 == 100 and tv3 == 200)
assert(coroutine.status(co_tail) == "dead")

print("ok-coro-basic")

-- ============================================================
-- 4. coroutine.wrap (direct calls + generic for-loop)
-- ============================================================

local w = coroutine.wrap(function(start)
    local cur = start
    while cur > 0 do
        cur = coroutine.yield(cur, cur * cur)
    end
    return "done"
end)
assert(type(w) == "function" and tostring(w) == "function")
local wa, wb = w(3)
assert(wa == 3 and wb == 9)
local wc, wd = w(2)
assert(wc == 2 and wd == 4)
assert(w(0) == "done")

-- Generic for-loop over coroutine.wrap generator
local function range_gen(n)
    return coroutine.wrap(function()
        for i = 1, n do
            coroutine.yield(i)
        end
    end)
end
local sum = 0
for v in range_gen(10) do
    sum = sum + v
end
assert(sum == 55)

print("ok-coro-wrap")

-- ============================================================
-- 5. Cross-coroutine open upvalues
-- ============================================================

local shared = 10
local function bump_from_main(d)
    shared = shared + d
    return shared
end
local co_uv = coroutine.create(function()
    assert(shared == 10)
    shared = shared + 5
    coroutine.yield(shared)
    assert(shared == 25)
    shared = shared * 2
    return shared
end)
local uok1, uv1 = coroutine.resume(co_uv)
assert(uok1 == true and uv1 == 15 and shared == 15)
assert(bump_from_main(10) == 25)
local uok2, uv2 = coroutine.resume(co_uv)
assert(uok2 == true and uv2 == 50 and shared == 50)

print("ok-coro-upval")

-- ============================================================
-- 6. Nested resume (normal / running status & invalid resumes)
-- ============================================================

local coA, coB
coB = coroutine.create(function()
    assert(coroutine.status(coA) == "normal")
    assert(coroutine.status(coB) == "running")
    -- Resuming a "normal" coroutine fails cleanly
    local nok, nerr = coroutine.resume(coA)
    assert(nok == false and nerr == "cannot resume non-suspended coroutine")
    -- Resuming a "running" coroutine fails cleanly
    local rok, rerr = coroutine.resume(coB)
    assert(rok == false and rerr == "cannot resume running coroutine")
    local x = coroutine.yield("fromB")
    return x + 1
end)
coA = coroutine.create(function()
    assert(coroutine.status(coA) == "running")
    local okb1, vb1 = coroutine.resume(coB)
    assert(okb1 == true and vb1 == "fromB")
    assert(coroutine.status(coB) == "suspended")
    local z = coroutine.yield("fromA")
    local okb2, vb2 = coroutine.resume(coB, z)
    assert(okb2 == true and vb2 == 42)
    return vb2 * 2
end)
local aok1, av1 = coroutine.resume(coA)
assert(aok1 == true and av1 == "fromA")
local aok2, av2 = coroutine.resume(coA, 41)
assert(aok2 == true and av2 == 84)
assert(coroutine.status(coA) == "dead" and coroutine.status(coB) == "dead")

print("ok-coro-nested")

-- ============================================================
-- 7. GC stress while coroutines are suspended
-- ============================================================

local co_gc = coroutine.create(function()
    local keep_tbl = { name = "alive", vals = { 10, 20, 30 } }
    local keep_str = "persist_" .. tostring(12345)
    local function get_both()
        return keep_tbl.name, keep_str, keep_tbl.vals[3]
    end
    coroutine.yield("paused")
    return get_both()
end)
local gok1, gv1 = coroutine.resume(co_gc)
assert(gok1 == true and gv1 == "paused")

for i = 1, 150 do
    local junk = { i, "junk_" .. tostring(i) }
end
collectgarbage("collect")
collectgarbage("collect")

local gok2, gn, gs, g3 = coroutine.resume(co_gc)
assert(gok2 == true and gn == "alive" and gs == "persist_12345" and g3 == 30)

print("ok-coro-gc")

-- ============================================================
-- 8. Coroutine error handling & C-call boundary yield checks
-- ============================================================

-- Error inside coroutine -> resume returns (false, msg) and status becomes dead
local co_err = coroutine.create(function()
    error("boom_in_coro")
end)
local eok, emsg = coroutine.resume(co_err)
assert(eok == false and emsg == "boom_in_coro")
assert(coroutine.status(co_err) == "dead")

-- Resuming dead coroutine
local dok, dmsg = coroutine.resume(co_err)
assert(dok == false and dmsg == "cannot resume dead coroutine")

-- coroutine.wrap propagates errors to pcall / xpcall
local w_err = coroutine.wrap(function()
    error("wrap_boom")
end)
local wpok, wpmsg = pcall(w_err)
assert(wpok == false and wpmsg == "wrap_boom")
local wxok, wxmsg = xpcall(function() w_err() end, function(e) return "caught:" .. tostring(e) end)
assert(wxok == false and wxmsg == "caught:cannot resume dead coroutine")

-- Yield outside coroutine caught by pcall
local yok_out, ymsg_out = pcall(coroutine.yield, 1)
assert(yok_out == false and ymsg_out == "attempt to yield from outside a coroutine")

-- Yield across __tostring C-call boundary caught by pcall
local co_ts = coroutine.create(function()
    local t = setmetatable({}, {
        __tostring = function()
            assert(coroutine.isyieldable() == false)
            coroutine.yield(1)
            return "never"
        end
    })
    local ok, err = pcall(tostring, t)
    assert(ok == false and err == "attempt to yield across a C-call boundary")
    return "ts_ok"
end)
local tsok, tsres = coroutine.resume(co_ts)
assert(tsok == true and tsres == "ts_ok")

-- Yield across table.sort C-call boundary caught by pcall
local co_sort = coroutine.create(function()
    local arr = { 3, 1, 2 }
    local ok, err = pcall(table.sort, arr, function(a, b)
        assert(coroutine.isyieldable() == false)
        coroutine.yield()
        return a < b
    end)
    assert(ok == false and err == "attempt to yield across a C-call boundary")
    return "sort_ok"
end)
local sok, sres = coroutine.resume(co_sort)
assert(sok == true and sres == "sort_ok")

print("ok-coro-errors")
