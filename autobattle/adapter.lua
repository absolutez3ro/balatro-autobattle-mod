local util = require('autobattle.util')
local evaluator = require('autobattle.evaluator')
local Adapter = {}
Adapter.__index = Adapter

function Adapter.new(get_game)
    return setmetatable({get_game = get_game, issuing = false}, Adapter)
end

function Adapter:context()
    local g = self.get_game()
    if not g or g.STAGE ~= g.STAGES.RUN or not g.GAME or not g.GAME.blind then return nil end
    return tostring(g.GAME) .. ':' .. tostring(g.GAME.round) .. ':' .. tostring(g.GAME.blind)
end

function Adapter:ended()
    local g = self.get_game()
    if not self:context() then return true end
    local state = g.STATE
    return state == g.STATES.NEW_ROUND or state == g.STATES.ROUND_EVAL
        or state == g.STATES.GAME_OVER or state == g.STATES.SHOP
        or state == g.STATES.BLIND_SELECT
end

function Adapter:suspended()
    local g = self.get_game()
    return not g or g.SETTINGS.paused or g.OVERLAY_MENU ~= nil or g.OVERLAY_TUTORIAL ~= nil
end

function Adapter:ready()
    local g = self.get_game()
    if not self:context() or self:suspended() then return false end
    if g.STATE ~= g.STATES.SELECTING_HAND or g.screenwipe or g.deck_preview then return false end
    if not g.hand or #g.hand.cards == 0 or not g.play or #g.play.cards > 0 then return false end
    if not g.buttons or g.buttons.REMOVED or not g.buttons.states.visible then return false end
    if g.GAME.current_round.hands_left <= 0 or (g.GAME.STOP_USE or 0) > 0 then return false end
    local controller = g.CONTROLLER
    if not controller or controller.locked or controller.is_cursor_down
        or controller.dragging.target or g.GAME.blind.block_play then return false end
    for _, locked in pairs(controller.locks) do if locked then return false end end
    return true
end

function Adapter:progress()
    local g = self.get_game()
    local round = g and g.GAME and g.GAME.current_round or {}
    return {hands = round.hands_played or 0, discards = round.discards_used or 0}
end

function Adapter:snapshot()
    local g = self.get_game()
    local snapshot = {
        context = self:context(), hand = {}, hand_levels = {}, rules = {}, blind_rules = {},
        hands_left = g.GAME.current_round.hands_left,
        discards_left = g.GAME.current_round.discards_left,
        deck_count = #g.deck.cards,
        score_remaining = math.max(0, g.GAME.blind.chips - g.GAME.chips),
        play_limit = math.min(5, g.hand.config.highlighted_limit),
        discard_limit = math.max(0, math.min(g.hand.config.highlighted_limit, g.discard.config.card_limit)),
        progress = self:progress(),
    }
    local flags = {['Four Fingers'] = 'four_fingers', Shortcut = 'shortcut',
        ['Smeared Joker'] = 'smeared', Splash = 'splash'}
    snapshot.jokers = {}
    for _, joker in ipairs(g.jokers.cards) do
        if not joker.debuff and flags[joker.ability.name] then snapshot.rules[flags[joker.ability.name]] = true end
        snapshot.jokers[#snapshot.jokers + 1] = {id = joker.sort_id, debuff = joker.debuff or false,
            ability = util.copy(joker.ability), edition = util.copy(joker.edition)}
    end
    for _, name in ipairs(evaluator.order) do
        local level = g.GAME.hands[name]
        if level then snapshot.hand_levels[name] = {chips = level.chips, mult = level.mult} end
    end
    local blind = g.GAME.blind
    if not blind.disabled then
        local debuff = blind.debuff or {}
        snapshot.blind_rules = {min_cards = debuff.h_size_ge, max_cards = debuff.h_size_le,
            forbidden = debuff.hand, only_hand = blind.name == 'The Mouth' and blind.only_hand or nil,
            used_hands = blind.name == 'The Eye' and util.copy(blind.hands) or nil,
            flint = blind.name == 'The Flint'}
    end
    local live_cards, seen = {}, {}
    for _, card in ipairs(g.hand.cards) do live_cards[#live_cards + 1] = card end
    table.sort(live_cards, function(a, b)
        if a.T.x ~= b.T.x then return a.T.x < b.T.x end
        return a.sort_id < b.sort_id
    end)
    for _, card in ipairs(live_cards) do
        local id = assert(card.sort_id, 'Card has no sort_id')
        assert(not seen[id], 'Duplicate card ID')
        seen[id] = true
        local visible, ability, base = card.facing == 'front', card.ability, card.base
        local entry = {id = id, visible = visible, forced = ability.forced_selection or false}
        if visible then
            local stone = ability.effect == 'Stone Card'
            entry.rank = not stone and base.id or nil
            entry.suit = not stone and base.suit or nil
            entry.stone, entry.wild = stone, ability.name == 'Wild Card'
            entry.debuffed = card.debuff or false
            entry.chip_value = entry.debuffed and 0 or ((stone and 0 or base.nominal)
                + (ability.bonus or 0) + (ability.perma_bonus or 0))
            local factor = stone and -1000 or 1
            entry.nominal = base.nominal + base.suit_nominal * factor
                + (base.suit_nominal_original or 0) * 0.0001 * factor
                + base.face_nominal + 0.000001 * card.unique_val
            entry.effects = {ability = util.copy(ability), edition = util.copy(card.edition), seal = card.seal}
        end
        snapshot.hand[#snapshot.hand + 1] = entry
    end
    snapshot.revision = util.encode(snapshot)
    return snapshot
end

function Adapter:find_cards(ids)
    local g = self.get_game()
    local lookup, found, result = {}, {}, {}
    for _, card in ipairs(g.hand.cards) do lookup[card.sort_id] = card end
    for _, id in ipairs(ids) do
        if found[id] or not lookup[id] or lookup[id].area ~= g.hand then return nil end
        found[id] = true
        result[#result + 1] = lookup[id]
    end
    for _, card in ipairs(g.hand.cards) do
        if card.ability.forced_selection and not found[card.sort_id] then return nil end
    end
    return result
end

function Adapter:highlighted_ids()
    local ids = {}
    for _, card in ipairs(self.get_game().hand.highlighted) do ids[#ids + 1] = card.sort_id end
    return ids
end

function Adapter:select(ids)
    local cards = self:find_cards(ids)
    if not cards then return false, 'Card selection is no longer valid' end
    if util.same_ids(ids, self:highlighted_ids()) then return true end
    local hand = self.get_game().hand
    hand:unhighlight_all()
    local kept = {}
    for _, id in ipairs(self:highlighted_ids()) do kept[id] = true end
    for _, card in ipairs(cards) do
        if not kept[card.sort_id] then hand:add_to_highlighted(card, true) end
    end
    if not util.same_ids(ids, self:highlighted_ids()) then return false, 'Game rejected card selection' end
    return true
end

function Adapter:preview(decision)
    if not self:ready() then return false end
    return self:select(decision.card_ids or {})
end

function Adapter:clear_selection()
    local g = self.get_game()
    if g and g.hand and g.STATE == g.STATES.SELECTING_HAND and #g.hand.highlighted > 0 then
        g.hand:unhighlight_all()
    end
end

function Adapter:execute(decision)
    if not self:ready() then return 'rejected', 'Game is busy' end
    local snapshot = self:snapshot()
    if snapshot.revision ~= decision.based_on_revision then return 'stale', 'Hand changed' end
    if decision.kind ~= 'play' and decision.kind ~= 'discard' then return 'rejected', 'Unknown action' end
    local ids = decision.card_ids or {}
    local limit = decision.kind == 'play' and snapshot.play_limit or snapshot.discard_limit
    if #ids < 1 or #ids > limit then return 'rejected', 'Invalid card count' end
    if decision.kind == 'discard' and snapshot.discards_left < 1 then return 'rejected', 'No discards left' end
    local g = self.get_game()
    local button = g.buttons:get_UIE_by_ID(decision.kind == 'play' and 'play_button' or 'discard_button')
    if not button or button.REMOVED or button.disable_button or not button.states.visible then
        return 'rejected', 'Action button is unavailable'
    end
    local selected, reason = self:select(ids)
    if not selected then return 'rejected', reason end
    local validator = decision.kind == 'play' and 'can_play' or 'can_discard'
    local action = decision.kind == 'play' and 'play_cards_from_highlighted' or 'discard_cards_from_highlighted'
    g.FUNCS[validator](button)
    if button.config.button ~= action then return 'rejected', 'Action is blocked' end
    self.issuing = true
    local ok, err = xpcall(function() g.FUNCS[action](button) end, debug.traceback)
    self.issuing = false
    if not ok then error(err) end
    return 'accepted'
end

return Adapter
