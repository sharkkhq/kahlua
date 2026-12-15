-- expect: deep_rec_ok
-- expect: unpack_byte_ok
-- expect: jit_big_proto_ok
-- expect: many_upvals_ok

-- 1. Deep non-tail recursion > old MAX_FRAME_CAP (512) -> proves default 4096 frames + JIT 512 native-depth C-stack clamp!
local function rec_sum(n)
    if n <= 0 then return 0 end
    return 1 + rec_sum(n - 1)
end
for k = 1, 6 do
    assert(rec_sum(10) == 10) -- heat & JIT-compile rec_sum under --jit!
end
assert(rec_sum(650) == 650)
print("deep_rec_ok")

-- 2. Growable stack in table.unpack & string.byte (> main initial 512 & coro initial 64)
local t800 = {}
for i = 1, 800 do t800[i] = i end
local function sum_args(...)
    local n = select("#", ...)
    local a = select(1, ...)
    local z = select(n, ...)
    return n, a, z
end
local un, ua, uz = sum_args(table.unpack(t800))
assert(un == 800 and ua == 1 and uz == 800)

local s700 = string.rep("A", 700)
local bn, ba, bz = sum_args(string.byte(s700, 1, 700))
assert(bn == 700 and ba == 65 and bz == 65)

local co = coroutine.create(function()
    local c200 = {}
    for i = 1, 200 do c200[i] = i * 2 end
    local cn, ca, cz = sum_args(table.unpack(c200))
    assert(cn == 200 and ca == 2 and cz == 400)
    local sb_n, sb_a, sb_z = sum_args(string.byte(string.rep("B", 150), 1, 150))
    assert(sb_n == 150 and sb_a == 66 and sb_z == 66)
    return true
end)
local cok, cres = coroutine.resume(co)
assert(cok and cres == true)
print("unpack_byte_ok")

-- 3. Uncapped JIT compilation of a >550-instruction hot function (strictly exceeds old MAX_JIT_CODE_LEN = 512!)
local parts = { "return function(x)\n  local s = x\n" }
for i = 1, 550 do
    parts[#parts + 1] = "  s = s + 1\n"
end
parts[#parts + 1] = "  return s\nend\n"
local big_fn = assert(load(table.concat(parts)))()
for k = 1, 8 do
    assert(big_fn(100) == 650)
end
print("jit_big_proto_ok")

-- 4. Closure capturing >255 upvalues (270 upvalues)
local up_parts = {}
for i = 1, 270 do
    up_parts[#up_parts + 1] = "local u" .. i .. " = " .. i .. "\n"
end
up_parts[#up_parts + 1] = "return function() return 0"
for i = 1, 270 do
    up_parts[#up_parts + 1] = "+u" .. i
end
up_parts[#up_parts + 1] = " end\n"
local up_fn = assert(load(table.concat(up_parts)))()
assert(up_fn() == 36585)
print("many_upvals_ok")
