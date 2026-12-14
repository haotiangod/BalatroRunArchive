-- 牌组显示来自 Battle Records 历史模组的显示层，随本项目按 GPL-3.0 分发。
local deck_view = {}

local SUITS = {'Spades', 'Hearts', 'Clubs', 'Diamonds'}
local SUIT_ALIASES = {s = 'Spades', h = 'Hearts', c = 'Clubs', d = 'Diamonds'}
local SUIT_SYMBOLS = {Spades = '♠', Hearts = '♥', Clubs = '♣', Diamonds = '♦'}
local SUIT_ICON = {
    Spades = {x = 3, y = 1}, Hearts = {x = 0, y = 1},
    Clubs = {x = 2, y = 1}, Diamonds = {x = 1, y = 1},
}
local RANK_NAMES = {
    ['14'] = 'Ace', ['13'] = 'King', ['12'] = 'Queen', ['11'] = 'Jack',
    a = 'Ace', ace = 'Ace', k = 'King', king = 'King', q = 'Queen', queen = 'Queen',
    j = 'Jack', jack = 'Jack', t = '10',
}
local RANK_ORDER = {Ace = 14, King = 13, Queen = 12, Jack = 11}
local SHORT_RANKS = {Ace = 'A', King = 'K', Queen = 'Q', Jack = 'J'}
local DISPLAY_RANKS = {'Ace', 'King', 'Queen', 'Jack', '10', '9', '8', '7', '6', '5', '4', '3', '2'}
local EDITIONS = {foil = true, holo = true, polychrome = true, negative = true}
local LEGACY_EDITIONS = {
    holographic = 'holo', ['闪箔'] = 'foil', ['镭射'] = 'holo', ['多彩'] = 'polychrome', ['负片'] = 'negative',
    ['閃箔'] = 'foil', ['鐳射'] = 'holo', ['負片'] = 'negative',
}
local LEGACY_ENHANCEMENTS = {
    ['奖励牌'] = 'm_bonus', ['倍率牌'] = 'm_mult', ['万能牌'] = 'm_wild', ['玻璃牌'] = 'm_glass',
    ['钢铁牌'] = 'm_steel', ['石头牌'] = 'm_stone', ['黄金牌'] = 'm_gold', ['幸运牌'] = 'm_lucky',
}
local SEALS = {red = 'Red', blue = 'Blue', gold = 'Gold', purple = 'Purple'}
local PREVIEW_WIDTH = 0.88
local PREVIEW_HEIGHT = 1.23
local BOARD_WIDTH = 9.83
local BOARD_PADDING = 0.10
local LANE_HEIGHT = 0.98
local LANE_PADDING = 0.035
local BOARD_HEIGHT = (#SUITS - 1) * LANE_HEIGHT + PREVIEW_HEIGHT + 0.06
local STRIP_WIDTH = BOARD_WIDTH - 2 * (BOARD_PADDING + LANE_PADDING)

local function string_value(value)
    if type(value) == 'string' or type(value) == 'number' then return tostring(value) end
    return ''
end

local function canonical_suit(value)
    local key = string_value(value)
    local lower = key:lower()
    if SUIT_ALIASES[lower] then return SUIT_ALIASES[lower] end
    for _, suit in ipairs(SUITS) do
        if lower == suit:lower() then return suit end
    end
    return key
end

local function canonical_rank(value)
    local key = string_value(value)
    return RANK_NAMES[key:lower()] or key
end

local function rank_weight(rank)
    if RANK_ORDER[rank] then return RANK_ORDER[rank] end
    local numeric = tonumber(rank)
    if numeric then return numeric end
    local custom = SMODS and SMODS.Ranks and SMODS.Ranks[rank]
    return custom and tonumber(custom.sort_nominal or custom.nominal) or 0
end

local function organize(record)
    local by_suit, groups, card_count = {}, {}, 0
    for _, suit in ipairs(SUITS) do
        local group = {suit = suit, cards = {}}
        by_suit[suit] = group
        groups[#groups + 1] = group
    end

    local extra = {}
    for index, card in ipairs(record.cards or {}) do
        if type(card) == 'table' then
            local base = G and G.P_CARDS and G.P_CARDS[card.base_key]
            local suit = canonical_suit(card.suit or (base and base.suit))
            local rank = canonical_rank(card.rank or (base and base.value))
            if not by_suit[suit] then
                local group = {suit = suit, cards = {}}
                by_suit[suit] = group
                extra[#extra + 1] = group
            end
            local cards = by_suit[suit].cards
            cards[#cards + 1] = {card = card, rank = rank, order = rank_weight(rank), index = index}
            card_count = card_count + 1
        end
    end
    table.sort(extra, function(a, b) return a.suit < b.suit end)
    if #extra > 0 then
        local has_standard_suit = false
        for _, group in ipairs(groups) do
            if #group.cards > 0 then has_standard_suit = true end
        end
        if not has_standard_suit then groups = {} end
    end
    for _, group in ipairs(extra) do groups[#groups + 1] = group end

    for _, group in ipairs(groups) do
        table.sort(group.cards, function(a, b)
            if a.order ~= b.order then return a.order > b.order end
            if a.rank ~= b.rank then return a.rank < b.rank end
            return a.index < b.index
        end)
    end
    return groups, card_count
end

local function atlas(name)
    if not name then return nil end
    return (SMODS and SMODS.get_atlas and SMODS.get_atlas(name)) or G.ASSET_ATLAS[name]
end

local function picture(source, position, width, height)
    if not (Sprite and source and position and type(position.x) == 'number' and type(position.y) == 'number') then
        return nil
    end
    local image = Sprite(0, 0, width, height, source, {x = position.x, y = position.y})
    image.states.drag.can = false
    image.states.hover.can = false
    image.states.click.can = false
    image.states.collide.can = false
    return image
end

local function object(image)
    return {n = G.UIT.O, config = {object = image, can_collide = false}}
end

local function text(value, size, colour)
    return {n = G.UIT.T, config = {text = value, scale = size, colour = colour or G.C.UI.TEXT_LIGHT}}
end

local function row(nodes, config)
    return {n = G.UIT.R, config = config or {align = 'cm', padding = 0.035}, nodes = nodes}
end

local function fit(value, max_width)
    local width, last_byte = 0, 0
    for index, char in value:gmatch('()([%z\1-\127\194-\244][\128-\191]*)') do
        width = width + (#char > 1 and 2 or 1)
        if width > max_width then return value:sub(1, last_byte) .. '…' end
        last_byte = index + #char - 1
    end
    return value
end

local function find_front(snapshot, rank, suit, fronts)
    if snapshot.base_key and G.P_CARDS[snapshot.base_key] then return G.P_CARDS[snapshot.base_key] end
    return fronts[suit .. '\0' .. rank]
end

local function find_center(snapshot, centers)
    local key = snapshot.enhancement_key or snapshot.enhancement
    local center = G.P_CENTERS[key] or G.P_CENTERS[LEGACY_ENHANCEMENTS[key]] or centers[key]
    if center and (center.set == 'Enhanced' or center.set == 'Default') then return center end
    return G.P_CENTERS.c_base
end

local function edition_shader(snapshot)
    local edition = string_value(snapshot.edition_key or snapshot.edition):lower():gsub('^e_', '')
    edition = LEGACY_EDITIONS[edition] or edition
    if EDITIONS[edition] and G.SHADERS and G.SHADERS[edition] then return edition end
end

local function seal_name(value)
    local key = string_value(value)
    return SEALS[key:lower():gsub('_seal$', ''):gsub(' seal$', '')] or key
end

local function render_card(snapshot, center, face, width, height)
    if not center or not center.pos then return nil end
    local hides_rank = center.replace_base_card or center.name == 'Stone Card'
    if not face and not hides_rank then return nil end

    local base = picture(atlas(center.atlas or 'centers'), center.pos, width, height)
    if not base then return nil end

    local front
    if not hides_rank then
        local source, position = get_front_spriteinfo(face)
        front = picture(source, position, width, height)
        if not front then
            base:remove()
            return nil
        end
    end

    local seal_key = seal_name(snapshot.seal)
    local template = G.shared_seals and G.shared_seals[seal_key]
    local seal = template and picture(template.atlas, template.sprite_pos, width, height)
    local edition = edition_shader(snapshot)
    local send = {0, 0}

    -- Only the UI element owns the base sprite. The front and seal follow its
    -- transform and are removed with it. None of them create a gameplay Card.
    local remove_base = base.remove
    function base:remove()
        if front then front:remove() end
        if seal then seal:remove() end
        remove_base(self)
    end

    function base:draw()
        if not self.states.visible then return end
        if front then front:glue_to_major(self) end
        if seal then seal:glue_to_major(self) end
        if edition == 'negative' then
            self:draw_shader(edition, nil, send, true)
            if front then front:draw_shader(edition, nil, send, true) end
            if G.SHADERS.negative_shine then self:draw_shader('negative_shine', nil, send, true) end
        else
            self:draw_self()
            if front then front:draw_self() end
            if edition then
                self:draw_shader(edition, nil, send, true)
                if front then front:draw_shader(edition, nil, send, true) end
            end
        end
        if seal then seal:draw_self() end
    end

    return base
end

local function suit_label(suit, locale)
    return (locale.suits or {})[suit] or (suit ~= '' and suit or (locale.language == 'zh' and '其他' or 'Other'))
end

local function property_label(value, locale)
    local key = string_value(value)
    local lower = key:lower():gsub('^e_', ''):gsub('_seal$', ''):gsub(' seal$', '')
    if lower == '' or lower == 'c_base' or lower == 'base' or lower == 'default base' then return nil end
    return (locale.properties or {})[key] or (locale.properties or {})[lower] or key
end

local function card_tile(entry, suit, locale, fronts, centers, width, height)
    local snapshot, rank = entry.card, entry.rank
    local face = find_front(snapshot, rank, suit, fronts)
    local center = find_center(snapshot, centers)
    local display_rank = SHORT_RANKS[rank] or (rank ~= '' and rank or '?')
    local sprite = render_card(snapshot, center, face, width, height)
    local tooltip = {title = suit_label(suit, locale) .. ' ' .. display_rank, text = {}}
    local enhancement = property_label(snapshot.enhancement_key or snapshot.enhancement, locale)
    local edition = property_label(snapshot.edition_key or snapshot.edition, locale)
    local seal = property_label(snapshot.seal, locale)
    for _, value in ipairs({enhancement or '', edition or '', seal or ''}) do
        if value ~= '' then tooltip.text[#tooltip.text + 1] = value end
    end
    if not sprite then
        tooltip.text[#tooltip.text + 1] = locale.language == 'zh' and '卡面不可用' or 'Card art unavailable'
    end
    local colour = G.C.SUITS and G.C.SUITS[suit]
    local text_scale = math.min(1, width / PREVIEW_WIDTH)
    local contents = sprite and {object(sprite)} or {
        row({text(fit(display_rank, 3), 0.35 * text_scale, colour or G.C.UI.TEXT_DARK)}, {align = 'cm', padding = 0}),
        row({text(SUIT_SYMBOLS[suit] or '·', 0.31 * text_scale, colour or G.C.UI.TEXT_DARK)}, {align = 'cm', padding = 0}),
    }
    if center and (center.replace_base_card or center.name == 'Stone Card') and enhancement then
        tooltip.title = enhancement
    end
    return {
        n = G.UIT.C,
        config = {
            align = 'cm', minw = width, minh = height, padding = 0,
            colour = (not sprite and G.C.WHITE or G.C.CLEAR), r = (not sprite and 0.06 or nil),
            on_demand_tooltip = tooltip,
        },
        nodes = contents,
    }
end

local function side_label(group, locale, colour, scale)
    local settings = G.SETTINGS or {}
    local icons = atlas(settings.colourblind_option and 'ui_2' or 'ui_1')
    local icon = picture(icons, SUIT_ICON[group.suit], 0.39 * scale, 0.39 * scale)
    if icon then return object(icon) end
    return text(fit(SUIT_SYMBOLS[group.suit] or suit_label(group.suit, locale), 5), 0.30 * scale, colour)
end

local function sidebar(record, groups, card_count, locale, lane_scale)
    local function sidebar_row(nodes)
        return row(nodes, {align = 'cm', padding = 0.02})
    end
    local name = string_value(record.deck_name or record.deck_key)
    if name == '' then name = locale.unknown or '?' end
    local heading = row({text(fit(name, 17), 0.32)}, {
        align = 'cm', padding = 0.02, maxw = 1.86, on_demand_tooltip = {title = name},
    })
    local nodes = {heading}
    local back = G.P_CENTERS[record.deck_key]
    local sprite = back and picture(atlas(back.atlas or 'centers'), back.pos, 0.69, 0.966)
    if sprite then nodes[#nodes + 1] = sidebar_row({object(sprite)}) end
    local count = locale.language == 'zh' and (card_count .. ' 张牌') or
        (card_count .. (card_count == 1 and ' card' or ' cards'))
    nodes[#nodes + 1] = sidebar_row({text(count, 0.34)})
    for _, group in ipairs(groups) do
        local colour = G.C.SUITS and G.C.SUITS[group.suit]
        nodes[#nodes + 1] = row({side_label(group, locale, colour, lane_scale),
            text(tostring(#group.cards), 0.32 * lane_scale)}, {align = 'cm', padding = 0.02 * lane_scale})
    end
    return {
        n = G.UIT.C,
        config = {align = 'tm', minw = 1.96, minh = 3.91, padding = 0.035, r = 0.1, colour = G.C.BLACK},
        nodes = nodes,
    }
end

local function rank_sidebar(record, locale, fronts, centers)
    local totals = {}
    for _, snapshot in ipairs(record.cards or {}) do
        if type(snapshot) == 'table' then
            local rank = canonical_rank(snapshot.rank)
            local suit = canonical_suit(snapshot.suit)
            local face = find_front(snapshot, rank, suit, fronts)
            local center = find_center(snapshot, centers)
            if face then rank = canonical_rank(face.value) end
            if not (center and (center.replace_base_card or center.no_rank or center.name == 'Stone Card')) then
                totals[rank] = (totals[rank] or 0) + 1
            end
        end
    end
    local nodes = {}
    for _, rank in ipairs(DISPLAY_RANKS) do
        nodes[#nodes + 1] = row({
            {
                n = G.UIT.C, config = {
                    align = 'cm', minw = 0.28, minh = 0.23, padding = 0, r = 0.05, colour = G.C.L_BLACK,
                },
                nodes = {text(SHORT_RANKS[rank] or rank, 0.23)},
            },
            {
                n = G.UIT.C, config = {align = 'cr', minw = 0.30, padding = 0},
                nodes = {text(tostring(totals[rank] or 0), 0.23)},
            },
        }, {align = 'cm', padding = 0.012})
    end
    return {
        n = G.UIT.C,
        config = {
            align = 'cm', minw = 0.74, minh = 3.91, padding = 0.02, r = 0.1, colour = G.C.BLACK,
            on_demand_tooltip = {title = locale.language == 'zh' and '原始牌面数量' or 'Base rank counts'},
        },
        nodes = nodes,
    }
end

local function preview_segments(entries, preview, scale)
    local segments = {}
    local current
    for _, entry in ipairs(entries) do
        local card = preview and preview.new_playing(entry.card, PREVIEW_WIDTH * scale, PREVIEW_HEIGHT * scale)
        if card then
            if not current then
                current = {cards = {}, entries = {}}
                segments[#segments + 1] = current
            end
            current.cards[#current.cards + 1] = card
            current.entries[#current.entries + 1] = entry
        else
            current = nil
            segments[#segments + 1] = {entries = {entry}}
        end
    end
    return segments
end

local function discard_previews(cards)
    for _, card in ipairs(cards or {}) do card:remove() end
end

local function segment_node(segment, width, height, card_width, group, locale, fronts, centers, preview)
    if segment.cards then
        local area = preview.new_area(width, height, segment.cards, {
            deck_view = true, card_width = card_width,
        })
        if area then return {n = G.UIT.O, config = {object = area, w = width, h = height}} end
        discard_previews(segment.cards)
    end
    local cells = {}
    local slot_width = width / #segment.entries
    local picture_width = math.min(slot_width, height * PREVIEW_WIDTH / PREVIEW_HEIGHT)
    local picture_height = picture_width * PREVIEW_HEIGHT / PREVIEW_WIDTH
    for _, entry in ipairs(segment.entries) do
        local node = card_tile(entry, group.suit, locale, fronts, centers, picture_width, picture_height)
        node.config.minw = slot_width
        cells[#cells + 1] = node
    end
    return {n = G.UIT.C, config = {align = 'cl', padding = 0, minw = width, minh = height}, nodes = cells}
end

local function card_lane(group, locale, fronts, centers, preview, lane_scale)
    local lane_height = LANE_HEIGHT * lane_scale
    local padding = LANE_PADDING * lane_scale
    local height = lane_height - 2 * padding

    local segments = preview_segments(group.cards, preview, lane_scale)
    local gaps = #group.cards - #segments
    -- Leave enough space to reach each card in unusually large or mixed rows.
    local minimum_width = PREVIEW_WIDTH * lane_scale * (#segments + 0.12 * gaps)
    local scale = lane_scale
    if minimum_width > STRIP_WIDTH then
        scale = lane_scale * STRIP_WIDTH / minimum_width
        for _, segment in ipairs(segments) do discard_previews(segment.cards) end
        segments = preview_segments(group.cards, preview, scale)
        gaps = #group.cards - #segments
    end

    local card_width = PREVIEW_WIDTH * scale
    local full_pitch = (STRIP_WIDTH - card_width) / math.max(1, #group.cards - 1)
    local between_segments = math.max(0, full_pitch - card_width)
    -- Separate native and fallback groups cannot overlap at their UI boundaries.
    local pitch = between_segments > 0 and full_pitch
        or math.max(0, (STRIP_WIDTH - #segments * card_width) / math.max(1, gaps))
    local strip = {}
    for index, segment in ipairs(segments) do
        if index > 1 and between_segments > 0 then
            strip[#strip + 1] = {n = G.UIT.B, config = {w = between_segments, h = 0}}
        end
        local width = card_width + pitch * (#segment.entries - 1)
        strip[#strip + 1] = segment_node(segment, width, height, card_width, group, locale, fronts, centers, preview)
    end
    -- The inner strip leaves inter-card spacing to native CardArea alignment.
    local strip_node = {n = G.UIT.C, config = {align = 'cm', padding = 0, minh = height}, nodes = strip}
    return row({strip_node}, {align = 'cm', minh = lane_height, padding = padding})
end

function deck_view.page_count() return 1 end

function deck_view.render(record, _, locale, preview)
    local groups, card_count = organize(record)
    if card_count == 0 then
        return row({text(locale.no_items, 0.36)}, {align = 'cm', minh = 1.3})
    end
    if preview and (type(preview.new_playing) ~= 'function' or type(preview.new_area) ~= 'function') then preview = nil end

    local fronts, centers = {}, {}
    for _, front in pairs(G.P_CARDS) do
        fronts[canonical_suit(front.suit) .. '\0' .. canonical_rank(front.value)] = front
    end
    for _, center in pairs(G.P_CENTERS) do
        if center.set == 'Enhanced' and center.name then centers[center.name] = center end
    end

    local occupied = {}
    for _, group in ipairs(groups) do
        if #group.cards > 0 then occupied[#occupied + 1] = group end
    end
    local lanes = {}
    local lane_scale = math.min(1, #SUITS / #occupied)
    for _, group in ipairs(occupied) do
        lanes[#lanes + 1] = card_lane(group, locale, fronts, centers, preview, lane_scale)
    end
    return row({
        {
            n = G.UIT.C, config = {align = 'tm', colour = G.C.CLEAR, padding = 0.02},
            nodes = {sidebar(record, groups, card_count, locale, math.min(1, #SUITS / #groups)),
                rank_sidebar(record, locale, fronts, centers)},
        },
        {
            n = G.UIT.C, config = {
                align = 'cm', minw = BOARD_WIDTH, minh = BOARD_HEIGHT, padding = BOARD_PADDING,
                colour = G.C.BLACK, r = 0.1, emboss = 0.05,
            },
            nodes = {{n = G.UIT.C, config = {align = 'cm', padding = 0}, nodes = lanes}},
        },
    }, {align = 'cm', padding = 0.08})
end

return deck_view
