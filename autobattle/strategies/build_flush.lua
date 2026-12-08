local evaluator = require('autobattle.evaluator')
local fallback = require('autobattle.strategies.best_hand')
local M = {id = 'build_flush', name = 'Build flush'}

function M.choose(snapshot, best, has_flush)
    if has_flush or (best and best.score >= snapshot.score_remaining)
        or snapshot.discards_left <= 0 or snapshot.deck_count <= 0 then
        return fallback.choose(snapshot, best)
    end
    local target, count, value = nil, 0, -1
    for _, suit in ipairs(evaluator.suits) do
        local total, chips = 0, 0
        for _, card in ipairs(snapshot.hand) do
            if evaluator.matches_suit(card, suit, snapshot.rules) then
                total, chips = total + 1, chips + card.chip_value
            end
        end
        if total > count or (total == count and chips > value) then
            target, count, value = suit, total, chips
        end
    end
    if count < 3 then return fallback.choose(snapshot, best) end
    local unwanted, forced = {}, {}
    for _, card in ipairs(snapshot.hand) do
        local keep = evaluator.matches_suit(card, target, snapshot.rules)
        if card.forced and keep then return fallback.choose(snapshot, best) end
        if not keep then
            if card.forced then forced[#forced + 1] = card else unwanted[#unwanted + 1] = card end
        end
    end
    if #forced > snapshot.discard_limit then return fallback.choose(snapshot, best) end
    table.sort(unwanted, function(a, b)
        if a.chip_value ~= b.chip_value then return a.chip_value < b.chip_value end
        return a.id < b.id
    end)
    local ids = {}
    for _, card in ipairs(forced) do ids[#ids + 1] = card.id end
    for _, card in ipairs(unwanted) do
        if #ids >= snapshot.discard_limit then break end
        ids[#ids + 1] = card.id
    end
    if #ids == 0 then return fallback.choose(snapshot, best) end
    return {kind = 'discard', card_ids = ids, reason = 'Keep ' .. count .. ' ' .. target .. ', seek a flush'}
end

return M
