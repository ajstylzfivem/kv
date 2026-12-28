KV = {}
KV.Shared = {}
KV.Functions = {}
KV.Config = Config

math.randomseed(GetGameTimer())

local Letters, Numbers = {}, {}
for i = 65, 90 do Letters[#Letters + 1] = string.char(i) end
for i = 97, 122 do Letters[#Letters + 1] = string.char(i) end
for i = 48, 57 do Numbers[#Numbers + 1] = string.char(i) end

function KV.Shared.RandomStr(length)
    local out = {}
    for i = 1, length do out[i] = Letters[math.random(1, #Letters)] end
    return table.concat(out)
end

function KV.Shared.RandomInt(length)
    local out = {}
    for i = 1, length do out[i] = Numbers[math.random(1, #Numbers)] end
    return table.concat(out)
end

function KV.Shared.Round(value, decimals)
    local p = 10 ^ (decimals or 0)
    return math.floor(value * p + 0.5) / p
end

function KV.Shared.Trim(value)
    return value and value:match('^%s*(.-)%s*$') or nil
end

function KV.Shared.SplitStr(str, delimiter)
    local result = {}
    local from = 1
    local delim_from, delim_to = string.find(str, delimiter, from, true)
    while delim_from do
        result[#result + 1] = string.sub(str, from, delim_from - 1)
        from = delim_to + 1
        delim_from, delim_to = string.find(str, delimiter, from, true)
    end
    result[#result + 1] = string.sub(str, from)
    return result
end

function KV.Shared.CommaValue(amount)
    local formatted = tostring(math.floor(tonumber(amount) or 0))
    local k
    while true do
        formatted, k = formatted:gsub('^(-?%d+)(%d%d%d)', '%1,%2')
        if k == 0 then break end
    end
    return formatted
end

exports('GetCoreObject', function() return KV end)
