local F = require('tests.fixtures')
local T = require('tests.support')
local evaluator = require('autobattle.evaluator')
local candidates = require('autobattle.candidates')
local test, equal = T.test, T.equal

local SPADES = {'Spades', 'Spades', 'Spades', 'Spades', 'Spades'}

local mixed_suits = {
    {'High Card', {14, 11, 8, 5, 2}},
    {'Pair', {13, 13, 8, 5, 2}},
    {'Two Pair', {13, 13, 8, 8, 2}},
    {'Three of a Kind', {13, 13, 13, 5, 2}},
    {'Straight', {14, 2, 3, 4, 5}},
    {'Full House', {13, 13, 13, 5, 5}},
    {'Four of a Kind', {13, 13, 13, 13, 2}},
    {'Five of a Kind', {13, 13, 13, 13, 13}},
}
for _, case in ipairs(mixed_suits) do
    test('classify ' .. case[1], function()
        equal(evaluator.classify(F.hand(case[2]), {}), case[1])
    end)
end

local single_suit = {
    {'Flush', {14, 11, 8, 5, 2}},
    {'Straight Flush', {10, 11, 12, 13, 14}},
    {'Flush House', {9, 9, 9, 3, 3}},
    {'Flush Five', {9, 9, 9, 9, 9}},
}
for _, case in ipairs(single_suit) do
    test('classify ' .. case[1], function()
        equal(evaluator.classify(F.hand(case[2], SPADES), {}), case[1])
    end)
end

test('Ace does not wrap around a straight', function()
    equal(evaluator.classify(F.hand({12, 13, 14, 2, 3}), {}), 'High Card')
end)

test('Four Fingers', function()
    equal(evaluator.classify(F.hand({2, 3, 4, 5}), {four_fingers = true}), 'Straight')
    equal(evaluator.classify(F.hand({2, 3, 4, 5}), {}), 'High Card')
end)

test('Shortcut', function()
    equal(evaluator.classify(F.hand({2, 4, 6, 8, 10}), {shortcut = true}), 'Straight')
end)

test('Shortcut cannot skip twice', function()
    equal(evaluator.classify(F.hand({2, 3, 6, 7, 8}), {shortcut = true}), 'High Card')
end)

test('Smeared Joker', function()
    local suits = {'Hearts', 'Diamonds', 'Hearts', 'Diamonds', 'Hearts'}
    equal(evaluator.classify(F.hand({2, 4, 7, 10, 14}, suits), {smeared = true}), 'Flush')
    equal(evaluator.classify(F.hand({2, 4, 7, 10, 14}, suits), {}), 'High Card')
end)

test('Wild and debuffed Wild', function()
    local cards = F.hand({2, 4, 7, 10, 14}, {'Spades', 'Spades', 'Spades', 'Spades', 'Hearts'})
    cards[5].wild = true
    equal(evaluator.classify(cards, {}), 'Flush')
    cards[5].debuffed = true
    equal(evaluator.classify(cards, {}), 'High Card')
end)

test('Stone does not make a pair or flush', function()
    local cards = F.hand({7, 7, 3, 4, 11}, SPADES)
    cards[1].stone = true
    cards[1].chip_value = 50
    cards[1].nominal = -1
    local result = evaluator.evaluate(cards, F.snapshot(cards))
    equal(result.hand_name, 'High Card')
    equal(result.score, 65)
end)

test('Pair score', function()
    local cards = F.hand({13, 13, 2})
    equal(evaluator.evaluate(cards, F.snapshot(cards)).score, 60)
end)

test('Splash', function()
    local cards = F.hand({13, 13, 2})
    local snapshot = F.snapshot(cards)
    snapshot.rules.splash = true
    equal(evaluator.evaluate(cards, snapshot).score, 64)
end)

test('Debuffed card gives no chips', function()
    local cards = F.hand({13, 13})
    cards[1].debuffed = true
    equal(evaluator.evaluate(cards, F.snapshot(cards)).score, 40)
end)

test('Flint halves base before adding card chips', function()
    local cards = F.hand({13, 13})
    local snapshot = F.snapshot(cards)
    snapshot.blind_rules.flint = true
    equal(evaluator.evaluate(cards, snapshot).score, 25)
end)

test('Hand without a level is not evaluated', function()
    local cards = F.hand({13, 13})
    local snapshot = F.snapshot(cards)
    snapshot.hand_levels.Pair = nil
    equal(evaluator.evaluate(cards, snapshot), nil)
end)

test('Pair prohibition includes three, four and five of a kind', function()
    for count = 3, 5 do
        local ranks = {}
        for i = 1, count do ranks[i] = 9 end
        local cards = F.hand(ranks)
        local snapshot = F.snapshot(cards)
        snapshot.blind_rules.forbidden = 'Pair'
        equal(evaluator.evaluate(cards, snapshot), nil)
    end
end)

test('Full house includes two pair for blind restrictions', function()
    local cards = F.hand({9, 9, 9, 5, 5})
    local snapshot = F.snapshot(cards)
    snapshot.blind_rules.forbidden = 'Two Pair'
    equal(evaluator.evaluate(cards, snapshot), nil)
end)

test('Blind card count limits', function()
    local cards = F.hand({13, 13, 2})
    local snapshot = F.snapshot(cards)
    snapshot.blind_rules.max_cards = 2
    equal(evaluator.evaluate(cards, snapshot), nil)
    snapshot.blind_rules = {min_cards = 4}
    equal(evaluator.evaluate(cards, snapshot), nil)
end)

test('218 candidates for eight cards', function()
    local count = 0
    candidates.each(F.flush_draw().hand, 5, function() count = count + 1 end)
    equal(count, 218)
end)

test('Forced card is in every candidate', function()
    local hand = F.flush_draw().hand
    hand[4].forced = true
    local count = 0
    candidates.each(hand, 5, function(cards)
        count = count + 1
        local present = false
        for _, card in ipairs(cards) do
            if card.id == hand[4].id then present = true end
        end
        assert(present, 'Candidate without the forced card')
    end)
    equal(count, 99)
end)
