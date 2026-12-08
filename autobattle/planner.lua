local candidates = require('autobattle.candidates')
local evaluator = require('autobattle.evaluator')
local strategies = require('autobattle.strategies.init')
local M = {}

local function better(candidate, best)
    if not best then return true end
    if candidate.score ~= best.score then return candidate.score > best.score end
    if #candidate.cards ~= #best.cards then return #candidate.cards < #best.cards end
    local a, b = {}, {}
    for _, card in ipairs(candidate.cards) do a[#a + 1] = card.id end
    for _, card in ipairs(best.cards) do b[#b + 1] = card.id end
    table.sort(a); table.sort(b)
    for i = 1, #a do if a[i] ~= b[i] then return a[i] < b[i] end end
    return false
end

function M.create(snapshot, strategy_id)
    assert(strategies.by_id[strategy_id], 'Unknown strategy')
    return coroutine.create(function()
        for _, card in ipairs(snapshot.hand) do
            if not card.visible then return {kind = 'pause', reason = 'Face-down cards: play manually'} end
        end
        local best, has_flush = nil, false
        candidates.each(snapshot.hand, snapshot.play_limit, function(cards)
            local result = evaluator.evaluate(cards, snapshot)
            if result then
                if better(result, best) then best = result end
                if result.hand_name:find('Flush') then has_flush = true end
            end
            coroutine.yield()
        end)
        local decision = strategies.by_id[strategy_id].choose(snapshot, best, has_flush)
        decision.based_on_revision = snapshot.revision
        decision.strategy_id = strategy_id
        return decision
    end)
end

function M.step(job, clock, budget, max_steps)
    local start = clock()
    for _ = 1, max_steps or 128 do
        local ok, value = coroutine.resume(job)
        if not ok then error(value) end
        if coroutine.status(job) == 'dead' then return value, true end
        if clock() - start >= (budget or 0.002) then return nil, false end
    end
    return nil, false
end

return M
