-- expect-err: COMP
-- expect-err-msg: line 5: type mismatch

local function is_ok(x: integer): boolean
    return "nope"
end
print(is_ok(1))
