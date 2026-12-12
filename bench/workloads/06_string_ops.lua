local parts = {}
for i = 1, 4000 do
    parts[i] = string.format("k%04d", i)
end
local joined = table.concat(parts, ",")
local rev = string.reverse(string.sub(joined, 1, 64))
print(#joined, rev)
