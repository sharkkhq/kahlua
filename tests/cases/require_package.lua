-- expect-exit: 0
-- expect-stdout:
-- ok-preseeded
-- ok-preload-cache
-- ok-nil-and-self-loaded
-- ok-custom-searcher
-- ok-missing-and-errors
-- ok-sandbox-and-meta

-- ============================================================
-- 1. Pre-seeded package.loaded & package metadata
-- ============================================================

assert(type(require) == "function")
assert(type(package) == "table")
assert(type(package.loaded) == "table")
assert(type(package.preload) == "table")
assert(type(package.searchers) == "table")
assert(type(package.path) == "string" and #package.path > 0)
assert(type(package.config) == "string" and #package.config > 0)

assert(package.loaded["_G"] == _G)
assert(package.loaded["string"] == string)
assert(package.loaded["table"] == table)
assert(package.loaded["math"] == math)
assert(package.loaded["utf8"] == utf8)
assert(package.loaded["coroutine"] == coroutine)
assert(package.loaded["debug"] == debug)
assert(package.loaded["package"] == package)

local rm, rm_extra = require("math")
assert(rm == math and rm_extra == nil)
local rs, rs_extra = require("string")
assert(rs == string and rs_extra == nil)
print("ok-preseeded")

-- ============================================================
-- 2. package.preload & caching semantics
-- ============================================================

local mylib_calls = 0
local mylib_seen_name = nil
local mylib_seen_data = nil
package.preload["mylib"] = function(name, data)
    mylib_calls = mylib_calls + 1
    mylib_seen_name = name
    mylib_seen_data = data
    return { answer = 42, double = function(x) return x * 2 end }
end

local m1, extra1 = require("mylib")
assert(mylib_calls == 1)
assert(mylib_seen_name == "mylib")
assert(mylib_seen_data == ":preload:")
assert(type(m1) == "table" and m1.answer == 42 and m1.double(21) == 42)
assert(extra1 == ":preload:")
assert(package.loaded["mylib"] == m1)

-- Second require returns cached value without re-running loader, and only 1 return value
local m2, extra2 = require("mylib")
assert(mylib_calls == 1)
assert(m2 == m1)
assert(extra2 == nil)

-- pcall(require, ...) on cached vs fresh preload
local ok_c, pc_m, pc_e = pcall(require, "mylib")
assert(ok_c == true and pc_m == m1 and pc_e == nil)

package.preload["fresh_pcall"] = function(name, data)
    return { tag = name .. "|" .. data }
end
local ok_f, pf_m, pf_e = pcall(require, "fresh_pcall")
assert(ok_f == true and pf_m.tag == "fresh_pcall|:preload:" and pf_e == ":preload:")
print("ok-preload-cache")

-- ============================================================
-- 3. Loader returning nil caches true; self-setting package.loaded
-- ============================================================

local side_effect = 0
package.preload["nil_mod"] = function()
    side_effect = side_effect + 1
    return nil
end
local nm1, nme1 = require("nil_mod")
assert(nm1 == true and nme1 == ":preload:" and side_effect == 1)
assert(package.loaded["nil_mod"] == true)
local nm2, nme2 = require("nil_mod")
assert(nm2 == true and nme2 == nil and side_effect == 1)

package.preload["self_reg"] = function(name)
    package.loaded[name] = { custom = "registered" }
    return nil
end
local sr1, sre1 = require("self_reg")
assert(type(sr1) == "table" and sr1.custom == "registered" and sre1 == ":preload:")
assert(package.loaded["self_reg"] == sr1)
print("ok-nil-and-self-loaded")

-- ============================================================
-- 4. Custom in-memory searcher via package.searchers[2] + load()
-- ============================================================

local vfs = {
    ["mem.alpha"] = [[
        local name, origin = ...
        return { name = name, origin = origin, val = 123 }
    ]],
}

package.searchers[2] = function(name)
    local src = vfs[name]
    if not src then
        return "\n\tno vfs entry '" .. name .. "'"
    end
    local fn, err = load(src, "@" .. name)
    if not fn then
        error(err)
    end
    return fn, "mem://" .. name
end

local a1, ad1 = require("mem.alpha")
assert(type(a1) == "table")
assert(a1.name == "mem.alpha")
assert(a1.origin == "mem://mem.alpha")
assert(a1.val == 123)
assert(ad1 == "mem://mem.alpha")

local a2, ad2 = require("mem.alpha")
assert(a2 == a1 and ad2 == nil)
print("ok-custom-searcher")

-- ============================================================
-- 5. Missing module & errors inside loaders (pcall + xpcall)
-- ============================================================

local ok_miss, err_miss = pcall(require, "does_not_exist")
assert(ok_miss == false and type(err_miss) == "string")
assert(string.find(err_miss, "module 'does_not_exist' not found", 1, true) ~= nil)
assert(string.find(err_miss, "no field package.preload['does_not_exist']", 1, true) ~= nil)
assert(string.find(err_miss, "no vfs entry 'does_not_exist'", 1, true) ~= nil)

package.preload["boom_mod"] = function()
    local function inner()
        error("loader-exploded")
    end
    inner()
end

local ok_bp, err_bp = pcall(require, "boom_mod")
assert(ok_bp == false and string.find(err_bp, "loader-exploded", 1, true) ~= nil)
assert(package.loaded["boom_mod"] == nil)

local ok_bx, err_bx = xpcall(function() return require("boom_mod") end, debug.traceback)
assert(ok_bx == false and type(err_bx) == "string")
assert(string.find(err_bx, "loader-exploded", 1, true) ~= nil)
assert(string.find(err_bx, "stack traceback:", 1, true) ~= nil)

local ok_bx2, err_bx2 = xpcall(require, debug.traceback, "boom_mod")
assert(ok_bx2 == false and type(err_bx2) == "string")
assert(string.find(err_bx2, "loader-exploded", 1, true) ~= nil)
assert(string.find(err_bx2, "stack traceback:", 1, true) ~= nil)

local ok_bad, _ = pcall(require)
assert(ok_bad == false)
local ok_bad2, _ = pcall(require, {})
assert(ok_bad2 == false)

-- Bounded recursion when a preload loader re-enters require directly
package.preload["self"] = require
local ok_self = pcall(require, "self")
assert(not ok_self)

-- Preserve @file:line and inner stack frames on errors inside require loaders
package.preload["boom"] = assert(load("\n\nlocal function deep_helper()\n  local x = nil\n  return x + 1\nend\ndeep_helper()\n", "@boom.lua"))
local ok_tb1, tb1 = xpcall(function() return require("boom") end, debug.traceback)
assert(ok_tb1 == false and type(tb1) == "string")
assert(string.find(tb1, "@boom.lua:5", 1, true) ~= nil)
assert(string.find(tb1, "deep_helper", 1, true) ~= nil)

local ok_tb2, tb2 = xpcall(require, debug.traceback, "boom")
assert(ok_tb2 == false and type(tb2) == "string")
assert(string.find(tb2, "@boom.lua:5", 1, true) ~= nil)
assert(string.find(tb2, "deep_helper", 1, true) ~= nil)
print("ok-missing-and-errors")

-- ============================================================
-- 6. Custom _ENV sandbox without package + callable table loader
-- ============================================================

local sb_fn = assert(load("return require('mylib')", "sb", "t", { require = require }))
local sb_mod = sb_fn()
assert(sb_mod == m1)

-- Callable table loader via __call metamethod + GC check
local tbl_loader = setmetatable({ tag = "callable-tbl" }, {
    __call = function(self, name, data)
        collectgarbage("collect")
        return { from = self.tag, name = name, data = data }
    end
})
package.preload["callable_mod"] = tbl_loader
local cm, cmd = require("callable_mod")
assert(cm.from == "callable-tbl" and cm.name == "callable_mod" and cmd == ":preload:")
print("ok-sandbox-and-meta")
