-- expect: 20
-- expect: 210
-- expect: 15
-- expect: ok-lt-cond

-- 20 nested functions (> old MAX_FUNCS = 16)
local function f1()
 local function f2()
  local function f3()
   local function f4()
    local function f5()
     local function f6()
      local function f7()
       local function f8()
        local function f9()
         local function f10()
          local function f11()
           local function f12()
            local function f13()
             local function f14()
              local function f15()
               local function f16()
                local function f17()
                 local function f18()
                  local function f19()
                   local function f20()
                    return 20
                   end return f20()
                  end return f19()
                 end return f18()
                end return f17()
               end return f16()
              end return f15()
             end return f14()
            end return f13()
           end return f12()
          end return f11()
         end return f10()
        end return f9()
       end return f8()
      end return f7()
     end return f6()
    end return f5()
   end return f4()
  end return f3()
 end return f2()
end
print(f1())

-- 20 locals in a single local statement + 20-way multi-assign (> old 16 cap)
local a1,a2,a3,a4,a5,a6,a7,a8,a9,a10,a11,a12,a13,a14,a15,a16,a17,a18,a19,a20 =
      1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20
a1,a2,a3,a4,a5,a6,a7,a8,a9,a10,a11,a12,a13,a14,a15,a16,a17,a18,a19,a20 =
      a20,a19,a18,a17,a16,a15,a14,a13,a12,a11,a10,a9,a8,a7,a6,a5,a4,a3,a2,a1
print(a1+a2+a3+a4+a5+a6+a7+a8+a9+a10+a11+a12+a13+a14+a15+a16+a17+a18+a19+a20)

-- Numeric for scoping: outer `i` must be visible in limit expression!
local i = 5
local sum = 0
for i = 1, i do
    sum = sum + i
end
print(sum)

-- Regression: `if local_var < non_imm8` lookahead without corrupting token state
local function check_lt(a, b, f)
    if a < b then return 1
    elseif a < -512 then return 2
    elseif f < 0.5 then return 3
    elseif a < 100000 then return 4
    end
    return 0
end
assert(check_lt(1, 5, 1.0) == 1)
assert(check_lt(-600, -700, 1.0) == 2)
assert(check_lt(10, 5, 0.25) == 3)
assert(check_lt(10, 5, 1.0) == 4)
print("ok-lt-cond")
