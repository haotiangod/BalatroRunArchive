-- 牌型等级显示来自 Battle Records 历史模组的显示层，随本项目按 GPL-3.0 分发。
local ROWS_AT_FULL_SIZE = 9
local UNKNOWN_VALUE = '—'

-- The starting chips, starting mult, chips per level and mult per level for
-- Balatro's original hands. Previous mod versions stored only the level.
local original_hands = {
    ['Flush Five'] = {160, 16, 50, 3, hidden = true},
    ['Flush House'] = {140, 14, 40, 4, hidden = true},
    ['Five of a Kind'] = {120, 12, 35, 3, hidden = true},
    ['Straight Flush'] = {100, 8, 40, 4},
    ['Four of a Kind'] = {60, 7, 30, 3},
    ['Full House'] = {40, 4, 25, 2},
    ['Flush'] = {35, 4, 15, 2},
    ['Straight'] = {30, 4, 30, 3},
    ['Three of a Kind'] = {30, 3, 20, 2},
    ['Two Pair'] = {20, 2, 20, 1},
    ['Pair'] = {10, 2, 15, 1},
    ['High Card'] = {5, 1, 10, 1},
}

local function legacy_hand(hand)
    return hand.visible == nil and hand.chips == nil and hand.mult == nil and hand.played == nil
end

local function visible_hands(record)
    local hands = {}
    for _, hand in ipairs(record.hands or {}) do
        if type(hand) == 'table' and hand.visible ~= false then
            local original = original_hands[hand.key]
            local level = tonumber(hand.level) or 1
            local played = tonumber(hand.played) or 0
            -- 新版记录带有 visible：已解锁的隐藏牌型即使还是 1 级、0 次也要显示；
            -- 旧记录没有这个字段，只能按“隐藏牌型 1 级且没打过”推断为未解锁。
            if hand.visible == true
                or not (original and original.hidden and level <= 1 and played == 0) then
                hands[#hands + 1] = hand
            end
        end
    end
    return hands
end

local function presented_score(hand)
    local original = original_hands[hand.key]
    local level = tonumber(hand.level)
    if (hand.chips == nil or hand.mult == nil) and original and level and level >= 0 and level < math.huge and level % 1 == 0 then
        local chips = math.max(0, original[1] + original[3] * (level - 1))
        local mult = math.max(1, original[2] + original[4] * (level - 1))
        if chips < math.huge and mult < math.huge then return chips, mult, true end
    end
    return hand.chips, hand.mult, false
end

local function stat_text(value)
    if type(value) == 'string' and value ~= '' then return value end
    if type(value) ~= 'number' then return UNKNOWN_VALUE end
    if type(number_format) == 'function' then
        local ok, formatted = pcall(number_format, value)
        if ok and type(formatted) == 'string' and formatted ~= '' then return formatted end
    end
    return tostring(value)
end

local function translated(key, set)
    if type(key) ~= 'string' or type(localize) ~= 'function' then return nil end
    local ok, value = pcall(localize, key, set)
    if ok and value ~= '' and value ~= 'ERROR' then return value end
end

local function text(value, colour, scale, shadow)
    return {
        n = G.UIT.T,
        config = {text = value, colour = colour, scale = scale, shadow = shadow},
    }
end

local function badge(value, width, fill, ink, options)
    return {
        n = G.UIT.C,
        config = {
            align = options.align or 'cm', minw = width, maxw = width, padding = options.padding,
            r = 0.1, colour = fill, outline = options.outline, outline_colour = G.C.WHITE,
        },
        nodes = {text(value, ink, options.scale, options.shadow)},
    }
end

local function hand_row(hand, locale, chip_value, mult_value, estimated, density)
    local colours = G.C
    local light = colours.UI.TEXT_LIGHT
    local scale = 0.40 * density
    local score_padding = 0.016 * density
    local level = tonumber(hand.level)
    local level_colour = level and colours.HAND_LEVELS
        and colours.HAND_LEVELS[math.floor(math.max(0, math.min(7, level)))]
    local level_prefix = translated('k_level_prefix')
    local level_label = type(level_prefix) == 'string' and level_prefix .. stat_text(hand.level)
        or (locale.level or 'Lv. %s'):format(stat_text(hand.level))
    local name = translated(hand.key, 'poker_hands')
    if type(name) ~= 'string' then name = hand.name or hand.key or locale.unknown or UNKNOWN_VALUE end
    local description = translated(hand.key, 'poker_hand_descriptions')
    local tooltip = type(description) == 'table' and #description > 0 and {text = description} or nil
    local row_colour = type(darken) == 'function' and darken(colours.JOKER_GREY, 0.1) or colours.JOKER_GREY
    local suffix = estimated and '*' or ''

    return {
        n = G.UIT.R,
        config = {
            align = 'cm', padding = 0.012 * density, colour = row_colour, r = 0.1, emboss = 0.025 * density,
            hover = tooltip ~= nil, force_focus = tooltip ~= nil, on_demand_tooltip = tooltip,
        },
        nodes = {
            {
                n = G.UIT.C,
                config = {align = 'cl', padding = 0},
                nodes = {
                    badge(level_label, 1.50, level_colour or colours.L_BLACK, level_colour and colours.UI.TEXT_DARK or light,
                        {scale = 0.45 * density, outline = 0.8, padding = 0.01 * density}),
                    {
                        n = G.UIT.C,
                        config = {align = 'cm', minw = 4.50, maxw = 4.50},
                        nodes = {text(name, light, scale, true)},
                    },
                },
            },
            {
                n = G.UIT.C,
                config = {align = 'cm', colour = colours.BLACK, r = 0.10, padding = 0.022 * density},
                nodes = {
                    badge(stat_text(chip_value) .. suffix, 1.20, colours.CHIPS, light,
                        {align = 'cr', scale = scale, padding = score_padding}),
                    text('X', colours.MULT, scale),
                    badge(stat_text(mult_value) .. suffix, 1.20, colours.MULT, light,
                        {align = 'cl', scale = scale, padding = score_padding}),
                },
            },
            {
                n = G.UIT.C,
                config = {align = 'cm', minw = 0.42},
                nodes = {text('#', light, scale, true)},
            },
            badge(stat_text(hand.played), 0.90, colours.L_BLACK, colours.FILTER,
                {scale = scale, padding = 0.025 * density, shadow = true}),
        },
    }
end

local function page_count()
    return 1
end

local function render(record, _, locale)
    local hands = visible_hands(record)
    local density = math.min(1, ROWS_AT_FULL_SIZE / math.max(1, #hands))
    local rows = {}
    local estimated, unrecorded
    for _, hand in ipairs(hands) do
        local chips, mult, inferred = presented_score(hand)
        rows[#rows + 1] = hand_row(hand, locale, chips, mult, inferred, density)
        estimated = estimated or inferred
        unrecorded = unrecorded or chips == nil or mult == nil or hand.played == nil
    end
    if #rows == 0 then
        rows[1] = {n = G.UIT.R, config = {align = 'cm'}, nodes = {
            text(locale.no_items or 'No entries', G.C.UI.TEXT_LIGHT, 0.33),
        }}
    elseif estimated or unrecorded then
        local chinese = locale.language == 'zh'
        local notes = {}
        if estimated then notes[#notes + 1] = chinese and '* 按原版牌型等级推算' or '* Estimated from vanilla hand levels' end
        if unrecorded then notes[#notes + 1] = chinese and '— 当时未记录' or '— Not recorded' end
        rows[#rows + 1] = {n = G.UIT.R, config = {align = 'cm', padding = 0.025}, nodes = {
            text(table.concat(notes, '   ·   '), G.C.UI.TEXT_LIGHT, 0.26),
        }}
    end
    return {n = G.UIT.C, config = {align = 'tm', minh = 4.15, padding = 0.012 * density}, nodes = rows}
end

return {page_count = page_count, render = render}
