-- expect: debug_tb_basic_ok
-- expect: debug_tb_names_lines_ok
-- expect: xpcall_multiret_ok
-- expect: xpcall_preunwind_ok
-- expect: xpcall_native_and_noncall_ok
-- expect: xpcall_msgh_err_ok
-- expect: xpcall_nested_ok
-- expect: pcall_bare_ok

local function contains(haystack, needle)
    return string.find(haystack, needle, 1, true) ~= nil
end

-- 1. debug.traceback() default args, string msg, number msg, table passthrough, level = 0, 1, 2
local tb_def = debug.traceback()
assert(string.sub(tb_def, 1, 16) == "stack traceback:")
assert(contains(tb_def, "[string]:"))
assert(contains(tb_def, ": in main chunk"))

local tb_msg = debug.traceback("custom msg")
assert(string.sub(tb_msg, 1, 27) == "custom msg\nstack traceback:")

local tb_num = debug.traceback(42)
assert(string.sub(tb_num, 1, 19) == "42\nstack traceback:")

local sentinel = { k = 1 }
local tb_tbl = debug.traceback(sentinel)
assert(tb_tbl == sentinel)

local function level_inner()
    local t0 = debug.traceback("L0", 0)
    local t1 = debug.traceback("L1", 1)
    local t2 = debug.traceback("L2", 2)
    return t0, t1, t2
end
local function level_outer()
    local a, b, c = level_inner()
    return a, b, c
end
local t0, t1, t2 = level_outer()
assert(contains(t0, "[C]: in function 'traceback'"))
assert(contains(t0, "function 'level_inner'"))
assert(not contains(t1, "[C]: in function 'traceback'"))
assert(contains(t1, "function 'level_inner'"))
assert(contains(t1, "function 'level_outer'"))
assert(not contains(t2, "function 'level_inner'"))
assert(contains(t2, "function 'level_outer'"))
print("debug_tb_basic_ok")

-- 2. Line numbers & function names (global, local, table field, method)
local M = {}
function M:qux()
    local tb = debug.traceback("named"); return tb
end
function M.baz()
    local r = M:qux(); return r
end
local function bar()
    local r = M.baz(); return r
end
function foo()
    local r = bar(); return r
end
local tb_named = foo(); local _ = tb_named
assert(contains(tb_named, "[string]:53: in function 'qux'"))
assert(contains(tb_named, "[string]:56: in function 'baz'"))
assert(contains(tb_named, "[string]:59: in function 'bar'"))
assert(contains(tb_named, "[string]:62: in function 'foo'"))
assert(contains(tb_named, "[string]:64: in main chunk"))
print("debug_tb_names_lines_ok")

-- 3. xpcall normal multi-return with arguments
local function add_mul(a, b)
    return a + b, a * b, "ok"
end
local ok_m, r1, r2, r3 = xpcall(add_mul, function(e) return "ERR:" .. tostring(e) end, 6, 7)
assert(ok_m == true and r1 == 13 and r2 == 42 and r3 == "ok")
print("xpcall_multiret_ok")

-- 4. xpcall pre-unwind msgh with debug.traceback(err, 2)
local function explode()
    error("kaboom"); return 0
end
local function caller_mid()
    local r = explode(); return r
end
local ok_u, tb_u = xpcall(caller_mid, function(err)
    return debug.traceback(err, 2)
end)
assert(ok_u == false)
assert(string.sub(tb_u, 1, 23) == "kaboom\nstack traceback:")
assert(contains(tb_u, "[string]:82: in function 'explode'"))
assert(contains(tb_u, "[string]:85: in function 'caller_mid'"))
print("xpcall_preunwind_ok")

-- 5. xpcall catching errors from native error(), table.sort, tostring __tostring, and non-callable f
local function tag_msgh(e)
    return "CAUGHT:" .. tostring(e)
end

local ok_n1, e_n1 = xpcall(error, tag_msgh, "nat")
assert(ok_n1 == false and e_n1 == "CAUGHT:nat")

local ok_n2, e_n2 = xpcall(table.sort, tag_msgh, { 3, 1, 2 }, function(a, b)
    error("cmp_fail")
end)
assert(ok_n2 == false and e_n2 == "CAUGHT:cmp_fail")

local bad_ts = setmetatable({}, {
    __tostring = function()
        error("ts_fail")
    end
})
local ok_n3, e_n3 = xpcall(tostring, tag_msgh, bad_ts)
assert(ok_n3 == false and e_n3 == "CAUGHT:ts_fail")

local ok_n4, e_n4 = xpcall(123, tag_msgh)
assert(ok_n4 == false and contains(e_n4, "CAUGHT:"))
print("xpcall_native_and_noncall_ok")

-- 6. xpcall when msgh itself raises an error or recurses past MAX_MSGH_DEPTH
local ok_mh1, e_mh1 = xpcall(function()
    error("orig")
end, function(e)
    error("msgh_boom")
end)
assert(ok_mh1 == false and e_mh1 == "error in error handling")

local function rec_msgh(e)
    local _, r = xpcall(function() error("loop") end, rec_msgh)
    return r
end
local ok_mh2, e_mh2 = xpcall(function() error("start") end, rec_msgh)
assert(ok_mh2 == false and e_mh2 == "error in error handling")

-- Invalid xpcall args (missing msgh or non-callable msgh) raise an error
local ok_bad1 = pcall(xpcall, function() end)
local ok_bad2 = pcall(xpcall, function() end, 999)
assert(ok_bad1 == false and ok_bad2 == false)
print("xpcall_msgh_err_ok")

-- 7. Nested pcall(xpcall, ...), xpcall(pcall, ...), xpcall(xpcall, ...)
local p1, x1, v1 = pcall(xpcall, function(x) return x + 1 end, tag_msgh, 41)
assert(p1 == true and x1 == true and v1 == 42)

local p2, x2, v2 = pcall(xpcall, function() error("inner_x") end, tag_msgh)
assert(p2 == true and x2 == false and v2 == "CAUGHT:inner_x")

local x3, p3, v3 = xpcall(pcall, tag_msgh, function() error("inner_p") end)
assert(x3 == true and p3 == false and v3 == "inner_p")

local x4, x5, v5 = xpcall(xpcall, function(e) return "OUTER:" .. tostring(e) end, function() error("deep") end, tag_msgh)
assert(x4 == true and x5 == false and v5 == "CAUGHT:deep")

local x6, v6 = xpcall(xpcall, function(e) return "OUTER_BAD" end, function() end)
assert(x6 == false and v6 == "OUTER_BAD")
print("xpcall_nested_ok")

-- 8. pcall still returns bare error messages untouched
local ok_b, err_b = pcall(function() error("bare_msg") end)
assert(ok_b == false and err_b == "bare_msg")
print("pcall_bare_ok")
