-- xfail: issue #1 (32-branch if/elseif silent drop)
-- expect: 35

local function pick(x)
    local r = 0
    if x == 1 then r = 1
    elseif x == 2 then r = 2
    elseif x == 3 then r = 3
    elseif x == 4 then r = 4
    elseif x == 5 then r = 5
    elseif x == 6 then r = 6
    elseif x == 7 then r = 7
    elseif x == 8 then r = 8
    elseif x == 9 then r = 9
    elseif x == 10 then r = 10
    elseif x == 11 then r = 11
    elseif x == 12 then r = 12
    elseif x == 13 then r = 13
    elseif x == 14 then r = 14
    elseif x == 15 then r = 15
    elseif x == 16 then r = 16
    elseif x == 17 then r = 17
    elseif x == 18 then r = 18
    elseif x == 19 then r = 19
    elseif x == 20 then r = 20
    elseif x == 21 then r = 21
    elseif x == 22 then r = 22
    elseif x == 23 then r = 23
    elseif x == 24 then r = 24
    elseif x == 25 then r = 25
    elseif x == 26 then r = 26
    elseif x == 27 then r = 27
    elseif x == 28 then r = 28
    elseif x == 29 then r = 29
    elseif x == 30 then r = 30
    elseif x == 31 then r = 31
    elseif x == 32 then r = 32
    elseif x == 33 then r = 33
    elseif x == 34 then r = 34
    elseif x == 35 then r = 35
    elseif x == 36 then r = 36
    else r = 99
    end
    return r
end

print(pick(35))
