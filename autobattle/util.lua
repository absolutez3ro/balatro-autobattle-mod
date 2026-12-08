local M = {}

function M.copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = M.copy(item) end
    return result
end

function M.encode(value)
    if type(value) ~= 'table' then return type(value) .. ':' .. tostring(value) end
    local keys, parts = {}, {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do
        local item = M.encode(value[key])
        parts[#parts + 1] = #tostring(key) .. ':' .. tostring(key) .. #item .. ':' .. item
    end
    return '{' .. table.concat(parts, '|') .. '}'
end

function M.ids(cards)
    local result = {}
    for _, card in ipairs(cards) do result[#result + 1] = card.id end
    return result
end

function M.contains(cards, id)
    for _, card in ipairs(cards) do if card.id == id then return true end end
    return false
end

function M.same_ids(a, b)
    if #a ~= #b then return false end
    local found = {}
    for _, id in ipairs(a) do
        if found[id] then return false end
        found[id] = true
    end
    for _, id in ipairs(b) do
        if not found[id] then return false end
        found[id] = nil
    end
    return true
end

return M
