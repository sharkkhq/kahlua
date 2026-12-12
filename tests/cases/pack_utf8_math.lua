-- expect-exit: 0
-- expect-stdout:
-- ok-pack
-- ok-utf8
-- ok-math-rng
-- ok-math-trig

local function approx(a, b, eps)
    eps = eps or 1e-12
    return math.abs(a - b) <= eps
end

local function is_neg_zero(x)
    return x == 0 and (1 / x) == -math.huge
end

local function is_pos_zero(x)
    return x == 0 and (1 / x) == math.huge
end

-- ============================================================
-- 1. string.pack / string.unpack / string.packsize
-- ============================================================

-- Endianness & basic integer types
local p_le = string.pack("<bBhHlLjJ", -128, 255, -32768, 65535, -1000000, 1000000, math.mininteger, math.maxinteger)
local b1, B1, h1, H1, l1, L1, j1, J1, next_p = string.unpack("<bBhHlLjJ", p_le)
assert(b1 == -128 and B1 == 255 and h1 == -32768 and H1 == 65535)
assert(l1 == -1000000 and L1 == 1000000 and j1 == math.mininteger and J1 == math.maxinteger)
assert(next_p == #p_le + 1)
assert(string.packsize("<bBhHlLjJ") == #p_le)

local p_be = string.pack(">HI2", 0x1234, 0xABCD)
assert(string.byte(p_be, 1) == 0x12 and string.byte(p_be, 2) == 0x34)
assert(string.byte(p_be, 3) == 0xAB and string.byte(p_be, 4) == 0xCD)
local u_be1, u_be2, np_be = string.unpack(">HI2", p_be)
assert(u_be1 == 0x1234 and u_be2 == 0xABCD and np_be == 5)

-- Custom-width integers: i3, I3, i12, I12 (little & big)
local p_i3 = string.pack("<i3I3>i3I3", -0x12345, 0xABCDEF, -0x12345, 0xABCDEF)
assert(#p_i3 == 12)
local ri1, ru1, ri2, ru2 = string.unpack("<i3I3>i3I3", p_i3)
assert(ri1 == -0x12345 and ru1 == 0xABCDEF and ri2 == -0x12345 and ru2 == 0xABCDEF)

local p_i12 = string.pack("<i12I12>i12I12", -42, 0x123456789ABC, -42, 0x123456789ABC)
assert(#p_i12 == 48)
local w1, w2, w3, w4 = string.unpack("<i12I12>i12I12", p_i12)
assert(w1 == -42 and w2 == 0x123456789ABC and w3 == -42 and w4 == 0x123456789ABC)

-- Unpack overflow on i12 / I12 when high bytes don't match sign-extension / 0
local bad_i12 = string.char(0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0)
assert(not pcall(string.unpack, "<i12", bad_i12))
assert(not pcall(string.unpack, "<I12", bad_i12))

-- Pack overflow on i1/I1/i3/I3
assert(not pcall(string.pack, "b", 128))
assert(not pcall(string.pack, "b", -129))
assert(not pcall(string.pack, "B", 256))
assert(not pcall(string.pack, "B", -1))
assert(not pcall(string.pack, "i3", 0x800000))
assert(not pcall(string.pack, "I3", 0x1000000))
assert(not pcall(string.pack, "I3", -1))

-- Alignment (!4, !, X, x)
local p_al = string.pack("!4bI4xXi4b", 1, 0x11223344, 2)
-- b(0..1) -> pad 3 (1..4) -> I4(4..8) -> x(8..9) -> Xi4 pad 3 (9..12) -> b(12..13)
assert(#p_al == 13 and string.packsize("!4bI4xXi4b") == 13)
local a1, a2, a3, anp = string.unpack("!4bI4xXi4b", p_al)
assert(a1 == 1 and a2 == 0x11223344 and a3 == 2 and anp == 14)

assert(string.packsize("!b d") == 16)
assert(not pcall(string.pack, "X<"))
assert(not pcall(string.pack, "!3b"))

-- Float32 (f) & Float64 (d, n)
local p_fl = string.pack("<ffff>ddd", 0.5, -0.0, math.huge, -math.huge, 3.141592653589793, -0.0, -math.huge)
local f1, f2, f3, f4, d1, d2, d3 = string.unpack("<ffff>ddd", p_fl)
assert(f1 == 0.5 and is_neg_zero(f2) and f3 == math.huge and f4 == -math.huge)
assert(d1 == 3.141592653589793 and is_neg_zero(d2) and d3 == -math.huge)

local p_pi32 = string.pack("<f", 3.14159)
local pi32 = string.unpack("<f", p_pi32)
assert(approx(pi32, 3.14159, 1e-5))

local p_nan = string.pack("<fd", 0/0, 0/0)
local nan32, nan64 = string.unpack("<fd", p_nan)
assert(nan32 ~= nan32 and nan64 ~= nan64)

-- Strings: c5, z, s2
local p_str = string.pack("<c5 z s2", "hi", "world", "payload!")
assert(#p_str == 5 + 6 + 2 + 8)
local sc, sz, ss, snp = string.unpack("<c5 z s2", p_str)
assert(sc == "hi\0\0\0" and sz == "world" and ss == "payload!" and snp == #p_str + 1)

-- Negative pos in unpack
local last_s, last_np = string.unpack("<s2", p_str, -10)
assert(last_s == "payload!" and last_np == #p_str + 1)

-- String pack/unpack error cases
assert(not pcall(string.pack, "c3", "toolong"))
assert(not pcall(string.pack, "z", "bad\0str"))
assert(not pcall(string.unpack, "z", "no_nul"))
assert(not pcall(string.pack, "s1", string.rep("a", 256)))
assert(not pcall(string.unpack, "<s2", string.pack("<H", 100) .. "short"))

-- packsize rejects variable-length formats s and z
local ok_ps1, err_ps1 = pcall(string.packsize, "s2")
assert(not ok_ps1 and err_ps1 == "variable-length format")
local ok_ps2, err_ps2 = pcall(string.packsize, "z")
assert(not ok_ps2 and err_ps2 == "variable-length format")

-- Mock binary wire header round-trip
local hdr_fmt = ">c4 B B H I4 d s2"
local wire = string.pack(hdr_fmt, "KHL1", 1, 0x05, 42, 0xDEADBEEF, 1700000000.25, "hello-wire")
local magic, ver, flags, seq, crc, ts, body, wire_end = string.unpack(hdr_fmt, wire)
assert(magic == "KHL1" and ver == 1 and flags == 0x05 and seq == 42)
assert(crc == 0xDEADBEEF and ts == 1700000000.25 and body == "hello-wire")
assert(wire_end == #wire + 1)

-- Unpack many strings to exercise GC roots & stack growth
local many_fmt = string.rep("s1", 80)
local many_args = {}
for i = 1, 80 do many_args[i] = "item" .. tostring(i) end
local many_packed = string.pack(many_fmt, table.unpack(many_args))
local unpacked = table.pack(string.unpack(many_fmt, many_packed))
assert(unpacked.n == 81 and unpacked[1] == "item1" and unpacked[80] == "item80" and unpacked[81] == #many_packed + 1)

-- Large multi-string unpack forcing GC cycles mid-unpack (Hydrogen audit regression)
local big_parts = {}
for i = 1, 1500 do
    big_parts[i] = string.format("R%06d", i) .. string.rep("Z", 57)
end
local big_blob = table.concat(big_parts)
local big_fmt = string.rep("c64", 1500)
local big_out = table.pack(string.unpack(big_fmt, big_blob))
assert(big_out.n == 1501)
for i = 1, 1500 do
    assert(big_out[i] == big_parts[i])
end

print("ok-pack")

-- ============================================================
-- 2. utf8.* library
-- ============================================================

-- utf8.char & utf8.codepoint
local u_str = utf8.char(65, 0xE9, 0x20AC, 0x1F600) -- "A", "é", "€", "😀"
assert(#u_str == 1 + 2 + 3 + 4)
assert(utf8.char() == "")
assert(not pcall(utf8.char, -1))
assert(not pcall(utf8.char, 0x110000))

local c1, c2, c3, c4 = utf8.codepoint(u_str, 1, -1)
assert(c1 == 65 and c2 == 0xE9 and c3 == 0x20AC and c4 == 0x1F600)
assert(utf8.codepoint(u_str) == 65)
assert(utf8.codepoint(u_str, 4) == 0x20AC)
assert(not pcall(utf8.codepoint, "\xFF"))

-- utf8.codes iterator
local positions = {}
local cps = {}
for p, c in utf8.codes(u_str) do
    positions[#positions + 1] = p
    cps[#cps + 1] = c
end
assert(#positions == 4)
assert(positions[1] == 1 and positions[2] == 2 and positions[3] == 4 and positions[4] == 7)
assert(cps[1] == 65 and cps[2] == 0xE9 and cps[3] == 0x20AC and cps[4] == 0x1F600)

-- utf8.codes on empty string
local cnt_empty = 0
for p, c in utf8.codes("") do cnt_empty = cnt_empty + 1 end
assert(cnt_empty == 0)

-- utf8.codes error on invalid UTF-8
local ok_bad_codes, err_bad_codes = pcall(function()
    for p, c in utf8.codes("ok\x80") do end
end)
assert(not ok_bad_codes and err_bad_codes == "invalid UTF-8 code")

-- utf8.len (valid, subrange, invalid, overlong, surrogate, lax)
assert(utf8.len(u_str) == 4)
assert(utf8.len(u_str, 2, 6) == 2) -- "é€"
assert(utf8.len("") == 0)

local l_bad, e_bad = utf8.len("ab\xFFcd")
assert(l_bad == nil and e_bad == 3)

-- Overlong encoding of '/' (U+002F) as C0 AF
local l_ov, e_ov = utf8.len("x\xC0\xAF")
assert(l_ov == nil and e_ov == 2)
-- Overlong rejected even in lax mode
local l_ov_lax, e_ov_lax = utf8.len("x\xC0\xAF", 1, -1, true)
assert(l_ov_lax == nil and e_ov_lax == 2)

-- Surrogate U+D800 (ED A0 80): rejected in strict, accepted in lax
local surr = "\xED\xA0\x80"
local l_sur, e_sur = utf8.len(surr)
assert(l_sur == nil and e_sur == 1)
assert(utf8.len(surr, 1, -1, true) == 1)
assert(utf8.codepoint(surr, 1, -1, true) == 0xD800)

-- 5-byte sequence in lax mode (U+200000 = F8 88 80 80 80)
local lax5 = "\xF8\x88\x80\x80\x80"
local l_5s, e_5s = utf8.len(lax5)
assert(l_5s == nil and e_5s == 1)
assert(utf8.len(lax5, 1, -1, true) == 1)
assert(utf8.codepoint(lax5, 1, -1, true) == 0x200000)

-- utf8.offset (positive, negative, 0, Lua 5.5 start+end returns, continuation error)
local s1, e1 = utf8.offset(u_str, 1)
assert(s1 == 1 and e1 == 1)
local s2, e2 = utf8.offset(u_str, 2)
assert(s2 == 2 and e2 == 3)
local s3, e3 = utf8.offset(u_str, 3)
assert(s3 == 4 and e3 == 6)
local s4, e4 = utf8.offset(u_str, 4)
assert(s4 == 7 and e4 == 10)
local s5, e5 = utf8.offset(u_str, 5)
assert(s5 == 11 and e5 == nil)
assert(utf8.offset(u_str, 6) == nil)

local sn1, en1 = utf8.offset(u_str, -1)
assert(sn1 == 7 and en1 == 10)
local sn2, en2 = utf8.offset(u_str, -2)
assert(sn2 == 4 and en2 == 6)
assert(utf8.offset(u_str, -5) == nil)

-- n == 0 finds start of character containing byte i
local s0, e0 = utf8.offset(u_str, 0, 5) -- inside '€' (bytes 4..6)
assert(s0 == 4 and e0 == 6)
local s0b, e0b = utf8.offset(u_str, 0, 10) -- last byte of '😀' (bytes 7..10)
assert(s0b == 7 and e0b == 10)

-- Continuation byte error when n ~= 0
assert(not pcall(utf8.offset, u_str, 1, 5))

-- utf8.charpattern exact bytes
assert(#utf8.charpattern == 14)
assert(utf8.charpattern == "[\0-\x7F\xC2-\xFD][\x80-\xBF]*")

print("ok-utf8")

-- ============================================================
-- 3. math.random / math.randomseed
-- ============================================================

local d1, d2 = math.randomseed()
assert(math.type(d1) == "integer" and math.type(d2) == "integer")
local seq1_a = math.random()
local seq1_b = math.random(1, 1000)
local seq1_c = math.random(0)

-- Same default seed reproduces exact sequence
math.randomseed(d1, d2)
assert(math.random() == seq1_a)
assert(math.random(1, 1000) == seq1_b)
assert(math.random(0) == seq1_c)

-- Custom 1-arg and 2-arg seeds
local r1, r2 = math.randomseed(12345)
assert(r1 == 12345 and r2 == 0)
local a_seq = {}
for i = 1, 10 do a_seq[i] = math.random() end
math.randomseed(12345)
for i = 1, 10 do
    assert(math.random() == a_seq[i])
    assert(a_seq[i] >= 0.0 and a_seq[i] < 1.0)
end

local k1, k2 = math.randomseed(42, 99)
assert(k1 == 42 and k2 == 99)
local b_val = math.random(1, 1000000)
math.randomseed(42, 99)
assert(math.random(1, 1000000) == b_val)

-- Ranges & bounds
for i = 1, 50 do
    local v1 = math.random(10)
    assert(math.type(v1) == "integer" and v1 >= 1 and v1 <= 10)
    local v2 = math.random(-10, 10)
    assert(math.type(v2) == "integer" and v2 >= -10 and v2 <= 10)
end
assert(math.random(7, 7) == 7)
assert(math.random(-5, -5) == -5)
assert(math.type(math.random(0)) == "integer")

-- Error cases
assert(not pcall(math.random, -1))
assert(not pcall(math.random, 10, 5))
assert(not pcall(math.random, 1, 2, 3))
assert(not pcall(math.randomseed, "nope"))

print("ok-math-rng")

-- ============================================================
-- 4. Transcendental math.*
-- ============================================================

-- rad / deg
assert(approx(math.rad(180), math.pi))
assert(approx(math.rad(90), math.pi / 2))
assert(approx(math.deg(math.pi), 180.0))
assert(approx(math.deg(math.rad(-45)), -45.0))

-- sin / cos / tan
assert(math.sin(0) == 0.0 and math.cos(0) == 1.0 and math.tan(0) == 0.0)
assert(approx(math.sin(math.pi / 6), 0.5))
assert(approx(math.cos(math.pi / 3), 0.5))
assert(approx(math.sin(math.pi / 2), 1.0))
assert(approx(math.cos(math.pi / 2), 0.0))
assert(approx(math.sin(math.pi), 0.0))
assert(approx(math.cos(math.pi), -1.0))
assert(approx(math.tan(math.pi / 4), 1.0))
assert(approx(math.tan(-math.pi / 4), -1.0))
-- Pythagorean identity across angles
for _, ang in ipairs({ -10.5, -3.0, -0.7, 0.3, 1.2, 5.5, 25.0 }) do
    local s, c = math.sin(ang), math.cos(ang)
    assert(approx(s * s + c * c, 1.0, 1e-13))
end
local snan = math.sin(math.huge)
assert(snan ~= snan)

-- asin / acos / atan
assert(approx(math.asin(0), 0.0))
assert(approx(math.asin(0.5), math.pi / 6))
assert(approx(math.asin(-1), -math.pi / 2))
assert(approx(math.acos(1), 0.0))
assert(approx(math.acos(0.5), math.pi / 3))
assert(approx(math.acos(0), math.pi / 2))
assert(approx(math.acos(-1), math.pi))
assert(math.asin(2) ~= math.asin(2))
assert(math.acos(-2) ~= math.acos(-2))

assert(approx(math.atan(0), 0.0))
assert(approx(math.atan(1), math.pi / 4))
assert(approx(math.atan(-1), -math.pi / 4))
assert(approx(math.atan(math.huge), math.pi / 2))
assert(approx(math.atan(-math.huge), -math.pi / 2))
assert(approx(math.atan(math.tan(0.6)), 0.6))
assert(approx(math.atan(math.tan(1.3)), 1.3))

-- 2-arg atan quadrants & signed zeros
assert(approx(math.atan(1, 1), math.pi / 4))
assert(approx(math.atan(1, -1), 3 * math.pi / 4))
assert(approx(math.atan(-1, -1), -3 * math.pi / 4))
assert(approx(math.atan(-1, 1), -math.pi / 4))
assert(approx(math.atan(1, 0), math.pi / 2))
assert(approx(math.atan(-1, 0), -math.pi / 2))
assert(approx(math.atan(0.0, -1), math.pi))
assert(approx(math.atan(-0.0, -1), -math.pi))
assert(approx(math.atan(math.huge, math.huge), math.pi / 4))
assert(approx(math.atan(-math.huge, -math.huge), -3 * math.pi / 4))

-- exp & log
assert(math.exp(0) == 1.0)
assert(approx(math.exp(1), 2.718281828459045))
assert(approx(math.exp(-1), 1.0 / 2.718281828459045))
assert(approx(math.exp(10), 22026.465794806718, 1e-9))
assert(math.exp(800) == math.huge)
assert(math.exp(-800) == 0.0)
assert(math.exp(-730) > 0.0) -- subnormal range

assert(math.log(1) == 0.0)
assert(approx(math.log(math.exp(3.5)), 3.5))
assert(approx(math.log(2), 0.6931471805599453))
assert(approx(math.log(1000, 10), 3.0))
assert(approx(math.log(1024, 2), 10.0))
assert(approx(math.log(math.exp(-730)), -730.0, 1e-6)) -- subnormal log (22-bit subnormal mantissa)
assert(math.log(0) == -math.huge)
assert(math.log(-1) ~= math.log(-1))
assert(math.log(math.huge) == math.huge)

-- modf
local mi1, mf1 = math.modf(42)
assert(mi1 == 42 and math.type(mi1) == "integer" and mf1 == 0.0)
local mi2, mf2 = math.modf(3.75)
assert(mi2 == 3 and math.type(mi2) == "integer" and mf2 == 0.75)
local mi3, mf3 = math.modf(-3.75)
assert(mi3 == -3 and math.type(mi3) == "integer" and mf3 == -0.75)
local mi4, mf4 = math.modf(-3.0)
assert(mi4 == -3 and is_neg_zero(mf4))
local mi5, mf5 = math.modf(math.huge)
assert(mi5 == math.huge and is_pos_zero(mf5))
local mi6, mf6 = math.modf(-math.huge)
assert(mi6 == -math.huge and is_neg_zero(mf6))
local mi7, mf7 = math.modf(0/0)
assert(mi7 ~= mi7 and mf7 ~= mf7)

print("ok-math-trig")
