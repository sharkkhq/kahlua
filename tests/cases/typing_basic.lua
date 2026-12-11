-- expect: 42
-- expect: 15
-- expect: hello
-- expect: number
-- expect: true

type Num = integer | float
type MaybeStr = string?

local a: integer = 6
local b: integer = 7
local n: Num = a * b
print(n)

local function sum_to(limit: integer): integer
    local acc: integer = 0
    for i: integer = 1, limit do
        acc = acc + i
    end
    return acc
end
print(sum_to(5))

local s: MaybeStr = nil
s = "hello"
print(s)

-- Contextual `type` builtin must remain 100% Lua 5.5 compatible!
print(type(n))

global ok_flag: boolean = (a < b)
print(ok_flag)
