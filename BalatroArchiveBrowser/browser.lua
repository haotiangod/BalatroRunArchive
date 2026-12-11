-- Archive Browser 0.1.1 -- two views over the run archive's purchases:
--   Overview : aggregated card grid per set (what vanilla's collection looks like)
--   By blind : run -> blind -> what was bought in that blind
-- Reads BalatroRunArchive's read-only API (RunArchive.api). Nothing here parses the archive files.

local Browser = rawget(_G, "BalatroArchiveBrowser") or {}
_G.BalatroArchiveBrowser = Browser

local PAGE_SIZE = 12
local COLS = 6
local SCALE = 0.82

local function is_zh()
    local lang = G and G.SETTINGS and (G.SETTINGS.real_language or G.SETTINGS.language) or ""
    return type(lang) == "string" and lang:sub(1, 2) == "zh"
end

local TEXT = {
    title      = { en = "Archive Browser", zh = "账本浏览器" },
    back       = { en = "Back", zh = "返回" },
    none       = { en = "None", zh = "无" },
    all        = { en = "All", zh = "全部" },
    overview   = { en = "Overview", zh = "概览" },
    by_blind   = { en = "By blind", zh = "按底注" },
    joker      = { en = "Jokers", zh = "小丑牌" },
    tarot      = { en = "Tarots", zh = "塔罗" },
    planet     = { en = "Planets", zh = "星球" },
    spectral   = { en = "Spectrals", zh = "幻灵" },
    voucher    = { en = "Vouchers", zh = "优惠券" },
    booster    = { en = "Boosters", zh = "补充包" },
    other      = { en = "Other", zh = "其他" },
    prev       = { en = "Prev", zh = "上一页" },
    next       = { en = "Next", zh = "下一页" },
    page       = { en = "Page %d/%d", zh = "第 %d/%d 页" },
    times      = { en = "x%d", zh = "×%d" },
    empty_run  = { en = "This run has no blinds recorded.", zh = "这局没有记录到盲注。" },
    no_buys    = { en = "Nothing bought in this blind.", zh = "这一注没有购买。" },
    not_vendor = { en = "Dependency missing: enable Balatro Run Archive first.", zh = "缺少依赖：请先启用 Balatro Run Archive。" },
    pick_run   = { en = "Pick a run", zh = "选择一局" },
    aggregate  = { en = "All runs", zh = "合计" },
    per_run    = { en = "One run", zh = "选局" },
    pick_blind = { en = "Pick a blind", zh = "选择底注" },
    agg_hint   = { en = "Summed over every run", zh = "所有局加和" },
    pick_ante  = { en = "Pick an ante", zh = "选择底注序号" },
    ante       = { en = "Ante", zh = "底注" },
    all_decks  = { en = "All decks", zh = "全部卡组" },
    deck_filter = { en = "Deck", zh = "卡组" },
    ante_sum   = { en = "Ante total", zh = "底注合计" },
}

local function t(key, a, b)
    local entry = TEXT[key]
    local s = entry and (is_zh() and entry.zh or entry.en) or key
    if a then s = s:gsub("%%d", tostring(a), 1) end
    if b then s = s:gsub("%%d", tostring(b), 1) end
    return s
end

local api_warned = false
local function api()
    local mod = rawget(_G, "BalatroRunArchive")
    local a = mod and mod.api or nil
    if not a then return nil end
    if tonumber(a.version) ~= 1 then
        if not api_warned then
            api_warned = true
            print("[BalatroArchiveBrowser] Archive API v" .. tostring(a.version) .. " is not supported (expected 1)")
        end
        return nil
    end
    return a
end

local function set_label(set)
    if set == "Joker" then return t("joker") end
    if set == "Tarot" then return t("tarot") end
    if set == "Planet" then return t("planet") end
    if set == "Spectral" then return t("spectral") end
    if set == "Voucher" then return t("voucher") end
    if set == "Booster" then return t("booster") end
    return t("other")
end

local function deck_name(key, fallback)
    local ok, name = pcall(function()
        return localize({ type = "name_text", set = "Back", key = key })
    end)
    if ok and type(name) == "string" and name ~= "" then return name end
    return fallback or key
end

local function text_node(str, scale, colour, shadow)
    return { n = G.UIT.T, config = { text = str, scale = scale or 0.26, colour = colour or G.C.UI.TEXT_LIGHT, shadow = shadow } }
end

-- Balatro dispatches clicks through config.button, which must be a G.FUNCS name.
local function button(label, func_name, colour, minw, scale)
    return { n = G.UIT.C, config = {
        align = "cm", padding = 0.05, r = 0.08, hover = true, shadow = true,
        colour = colour or G.C.BLUE, button = func_name, minw = minw or 1.3, minh = 0.45
    }, nodes = { text_node(label, scale or 0.24, G.C.UI.TEXT_LIGHT, true) }}
end

local function row_button(label, func_name, minw)
    return { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
        button(label, func_name, G.C.BLUE, minw or 1.6, 0.26)
    }}
end

local function pager(page, pages, prev_func, next_func)
    return { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
        button(t("prev"), prev_func, page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.1),
        { n = G.UIT.C, config = { align = "cm", minw = 1.4, padding = 0.02 }, nodes = {
            text_node(t("page", page, pages), 0.22, G.C.UI.TEXT_INACTIVE, true)
        }},
        button(t("next"), next_func, page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.1)
    }}
end

local function make_card(key, on_click)
    if not (Card and G and G.P_CENTERS and G.P_CENTERS[key]) then return nil end
    local center = G.P_CENTERS[key]
    local params = { bypass_discovery_center = true, bypass_discovery_ui = true, bypass_lock = true }
    if not (center.set == "Joker" or center.set == "Voucher" or center.set == "Tarot"
        or center.set == "Planet" or center.set == "Spectral") then
        params.playing_card = true
    end
    local card = Card(0, 0, G.CARD_W * SCALE, G.CARD_H * SCALE, nil, center, params)
    if not card then return nil end
    card.facing = "front"
    card.sprite_facing = "front"
    card.states.hover.can = true
    card.states.drag.can = false
    card.states.collide.can = true
    if on_click then
        card.states.click.can = true
        card.click = on_click
    else
        card.states.click.can = false
    end
    return card
end

-- One CardArea per card, each inside its own column with the count under it. A single wide area
-- with a separate counts row never lined up: CardArea spaces cards on its own, so the numbers
-- drifted right of the cards they belonged to (user report, 12-10).
local function card_row_with_counts(items)
    local cols = {}
    local card_w = G.CARD_W * SCALE
    local card_h = G.CARD_H * SCALE * 1.12
    for _, item in ipairs(items) do
        local card = make_card(item.key)
        if card then
            local area = CardArea(0, 0, card_w * 1.05, card_h, {
                card_limit = 1, type = "title_2", view_deck = true,
                highlight_limit = 0, card_w = card_w, draw_layers = { "card" },
            })
            area:emplace(card)
            cols[#cols + 1] = { n = G.UIT.C, config = { align = "cm", padding = 0.02, minw = card_w * 1.18 }, nodes = {
                { n = G.UIT.R, config = { align = "cm", padding = 0 }, nodes = {
                    { n = G.UIT.O, config = { object = area } }
                }},
                { n = G.UIT.R, config = { align = "cm", padding = 0.01 }, nodes = {
                    text_node(t("times", item.count or 1), 0.24, G.C.MONEY, true)
                }}
            }}
        end
    end
    if #cols == 0 then return nil end
    return { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = cols }
end

local SET_ORDER = { Joker = 1, Tarot = 2, Planet = 3, Spectral = 4, Voucher = 5, Booster = 6, Default = 7 }

local function filter_by_set(items, state_key)
    local set = Browser[state_key]
    if not set then return items end
    local out = {}
    for _, item in ipairs(items) do
        if item.set == set then out[#out + 1] = item end
    end
    return out
end

-- Same "all / jokers / tarots ..." row as the overview, for the paged card views.
local function set_tab_row(items, state_key, prefix)
    local present, order = {}, {}
    for _, item in ipairs(items) do
        if item.set and not present[item.set] then
            present[item.set] = true
            order[#order + 1] = item.set
        end
    end
    if #order <= 1 then return nil end
    table.sort(order, function(a, b) return (SET_ORDER[a] or 99) < (SET_ORDER[b] or 99) end)

    local current = Browser[state_key]
    if current and not present[current] then
        current = nil
        Browser[state_key] = nil
    end

    local nodes = {}
    G.FUNCS[prefix .. "_all"] = function()
        Browser[state_key] = nil
        Browser.reopen()
    end
    nodes[#nodes + 1] = button(t("all"), prefix .. "_all", current == nil and G.C.GREEN or G.C.BLUE, 1.15, 0.22)
    for i, set in ipairs(order) do
        local func = prefix .. "_" .. tostring(i)
        G.FUNCS[func] = function()
            Browser[state_key] = set
            Browser.reopen()
        end
        nodes[#nodes + 1] = button(set_label(set), func, current == set and G.C.GREEN or G.C.BLUE, 1.15, 0.22)
    end
    return { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = nodes }
end

local function set_list(data)
    local order = { "Joker", "Tarot", "Planet", "Spectral", "Voucher", "Booster" }
    local out = {}
    for _, set in ipairs(order) do
        if data[set] and data[set].total > 0 then out[#out + 1] = set end
    end
    for set in pairs(data) do
        local known = false
        for _, s2 in ipairs(order) do if s2 == set then known = true break end end
        if not known then out[#out + 1] = set end
    end
    return out
end

-- ===== overview: aggregated grid, one set at a time =====
local function overview_rows(a)
    local rows = {}
    local data = a.purchases() or {}
    local sets = set_list(data)
    if #sets == 0 then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = { text_node(t("none"), 0.26) } }
        return rows
    end
    if not Browser.set or not data[Browser.set] then Browser.set = sets[1] end

    local nodes = {}
    for i, set in ipairs(sets) do
        local func = "archivebrowser_set_" .. tostring(i)
        G.FUNCS[func] = function()
            Browser.set = set
            Browser.page = 1
            Browser.reopen()
        end
        nodes[#nodes + 1] = button(set_label(set), func, set == Browser.set and G.C.GREEN or G.C.BLUE, 1.28)
    end
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = nodes }

    local bucket = data[Browser.set]
    if not bucket or bucket.total == 0 then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = { text_node(t("none"), 0.26) } }
        return rows
    end

    local pages = math.max(1, math.ceil(#bucket.order / PAGE_SIZE))
    Browser.page = math.max(1, math.min(Browser.page or 1, pages))
    local first = ((Browser.page - 1) * PAGE_SIZE) + 1

    local chunk = {}
    for i = first, math.min(#bucket.order, first + PAGE_SIZE - 1) do
        chunk[#chunk + 1] = bucket.items[bucket.order[i]]
    end
    for i = 1, #chunk, COLS do
        local slice = {}
        for j = i, math.min(#chunk, i + COLS - 1) do slice[#slice + 1] = chunk[j] end
        local card_row = card_row_with_counts(slice)
        if card_row then
            rows[#rows + 1] = card_row
        else
            local names = {}
            for _, item in ipairs(slice) do names[#names + 1] = (item.name or item.key) .. " " .. t("times", item.count) end
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = { text_node(table.concat(names, "   "), 0.22) } }
        end
    end

    if pages > 1 then
        G.FUNCS.archivebrowser_prev = function()
            Browser.page = math.max(1, (Browser.page or 1) - 1)
            Browser.reopen()
        end
        G.FUNCS.archivebrowser_next = function()
            Browser.page = math.min(pages, (Browser.page or 1) + 1)
            Browser.reopen()
        end
        rows[#rows + 1] = pager(Browser.page, pages, "archivebrowser_prev", "archivebrowser_next")
    end
    return rows
end

-- ===== by blind: run -> blind -> purchases in that blind =====
local function node_purchase_items(node)
    local items, seen = {}, {}
    local function add(set, key, name)
        if not key then return end
        local id = tostring(set) .. ":" .. tostring(key)
        if not seen[id] then
            seen[id] = { set = set, key = key, name = name, count = 0 }
            items[#items + 1] = seen[id]
        end
        seen[id].count = seen[id].count + 1
    end
    local shop = node.shop or {}
    for _, item in ipairs(shop.items or {}) do
        local set = item.set
        -- Jokers/Spectrals: bought. Tarot/Planet: used (a bought-but-unused card must not count).
        -- Booster packs: a "use" at the moment they are opened. Vouchers: only when redeemed.
        if set == "Voucher" then
            if item.kind == "redeem" then add(set, item.key, item.name) end
        elseif set == "Tarot" or set == "Planet" or set == "Booster" then
            if item.kind == "use" then add(set, item.key, item.name) end
        elseif item.kind == "buy" then
            add(set or "Other", item.key, item.name)
        end
    end
    table.sort(items, function(x, y) return x.count > y.count end)
    return items
end

local function blind_sort_key(label)
    local a, sl = tostring(label or ""):match("^(%d+)%-(%d+)$")
    return tonumber(a) or 99, tonumber(sl) or 99
end

local function bucket_add(bucket, item)
    local id = tostring(item.set) .. ":" .. tostring(item.key)
    local entry = bucket.items[id]
    if not entry then
        entry = { set = item.set, key = item.key, name = item.name, count = 0 }
        bucket.items[id] = entry
        bucket.order[#bucket.order + 1] = id
    end
    entry.count = entry.count + item.count
    bucket.total = bucket.total + item.count
end

-- Aggregate over every run, both merged and per deck, keyed by blind label ("3-2").
-- One pass over the archive, cached by run count.
local function build_aggregate(a)
    local runs = a.runs()
    local key = tostring(#runs) .. ":" .. tostring(runs[1] and runs[1].id or 0)
    local cache = Browser.agg_cache
    if cache and cache.key == key then return cache.data end

    local merged, by_deck, decks, seen = {}, {}, {}, {}
    for _, summary in ipairs(runs) do
        local deck = tostring(summary.deck_key or "?")
        if not seen[deck] then
            seen[deck] = true
            by_deck[deck] = {}
            decks[#decks + 1] = { key = deck, name = deck_name(deck, summary.deck_name or deck) }
        end
        local full = a.load(summary.id)
        for _, node in ipairs(full and full.nodes or {}) do
            local label = tostring(node.label or "?")
            local items = node_purchase_items(node)
            if #items > 0 then
                local targets = { merged, by_deck[deck] }
                for _, tgt in ipairs(targets) do
                    local bucket = tgt[label]
                    if not bucket then
                        bucket = { total = 0, items = {}, order = {} }
                        tgt[label] = bucket
                    end
                    for _, item in ipairs(items) do bucket_add(bucket, item) end
                end
            end
        end
    end

    local function sort_buckets(set)
        for _, bucket in pairs(set) do
            table.sort(bucket.order, function(x, y) return bucket.items[x].count > bucket.items[y].count end)
        end
    end
    sort_buckets(merged)
    for _, deck in ipairs(decks) do sort_buckets(by_deck[deck.key]) end
    table.sort(decks, function(x, y) return tostring(x.name) < tostring(y.name) end)

    local data = { merged = merged, by_deck = by_deck, decks = decks }
    Browser.agg_cache = { key = key, data = data }
    return data
end

local function item_grid(rows, items, page_key, prev_func, next_func, page_size)
    if #items == 0 then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = { text_node(t("none"), 0.26) } }
        return
    end
    page_size = page_size or PAGE_SIZE
    local pages = math.max(1, math.ceil(#items / page_size))
    Browser[page_key] = math.max(1, math.min(Browser[page_key] or 1, pages))
    local first = ((Browser[page_key] - 1) * page_size) + 1
    local chunk = {}
    for i = first, math.min(#items, first + page_size - 1) do chunk[#chunk + 1] = items[i] end

    for i = 1, #chunk, COLS do
        local slice = {}
        for j = i, math.min(#chunk, i + COLS - 1) do slice[#slice + 1] = chunk[j] end
        local card_row = card_row_with_counts(slice)
        if card_row then
            rows[#rows + 1] = card_row
        else
            local names = {}
            for _, item in ipairs(slice) do names[#names + 1] = (item.name or item.key) .. " " .. t("times", item.count) end
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = { text_node(table.concat(names, "   "), 0.22) } }
        end
    end

    if pages > 1 then
        G.FUNCS[prev_func] = function()
            Browser[page_key] = math.max(1, (Browser[page_key] or 1) - 1)
            Browser.reopen()
        end
        G.FUNCS[next_func] = function()
            Browser[page_key] = math.min(pages, (Browser[page_key] or 1) + 1)
            Browser.reopen()
        end
        rows[#rows + 1] = pager(Browser[page_key], pages, prev_func, next_func)
    end
end

local function ante_totals(bucket_set)
    local totals, list = {}, {}
    for label, bucket in pairs(bucket_set) do
        local ante = blind_sort_key(label)
        if not totals[ante] then
            totals[ante] = 0
            list[#list + 1] = ante
        end
        totals[ante] = totals[ante] + bucket.total
    end
    table.sort(list)
    return totals, list
end

local function ante_items(bucket_set, ante)
    local merged = { total = 0, items = {}, order = {} }
    for label, bucket in pairs(bucket_set) do
        if blind_sort_key(label) == ante then
            for _, id in ipairs(bucket.order) do
                local item = bucket.items[id]
                local entry = merged.items[id]
                if not entry then
                    entry = { set = item.set, key = item.key, name = item.name, count = 0 }
                    merged.items[id] = entry
                    merged.order[#merged.order + 1] = id
                end
                entry.count = entry.count + item.count
                merged.total = merged.total + item.count
            end
        end
    end
    table.sort(merged.order, function(x, y) return merged.items[x].count > merged.items[y].count end)
    local items = {}
    for _, id in ipairs(merged.order) do items[#items + 1] = merged.items[id] end
    return items
end

local function aggregate_rows(a)
    local rows = {}
    local data = build_aggregate(a)
    local bucket_set = Browser.agg_deck and data.by_deck[Browser.agg_deck] or data.merged

    local current_deck = t("all_decks")
    for _, deck in ipairs(data.decks) do
        if Browser.agg_deck == deck.key then current_deck = deck.name end
    end

    G.FUNCS.archivebrowser_deck_menu = function()
        Browser.deck_menu = not Browser.deck_menu
        Browser.reopen()
    end
    rows[#rows + 1] = row_button(t("deck_filter") .. ": " .. current_deck, "archivebrowser_deck_menu", 6.6)

    if Browser.deck_menu then
        local options = { { key = nil, name = t("all_decks") } }
        for _, deck in ipairs(data.decks) do options[#options + 1] = deck end
        for i = 1, #options, 2 do
            local line = {}
            for j = i, math.min(#options, i + 1) do
                local option = options[j]
                local func = "archivebrowser_pickdeck_" .. tostring(j)
                G.FUNCS[func] = function()
                    Browser.agg_deck = option.key
                    Browser.deck_menu = false
                    Browser.agg_ante = nil
                    Browser.agg_label = nil
                    Browser.ante_page = 1
                    Browser.reopen()
                end
                local active = (option.key == Browser.agg_deck)
                line[#line + 1] = button(option.name, func, active and G.C.GREEN or G.C.BLUE, 4.6, 0.25)
            end
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = line }
        end
        G.FUNCS.archivebrowser_deck_close = function()
            Browser.deck_menu = false
            Browser.reopen()
        end
        rows[#rows + 1] = row_button(t("back"), "archivebrowser_deck_close", 1.8)
        return rows
    end

    if not bucket_set or next(bucket_set) == nil then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = { text_node(t("none"), 0.26) } }
        return rows
    end

    local by_ante, antes = {}, {}
    for label in pairs(bucket_set) do
        local ante, slot = blind_sort_key(label)
        if not by_ante[ante] then
            by_ante[ante] = {}
            antes[#antes + 1] = ante
        end
        by_ante[ante][#by_ante[ante] + 1] = { label = label, slot = slot, total = bucket_set[label].total }
    end
    table.sort(antes)
    for _, list in pairs(by_ante) do
        table.sort(list, function(x, y) return x.slot < y.slot end)
    end

    if not Browser.agg_ante then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            text_node(t("pick_ante"), 0.3, G.C.UI.TEXT_LIGHT, true)
        }}
        local totals = ante_totals(bucket_set)
        local per_page = 8
        local pages = math.max(1, math.ceil(#antes / per_page))
        Browser.ante_page = math.max(1, math.min(Browser.ante_page or 1, pages))
        local first = ((Browser.ante_page - 1) * per_page) + 1
        for i = first, math.min(#antes, first + per_page - 1) do
            local ante = antes[i]
            if (i - first) % 4 == 0 then rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {} } end
            local func = "archivebrowser_ante_" .. tostring(ante)
            G.FUNCS[func] = function()
                Browser.agg_ante = ante
                Browser.agg_label = nil
                Browser.reopen()
            end
            local row = rows[#rows]
            row.nodes[#row.nodes + 1] = button(tostring(ante) .. "  " .. t("times", totals[ante] or 0), func, G.C.BLUE, 2.8, 0.28)
        end
        if pages > 1 then
            G.FUNCS.archivebrowser_ante_prev = function()
                Browser.ante_page = math.max(1, (Browser.ante_page or 1) - 1)
                Browser.reopen()
            end
            G.FUNCS.archivebrowser_ante_next = function()
                Browser.ante_page = math.min(pages, (Browser.ante_page or 1) + 1)
                Browser.reopen()
            end
            rows[#rows + 1] = pager(Browser.ante_page, pages, "archivebrowser_ante_prev", "archivebrowser_ante_next")
        end
        return rows
    end

    local list = by_ante[Browser.agg_ante] or {}

    if not Browser.agg_label then
        -- Structure the user asked for: every level shows the summed cards for that level.
        -- Ante page = 1-1 + 1-2 + 1-3 merged; the blind buttons below drill into one of them.
        local ante_total = 0
        for _, entry in ipairs(list) do ante_total = ante_total + entry.total end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            text_node(t("ante") .. " " .. tostring(Browser.agg_ante) .. "  " .. t("times", ante_total),
                0.32, G.C.UI.TEXT_LIGHT, true)
        }}

        local items = ante_items(bucket_set, Browser.agg_ante)
        local tab_row = set_tab_row(items, "ante_set", "archivebrowser_anteset")
        if tab_row then rows[#rows + 1] = tab_row end
        items = filter_by_set(items, "ante_set")
        item_grid(rows, items, "ante_grid_page", "archivebrowser_antegrid_prev", "archivebrowser_antegrid_next", 12)

        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
            text_node(t("per_blind"), 0.24, G.C.UI.TEXT_INACTIVE, true)
        }}
        local blind_line = {}
        for _, entry in ipairs(list) do
            local func = "archivebrowser_agblind_" .. tostring(entry.label)
            G.FUNCS[func] = function()
                Browser.agg_label = entry.label
                Browser.agg_page = 1
                Browser.reopen()
            end
            blind_line[#blind_line + 1] = button(tostring(entry.label) .. "  " .. t("times", entry.total), func, G.C.BLUE, 2.2, 0.25)
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = blind_line }

        G.FUNCS.archivebrowser_ante_back = function()
            Browser.agg_ante = nil
            Browser.reopen()
        end
        rows[#rows + 1] = row_button(t("back"), "archivebrowser_ante_back", 1.8)
        return rows
    end

    local items = {}
    local title
    local ante_prefix = Browser.agg_label:match("^ante:(%d+)$")
    if ante_prefix then
        items = ante_items(bucket_set, tonumber(ante_prefix))
        title = (Browser.agg_deck and current_deck or t("aggregate")) .. "  ·  " .. t("ante") .. " " .. ante_prefix
    else
        local bucket = bucket_set[Browser.agg_label]
        if bucket then
            for _, id in ipairs(bucket.order) do items[#items + 1] = bucket.items[id] end
        end
        title = (Browser.agg_deck and current_deck or t("aggregate")) .. "  ·  " .. tostring(Browser.agg_label)
    end

    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
        text_node(title, 0.3, G.C.UI.TEXT_LIGHT, true)
    }}
    item_grid(rows, items, "agg_page", "archivebrowser_agg_prev", "archivebrowser_agg_next")
    G.FUNCS.archivebrowser_agg_back = function()
        Browser.agg_label = nil
        Browser.agg_page = 1
        Browser.reopen()
    end
    rows[#rows + 1] = row_button(t("back"), "archivebrowser_agg_back", 1.8)
    return rows
end

-- One run -> its blinds -> purchases in that blind.
local function run_rows(a)
    local rows = {}
    local runs = a.runs()

    if not Browser.run_id then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            text_node(t("pick_run"), 0.3, G.C.UI.TEXT_LIGHT, true)
        }}
        local pages = math.max(1, math.ceil(#runs / 6))
        Browser.blind_page = math.max(1, math.min(Browser.blind_page or 1, pages))
        local first = ((Browser.blind_page - 1) * 6) + 1
        for i = first, math.min(#runs, first + 5) do
            local run = runs[i]
            local func = "archivebrowser_run_" .. tostring(i)
            G.FUNCS[func] = function()
                Browser.run_id = run.id
                Browser.node_label = nil
                Browser.reopen()
            end
            local label = "#" .. tostring(run.id) .. "  " .. tostring(run.seed or "?") .. "  " .. tostring(run.finished_at or "")
            rows[#rows + 1] = row_button(label, func, 8.6)
        end
        if pages > 1 then
            G.FUNCS.archivebrowser_blind_prev = function()
                Browser.blind_page = math.max(1, (Browser.blind_page or 1) - 1)
                Browser.reopen()
            end
            G.FUNCS.archivebrowser_blind_next = function()
                Browser.blind_page = math.min(pages, (Browser.blind_page or 1) + 1)
                Browser.reopen()
            end
            rows[#rows + 1] = pager(Browser.blind_page, pages, "archivebrowser_blind_prev", "archivebrowser_blind_next")
        end
        return rows
    end

    local run = a.load(Browser.run_id)
    if not run or not run.nodes or #run.nodes == 0 then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = { text_node(t("empty_run"), 0.26) } }
    elseif not Browser.node_label then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            text_node("#" .. tostring(run.id) .. "  " .. tostring(run.seed or ""), 0.3, G.C.UI.TEXT_LIGHT, true)
        }}
        local per_row = 6
        for i = 1, #run.nodes, per_row do
            local line = {}
            for j = i, math.min(#run.nodes, i + per_row - 1) do
                local node = run.nodes[j]
                local func = "archivebrowser_node_" .. tostring(j)
                G.FUNCS[func] = function()
                    Browser.node_label = node.label
                    Browser.node_page = 1
                    Browser.reopen()
                end
                line[#line + 1] = button(tostring(node.label or "?"), func, G.C.BLUE, 1.15, 0.22)
            end
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = line }
        end
    else
        local node
        for _, n in ipairs(run.nodes) do
            if n.label == Browser.node_label then node = n break end
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            text_node("#" .. tostring(run.id) .. "  " .. tostring(Browser.node_label), 0.3, G.C.UI.TEXT_LIGHT, true)
        }}
        local items = node and node_purchase_items(node) or {}
        local tab_row = set_tab_row(items, "blind_set", "archivebrowser_blindset")
        if tab_row then rows[#rows + 1] = tab_row end
        items = filter_by_set(items, "blind_set")
        item_grid(rows, items, "node_page", "archivebrowser_node_prev", "archivebrowser_node_next")
        if #items == 0 then
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = { text_node(t("no_buys"), 0.24) } }
        end
        G.FUNCS.archivebrowser_node_back = function()
            Browser.node_label = nil
            Browser.reopen()
        end
        rows[#rows + 1] = row_button(t("back"), "archivebrowser_node_back", 1.8)
    end

    G.FUNCS.archivebrowser_run_back = function()
        Browser.run_id = nil
        Browser.node_label = nil
        Browser.blind_page = 1
        Browser.reopen()
    end
    rows[#rows + 1] = row_button(t("back"), "archivebrowser_run_back", 1.8)
    return rows
end

local function build_rows()
    local a = api()
    if not a then
        return { { n = G.UIT.R, config = { align = "cm", padding = 0.06 }, nodes = { text_node(t("not_vendor"), 0.28, G.C.RED, true) } } }
    end

    local rows = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
            text_node(t("title"), 0.5, G.C.UI.TEXT_LIGHT, true)
        }},
    }

    local mode_row = {}
    for _, mode in ipairs({ "overview", "blinds" }) do
        local func = "archivebrowser_mode_" .. mode
        G.FUNCS[func] = function()
            Browser.mode = mode
            Browser.page = 1
            Browser.blind_page = 1
            Browser.run_id = nil
            Browser.node_label = nil
            Browser.reopen()
        end
        mode_row[#mode_row + 1] = button(mode == "overview" and t("overview") or t("by_blind"), func,
            Browser.mode == mode and G.C.GREEN or G.C.BLUE, 1.7, 0.26)
    end
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = mode_row }

    local inner
    if Browser.mode == "blinds" then
        local sub = {}
        for _, bm in ipairs({ "aggregate", "run" }) do
            local func = "archivebrowser_blindmode_" .. bm
            G.FUNCS[func] = function()
                Browser.blind_mode = bm
                Browser.run_id = nil
                Browser.node_label = nil
                Browser.agg_label = nil
                Browser.agg_page = 1
                Browser.blind_page = 1
                Browser.reopen()
            end
            sub[#sub + 1] = button(bm == "aggregate" and t("aggregate") or t("per_run"), func,
                (Browser.blind_mode or "aggregate") == bm and G.C.GREEN or G.C.BLUE, 1.5, 0.24)
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = sub }
        inner = (Browser.blind_mode or "aggregate") == "run" and run_rows(a) or aggregate_rows(a)
    else
        inner = overview_rows(a)
    end
    for _, row in ipairs(inner) do rows[#rows + 1] = row end
    return rows
end

function Browser.reopen()
    G.FUNCS.overlay_menu({
        definition = create_UIBox_generic_options({
            back_label = t("back"),
            back_func = "archivebrowser_close",
            minw = 13.4,
            contents = build_rows(),
        })
    })
end

G.FUNCS.archivebrowser_close = function()
    G.FUNCS.exit_overlay_menu()
end

G.FUNCS.archivebrowser_open = function()
    if not api() then
        print("[BalatroArchiveBrowser] " .. t("not_vendor"))
        return
    end
    Browser.mode = Browser.mode or "overview"
    Browser.blind_mode = Browser.blind_mode or "aggregate"
    Browser.page = 1
    Browser.reopen()
end

-- Main-menu entry: the options box (设置/统计数据/...) is where Run Archive puts its own button.
-- This one sits right after it so the two read as a pair. Guarded: if the archive is missing the
-- button still opens and explains what is missing.
local function options_contents_nodes(ui)
    return ui
        and ui.nodes and ui.nodes[1]
        and ui.nodes[1].nodes and ui.nodes[1].nodes[1]
        and ui.nodes[1].nodes[1].nodes and ui.nodes[1].nodes[1].nodes[1]
        and ui.nodes[1].nodes[1].nodes[1].nodes
        or nil
end

local function insert_options_button(ui)
    local contents = options_contents_nodes(ui)
    if type(contents) ~= "table" then return false end
    for _, node in ipairs(contents) do
        if type(node) == "table" and node.config and node.config.button == "archivebrowser_open" then
            return true
        end
    end

    local entry = UIBox_button({
        id = "archivebrowser_options_button",
        button = "archivebrowser_open",
        colour = G.C.BLUE,
        minw = 5,
        label = { t("title") },
        scale = is_zh() and 0.45 or 0.42,
    })

    for i, node in ipairs(contents) do
        if type(node) == "table" and node.config and node.config.button == "runarchive_open" then
            table.insert(contents, i + 1, entry)
            return true
        end
    end
    for i, node in ipairs(contents) do
        if type(node) == "table" and node.config and node.config.button == "high_scores" then
            table.insert(contents, i + 1, entry)
            return true
        end
    end
    contents[#contents + 1] = entry
    return true
end

if type(create_UIBox_options) == "function" then
    local original_create_UIBox_options = create_UIBox_options
    function create_UIBox_options()
        local ui = original_create_UIBox_options()
        pcall(insert_options_button, ui)
        return ui
    end
else
    print("[BalatroArchiveBrowser] create_UIBox_options missing; no menu entry")
end

if SMODS and SMODS.Keybind then
    local ok, err = pcall(function()
        SMODS.Keybind({
            key_pressed = "b",
            event = "pressed",
            action = function()
                if not api() then return end
                Browser.mode = Browser.mode or "overview"
                Browser.reopen()
            end,
        })
    end)
    print("[BalatroArchiveBrowser] keybind B ok=" .. tostring(ok) .. " err=" .. tostring(err))
else
    local original_keypressed = love.keypressed
    function love.keypressed(key, scancode, isrepeat)
        if key == "b" and not isrepeat and G.CONTROLLER and not G.CONTROLLER.text_input_hook
            and not G.OVERLAY_MENU and not G.CONTROLLER.locked
            and (G.STAGE == G.STAGES.MAIN_MENU or G.STAGE == G.STAGES.RUN) and api() then
            G.FUNCS.archivebrowser_open()
            return
        end
        return original_keypressed(key, scancode, isrepeat)
    end
end

print("[BalatroArchiveBrowser] browser active")
