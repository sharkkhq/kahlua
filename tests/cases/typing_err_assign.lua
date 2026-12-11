-- expect-err: COMP
-- expect-err-msg: line 5: type mismatch

local s: string = "hello"
s = 123
print(s)
