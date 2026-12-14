-- Test: Budget-paced tri-color incremental GC & write barriers (interp + JIT)

-- 1. Verify collectgarbage("step", n) is incremental (takes multiple steps per cycle)
local live = {}
for i = 1, 100 do
    live[i] = { name = "node_" .. i, val = i * 3 }
end
collectgarbage("collect")

local steps = 0
while not collectgarbage("step", 24) do
    steps = steps + 1
    assert(steps < 5000, "incremental GC failed to terminate")
end
assert(steps >= 3, "expected multi-step incremental cycle, got " .. steps)

-- Verify all 100 live nodes survived intact
for i = 1, 100 do
    assert(live[i].name == "node_" .. i)
    assert(live[i].val == i * 3)
end

-- 2. Verify collectgarbage("step", 0) terminates (no infinite loop on budget=0)
local zsteps = 0
while not collectgarbage("step", 0) do
    zsteps = zsteps + 1
    assert(zsteps < 10000, "step(0) did not terminate")
end
assert(zsteps >= 1)

-- 3. Hot JIT OP_SET_TABLE & OP_SET_FIELD write-barrier stress!
-- Trigger JIT compilation on mutators, then interleave incremental GC steps with
-- stores of brand-new WHITE tables/strings into already-BLACK tables.
local box_arr = {}
for i = 1, 32 do box_arr[i] = 0 end
local box_obj = { a = 0, b = 0, c = 0 }

local function jit_set_arr(t, idx, v)
    local s = 0
    for k = 1, 8 do
        t[idx] = v
        s = s + 1
    end
    return s
end

local function jit_set_field(t, v)
    local s = 0
    for k = 1, 8 do
        t.a = v
        s = s + 1
    end
    return s
end

-- Warm up JIT
for i = 1, 16 do
    jit_set_arr(box_arr, 1, i)
    jit_set_field(box_obj, i)
end

-- Now run incremental GC cycles while storing freshly-allocated WHITE strings & tables
-- via JIT OP_SET_TABLE and OP_SET_FIELD into BLACK box_arr and box_obj!
for round = 1, 15 do
    -- Start mark & advance partway so box_arr / box_obj become BLACK
    collectgarbage("step", 48)
    collectgarbage("step", 48)
    local fresh_str = "jit_alive_" .. round
    local fresh_tbl = { tag = "tbl_" .. round, n = round }
    jit_set_arr(box_arr, (round % 32) + 1, fresh_str)
    jit_set_field(box_obj, fresh_tbl)
    -- Drop stack references immediately and finish GC cycle!
    fresh_str = nil
    fresh_tbl = nil
    while not collectgarbage("step", 64) do end
    -- Allocate junk to overwrite any prematurely freed memory!
    for j = 1, 12 do local _ = "overwrite_junk_" .. j .. "_" .. round end
    assert(box_arr[(round % 32) + 1] == "jit_alive_" .. round)
    assert(box_obj.a.tag == "tbl_" .. round)
    assert(box_obj.a.n == round)
end

-- 4. Soft-deleted hash key revival with primitive val + non-interned KStr replacement
do
    local t = {}
    for round = 1, 12 do
        local k1 = "revive_" .. round
        t[k1] = 1
        t[k1] = nil
        k1 = nil
        collectgarbage("step", 32)
        collectgarbage("step", 32)
        -- Revive slot with a brand-new KStr having identical bytes + primitive value
        local k2 = "revive_" .. round
        t[k2] = round * 10
        k2 = nil
        while not collectgarbage("step", 64) do end
        for j = 1, 10 do local _ = "pad_" .. j .. "_" .. round end
        assert(t["revive_" .. round] == round * 10)
    end
end

-- 5. Closed upvalue & OP_SET_UPVAL write barrier across incremental steps
do
    local getters = {}
    local setters = {}
    for i = 1, 16 do
        local cell = "init_" .. i
        getters[i] = function() return cell end
        setters[i] = function(v) cell = v end
    end
    for round = 1, 12 do
        collectgarbage("step", 48)
        local idx = (round % 16) + 1
        setters[idx]({ payload = "uv_" .. round })
        while not collectgarbage("step", 64) do end
        for j = 1, 10 do local _ = "uvjunk_" .. j end
        assert(getters[idx]().payload == "uv_" .. round)
    end
end

-- 6. setmetatable write barrier + string.gmatch across incremental steps
do
    local target = { x = 7 }
    for round = 1, 10 do
        collectgarbage("step", 48)
        local mt = { __index = { magic = "mt_" .. round } }
        setmetatable(target, mt)
        mt = nil
        while not collectgarbage("step", 64) do end
        for j = 1, 10 do local _ = "mtjunk_" .. j end
        assert(target.magic == "mt_" .. round)
    end

    local words = {}
    for w in string.gmatch("alpha beta gamma delta epsilon", "%a+") do
        collectgarbage("step", 32)
        words[#words + 1] = w
    end
    assert(#words == 5 and words[1] == "alpha" and words[5] == "epsilon")
end

-- 7. Coroutine yield/resume + dead coroutine with live captured upvalue under incremental GC
do
    local live_uv_getter = nil
    local dead_co = coroutine.create(function()
        local secret = { msg = "survived_dead_coro" }
        live_uv_getter = function() return secret.msg end
        coroutine.yield("first")
    end)
    local ok, v1 = coroutine.resume(dead_co)
    assert(ok and v1 == "first")
    dead_co = nil
    -- Force incremental cycles so dead_co dies while live_uv_getter stays alive
    for r = 1, 2 do
        while not collectgarbage("step", 48) do
            for j = 1, 6 do local _ = { "co_junk", j, r } end
        end
    end
    assert(live_uv_getter() == "survived_dead_coro")

    -- Active coroutine yielding/resuming fresh WHITE objects across GC_PROPAGATE
    local worker = coroutine.create(function(init)
        local acc = { init }
        for i = 1, 12 do
            local incoming = coroutine.yield(acc[#acc])
            acc[#acc + 1] = incoming
        end
        return #acc
    end)
    local ok0, r0 = coroutine.resume(worker, { tag = "seed" })
    assert(ok0 and r0.tag == "seed")
    for i = 1, 12 do
        collectgarbage("step", 48)
        local ok, r = coroutine.resume(worker, { tag = "msg_" .. i })
        assert(ok)
        while not collectgarbage("step", 64) do end
        if i < 12 then
            assert(r.tag == "msg_" .. i)
        else
            assert(r == 13)
        end
    end
end

-- 8. pairs() deletion across incremental GC steps
do
    local m = {}
    for i = 1, 40 do m["key_" .. i] = "val_" .. i end
    local count = 0
    for k, v in pairs(m) do
        m[k] = nil
        count = count + 1
        if count % 5 == 0 then
            collectgarbage("step", 32)
        end
    end
    assert(count == 40)
    assert(next(m) == nil)
end

print("ok-incremental-gc")
