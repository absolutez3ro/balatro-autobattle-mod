local F = require('tests.fixtures')
local T = require('tests.support')
local Adapter = require('autobattle.adapter')
local util = require('autobattle.util')
local test, equal, plan = T.test, T.equal, T.plan

local function live()
    local game = F.game(F.flush_draw())
    local adapter = Adapter.new(function() return game end)
    return game, adapter
end

local function live_plan()
    local game, adapter = live()
    return game, adapter, plan(adapter:snapshot())
end

local function highlighted(game)
    local ids = {}
    for _, card in ipairs(game.hand.highlighted) do ids[#ids + 1] = card.sort_id end
    return ids
end

test('Adapter calls real button callback once', function()
    local game, adapter, decision = live_plan()
    equal(adapter:execute(decision), 'accepted')
    equal(game.commands, 1)
    equal(adapter.issuing, false)
    assert(util.same_ids(highlighted(game), decision.card_ids), 'Selection differs from the plan')
end)

test('Adapter sends a discard through the discard button', function()
    local game, adapter = live()
    local decision = plan(adapter:snapshot(), 'build_flush')
    equal(decision.kind, 'discard')
    equal(adapter:execute(decision), 'accepted')
    equal(game.commands, 1)
end)

test('Adapter rejects stale snapshot', function()
    local game, adapter, decision = live_plan()
    game.GAME.chips = 1
    equal(adapter:execute(decision), 'stale')
    equal(game.commands, 0)
end)

test('Adapter resolves IDs after hand array reorder', function()
    local game, adapter, decision = live_plan()
    game.hand.cards[1], game.hand.cards[2] = game.hand.cards[2], game.hand.cards[1]
    equal(adapter:execute(decision), 'accepted')
    assert(util.same_ids(highlighted(game), decision.card_ids), 'Selection differs from the plan')
end)

test('Adapter rejects missing and duplicate IDs', function()
    local game, adapter, decision = live_plan()
    decision.card_ids = {999}
    equal(adapter:execute(decision), 'rejected')
    local id = game.hand.cards[1].sort_id
    decision.card_ids = {id, id}
    equal(adapter:execute(decision), 'rejected')
    equal(game.commands, 0)
end)

test('Adapter rejects wrong card count and unknown action', function()
    local game, adapter, decision = live_plan()
    decision.card_ids = {}
    for i = 1, 6 do decision.card_ids[i] = game.hand.cards[i].sort_id end
    equal(select(2, adapter:execute(decision)), 'Invalid card count')
    decision.card_ids = {}
    equal(select(2, adapter:execute(decision)), 'Invalid card count')
    decision.kind = 'sell'
    equal(select(2, adapter:execute(decision)), 'Unknown action')
    equal(game.commands, 0)
end)

test('Adapter rejects a discard without discards', function()
    local game, adapter = live()
    game.GAME.current_round.discards_left = 0
    local decision = {kind = 'discard', card_ids = {game.hand.cards[1].sort_id},
        based_on_revision = adapter:snapshot().revision}
    local result, reason = adapter:execute(decision)
    equal(result, 'rejected')
    equal(reason, 'No discards left')
    equal(game.commands, 0)
end)

test('Adapter respects forced selection', function()
    local game, adapter = live()
    local forced = game.hand.cards[1]
    forced.ability.forced_selection = true
    game.hand.highlighted = {forced}
    local decision = plan(adapter:snapshot())
    equal(adapter:execute(decision), 'accepted')
    local found = false
    for _, card in ipairs(game.hand.highlighted) do
        if card == forced then found = true end
    end
    assert(found, 'Forced card left the selection')
end)

test('Adapter rejects a plan without the forced card', function()
    local game, adapter, decision = live_plan()
    game.hand.cards[1].ability.forced_selection = true
    decision.based_on_revision = adapter:snapshot().revision
    equal(adapter:execute(decision), 'rejected')
    equal(game.commands, 0)
end)

test('Adapter rejects forbidden selection', function()
    local game, adapter, decision = live_plan()
    game.hand.add_to_highlighted = function() end
    local result, reason = adapter:execute(decision)
    equal(result, 'rejected')
    equal(reason, 'Game rejected card selection')
    equal(game.commands, 0)
end)

test('Adapter never plays a selection that differs from the plan', function()
    local game, adapter, decision = live_plan()
    local add, accepted = game.hand.add_to_highlighted, 0
    game.hand.add_to_highlighted = function(self, card)
        accepted = accepted + 1
        if accepted == 1 then add(self, card) end
    end
    equal(#decision.card_ids, 2)
    equal(adapter:execute(decision), 'rejected')
    equal(#game.hand.highlighted, 1)
    equal(game.commands, 0)
end)

test('Adapter trusts the button check of the game', function()
    local game, adapter, decision = live_plan()
    game.FUNCS.can_play = function(button) button.config.button = nil end
    local result, reason = adapter:execute(decision)
    equal(result, 'rejected')
    equal(reason, 'Action is blocked')
    equal(game.commands, 0)
end)

test('Adapter blocks pause, locks, drag and played cards', function()
    local game, adapter = live()
    assert(adapter:ready())
    game.SETTINGS.paused = true
    assert(not adapter:ready())
    game.SETTINGS.paused = false
    game.CONTROLLER.locks.test = true
    assert(not adapter:ready())
    game.CONTROLLER.locks.test = nil
    game.CONTROLLER.dragging.target = {}
    assert(not adapter:ready())
    game.CONTROLLER.dragging.target = nil
    game.CONTROLLER.is_cursor_down = true
    assert(not adapter:ready())
    game.CONTROLLER.is_cursor_down = false
    game.GAME.STOP_USE = 1
    assert(not adapter:ready())
    game.GAME.STOP_USE = 0
    game.play.cards[1] = {}
    assert(not adapter:ready())
end)

test('Adapter is not ready outside hand selection', function()
    local game, adapter = live()
    game.STATE = game.STATES.HAND_PLAYED
    assert(not adapter:ready())
    game.STATE = game.STATES.SELECTING_HAND
    game.GAME.current_round.hands_left = 0
    assert(not adapter:ready())
    game.GAME.current_round.hands_left = 4
    game.buttons.states.visible = false
    assert(not adapter:ready())
    game.buttons.states.visible = true
    game.OVERLAY_MENU = {}
    assert(not adapter:ready())
    assert(adapter:suspended())
end)

test('Adapter reports the end of a blind', function()
    local game, adapter = live()
    assert(not adapter:ended())
    for _, name in ipairs({'NEW_ROUND', 'ROUND_EVAL', 'GAME_OVER', 'SHOP', 'BLIND_SELECT'}) do
        game.STATE = game.STATES[name]
        assert(adapter:ended(), name .. ' must end the blind')
    end
    game.STATE = game.STATES.SELECTING_HAND
    local context = adapter:context()
    game.GAME.round = 2
    assert(adapter:context() ~= context, 'Context must follow the round')
    game.STAGE = 2
    equal(adapter:context(), nil)
    assert(adapter:ended())
end)

test('Adapter counts played hands and discards', function()
    local game, adapter = live()
    game.GAME.current_round.hands_played = 2
    game.GAME.current_round.discards_used = 1
    local progress = adapter:progress()
    equal(progress.hands, 2)
    equal(progress.discards, 1)
end)

test('Adapter clears own-action flag after error', function()
    local game, adapter, decision = live_plan()
    game.FUNCS.play_cards_from_highlighted = function() error('Expected test error') end
    equal(pcall(function() adapter:execute(decision) end), false)
    equal(adapter.issuing, false)
end)

test('Preview highlights the planned cards', function()
    local game, adapter, decision = live_plan()
    equal(adapter:preview(decision), true)
    assert(util.same_ids(highlighted(game), decision.card_ids), 'Selection differs from the plan')
    equal(game.commands, 0)
end)

test('Preview is refused while the game is busy', function()
    local game, adapter, decision = live_plan()
    game.SETTINGS.paused = true
    equal(adapter:preview(decision), false)
    equal(#game.hand.highlighted, 0)
end)

test('Execute keeps the previewed selection', function()
    local game, adapter, decision = live_plan()
    adapter:preview(decision)
    local resets, unhighlight_all = 0, game.hand.unhighlight_all
    game.hand.unhighlight_all = function(self)
        resets = resets + 1
        unhighlight_all(self)
    end
    equal(adapter:execute(decision), 'accepted')
    equal(resets, 0)
end)

test('Clear selection keeps the forced card', function()
    local game, adapter, decision = live_plan()
    adapter:preview(decision)
    local forced = game.hand.highlighted[1]
    forced.ability.forced_selection = true
    adapter:clear_selection()
    equal(#game.hand.highlighted, 1)
    equal(game.hand.highlighted[1], forced)
end)

test('Clear selection waits for hand selection', function()
    local game, adapter, decision = live_plan()
    adapter:preview(decision)
    game.STATE = game.STATES.HAND_PLAYED
    adapter:clear_selection()
    equal(#game.hand.highlighted, #decision.card_ids)
end)

test('Adapter hides face-down data', function()
    local game, adapter = live()
    game.hand.cards[1].facing = 'back'
    local snapshot = adapter:snapshot()
    equal(snapshot.hand[1].visible, false)
    equal(snapshot.hand[1].rank, nil)
    equal(snapshot.hand[1].suit, nil)
    equal(snapshot.hand[1].chip_value, nil)
end)

test('Adapter reads no live evaluation methods', function()
    local game, adapter = live()
    local before = game.GAME.blind.triggered
    for _, card in ipairs(game.hand.cards) do
        card.get_id = function() error('Unsafe method') end
        card.get_chip_mult = function() error('Unsafe method') end
    end
    game.GAME.blind.debuff_hand = function() error('Unsafe method') end
    plan(adapter:snapshot())
    equal(game.GAME.blind.triggered, before)
end)

test('Snapshot holds plain copies of live data', function()
    local game, adapter = live()
    local snapshot = adapter:snapshot()
    equal(#snapshot.hand, #game.hand.cards)
    equal(snapshot.hands_left, 4)
    equal(snapshot.discards_left, 3)
    equal(snapshot.deck_count, 1)
    equal(snapshot.score_remaining, 1000)
    equal(snapshot.play_limit, 5)
    equal(snapshot.discard_limit, 5)
    for index, entry in ipairs(snapshot.hand) do
        equal(entry.id, game.hand.cards[index].sort_id)
        assert(entry.effects.ability ~= game.hand.cards[index].ability, 'Ability must be copied')
    end
    assert(snapshot.hand_levels.Pair ~= game.GAME.hands.Pair, 'Hand level must be copied')
end)

test('Snapshot takes stone, wild, bonus and debuff from cards', function()
    local game, adapter = live()
    local cards = game.hand.cards
    cards[1].ability.effect = 'Stone Card'
    cards[1].ability.bonus = 50
    cards[2].ability.name = 'Wild Card'
    cards[3].ability.bonus = 30
    cards[3].ability.perma_bonus = 5
    cards[4].debuff = true
    local hand = adapter:snapshot().hand
    equal(hand[1].stone, true)
    equal(hand[1].rank, nil)
    equal(hand[1].suit, nil)
    equal(hand[1].chip_value, 50)
    equal(hand[2].wild, true)
    equal(hand[3].chip_value, 40)
    equal(hand[4].debuffed, true)
    equal(hand[4].chip_value, 0)
end)

test('Snapshot carries joker rules', function()
    local game, adapter = live()
    game.jokers.cards = {
        {sort_id = 901, ability = {name = 'Four Fingers'}},
        {sort_id = 902, ability = {name = 'Shortcut'}, debuff = true},
        {sort_id = 903, ability = {name = 'Splash'}},
        {sort_id = 904, ability = {name = 'Joker'}},
    }
    local rules = adapter:snapshot().rules
    equal(rules.four_fingers, true)
    equal(rules.shortcut, nil)
    equal(rules.splash, true)
    equal(rules.smeared, nil)
end)

test('Snapshot reads boss restrictions', function()
    local game, adapter = live()
    local blind = game.GAME.blind
    blind.name, blind.debuff = 'The Psychic', {h_size_ge = 5}
    equal(adapter:snapshot().blind_rules.min_cards, 5)
    blind.name, blind.debuff, blind.hands = 'The Eye', {}, {Pair = true}
    local used = adapter:snapshot().blind_rules.used_hands
    equal(used.Pair, true)
    assert(used ~= blind.hands, 'Used hands must be copied')
    blind.name, blind.only_hand = 'The Mouth', 'Flush'
    equal(adapter:snapshot().blind_rules.only_hand, 'Flush')
    equal(adapter:snapshot().blind_rules.used_hands, nil)
    blind.name = 'The Flint'
    equal(adapter:snapshot().blind_rules.flint, true)
    blind.disabled = true
    equal(next(adapter:snapshot().blind_rules), nil)
end)

test('Revision follows significant changes only', function()
    local game, adapter = live()
    local revision = adapter:snapshot().revision
    equal(adapter:snapshot().revision, revision)
    game.hand.cards[1], game.hand.cards[2] = game.hand.cards[2], game.hand.cards[1]
    equal(adapter:snapshot().revision, revision)
    game.hand.cards[1].T.y = 42
    equal(adapter:snapshot().revision, revision)
    game.hand.cards[1].T.x, game.hand.cards[2].T.x = game.hand.cards[2].T.x, game.hand.cards[1].T.x
    assert(adapter:snapshot().revision ~= revision, 'Card order must change the revision')
    game.hand.cards[1].T.x, game.hand.cards[2].T.x = game.hand.cards[2].T.x, game.hand.cards[1].T.x
    equal(adapter:snapshot().revision, revision)
    game.GAME.hands.Pair.mult = 3
    assert(adapter:snapshot().revision ~= revision, 'Hand level must change the revision')
end)
