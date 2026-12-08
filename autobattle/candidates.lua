local M = {}

function M.each(cards, limit, visit)
    local selected = {}
    local function walk(first)
        if #selected > 0 then
            local legal = true
            for _, card in ipairs(cards) do
                if card.forced then
                    local present = false
                    for _, chosen in ipairs(selected) do
                        if chosen.id == card.id then present = true; break end
                    end
                    if not present then legal = false; break end
                end
            end
            if legal then
                local candidate = {}
                for i, card in ipairs(selected) do candidate[i] = card end
                visit(candidate)
            end
        end
        if #selected >= limit then return end
        for i = first, #cards do
            selected[#selected + 1] = cards[i]
            walk(i + 1)
            selected[#selected] = nil
        end
    end
    walk(1)
end

return M
