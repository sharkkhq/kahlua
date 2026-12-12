-- expect: ok-str-methods
-- expect: ok-str-mt-api
-- expect: ok-str-custom
-- expect: ok-str-gc-jit

-- 1. Issue #16 reproducer: string method calls, chaining, direct indexing
local s = "Hello"
assert(s:lower() == "hello")
assert(s:sub(1, 3) == "Hel")
assert(("%d"):format(42) == "42")
assert(("abc123"):match("%d+") == "123")

local chained = ("  hello world  "):upper():gsub("WORLD", "LUA"):match("HELLO%s+LUA")
assert(chained == "HELLO LUA")

assert(("abc").upper == string.upper)
assert(("abc")["len"] == string.len)
assert(("abc").nonexistent == nil)
print("ok-str-methods")

-- 2. getmetatable / setmetatable contract on strings
local smt = getmetatable("")
assert(type(smt) == "table")
assert(smt.__index == string)
assert(getmetatable("a") == getmetatable("b"))
assert(getmetatable("a") == smt)

local ok_set = pcall(setmetatable, "", {})
assert(not ok_set)

local ok_newidx = pcall(function() ("abc").foo = 1 end)
assert(not ok_newidx)
print("ok-str-mt-api")

-- 3. User extensions on string table, custom __index, and Lua 5.5 #s / tostring invariants
string.shout = function(self)
    return self:upper() .. "!"
end
assert(("yo"):shout() == "YO!")
string.shout = nil

-- Custom __index function receives the string as self
local saved_idx = smt.__index
smt.__index = function(self, key)
    if key == "tag" then
        return "[" .. self .. "]"
    end
    return string[key]
end
assert(("hi").tag == "[hi]")
assert(("hi"):upper() == "HI")

-- Removing __index makes indexing a string fail (Lua 5.5)
smt.__index = nil
local ok_noidx = pcall(function() return ("abc").upper end)
assert(not ok_noidx)
local ok_noidx_self = pcall(function() return ("abc"):upper() end)
assert(not ok_noidx_self)
smt.__index = saved_idx

-- #s always returns byte length even if __len is set on string metatable
smt.__len = function() return 999 end
assert(#"hello" == 5)
smt.__len = nil

-- tostring(s) ignores __tostring on string metatable
smt.__tostring = function() return "override" end
assert(tostring("raw") == "raw")
smt.__tostring = nil

-- __call on string metatable works like PUC Lua 5.5
getmetatable("").__call = function(s, x) return s .. x end
assert(("hi")("!") == "hi!")
getmetatable("").__call = nil
print("ok-str-custom")

-- 4. GC survival of vm.small_bins[23] (str_mt) + hot loop under JIT
for i = 1, 2000 do
    local t = { i, tostring(i) }
end
collectgarbage("collect")
assert(("StillAlive"):lower() == "stillalive")
assert(getmetatable("StillAlive").__index == string)

local function hot_sub(str, n)
    local total = 0
    for i = 1, n do
        local ch = str:sub(1, 3)
        total = total + #ch
    end
    return total
end
assert(hot_sub("abcdef", 100) == 300)
print("ok-str-gc-jit")
