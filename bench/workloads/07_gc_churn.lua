local acc = 0
for i = 1, 15000 do
    local t = { a = i, b = i + 1, c = i + 2 }
    local f = function(k)
        return t.a + t.b + k
    end
    acc = acc + f(t.c)
end
print(acc)
