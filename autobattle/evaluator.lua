local M = {}
M.suits = {'Spades', 'Hearts', 'Clubs', 'Diamonds'}
M.order = {'Flush Five', 'Flush House', 'Five of a Kind', 'Straight Flush',
    'Four of a Kind', 'Full House', 'Flush', 'Straight', 'Three of a Kind',
    'Two Pair', 'Pair', 'High Card'}

function M.matches_suit(card, suit, rules)
    if card.stone then return false end
    if card.wild and not card.debuffed then return true end
    if rules.smeared then
        local red_card = card.suit == 'Hearts' or card.suit == 'Diamonds'
        local red_suit = suit == 'Hearts' or suit == 'Diamonds'
        return red_card == red_suit
    end
    return card.suit == suit
end

local function join(a, b)
    local result, seen = {}, {}
    for _, group in ipairs({a, b}) do
        for _, card in ipairs(group or {}) do
            if not seen[card.id] then result[#result + 1] = card; seen[card.id] = true end
        end
    end
    return result
end

function M.classify(cards, rules)
    rules = rules or {}
    if #cards == 0 then return nil end
    local groups, ranks = {}, {}
    for _, card in ipairs(cards) do
        if card.rank and not card.stone then
            groups[card.rank] = groups[card.rank] or {}
            groups[card.rank][#groups[card.rank] + 1] = card
        end
    end
    for rank in pairs(groups) do ranks[#ranks + 1] = rank end
    table.sort(ranks, function(a, b) return a > b end)
    local equal = {[2] = {}, [3] = {}, [4] = {}, [5] = {}}
    for _, rank in ipairs(ranks) do
        local group = groups[rank]
        if equal[#group] then equal[#group][#equal[#group] + 1] = group end
    end
    local need = rules.four_fingers and 4 or 5
    local flush
    for _, suit in ipairs(M.suits) do
        local suited = {}
        for _, card in ipairs(cards) do
            if M.matches_suit(card, suit, rules) then suited[#suited + 1] = card end
        end
        if #suited >= need then flush = suited; break end
    end
    local straight, chain, count, skipped = nil, {}, 0, false
    for rank = 1, 14 do
        local group = groups[rank == 1 and 14 or rank]
        if group then
            chain = join(chain, group)
            count, skipped = count + 1, false
        elseif rules.shortcut and not skipped and rank ~= 14 then
            skipped = true
        else
            if count >= need then straight = chain; break end
            chain, count, skipped = {}, 0, false
        end
        if count >= need then straight = chain end
    end
    local highest = cards[1]
    for _, card in ipairs(cards) do
        if (card.nominal or card.rank or -1) > (highest.nominal or highest.rank or -1) then
            highest = card
        end
    end
    local kinds = {['High Card'] = {highest}}
    if equal[2][1] then kinds.Pair = equal[2][1] end
    if equal[2][2] then kinds['Two Pair'] = join(equal[2][1], equal[2][2]) end
    if equal[3][1] then kinds['Three of a Kind'] = equal[3][1] end
    if straight then kinds.Straight = straight end
    if flush then kinds.Flush = flush end
    if equal[3][1] and equal[2][1] then kinds['Full House'] = join(equal[3][1], equal[2][1]) end
    if equal[4][1] then kinds['Four of a Kind'] = equal[4][1] end
    if straight and flush then kinds['Straight Flush'] = join(straight, flush) end
    if equal[5][1] then kinds['Five of a Kind'] = equal[5][1] end
    if kinds['Full House'] and flush then kinds['Flush House'] = kinds['Full House'] end
    if equal[5][1] and flush then kinds['Flush Five'] = equal[5][1] end
    if kinds['Full House'] then kinds['Two Pair'] = kinds['Full House'] end
    if kinds['Five of a Kind'] then kinds['Four of a Kind'] = kinds['Five of a Kind'] end
    if kinds['Four of a Kind'] then kinds['Three of a Kind'] = kinds['Four of a Kind'] end
    if kinds['Three of a Kind'] then kinds.Pair = kinds['Three of a Kind'] end
    for _, name in ipairs(M.order) do
        if kinds[name] then return name, kinds[name], kinds end
    end
end

function M.evaluate(cards, snapshot)
    local name, scoring, kinds = M.classify(cards, snapshot.rules)
    if not name then return nil end
    local blind = snapshot.blind_rules or {}
    if blind.min_cards and #cards < blind.min_cards then return nil end
    if blind.max_cards and #cards > blind.max_cards then return nil end
    if blind.forbidden and kinds[blind.forbidden] then return nil end
    if blind.only_hand and name ~= blind.only_hand then return nil end
    if blind.used_hands and blind.used_hands[name] then return nil end
    local levels = snapshot.hand_levels[name]
    if not levels then return nil end
    if snapshot.rules.splash then scoring = cards else
        local stones = {}
        for _, card in ipairs(cards) do if card.stone then stones[#stones + 1] = card end end
        scoring = join(scoring, stones)
    end
    local chips, mult = levels.chips, levels.mult
    if blind.flint then
        chips = math.max(math.floor(chips * 0.5 + 0.5), 0)
        mult = math.max(math.floor(mult * 0.5 + 0.5), 1)
    end
    for _, card in ipairs(scoring) do
        if not card.debuffed then chips = chips + card.chip_value end
    end
    return {hand_name = name, score = chips * mult, cards = cards, scoring = scoring}
end

return M
