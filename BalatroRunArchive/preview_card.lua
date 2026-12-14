-- 牌面预览来自 Battle Records 历史模组的显示层，随本项目按 GPL-3.0 分发。
local previews = {}
local logged_preview_errors = {}

local editions = {
    foil = 'e_foil', holo = 'e_holo', holographic = 'e_holo', polychrome = 'e_polychrome', negative = 'e_negative',
    ['闪箔'] = 'e_foil', ['镭射'] = 'e_holo', ['多彩'] = 'e_polychrome', ['负片'] = 'e_negative',
    ['閃箔'] = 'e_foil', ['鐳射'] = 'e_holo', ['負片'] = 'e_negative',
}
local native_editions = {e_foil = true, e_holo = true, e_polychrome = true, e_negative = true}
local stickers = {
    eternal = 'eternal', perishable = 'perishable', rental = 'rental',
    ['永恒'] = 'eternal', ['永恒卡'] = 'eternal', ['永恆卡'] = 'eternal', ['易腐'] = 'perishable',
    ['租赁'] = 'rental', ['租用'] = 'rental', ['租賃'] = 'rental',
}
local enhancements = {
    ['奖励牌'] = 'm_bonus', ['倍率牌'] = 'm_mult', ['万能牌'] = 'm_wild', ['玻璃牌'] = 'm_glass',
    ['钢铁牌'] = 'm_steel', ['石头牌'] = 'm_stone', ['黄金牌'] = 'm_gold', ['幸运牌'] = 'm_lucky',
    ['獎勵牌'] = 'm_bonus', ['萬用牌'] = 'm_wild', ['鋼鐵牌'] = 'm_steel', ['石頭牌'] = 'm_stone',
    ['黃金牌'] = 'm_gold', ['幸運牌'] = 'm_lucky',
}
local native_enhancements = {
    m_bonus = true, m_mult = true, m_wild = true, m_glass = true,
    m_steel = true, m_stone = true, m_gold = true, m_lucky = true,
}
local seals = {red = 'Red', blue = 'Blue', gold = 'Gold', purple = 'Purple'}
local ranks = {a = 'Ace', k = 'King', q = 'Queen', j = 'Jack', t = '10',
    ['14'] = 'Ace', ['13'] = 'King', ['12'] = 'Queen', ['11'] = 'Jack'}
local suit_initials = {s = 'Spades', h = 'Hearts', c = 'Clubs', d = 'Diamonds'}
local native_suits = {Spades = true, Hearts = true, Clubs = true, Diamonds = true}
local native_ranks = {Ace = true, King = true, Queen = true, Jack = true,
    ['2'] = true, ['3'] = true, ['4'] = true, ['5'] = true, ['6'] = true, ['7'] = true,
    ['8'] = true, ['9'] = true, ['10'] = true}
local ability_keys = {
    extra = true, extra_value = true, mult = true, t_mult = true, t_chips = true, x_mult = true, Xmult = true,
    x_chips = true, bonus = true, h_chips = true, h_mult = true, h_x_mult = true, h_x_chips = true,
    h_dollars = true, p_dollars = true, repetitions = true, perish_tally = true, perishable_rounds = true,
    caino_xmult = true, yorick_discards = true, loyalty_remaining = true, burnt_hand = true,
    invis_rounds = true, doggerel = true, driver_tally = true, steel_tally = true,
    nine_tally = true, stone_tally = true, to_do_poker_hand = true, blueprint_compat = true,
    perma_bonus = true, perma_mult = true, perma_x_mult = true, perma_x_chips = true,
    perma_h_chips = true, perma_h_mult = true, perma_h_x_chips = true, perma_h_x_mult = true,
    perma_p_dollars = true, perma_h_dollars = true, perma_score = true, perma_x_score = true,
    perma_h_score = true, perma_h_x_score = true, perma_repetitions = true,
}

local function string_value(value)
    if type(value) == 'string' and value ~= '' then return value end
end

local function native_center(center, set)
    return center and center.set == set and not center.mod and not center.original_mod
end

local function copy_values(value, depth)
    local kind = type(value)
    if kind == 'number' then
        if value == value and value ~= math.huge and value ~= -math.huge then return value end
    elseif kind == 'string' or kind == 'boolean' then
        return value
    elseif kind == 'table' and depth > 0 then
        local result = {}
        for key, child in pairs(value) do
            if type(key) == 'string' or type(key) == 'number' then
                result[tonumber(key) or key] = copy_values(child, depth - 1)
            end
        end
        return result
    end
end

local function find_center(value, set, allowed)
    local direct = G.P_CENTERS[value]
    if allowed[value] and native_center(direct, set) then return value end
    local lower = value:lower()
    for key in pairs(allowed) do
        local center = G.P_CENTERS[key]
        if native_center(center, set) then
            local name = string_value(center.name)
            local ok, localized = pcall(localize, {type = 'name_text', set = set, key = key})
            if (name and name:lower() == lower) or (ok and localized == value) then return key end
        end
    end
end

local function clear_registration(list, object)
    for index = #(list or {}), 1, -1 do
        if list[index] == object then table.remove(list, index); break end
    end
end

local function remove_preview(self)
    if self.REMOVED then return end
    if self.area then self.area:remove_card(self) end
    clear_registration(G.I.CARD, self)
    Moveable.remove(self)
end

local function apply_snapshot(card, snapshot)
    for key, value in pairs(snapshot.ability or {}) do
        if ability_keys[key] then
            local previous = card.ability[key]
            local copy = copy_values(value, 4)
            if previous == nil or type(previous) == type(copy) then card.ability[key] = copy end
        end
    end
    local edition = string_value(snapshot.edition_key) or string_value(snapshot.edition)
    if edition then
        local key = find_center(editions[edition:lower()] or edition, 'Edition', native_editions)
        if key then
            local edition_type = key:sub(3)
            local definition = G.P_CENTERS[key]
            card.edition = copy_values(definition.config, 3) or {}
            card.edition.key, card.edition.type, card.edition[edition_type] = key, edition_type, true
        end
    end
    local sticker_values = snapshot.sticker_keys
    if not sticker_values or #sticker_values == 0 then sticker_values = snapshot.stickers end
    for _, label in ipairs(sticker_values or {}) do
        local key = stickers[label] or (type(label) == 'string' and stickers[label:lower()])
        if key then card.ability[key] = true end
    end
    if card.ability.perishable then card.ability.perish_tally = card.ability.perish_tally or 5 end
    local seal = string_value(snapshot.seal_key) or string_value(snapshot.seal)
    if seal then
        local key = seals[seal:lower():gsub('_seal$', '')]
        local definition = key and G.P_SEALS and G.P_SEALS[key]
        if definition and not definition.mod and not definition.original_mod then card.seal = key end
    end
end

local function snapshot_tooltip(card, vars)
    local badges = {card_type = true, force_rarity = true}
    if card.edition then
        local kind = card.edition.type
        badges[#badges + 1] = kind == 'holo' and 'holographic' or kind
    end
    for _, key in ipairs({'eternal', 'perishable', 'rental'}) do
        if card.ability[key] then badges[#badges + 1] = key end
    end
    if card.ability.perishable then vars.perish_tally = card.ability.perish_tally end
    vars.sticker = G.SETTINGS.run_stake_stickers and card.sticker_run ~= 'NONE' and card.sticker_run or nil
    return generate_card_ui(card.config.center, nil, vars, 'Joker', badges, nil, nil, nil, card)
end

local function fallback_tooltip(card)
    local center = card.config.center
    local descriptions = G.localization and G.localization.descriptions or {}
    local entry = descriptions[center.set] and descriptions[center.set][center.key]
    local lines = {}
    local native_lines = entry and entry.text
    if type(native_lines) == 'table' then
        for _, line in ipairs(native_lines) do
            if type(line) == 'string' then
                lines[#lines + 1] = line:gsub('{[^}]*}', ''):gsub('#%d+#', '—')
            end
        end
    end
    local title = entry and entry.name or center.name or card.base.value or center.key
    if type(title) ~= 'string' then title = center.name or center.key end
    return create_popup_UIBox_tooltip({title = title, text = lines})
end

local function hover_preview(card)
    Moveable.juice_up(card, 0.03, 0.012)
    if card.states.drag.is or G.debug_tooltip_toggle or card.children.h_popup then return end
    local builder = card.preview_tooltip and snapshot_tooltip or card.generate_UIBox_ability_table
    local ok, content = pcall(builder, card, copy_values(card.preview_tooltip, 4))
    local popup
    if ok and content then
        card.ability_UIBox_table = content
        local built, native_popup = pcall(G.UIDEF.card_h_popup, card)
        if built then popup = native_popup end
    end
    popup = popup or fallback_tooltip(card)
    card.config.h_popup = popup
    card.config.h_popup_config = card:align_h_popup()
    Node.hover(card)
end

local function create_preview(snapshot, base, center, width, height)
    -- The game's overlay context prevents Card:set_ability from changing the
    -- live used-Joker table. The preview needs the original key for enhancements.
    if not G.OVERLAY_MENU or not Card or type(Card.init) ~= 'function' then return nil end
    local card = setmetatable({}, Card)
    local construction_center = center
    local has_variant = center.pos and center.pos.v
    if center.name == 'To Do List' or has_variant then
        -- Keep the key and inherited methods while avoiding preview-only RNG.
        construction_center = setmetatable({
            name = center.name == 'To Do List' and center.key or center.name,
            pos = has_variant and {x = center.pos.x or 0, y = center.pos.y or 0} or center.pos,
        }, {__index = center})
    end
    card.set_cost = Node.update
    card.remove = remove_preview
    card.update = Node.update
    card.hover = hover_preview
    card.click = Node.click
    card.release = Node.release
    card.viewed = true

    local sort_id = G.sort_id
    local ok, err = pcall(Card.init, card, 0, 0, width, height, base, construction_center, {
        bypass_discovery_center = true, bypass_discovery_ui = true, bypass_lock = true,
    })
    G.sort_id = sort_id
    clear_registration(G.I.CARD, card)
    if not ok then
        if card.T then pcall(Moveable.remove, card) end
        if type(sendWarnMessage) == 'function' and not logged_preview_errors[center] then
            logged_preview_errors[center] = true
            sendWarnMessage(('Card preview %s: %s'):format(center.key or '?', tostring(err)), 'BalatroRunArchive')
        end
        return nil
    end

    card.config.center = center
    card.config.center_key = center.key
    card.ability.name = center.name
    card.sticker_run = 'NONE'
    card.states.click.can = false
    if center.name == 'To Do List' then card.ability.to_do_poker_hand = 'High Card' end
    apply_snapshot(card, snapshot)
    if center.set == 'Joker' then
        -- Previews skip Card:update. Keep Card:draw's native setting and sprite lookup.
        if type(get_joker_win_sticker) == 'function' then
            local found, sticker = pcall(get_joker_win_sticker, center)
            if found then card.sticker_run = string_value(sticker) or 'NONE' end
        end
        card.preview_tooltip = type(snapshot.tooltip_vars) == 'table' and copy_values(snapshot.tooltip_vars, 4) or nil
    end
    return card
end

function previews.new_joker(snapshot, width, height)
    local center = G.P_CENTERS[string_value(snapshot.key)]
    if not native_center(center, 'Joker') then return nil end
    return create_preview(snapshot, G.P_CARDS.empty, center, width, height)
end

local function native_face(snapshot)
    local base = G.P_CARDS[string_value(snapshot.base_key)]
    if base then
        if native_suits[base.suit] and native_ranks[base.value] then return base end
        return nil
    end
    local suit = string_value(snapshot.suit) or ''
    suit = suit_initials[suit:lower()] or suit:gsub('^%l', string.upper)
    local rank = tostring(snapshot.rank or '')
    rank = ranks[rank:lower()] or rank:gsub('^%l', string.upper)
    if not native_suits[suit] or not native_ranks[rank] then return nil end
    local suit_proto = SMODS and SMODS.Suits and SMODS.Suits[suit]
    local rank_proto = SMODS and SMODS.Ranks and SMODS.Ranks[rank]
    if suit_proto and rank_proto then
        local key = suit_proto.card_key .. '_' .. rank_proto.card_key
        return G.P_CARDS[key]
    end
end

function previews.new_playing(snapshot, width, height)
    local base = native_face(snapshot)
    if not base then return nil end
    local raw = string_value(snapshot.enhancement_key) or string_value(snapshot.enhancement)
    local key = raw and find_center(enhancements[raw] or raw, 'Enhanced', native_enhancements) or 'c_base'
    if raw and key == 'c_base' and raw ~= 'c_base' then return nil end
    local center = G.P_CENTERS[key]
    if not native_center(center, 'Enhanced') and not native_center(center, 'Default') then return nil end
    return create_preview(snapshot, base, center, width, height)
end

function previews.new_area(width, height, cards, options)
    options = options or {}
    local deck_view = options.deck_view
    local area = CardArea(0, 0, width, height, {
        type = 'title_2', card_w = options.card_width,
        card_limit = #cards, highlight_limit = 0, no_card_count = true, spread = true,
        view_deck = deck_view,
    })
    clear_registration(G.I.CARDAREA, area)
    local original_remove = area.remove
    function area:remove()
        while self.cards and #self.cards > 0 do self.cards[#self.cards]:remove() end
        return original_remove(self)
    end
    area.can_highlight = function() return false end
    area.update = Node.update
    for _, card in ipairs(cards) do area:emplace(card) end
    return area
end

return previews
