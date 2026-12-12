-- tests/host_cli_smoke.lua — End-to-end smoke test for cli/kahlua_host.asm
-- Expected invocation: kahlua_host [--jit] tests/host_cli_smoke.lua alpha beta

-- 1. Standard Lua `arg` table
assert(type(arg) == "table", "arg table missing")
assert(type(arg[0]) == "string", "arg[0] must be string")
assert(string.sub(arg[0], -18) == "host_cli_smoke.lua", "arg[0] mismatch: " .. tostring(arg[0]))
assert(arg[1] == "alpha", "arg[1] mismatch")
assert(arg[2] == "beta", "arg[2] mismatch")

-- 2. host.time
assert(type(host) == "table", "host table missing")
local t1 = host.time.monotonic_ns()
assert(t1 > 0, "monotonic_ns must be > 0")
local ms1 = host.time.monotonic_ms()
assert(ms1 >= 0, "monotonic_ms must be >= 0")
local acc = 0
for i = 1, 2000 do
    acc = acc + i
end
assert(acc == 2001000)
local t2 = host.time.monotonic_ns()
assert(t2 >= t1, "monotonic_ns must be monotonic")

-- 3. host.fs
local cwd = host.fs.getcwd()
assert(type(cwd) == "string" and #cwd > 0, "getcwd failed")

local base_dir = "/tmp/opencode/kahlua_host_smoke_" .. tostring(t1 % 1000000)
assert(host.fs.mkdir(base_dir) == true, "mkdir failed: " .. base_dir)
assert(host.fs.exists(base_dir) == true, "exists(dir) failed")

local f1 = base_dir .. "/a.txt"
local f2 = base_dir .. "/b.txt"
local ok_w, err_w = host.fs.write(f1, "hello-fs-world")
assert(ok_w == true and err_w == nil, "fs.write failed")
assert(host.fs.exists(f1) == true, "exists(f1) failed")

local data, err_r = host.fs.read(f1)
assert(data == "hello-fs-world" and err_r == nil, "fs.read mismatch")

local missing, err_m = host.fs.read(base_dir .. "/does_not_exist.txt")
assert(missing == nil and type(err_m) == "string", "fs.read missing should return nil, err")

assert(host.fs.rename(f1, f2) == true, "fs.rename failed")
assert(host.fs.exists(f1) == false, "old path should not exist after rename")
assert(host.fs.exists(f2) == true, "new path should exist after rename")

local entries = host.fs.ls(base_dir)
assert(type(entries) == "table", "fs.ls failed")
local found_b = false
for i = 1, #entries do
    if entries[i] == "b.txt" then
        found_b = true
    end
end
assert(found_b, "fs.ls did not list b.txt")

assert(host.fs.unlink(f2) == true, "fs.unlink(f2) failed")
assert(host.fs.exists(f2) == false, "f2 still exists after unlink")
assert(host.fs.unlink(base_dir) == true, "fs.unlink(base_dir) failed")

-- 4. host.proc
local rc1, out1 = host.proc.exec("/bin/echo", "hello-kahlua")
assert(rc1 == 0 and out1 == "hello-kahlua\n", "proc.exec /bin/echo failed: " .. tostring(rc1) .. " / " .. tostring(out1))

local rc2, out2 = host.proc.exec("echo", "via-path")
assert(rc2 == 0 and out2 == "via-path\n", "proc.exec echo via PATH failed: " .. tostring(rc2) .. " / " .. tostring(out2))

-- 5. host.net loopback TCP
local lfd = -1
local port = 19847
while port <= 19860 do
    lfd = host.net.tcp_listen(port)
    if lfd >= 0 then
        break
    end
    port = port + 1
end
assert(lfd >= 0, "tcp_listen failed on ports 19847..19860")

local cfd = host.net.tcp_connect("127.0.0.1", port)
assert(cfd >= 0, "tcp_connect failed")

local afd = host.net.tcp_accept(lfd)
assert(afd >= 0, "tcp_accept failed")

local sent = host.net.send(cfd, "PING")
assert(sent == 4, "net.send failed: " .. tostring(sent))

local got = host.net.recv(afd, 64)
assert(got == "PING", "net.recv mismatch: " .. tostring(got))

assert(host.net.close(cfd) == 0, "close cfd failed")
assert(host.net.close(afd) == 0, "close afd failed")
assert(host.net.close(lfd) == 0, "close lfd failed")

-- 6. Standard Lua 5.5 library features inside kahlua_host
local fn, lerr = load("local x = ...; return x * 3 + 1")
assert(fn ~= nil and lerr == nil, "load failed")
assert(fn(13) == 40, "load result mismatch")

local co = coroutine.create(function(n)
    coroutine.yield(n + 10)
    return n + 20
end)
local ok1, v1 = coroutine.resume(co, 5)
local ok2, v2 = coroutine.resume(co)
assert(ok1 and v1 == 15 and ok2 and v2 == 25, "coroutine failed")

local packed = string.pack("<I2I2", 0x1234, 0x5678)
local u1, u2 = string.unpack("<I2I2", packed)
assert(u1 == 0x1234 and u2 == 0x5678, "string.pack/unpack failed")

local gres, gcnt = string.gsub("a1b2c3", "%d", function(d) return tostring(tonumber(d) * 2) end)
assert(gres == "a2b4c6" and gcnt == 3, "string.gsub failed")

local ulen = utf8.len("hello\xE2\x9C\x93")
assert(ulen == 6, "utf8.len failed")

collectgarbage("collect")
local kib = collectgarbage("count")
assert(type(kib) == "number" and kib > 0, "collectgarbage count failed")

-- 7. Opt-in filesystem require() via package.searchers[2] & package.path
assert(type(package) == "table", "package table missing")
assert(type(package.searchers) == "table", "package.searchers missing")
assert(type(package.searchers[2]) == "function", "package.searchers[2] missing")

local req_dir = "/tmp/opencode/kahlua_host_smoke_req_" .. tostring(host.time.monotonic_ns() % 1000000)
local req_sub = req_dir .. "/sub"
assert(host.fs.mkdir(req_dir) == true, "mkdir req_dir failed: " .. req_dir)
assert(host.fs.mkdir(req_sub) == true, "mkdir req_sub failed: " .. req_sub)

local f_greet = req_dir .. "/greet.lua"
local f_sub_init = req_sub .. "/init.lua"
local f_sub_leaf = req_sub .. "/leaf.lua"
assert(host.fs.write(f_greet, 'local M = {}\nfunction M.hi(who) return "hi " .. who end\nreturn M\n') == true, "write greet.lua failed")
assert(host.fs.write(f_sub_init, "return { ok = 123 }\n") == true, "write sub/init.lua failed")
assert(host.fs.write(f_sub_leaf, "return { leaf = 456 }\n") == true, "write sub/leaf.lua failed")

local saved_pkg_path = package.path
package.path = req_dir .. "/?.lua;" .. req_dir .. "/?/init.lua;" .. (saved_pkg_path or "")

local g, path1 = require("greet")
assert(type(g) == "table" and g.hi("kahlua") == "hi kahlua", "require('greet') result mismatch")
assert(path1 == f_greet, "require('greet') path mismatch: " .. tostring(path1))

local sub, path2 = require("sub")
assert(type(sub) == "table" and sub.ok == 123, "require('sub') result mismatch")
assert(path2 == f_sub_init, "require('sub') path mismatch: " .. tostring(path2))

local leaf, path3 = require("sub.leaf")
assert(type(leaf) == "table" and leaf.leaf == 456, "require('sub.leaf') result mismatch")
assert(path3 == f_sub_leaf, "require('sub.leaf') path mismatch: " .. tostring(path3))

local ok_miss, err_miss = pcall(require, "no_such_file_mod")
assert(ok_miss == false, "require('no_such_file_mod') should fail")
assert(type(err_miss) == "string" and string.find(err_miss, "no file '", 1, true) ~= nil, "missing module error mismatch: " .. tostring(err_miss))

package.path = saved_pkg_path
assert(host.fs.unlink(f_sub_leaf) == true, "unlink sub/leaf.lua failed")
assert(host.fs.unlink(f_sub_init) == true, "unlink sub/init.lua failed")
assert(host.fs.unlink(req_sub) == true, "unlink req_sub failed")
assert(host.fs.unlink(f_greet) == true, "unlink greet.lua failed")
assert(host.fs.unlink(req_dir) == true, "unlink req_dir failed")

print("ok-host-cli")
