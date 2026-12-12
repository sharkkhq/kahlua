-- expect-exit: 0
-- expect-stdout:
-- ok-pow-ieee754

local function approx(a, b, eps)
    eps = eps or 1e-12
    return math.abs(a - b) <= eps
end

local function is_nan(x)
    return x ~= x
end

local function is_pos_zero(x)
    return x == 0 and (1 / x) == math.huge
end

local function is_neg_zero(x)
    return x == 0 and (1 / x) == -math.huge
end

-- Issue #15 reproducer
assert(2 ^ -1 == 0.5)
assert(4 ^ 0.5 == 2.0)
assert(2 ^ 65 > 1e19)
assert(2 ^ 65 == 36893488147419103232.0)

-- Negative integer exponents
assert(approx(10 ^ -3, 1e-3, 1e-15))
assert((-2) ^ -3 == -0.125)
assert((-2) ^ -2 == 0.25)
assert(2 ^ -10 == 1 / 1024)
assert(2 ^ -1 == 0.5)
assert((-1) ^ -3 == -1.0)
assert((-1) ^ -2 == 1.0)

-- Positive integer exponents (small & moderate)
assert(2 ^ 0 == 1.0)
assert(2 ^ 1 == 2.0)
assert(2 ^ 10 == 1024.0)
assert(2 ^ 53 == 9007199254740992.0)
assert(10 ^ 20 == 1e20)
assert((-2) ^ 3 == -8.0)
assert((-2) ^ 4 == 16.0)
assert((-3) ^ 5 == -243.0)
assert((-1) ^ 1023 == -1.0)
assert((-1) ^ 1024 == 1.0)
assert((-1) ^ 1025 == -1.0)

-- Fractional exponents
assert(9 ^ 0.5 == 3.0)
assert(approx(27 ^ (1 / 3), 3.0, 1e-12))
assert(approx(8 ^ (2 / 3), 4.0, 1e-12))
assert(approx(2 ^ 1.5, 2.8284271247461903, 1e-12))
assert(approx(16 ^ -0.25, 0.5, 1e-12))
assert(approx(100 ^ -0.5, 0.1, 1e-12))

-- Large, overflow, and underflow exponents
assert(2 ^ 100 == (2 ^ 50) * (2 ^ 50))
assert(string.unpack("<I8", string.pack("<d", 2 ^ 100)) == 0x4630000000000000)
assert(2 ^ 1023 > 8e307 and 2 ^ 1023 < math.huge)
assert(2 ^ 1024 == math.huge)
assert((-2) ^ 1024 == math.huge)
assert((-2) ^ 1025 == -math.huge)
assert(2 ^ -1024 > 0.0)
assert(is_pos_zero(2 ^ -1075))
assert(is_neg_zero((-2) ^ -1075))
assert(is_pos_zero(2 ^ math.mininteger))
assert(1 ^ math.mininteger == 1.0)
assert((-1) ^ math.mininteger == 1.0)
assert((-1) ^ math.maxinteger == 1.0)
assert((-1) ^ (2^52 + 1) == -1.0)
assert((-1) ^ (2^53) == 1.0)

-- IEEE-754 Rule 1: b == +-0.0 -> 1.0
local nan = 0 / 0
assert(0 ^ 0 == 1.0)
assert((-0.0) ^ 0 == 1.0)
assert(0 ^ (-0.0) == 1.0)
assert(nan ^ 0 == 1.0)
assert(nan ^ (-0.0) == 1.0)
assert(math.huge ^ 0 == 1.0)
assert((-math.huge) ^ 0 == 1.0)

-- IEEE-754 Rule 2: a == +1.0 -> 1.0
assert(1 ^ nan == 1.0)
assert(1 ^ math.huge == 1.0)
assert(1 ^ (-math.huge) == 1.0)
assert(1 ^ -1 == 1.0)

-- IEEE-754 Rule 3: NaN propagation
assert(is_nan(nan ^ 1))
assert(is_nan(nan ^ 2))
assert(is_nan(2 ^ nan))
assert(is_nan((-1) ^ nan))
assert(is_nan(0 ^ nan))
assert(is_nan(math.huge ^ nan))

-- IEEE-754 Rule 4: b == +-inf
assert((-1) ^ math.huge == 1.0)
assert((-1) ^ (-math.huge) == 1.0)
assert(2 ^ math.huge == math.huge)
assert((-2) ^ math.huge == math.huge)
assert(is_pos_zero(2 ^ (-math.huge)))
assert(is_pos_zero((-2) ^ (-math.huge)))
assert(is_pos_zero(0.5 ^ math.huge))
assert(is_pos_zero((-0.5) ^ math.huge))
assert(0.5 ^ (-math.huge) == math.huge)
assert((-0.5) ^ (-math.huge) == math.huge)

-- IEEE-754 Rule 5: a == +-0.0
assert(is_pos_zero(0 ^ 5))
assert(is_pos_zero(0 ^ 2))
assert(is_pos_zero(0 ^ 0.5))
assert(is_neg_zero((-0.0) ^ 3))
assert(is_pos_zero((-0.0) ^ 2))
assert(is_pos_zero((-0.0) ^ 0.5))
assert(0 ^ -1 == math.huge)
assert(0 ^ -2 == math.huge)
assert(0 ^ -0.5 == math.huge)
assert((-0.0) ^ -3 == -math.huge)
assert((-0.0) ^ -2 == math.huge)
assert((-0.0) ^ -0.5 == math.huge)

-- IEEE-754 Rule 6: a == +-inf
assert(math.huge ^ 2 == math.huge)
assert(math.huge ^ 3 == math.huge)
assert(math.huge ^ 0.5 == math.huge)
assert(is_pos_zero(math.huge ^ -2))
assert(is_pos_zero(math.huge ^ -3))
assert((-math.huge) ^ 3 == -math.huge)
assert((-math.huge) ^ 2 == math.huge)
assert((-math.huge) ^ 0.5 == math.huge)
assert(is_neg_zero((-math.huge) ^ -3))
assert(is_pos_zero((-math.huge) ^ -2))
assert(is_pos_zero((-math.huge) ^ -0.5))

-- IEEE-754 Rule 7: a < 0 and non-integer b -> NaN
assert(is_nan((-2) ^ 0.5))
assert(is_nan((-2) ^ -0.5))
assert(is_nan((-2) ^ 1.5))
assert(is_nan((-1) ^ 0.5))

-- Dynamic (non-constant-folded) expressions to ensure VM OP_POW executes
local function pow_dyn(x, y)
    return x ^ y
end
assert(pow_dyn(2, -1) == 0.5)
assert(pow_dyn(4, 0.5) == 2.0)
assert(pow_dyn(2, 65) == 36893488147419103232.0)
assert(is_nan(pow_dyn(-2, 0.5)))
assert(pow_dyn(-0.0, -3) == -math.huge)

print("ok-pow-ieee754")
