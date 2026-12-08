local M = {id = 'best_hand', name = 'Best hand'}

function M.choose(snapshot, best)
    if not best then return {kind = 'pause', reason = 'No supported scoring hand'} end
    local ids = {}
    for _, card in ipairs(best.cards) do ids[#ids + 1] = card.id end
    return {kind = 'play', card_ids = ids, estimated_score = best.score,
        hand_name = best.hand_name, reason = best.hand_name .. ': best base estimate'}
end

return M
