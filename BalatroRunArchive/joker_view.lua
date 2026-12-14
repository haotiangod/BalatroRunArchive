-- 小丑牌面显示来自 Battle Records 历史模组的显示层，随本项目按 GPL-3.0 分发。
local TABLE_WIDTH = 12.45
local TABLE_HEIGHT = 3.70
local ART_WIDTH = 1.88
local CARD_GAP = 0.20

local edition_shaders = {
    e_foil = 'foil', e_holo = 'holo', e_polychrome = 'polychrome', e_negative = 'negative',
}
local edition_aliases = {
    foil = 'e_foil', holo = 'e_holo', holographic = 'e_holo',
    polychrome = 'e_polychrome', negative = 'e_negative',
    ['闪箔'] = 'e_foil', ['镭射'] = 'e_holo', ['多彩'] = 'e_polychrome', ['负片'] = 'e_negative',
    ['閃箔'] = 'e_foil', ['鐳射'] = 'e_holo', ['負片'] = 'e_negative',
}
local sticker_aliases = {
    ['永恒'] = 'eternal', ['永恒卡'] = 'eternal', ['永恆卡'] = 'eternal',
    ['易腐'] = 'perishable', ['租用'] = 'rental', ['租赁'] = 'rental', ['租賃'] = 'rental',
}
local default_sticker_keys = {'eternal', 'perishable', 'rental'}

local function string_value(value)
    return type(value) == 'string' and value ~= '' and value or nil
end

local function local_name(set, key)
    if not key or type(localize) ~= 'function' then return nil end
    local ok, name = pcall(localize, {type = 'name_text', set = set, key = key})
    return ok and name ~= 'ERROR' and string_value(name) or nil
end

local function edition_key(item)
    local value = string_value(item.edition_key) or string_value(item.edition)
    if not value then return nil end
    if value:sub(1, 2) == 'e_' then return value end
    local alias = edition_aliases[value:lower()]
    if alias then return alias end
    for key in pairs(edition_shaders) do
        if local_name('Edition', key) == value then return key end
    end
end

local function sticker_sprite(key)
    return (G.shared_stickers or {})[key] or G['shared_sticker_' .. key]
end

local function resolve_sticker(value)
    if not string_value(value) then return nil end
    local key = sticker_aliases[value] or value:lower()
    if sticker_sprite(key) then return key end
    if sticker_sprite(value) then return value end
    for _, vanilla_key in ipairs(default_sticker_keys) do
        if local_name('Other', vanilla_key) == value then return vanilla_key end
    end
    for mod_key in pairs(SMODS and SMODS.Stickers or {}) do
        if local_name('Other', mod_key) == value then return mod_key end
    end
end

local function atlas_for(key)
    return (G.ASSET_ATLAS or {})[key] or (G.ANIMATION_ATLAS or {})[key]
end

local function static_sprite(atlas, pos, width, height)
    if type(atlas) ~= 'table' or not atlas.image or type(pos) ~= 'table' then return nil end
    -- Passing v to Sprite would select a random atlas variant using the game RNG.
    local sprite = Sprite(0, 0, width, height, atlas, {x = pos.x or 0, y = pos.y or 0})
    sprite.states.collide.can = false
    sprite.states.hover.can = false
    sprite.states.click.can = false
    sprite.states.drag.can = false
    return sprite
end

local function card_art(center, item, saved_edition, width, height)
    if not center then return nil end
    local atlas = atlas_for(center.atlas or 'Joker')
    local art = static_sprite(atlas, center.pos, width, height)
    if not art then return nil end

    local layers, seen = {}, {}
    local sticker_values = item.sticker_keys
    if not sticker_values or #sticker_values == 0 then sticker_values = item.stickers end
    for _, value in ipairs(sticker_values or {}) do
        local key = resolve_sticker(value)
        local source = key and not seen[key] and sticker_sprite(key)
        if source then
            local layer = static_sprite(source.atlas, source.sprite_pos, width, height)
            if layer then
                layers[#layers + 1] = layer
                seen[key] = true
            end
        end
    end
    local soul = static_sprite(atlas, center.soul_pos, width, height)

    local original_draw, original_remove = art.draw, art.remove
    local shader = edition_shaders[saved_edition]
    local send = {0, 0}

    function art:draw(...)
        if not self.states.visible then return end
        local shaders = G.SHADERS or {}
        local now = G.TIMERS.REAL
        send[1], send[2] = now / 28, now
        if shader == 'negative' and shaders.negative then
            self:draw_shader('negative', nil, send, true)
            if shaders.negative_shine then self:draw_shader('negative_shine', nil, send, true) end
        else
            original_draw(self, ...)
            if shader and shaders[shader] then self:draw_shader(shader, nil, send, true) end
        end
        for _, layer in ipairs(layers) do
            layer:draw_from(self)
        end
        if soul then
            if item.key == 'j_hologram' and shaders.hologram then
                soul:draw_shader('hologram', nil, send, true, self)
            else
                soul:draw_from(self)
            end
        end
    end

    function art:remove()
        for _, layer in ipairs(layers) do layer:remove() end
        if soul then soul:remove() end
        return original_remove(self)
    end

    return art
end

local function label_row(text, scale, colour, width)
    return {
        n = G.UIT.R, config = {align = 'cm', padding = 0, maxw = width},
        nodes = {{n = G.UIT.T, config = {text = text, scale = scale, colour = colour}}},
    }
end

local function joker_tile(item, locale, width, height)
    local key = string_value(item.key)
    local center = key and (G.P_CENTERS or {})[key]
    if center and center.set ~= 'Joker' then center = nil end
    local name = center and local_name('Joker', key) or string_value(item.name) or key or locale.unknown
    local saved_edition = edition_key(item)
    local art = card_art(center, item, saved_edition, width, height)
    local image_node
    if art then
        image_node = {n = G.UIT.O, config = {object = art, w = width, h = height}}
    else
        local missing = locale.language == 'zh' and '牌面不可用' or 'Art unavailable'
        image_node = {
            n = G.UIT.C, config = {align = 'cm', padding = 0, minw = width, minh = height, colour = G.C.BLACK, r = 0.1},
            nodes = {label_row(missing, 0.24, G.C.UI.TEXT_INACTIVE or G.C.UI.TEXT_LIGHT, width)},
        }
    end

    local nodes = {
        {n = G.UIT.R, config = {align = 'cm', padding = 0}, nodes = {image_node}},
        label_row(name, 0.30, G.C.UI.TEXT_LIGHT, width),
    }
    local edition = local_name('Edition', saved_edition) or string_value(item.edition) or saved_edition
    local stickers = {}
    local sticker_values = item.stickers
    if not sticker_values or #sticker_values == 0 then sticker_values = item.sticker_keys end
    for _, value in ipairs(sticker_values or {}) do
        if string_value(value) then
            local label = local_name('Other', resolve_sticker(value)) or value
            stickers[#stickers + 1] = label
        end
    end
    local metadata_colour = G.C.UI.TEXT_INACTIVE or G.C.UI.TEXT_LIGHT
    if edition then nodes[#nodes + 1] = label_row(edition, 0.23, metadata_colour, width) end
    if #stickers > 0 then nodes[#nodes + 1] = label_row(table.concat(stickers, ' · '), 0.23, metadata_colour, width) end
    local tooltip = {title = name, text = {}}
    if edition then tooltip.text[#tooltip.text + 1] = edition end
    for _, sticker in ipairs(stickers) do tooltip.text[#tooltip.text + 1] = sticker end
    return {n = G.UIT.C, config = {
        align = 'tm', minw = width, padding = 0, on_demand_tooltip = tooltip,
    }, nodes = nodes}
end

local function row_geometry(count, allow_overlap)
    local gap = math.min(CARD_GAP, TABLE_WIDTH / (count + 1) * 0.20)
    local width = math.min(ART_WIDTH, math.max(0.95, TABLE_WIDTH / (count * 0.72)))
    if not allow_overlap then
        width = math.min(width, (TABLE_WIDTH - gap * (count - 1)) / count)
    end
    local pitch = math.min(width + gap, (TABLE_WIDTH - width) / math.max(1, count - 1))
    return width, width * G.CARD_H / G.CARD_W, pitch
end

local function create_cards(jokers, preview, width, height)
    local cards, complete = {}, true
    for index, item in ipairs(jokers) do
        cards[index] = preview and preview.new_joker(item, width, height) or false
        complete = complete and cards[index] ~= false
    end
    return cards, complete
end

local function preview_strip(cards, preview, width, pitch)
    local span = width + pitch * (#cards - 1)
    local area = preview.new_area(span, TABLE_HEIGHT, cards, {card_width = width})
    if area then return {n = G.UIT.O, config = {object = area, w = span, h = TABLE_HEIGHT}} end
end

local function mixed_row(jokers, cards, locale, preview, width, height, pitch)
    local columns = {}
    local index = 1
    while index <= #jokers do
        if cards[index] then
            local first = index
            local group = {}
            while cards[index] do
                group[#group + 1] = cards[index]
                index = index + 1
            end
            local strip = preview_strip(group, preview, width, pitch)
            if strip then
                columns[#columns + 1] = strip
            else
                for offset, card in ipairs(group) do
                    card:remove()
                    columns[#columns + 1] = joker_tile(jokers[first + offset - 1], locale, width, height)
                end
            end
        else
            columns[#columns + 1] = joker_tile(jokers[index], locale, width, height)
            index = index + 1
        end
    end
    return columns
end

local function render(record, _, locale, preview)
    local jokers = record.jokers or {}
    local count = #jokers
    if count == 0 then
        return {n = G.UIT.R, config = {align = 'cm', minh = 0.8}, nodes = {
            {n = G.UIT.T, config = {text = locale.no_items, scale = 0.32, colour = G.C.UI.TEXT_LIGHT}},
        }}
    end

    local width, height, pitch = row_geometry(count, true)
    local cards, complete = create_cards(jokers, preview, width, height)
    local strip = complete and preview_strip(cards, preview, width, pitch)
    if strip then
        return {n = G.UIT.R, config = {align = 'cm', padding = 0.04, minh = TABLE_HEIGHT}, nodes = {strip}}
    end

    -- A missing Joker keeps its slot. Native cards on either side still use
    -- CardAreas, and each static slot needs room for its full face.
    local mixed_width, mixed_height, mixed_pitch = row_geometry(count, false)
    if mixed_width ~= width then
        for _, card in ipairs(cards) do if card then card:remove() end end
        cards = create_cards(jokers, preview, mixed_width, mixed_height)
    end
    local columns = mixed_row(jokers, cards, locale, preview, mixed_width, mixed_height, mixed_pitch)
    return {n = G.UIT.R, config = {
        align = 'cm', padding = math.max(0, mixed_pitch - mixed_width), minh = TABLE_HEIGHT,
    }, nodes = columns}
end

return {page_count = function() return 1 end, render = render}
