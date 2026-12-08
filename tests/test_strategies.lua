local F = require('tests.fixtures')
local T = require('tests.support')
local planner = require('autobattle.planner')
local util = require('autobattle.util')
local test, equal, plan = T.test, T.equal, T.plan

local function has_id(ids, id)
    for _, value in ipairs(ids) do
        if value == id then return true end
    end
    return false
end

local function suit_of(snapshot, id)
    for _, card in ipairs(snapshot.hand) do
        if card.id == id then return card.suit end
    end
end

test('Current hand levels', function()
    local snapshot = F.snapshot(F.hand({13, 13}))
    snapshot.hand_levels.Pair = {chips = 100, mult = 5}
    equal(plan(snapshot).estimated_score, 600)
end)

test('Tie prefers fewer cards', function()
    local snapshot = F.snapshot(F.hand({14, 9, 5}))
    local decision = plan(snapshot)
    equal(decision.hand_name, 'High Card')
    equal(#decision.card_ids, 1)
    equal(decision.card_ids[1], snapshot.hand[1].id)
end)

test('Decision carries revision and strategy', function()
    local decision = plan(F.flush_draw(), 'build_flush')
    equal(decision.based_on_revision, 'original')
    equal(decision.strategy_id, 'build_flush')
end)

test('Different strategies on same hand', function()
    local snapshot = F.flush_draw()
    local best, flush = plan(snapshot), plan(snapshot, 'build_flush')
    equal(best.kind, 'play')
    equal(best.hand_name, 'Pair')
    equal(#best.card_ids, 2)
    equal(flush.kind, 'discard')
    equal(#flush.card_ids, 4)
    for _, id in ipairs(flush.card_ids) do
        assert(suit_of(snapshot, id) ~= 'Spades', 'Discarded a card of the target suit')
    end
end)

test('Ready flush is played', function()
    local suits = {'Spades', 'Spades', 'Spades', 'Spades', 'Spades', 'Clubs', 'Diamonds', 'Hearts'}
    local decision = plan(F.snapshot(F.hand({9, 7, 5, 2, 13, 13, 12, 11}, suits)), 'build_flush')
    equal(decision.kind, 'play')
    equal(decision.hand_name, 'Flush')
end)

test('Fewer than three suited cards', function()
    local suits = {'Spades', 'Spades', 'Hearts', 'Hearts', 'Clubs', 'Clubs', 'Diamonds', 'Diamonds'}
    local decision = plan(F.snapshot(F.hand({14, 12, 10, 9, 7, 5, 4, 2}, suits)), 'build_flush')
    equal(decision.kind, 'play')
end)

test('Suit is chosen by count, then by chips', function()
    local suits = {'Spades', 'Spades', 'Spades', 'Hearts', 'Hearts', 'Hearts', 'Clubs', 'Clubs'}
    local snapshot = F.snapshot(F.hand({2, 3, 4, 13, 12, 10, 7, 8}, suits))
    local decision = plan(snapshot, 'build_flush')
    equal(decision.kind, 'discard')
    for _, id in ipairs(decision.card_ids) do
        assert(suit_of(snapshot, id) ~= 'Hearts', 'Discarded a card of the target suit')
    end
end)

test('Lowest unwanted cards are discarded first', function()
    local suits = {'Spades', 'Spades', 'Spades', 'Hearts', 'Clubs', 'Diamonds', 'Hearts', 'Clubs'}
    local snapshot = F.snapshot(F.hand({9, 7, 5, 2, 13, 6, 14, 3}, suits))
    snapshot.discard_limit = 2
    local decision = plan(snapshot, 'build_flush')
    equal(#decision.card_ids, 2)
    equal(decision.card_ids[1], snapshot.hand[4].id)
    equal(decision.card_ids[2], snapshot.hand[8].id)
end)

test('No discards remaining', function()
    local snapshot = F.flush_draw()
    snapshot.discards_left = 0
    equal(plan(snapshot, 'build_flush').kind, 'play')
end)

test('Empty deck', function()
    local snapshot = F.flush_draw()
    snapshot.deck_count = 0
    equal(plan(snapshot, 'build_flush').kind, 'play')
end)

test('Estimated target already reached', function()
    local snapshot = F.flush_draw()
    snapshot.score_remaining = 50
    equal(plan(snapshot, 'build_flush').kind, 'play')
end)

test('Discard limit', function()
    local snapshot = F.flush_draw()
    snapshot.discard_limit = 2
    equal(#plan(snapshot, 'build_flush').card_ids, 2)
end)

test('Face-down card', function()
    local snapshot = F.flush_draw()
    snapshot.hand[1] = {id = snapshot.hand[1].id, visible = false}
    equal(plan(snapshot).kind, 'pause')
    equal(plan(snapshot, 'build_flush').kind, 'pause')
end)

test('Forced card included in play', function()
    local snapshot = F.flush_draw()
    snapshot.hand[4].forced = true
    assert(has_id(plan(snapshot).card_ids, snapshot.hand[4].id), 'Forced card is missing')
end)

test('Forced suited card prevents flush discard', function()
    local snapshot = F.flush_draw()
    snapshot.hand[1].forced = true
    equal(plan(snapshot, 'build_flush').kind, 'play')
end)

test('Forced unsuited card is discarded', function()
    local snapshot = F.flush_draw()
    snapshot.hand[8].forced = true
    snapshot.discard_limit = 1
    local decision = plan(snapshot, 'build_flush')
    equal(decision.kind, 'discard')
    equal(#decision.card_ids, 1)
    equal(decision.card_ids[1], snapshot.hand[8].id)
end)

test('Five-card boss restriction', function()
    local snapshot = F.flush_draw()
    snapshot.blind_rules.min_cards = 5
    equal(#plan(snapshot).card_ids, 5)
end)

test('Mouth restriction', function()
    local snapshot = F.flush_draw()
    snapshot.blind_rules.only_hand = 'High Card'
    equal(plan(snapshot).hand_name, 'High Card')
end)

test('Eye restriction', function()
    local snapshot = F.flush_draw()
    snapshot.blind_rules.used_hands = {Pair = true}
    equal(plan(snapshot).hand_name, 'High Card')
end)

test('No legal candidate', function()
    local snapshot = F.flush_draw()
    snapshot.blind_rules.min_cards = 6
    equal(plan(snapshot).kind, 'pause')
end)

test('Pure and deterministic search', function()
    local snapshot = F.flush_draw()
    local before = util.encode(snapshot)
    local random = math.random
    math.random = function() error('Unexpected RNG call') end
    local ok, err = pcall(function()
        equal(util.encode(plan(snapshot)), util.encode(plan(snapshot)))
        equal(util.encode(plan(snapshot, 'build_flush')), util.encode(plan(snapshot, 'build_flush')))
        equal(util.encode(snapshot), before)
    end)
    math.random = random
    assert(ok, err)
end)

test('Result does not depend on slice size', function()
    local snapshot = F.flush_draw()
    local function run(max_steps)
        local job = planner.create(snapshot, 'best_hand')
        for _ = 1, 2000 do
            local decision, done = planner.step(job, function() return 0 end, 1, max_steps)
            if done then return util.encode(decision) end
        end
    end
    equal(run(1), run(500))
end)

test('Search can be cancelled between slices', function()
    local job = planner.create(F.flush_draw(), 'best_hand')
    local _, done = planner.step(job, function() return 0 end, 1, 1)
    equal(done, false)
    equal(coroutine.status(job), 'suspended')
end)

test('Search stops when the time budget is spent', function()
    local now = 0
    local job = planner.create(F.flush_draw(), 'best_hand')
    local _, done = planner.step(job, function() now = now + 0.001; return now end, 0.002, 128)
    equal(done, false)
end)
