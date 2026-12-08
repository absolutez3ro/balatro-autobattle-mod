local M = {}
local serial = 0

function M.card(rank, suit, extras)
    serial = serial + 1
    local card = {id = serial, rank = rank, suit = suit or 'Spades',
        chip_value = rank == 14 and 11 or math.min(rank, 10), nominal = rank,
        visible = true, debuffed = false, forced = false}
    for key, value in pairs(extras or {}) do card[key] = value end
    return card
end

function M.hand(ranks, suits)
    local cards = {}
    local cycle = {'Spades', 'Hearts', 'Clubs', 'Diamonds'}
    for i, rank in ipairs(ranks) do cards[i] = M.card(rank, suits and suits[i] or cycle[(i - 1) % 4 + 1]) end
    return cards
end

function M.snapshot(cards)
    return {hand = cards, rules = {}, blind_rules = {}, play_limit = 5, discard_limit = 5,
        discards_left = 3, hands_left = 4, deck_count = 44, score_remaining = 1000, revision = 'original',
        hand_levels = {
            ['High Card'] = {chips = 5, mult = 1}, Pair = {chips = 10, mult = 2},
            ['Two Pair'] = {chips = 20, mult = 2}, ['Three of a Kind'] = {chips = 30, mult = 3},
            Straight = {chips = 30, mult = 4}, Flush = {chips = 35, mult = 4},
            ['Full House'] = {chips = 40, mult = 4}, ['Four of a Kind'] = {chips = 60, mult = 7},
            ['Straight Flush'] = {chips = 100, mult = 8}, ['Five of a Kind'] = {chips = 120, mult = 12},
            ['Flush House'] = {chips = 140, mult = 14}, ['Flush Five'] = {chips = 160, mult = 16},
        }}
end

function M.flush_draw()
    return M.snapshot(M.hand({9, 7, 5, 2, 13, 13, 12, 11},
        {'Spades', 'Spades', 'Spades', 'Spades', 'Hearts', 'Clubs', 'Diamonds', 'Hearts'}))
end

function M.adapter(snapshot)
    local adapter = {data = snapshot, ready_value = true, suspended_value = false,
        ended_value = false, token = 'run:1', calls = 0, previews = 0, clears = 0,
        counts = {hands = 0, discards = 0}}
    function adapter:context() return self.token end
    function adapter:ended() return self.ended_value end
    function adapter:suspended() return self.suspended_value end
    function adapter:ready() return self.ready_value end
    function adapter:snapshot() return self.data end
    function adapter:progress() return {hands = self.counts.hands, discards = self.counts.discards} end
    function adapter:preview(decision)
        self.previews = self.previews + 1
        self.previewed = decision
        return true
    end
    function adapter:clear_selection() self.clears = self.clears + 1 end
    function adapter:execute(decision)
        self.calls = self.calls + 1
        self.last = decision
        if self.on_execute then self:on_execute(decision) end
        return self.result or 'accepted', 'Rejected by fixture'
    end
    return adapter
end

function M.game(snapshot)
    local g = {STAGES = {RUN = 1}, STAGE = 1,
        STATES = {SELECTING_HAND = 1, DRAW_TO_HAND = 2, HAND_PLAYED = 3, NEW_ROUND = 4,
            ROUND_EVAL = 5, GAME_OVER = 6, SHOP = 7, BLIND_SELECT = 8}, STATE = 1,
        SETTINGS = {paused = false}, CONTROLLER = {locks = {}, dragging = {}},
        GAME = {round = 1, chips = 0, STOP_USE = 0, hands = snapshot.hand_levels,
            current_round = {hands_left = 4, discards_left = 3, hands_played = 0, discards_used = 0},
            blind = {chips = 1000, name = 'Small Blind', debuff = {}}},
        hand = {cards = {}, highlighted = {}, config = {highlighted_limit = 5}},
        play = {cards = {}}, deck = {cards = {true}}, discard = {config = {card_limit = 500}},
        jokers = {cards = {}}, FUNCS = {}, commands = 0}
    for i, card in ipairs(snapshot.hand) do
        local live = {sort_id = card.id, facing = card.visible and 'front' or 'back', T = {x = i},
            area = g.hand, debuff = card.debuffed, unique_val = 0.1,
            ability = {bonus = 0, forced_selection = card.forced, name = 'Default', effect = 'Default'},
            base = {id = card.rank, suit = card.suit, nominal = card.chip_value, suit_nominal = 0.01, face_nominal = 0}}
        g.hand.cards[#g.hand.cards + 1] = live
    end
    function g.hand:unhighlight_all()
        local keep = {}
        for _, card in ipairs(self.highlighted) do if card.ability.forced_selection then keep[#keep + 1] = card end end
        self.highlighted = keep
    end
    function g.hand:add_to_highlighted(card)
        if #self.highlighted < self.config.highlighted_limit then self.highlighted[#self.highlighted + 1] = card end
    end
    local play = {config = {}, states = {visible = true}}
    local discard = {config = {}, states = {visible = true}}
    g.buttons = {states = {visible = true}}
    function g.buttons:get_UIE_by_ID(id) return id == 'play_button' and play or discard end
    g.FUNCS.can_play = function(button)
        button.config.button = #g.hand.highlighted > 0 and not g.GAME.blind.block_play and 'play_cards_from_highlighted' or nil
    end
    g.FUNCS.can_discard = function(button)
        button.config.button = #g.hand.highlighted > 0 and g.GAME.current_round.discards_left > 0 and 'discard_cards_from_highlighted' or nil
    end
    g.FUNCS.play_cards_from_highlighted = function(button)
        assert(button == play)
        g.commands = g.commands + 1
    end
    g.FUNCS.discard_cards_from_highlighted = function(button, hook)
        assert(hook or button == discard)
        g.commands = g.commands + 1
    end
    return g
end

return M
