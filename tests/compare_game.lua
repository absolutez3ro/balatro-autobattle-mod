package.path = './?.lua;./?/init.lua;' .. package.path
local evaluator = require('autobattle.evaluator')
local util = require('autobattle.util')
local root = assert(os.getenv('BALATRO_SOURCE'), 'Set BALATRO_SOURCE to the unpacked game folder')
Moveable = {extend = function() return {} end}
dofile(root .. '/card.lua')
dofile(root .. '/functions/misc_functions.lua')
local active_rules = {}
local flags = {['Four Fingers'] = 'four_fingers', Shortcut = 'shortcut', ['Smeared Joker'] = 'smeared'}
find_joker = function(name) return active_rules[flags[name]] and {true} or {} end
local seed = 173
local function random(limit)
    seed = (seed * 16807) % 2147483647
    return seed % limit + 1
end
local checked = 0
for mask = 0, 7 do
    active_rules = {four_fingers = mask % 2 == 1, shortcut = math.floor(mask / 2) % 2 == 1,
        smeared = math.floor(mask / 4) % 2 == 1}
    for iteration = 1, 2000 do
        local live, normalized = {}, {}
        for id = 1, random(5) do
            local rank, suit = random(13) + 1, random(4)
            local stone, wild, debuff = random(25) == 1, random(10) == 1, random(8) == 1
            local card = setmetatable({id = id, unique_val = id, debuff = debuff,
                ability = {effect = stone and 'Stone Card' or 'Base', name = wild and 'Wild Card' or 'Base'},
                base = {id = rank, nominal = rank == 14 and 11 or math.min(rank, 10),
                    suit = evaluator.suits[suit], suit_nominal = suit * 0.1, face_nominal = rank > 10 and rank * 0.01 or 0}},
                {__index = Card})
            live[#live + 1] = card
            normalized[#normalized + 1] = {id = id, rank = rank, suit = card.base.suit,
                stone = stone, wild = wild, debuffed = debuff, nominal = card:get_nominal()}
        end
        local native = evaluate_poker_hand(live)
        local name, scoring, kinds = evaluator.classify(normalized, active_rules)
        local native_name
        for _, category in ipairs(evaluator.order) do
            local present = next(native[category]) ~= nil
            assert(present == (kinds[category] ~= nil), category .. ' differs: ' .. util.encode(normalized))
            if present and not native_name then native_name = category end
        end
        assert(name == native_name, 'Hand category differs')
        assert(util.same_ids(util.ids(scoring), util.ids(native[name][1])), 'Scoring cards differ: ' .. name)
        checked = checked + 1
    end
end
print('Native game comparison: ' .. checked .. ' hands passed')
