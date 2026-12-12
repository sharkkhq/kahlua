local function sum_tail(n, acc)
    if n == 0 then
        return acc
    end
    return sum_tail(n - 1, acc + n)
end
print(sum_tail(50000, 0))
