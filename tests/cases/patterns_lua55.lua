-- expect-exit: 0
-- expect-stdout:
-- ok-find
-- ok-match
-- ok-gmatch
-- ok-gsub-str
-- ok-gsub-tbl
-- ok-gsub-fn
-- ok-errors

-- ============================================================
-- 1. string.find (plain, patterns, init, captures, classes)
-- ============================================================

-- Plain literal search (ignores magic characters)
local s1, e1 = string.find("a(%d+)b", "(%d+)", 1, true)
assert(s1 == 2 and e1 == 6)
assert(string.find("a123b", "(%d+)", 1, true) == nil)

-- Fast literal path (no magic chars) & empty pattern
local s2, e2 = string.find("hello world", "world")
assert(s2 == 7 and e2 == 11)
local s3, e3 = string.find("hello", "")
assert(s3 == 1 and e3 == 0)
local s4, e4 = string.find("hello", "", 6)
assert(s4 == 6 and e4 == 5)
assert(string.find("hello", "", 7) == nil)

-- Negative init & clamping
local s5, e5 = string.find("abcabc", "abc", -3)
assert(s5 == 4 and e5 == 6)
local s6, e6 = string.find("abc", "a", -100)
assert(s6 == 1 and e6 == 1)
assert(string.find("abc", "a", 10) == nil)

-- Captures & empty position capture ()
local fs, fe, c1, c2, pos = string.find("key = 42!", "(%a+)%s*=%s*(%d+)()")
assert(fs == 1 and fe == 8 and c1 == "key" and c2 == "42" and pos == 9)

-- Nested captures
local ns, ne, outer, inner = string.find("hello [world]", "(%[(%a+)%])")
assert(ns == 7 and ne == 13 and outer == "[world]" and inner == "world")

-- Character classes & uppercase complements
assert(string.find("123abc", "%a+") == 4)
assert(string.find("abc123", "%A+") == 4)
assert(string.find("abc99", "%d+") == 4)
assert(string.find("99abc", "%D+") == 3)
assert(string.find("ABcd", "%l+") == 3)
assert(string.find("cdAB", "%u+") == 3)
assert(string.find("   \t\nX", "%S") == 6)
assert(string.find("abc!@#", "%p+") == 4)
assert(string.find("  abc", "%g+") == 3)
assert(string.find("zz1aF9", "%x+") == 3)
assert(string.find("a\0b", "%z") == 2)
assert(string.find("a\0b", "%c") == 2)
assert(string.find("---a1B---", "%w+") == 4)
assert(string.find("a.b", "%.") == 2)

-- Character sets: [...], [^...], leading ']', ranges, %class inside sets
assert(string.find("12345abc", "[^0-9]+") == 6)
local bs, be = string.find("foo]bar", "[]a]+")
assert(bs == 4 and be == 4)
local nb1, nb2 = string.find("]]]x]", "[^]]+")
assert(nb1 == 4 and nb2 == 4)
local rs, re = string.find("___ab_12___", "[%a%d]+")
assert(rs == 4 and re == 5)
local rs2, re2 = string.find("a-z9", "[a-z-]+")
assert(rs2 == 1 and re2 == 3)

-- Quantifiers: *, +, -, ?
local qs1, qe1 = string.find("<a><b>", "<.*>")
assert(qs1 == 1 and qe1 == 6)
local qs2, qe2 = string.find("<a><b>", "<.->")
assert(qs2 == 1 and qe2 == 3)
local qs3, qe3 = string.find("colour color", "colou?r", 1)
assert(qs3 == 1 and qe3 == 6)
local qs4, qe4 = string.find("colour color", "colou?r", 7)
assert(qs4 == 8 and qe4 == 12)

-- Anchors ^ and $
assert(string.find("hello", "^hel") == 1)
assert(string.find("hello", "^ell") == nil)
assert(string.find("hello", "llo$") == 3)
assert(string.find("hello", "hel$") == nil)
assert(string.find("a^b$c", "a^b$c") == 1) -- non-boundary ^ and $ are literal

-- Balanced match %bxy
local bal_s, bal_e = string.find("x (a (b) c) y", "%b()")
assert(bal_s == 3 and bal_e == 11)
local bal2_s, bal2_e = string.find('say "hi" ok', '%b""')
assert(bal2_s == 5 and bal2_e == 8)

-- Frontier pattern %f[set]
local f1, f2 = string.find("the anthem is the theme", "%f[%a]the%f[%A]")
assert(f1 == 1 and f2 == 3)
local f3, f4 = string.find("the anthem is the theme", "%f[%a]the%f[%A]", 2)
assert(f3 == 15 and f4 == 17)

-- Backreferences %1..%9
local q_s, q_e, q_mark, q_body = string.find([[he said 'hello "world"'!]], [[(["'])(.-)%1]])
assert(q_s == 9 and q_e == 23 and q_mark == "'" and q_body == 'hello "world"')

print("ok-find")

-- ============================================================
-- 2. string.match
-- ============================================================

assert(string.match("hello 123 world", "%d+") == "123")
local k, v = string.match("from=world, to=Lua", "(%w+)=(%w+)")
assert(k == "from" and v == "world")
local k2, v2 = string.match("from=world, to=Lua", "(%w+)=(%w+)", 12)
assert(k2 == "to" and v2 == "Lua")
assert(string.match("abc", "%d+") == nil)
assert(string.match("abcdef", "def", -3) == "def")
local p1, word, p2 = string.match("  hello  ", "()(%a+)()")
assert(p1 == 3 and word == "hello" and p2 == 8)

print("ok-match")

-- ============================================================
-- 3. string.gmatch (for-in AND manual iterator)
-- ============================================================

-- for-in with multi-captures
local pairs_out = {}
for kk, vv in string.gmatch("a=1, b=22, c=333", "(%w+)=(%d+)") do
    pairs_out[#pairs_out + 1] = kk .. ":" .. vv
end
assert(#pairs_out == 3)
assert(pairs_out[1] == "a:1" and pairs_out[2] == "b:22" and pairs_out[3] == "c:333")

-- Manual iterator call: local it = string.gmatch(...); it()
local it = string.gmatch("one two three", "%a+")
assert(it() == "one")
assert(it() == "two")
assert(it() == "three")
assert(it() == nil)
assert(it() == nil)

-- Leading '^' in gmatch is literal, NOT anchored!
local carets = {}
for m in string.gmatch("a^1 b^2", "^%d") do
    carets[#carets + 1] = m
end
assert(#carets == 2 and carets[1] == "^1" and carets[2] == "^2")

-- Empty-match progression (PUC Lua 5.5 semantics)
local em1 = {}
for m in string.gmatch("ab", "a*") do
    em1[#em1 + 1] = m
end
assert(#em1 == 2 and em1[1] == "a" and em1[2] == "")

local em2 = {}
for m in string.gmatch("a", "a*") do
    em2[#em2 + 1] = m
end
assert(#em2 == 1 and em2[1] == "a")

local em3 = {}
for m in string.gmatch("ab", "") do
    em3[#em3 + 1] = m
end
assert(#em3 == 3 and em3[1] == "" and em3[2] == "" and em3[3] == "")

-- init parameter in gmatch
local gi = {}
for m in string.gmatch("10 20 30 40", "%d+", 4) do
    gi[#gi + 1] = m
end
assert(#gi == 3 and gi[1] == "20" and gi[2] == "30" and gi[3] == "40")

print("ok-gmatch")

-- ============================================================
-- 4. string.gsub (string & number replacement)
-- ============================================================

local g1, n1 = string.gsub("hello world", "(%w+)", "%1 %1")
assert(g1 == "hello hello world world" and n1 == 2)

local g2, n2 = string.gsub("hello world", "%w+", "%0 %0", 1)
assert(g2 == "hello hello world" and n2 == 1)

local g3, n3 = string.gsub("hello world from Lua", "(%w+)%s*(%w+)", "%2 %1")
assert(g3 == "world hello Lua from" and n3 == 2)

-- %% literal percent, %1 with 0 captures == whole match, position capture
local g4, n4 = string.gsub("abc", "%a", "[%1%%]")
assert(g4 == "[a%][b%][c%]" and n4 == 3)

local g5, n5 = string.gsub("ab", "()", "<%1>")
assert(g5 == "<1>a<2>b<3>" and n5 == 3)

-- Empty match & max_n == 0 / negative
local g6, n6 = string.gsub("ab", "", "-")
assert(g6 == "-a-b-" and n6 == 3)

local g7, n7 = string.gsub("aaa", "a", "b", 0)
assert(g7 == "aaa" and n7 == 0)

local g8, n8 = string.gsub("aaa", "a", "b", -5)
assert(g8 == "aaa" and n8 == 0)

-- Anchored ^ in gsub
local g9, n9 = string.gsub("hello", "^h", "H")
assert(g9 == "Hello" and n9 == 1)
local g10, n10 = string.gsub("hello", "^e", "E")
assert(g10 == "hello" and n10 == 0)

-- Number replacement
local g11, n11 = string.gsub("a1b2", "%d", 99)
assert(g11 == "a99b99" and n11 == 2)

print("ok-gsub-str")

-- ============================================================
-- 5. string.gsub (plain table & metatable-table replacement)
-- ============================================================

-- Plain table: hit, nil/false passthrough, number value
local tbl = { name = "Lua", version = 55, keep = false }
local t1, tn1 = string.gsub("$name-$version-$missing-$keep", "%$(%w+)", tbl)
assert(t1 == "Lua-55-$missing-$keep" and tn1 == 4)

-- Metatable-bearing table with __index table fallback
local fallback = { lang = "Kahlua", num = 42 }
local mt_tbl = setmetatable({ greeting = "hi" }, { __index = fallback })
local t2, tn2 = string.gsub("$greeting $lang $num $none", "%$(%w+)", mt_tbl)
assert(t2 == "hi Kahlua 42 $none" and tn2 == 4)

-- Metatable-bearing table with __index function fallback
local fn_tbl = setmetatable({ x = "X" }, {
    __index = function(self, key)
        if key == "y" then return "Y_FROM_FN" end
        if key == "z" then return false end
        return nil
    end
})
local t3, tn3 = string.gsub("x y z w", "%a+", fn_tbl)
assert(t3 == "X Y_FROM_FN z w" and tn3 == 4)

-- __index function error caught by pcall
local err_tbl = setmetatable({}, {
    __index = function() error("idx_boom") end
})
local ok_mt, msg_mt = pcall(string.gsub, "abc", "%a", err_tbl)
assert(not ok_mt and msg_mt == "idx_boom")

print("ok-gsub-tbl")

-- ============================================================
-- 6. string.gsub (function replacement + pcall/xpcall + GC)
-- ============================================================

-- 0 captures -> receives whole match; nil/false passthrough; number return
local f1_res, f1_n = string.gsub("a1 b2 c3", "%a%d", function(m)
    if m == "a1" then return "A1" end
    if m == "b2" then return false end
    return 300
end)
assert(f1_res == "A1 b2 300" and f1_n == 3)

-- Multi-captures
local f2_res, f2_n = string.gsub("x=10, y=20", "(%a+)=(%d+)", function(k_cap, v_cap)
    return k_cap .. ":" .. tostring(tonumber(v_cap) * 2)
end)
assert(f2_res == "x:20, y:40" and f2_n == 2)

-- Error inside callback caught by pcall and xpcall
local ok_cb, msg_cb = pcall(string.gsub, "abc", "%a", function(c)
    if c == "b" then error("cb_boom") end
    return string.upper(c)
end)
assert(not ok_cb and msg_cb == "cb_boom")

local ok_xp, msg_xp = xpcall(function()
    return string.gsub("abc", "%a", function(c)
        if c == "c" then error("xp_boom") end
        return c
    end)
end, function(e)
    return "caught:" .. tostring(e)
end)
assert(not ok_xp and msg_xp == "caught:xp_boom")

-- GC pressure inside gsub callback (allocating many tables/strings)
local gc_res, gc_n = string.gsub(string.rep("ab", 100), "(a)(b)", function(a, b)
    local tmp = {}
    for i = 1, 20 do
        tmp[i] = a .. tostring(i) .. b
    end
    return tmp[20]
end)
assert(gc_n == 100 and #gc_res == 400 and string.sub(gc_res, 1, 4) == "a20b")

print("ok-gsub-fn")

-- ============================================================
-- 7. Error cases & bounded depth
-- ============================================================

local function must_err(fn, ...)
    local ok = pcall(fn, ...)
    assert(not ok)
end

-- Malformed patterns
must_err(string.find, "abc", "[")
must_err(string.find, "abc", "[]")
must_err(string.find, "abc", "%")
must_err(string.find, "abc", "%1")
must_err(string.find, "abc", "%b")
must_err(string.find, "abc", "%bx")
must_err(string.find, "abc", "%f")
must_err(string.find, "abc", "%fa")
must_err(string.find, "abc", "(abc")
must_err(string.find, "abc", "abc)")

-- Invalid % escape in gsub replacement string
must_err(string.gsub, "abc", "(a)", "%2")
must_err(string.gsub, "abc", "a", "%")
must_err(string.gsub, "abc", "a", "%x")

-- Invalid replacement value type from table / function
must_err(string.gsub, "a", "a", { a = {} })
must_err(string.gsub, "a", "a", function() return {} end)

-- Excessive match depth bounded cleanly (MAX_MATCH_DEPTH = 200)
must_err(string.find, string.rep("a", 220), string.rep("a?", 220) .. "b")

-- SIMD literal-first-byte & plain find_mem edge cases (>64B blocks, escapes, optional quantifiers)
do
    local big = string.rep("abcd", 200) .. "NEEDLE" .. string.rep("wxyz", 200)
    local a, b = string.find(big, "NEEDLE", 1, true)
    assert(a == 801 and b == 806)
    a, b = string.find(big, "N", 1, true)
    assert(a == 801 and b == 801)
    a, b = string.find(big, "N%u+E")
    assert(a == 801 and b == 806)
    assert(string.find("xyz", "a*y") == 2)
    assert(string.find("xyz", "a?z") == 3)
    assert(string.find("xyz", "a-x") == 1)
    assert(string.find("123a.b", "%.b") == 5)
    assert(string.find("123a%b", "%%b") == 5)
    assert(string.find("123xyz", "%.?x") == 4)
    local s1, n1 = string.gsub(string.rep("x", 80) .. "k1" .. string.rep("y", 80) .. "kx" .. "k2", "k(%d)", "[%1]")
    assert(n1 == 2 and #s1 == 168)
    local s2, n2 = string.gsub(string.rep("x", 80) .. "k1" .. string.rep("y", 80) .. "kx" .. "k2", "k(%d)", function(d) return "(" .. d .. ")" end)
    assert(n2 == 2 and s2 == string.rep("x", 80) .. "(1)" .. string.rep("y", 80) .. "kx(2)")
end

print("ok-errors")
