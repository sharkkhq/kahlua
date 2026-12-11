-- expect-err: COMP
-- expect-err-msg: line 4: type mismatch

local x: integer = "not an int"
print(x)
