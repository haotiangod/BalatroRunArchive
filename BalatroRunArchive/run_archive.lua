local api = require("balatro_archive_recorder.recorder").api
-- 历史详情里的卡牌与牌型显示沿用 Battle Records 的实现。
-- 这些模块只依赖游戏对象，不依赖 Steamodded，因此仍可在仅装 Lovely 的环境加载。
local preview = require("balatro_run_archive.preview_card")
local joker_view = require("balatro_run_archive.joker_view")
local hand_view = require("balatro_run_archive.hand_view")
local deck_view = require("balatro_run_archive.deck_view")
local function archive() return {runs = api.runs()} end
local function find_run(id) return api.report(id) end

local RunArchive = rawget(_G, "BalatroRunArchive") or {}
_G.BalatroRunArchive = RunArchive

local SETTINGS_FILE = "run-archive-settings.txt"
local function save_settings()
    if not love or not love.filesystem then return end
    pcall(love.filesystem.write, SETTINGS_FILE,
        "count_unplayed_restarts=" .. tostring(RunArchive.count_unplayed_restarts == true))
end
if RunArchive.count_unplayed_restarts == nil then
    local ok, data = pcall(love and love.filesystem and love.filesystem.read or function() end, SETTINGS_FILE)
    RunArchive.count_unplayed_restarts = ok and type(data) == "string"
        and data:match("count_unplayed_restarts=true") ~= nil or false
end

RunArchive.list_page = RunArchive.list_page or 1
RunArchive.detail_id = RunArchive.detail_id or nil
RunArchive.detail_tab = RunArchive.detail_tab or "overview"
RunArchive.archive_tab = RunArchive.archive_tab or "runs"
RunArchive.filter_result = RunArchive.filter_result or "all"
RunArchive.filter_deck = RunArchive.filter_deck or "all"
RunArchive.filter_stake = RunArchive.filter_stake or "all"
RunArchive.sort_mode = RunArchive.sort_mode or "newest"
RunArchive.confirm_clear = RunArchive.confirm_clear or false
RunArchive.final_expanded = RunArchive.final_expanded or {}
-- Which blind node the "by ante" tab is drilled into; nil shows the 1-1 / 1-2 / 1-3 list.
RunArchive.node_id = RunArchive.node_id or nil
RunArchive.node_page = RunArchive.node_page or 1
RunArchive.play_page = RunArchive.play_page or 1
RunArchive.item_page = RunArchive.item_page or 1
RunArchive.play_item_page = RunArchive.play_item_page or 1
-- Page of the whole blind detail screen (12 rows each); the section pagers it replaced no longer
-- exist, but the two fields above stay so old sessions do not error on a nil.
RunArchive.node_detail_page = RunArchive.node_detail_page or 1
RunArchive.hand_list = RunArchive.hand_list or false
RunArchive.hand_page = RunArchive.hand_page or 1
RunArchive.page_jump = RunArchive.page_jump or false
RunArchive.final_pages = RunArchive.final_pages or {}

local LIST_PAGE_SIZE = 5
local DECK_PAGE_SIZE = 6
local FILTER_PAGE_SIZE = 15
local PANEL = HEX("476881")
local SELECTED = HEX("259C79")
-- One blind is normally a handful of hands and a handful of shop actions; 8 per page keeps both
-- sections readable without turning the detail page into a wall of text.
local NODE_LIST_PAGE_SIZE = 8
-- One blind page is twelve rows: title, back, up to four stat rows, two section titles, the
-- three-hand preview and its link, then actions. Anything past that goes to the next page --
-- the overlay has no scroll, so an uncut page simply runs off the bottom of the screen.
local NODE_DETAIL_PAGE_ROWS = 14
-- The "by ante" grid draws three buttons per row, so one row is one ante. A run that stops at
-- ante 8 is 24 nodes = 8 rows and fits one screen; endless runs go to ante 39 (117 nodes = 39
-- rows) and the bottom of the grid lands off-screen with no way to scroll. 24 nodes is therefore
-- one page: an ante-8 run keeps exactly the layout it had before, and endless gets a pager.
-- If 8 rows plus the pager still crowds the bottom edge, lower this to 21 (7 rows).
-- Node buttons hold a label plus a blind name, so they get their own text size instead of the
-- 0.27 / 0.24 that simple_button defaults to. The row height is still minh 0.45, so raising this
-- makes the text bigger without pushing the grid downwards.
local NODE_LABEL_SCALE_ZH = 0.30
local NODE_LABEL_SCALE_OTHER = 0.27
local FINAL_CARD_PAGE_SIZE = 32
local FINAL_CARD_ROW_SIZE = 8
local FINAL_CARD_SCALE = 0.42
local ARCHIVE_VIEW_ID = "runarchive_embedded_view"

-- 游戏每次调用 overlay_menu 都会把整个界面从下方滑上来。第一次打开保留这个动画，
-- 之后的标签页、翻页、详情切换只替换内部的 UIBox，不再重建整个 overlay。
local function show_archive(definition)
    local overlay = G and G.OVERLAY_MENU
    local panel = overlay and overlay.get_UIE_by_ID and overlay:get_UIE_by_ID(ARCHIVE_VIEW_ID)
    if panel and panel.config and panel.config.object then
        panel.config.object:remove()
        panel.config.object = UIBox{ definition = definition, config = { align = "cm", parent = panel } }
        panel.UIBox:recalculate()
        return
    end
    G.FUNCS.overlay_menu({
        definition = {
            n = G.UIT.ROOT,
            config = { align = "cm", colour = G.C.CLEAR, padding = 0 },
            nodes = {{
                n = G.UIT.O,
                config = {
                    id = ARCHIVE_VIEW_ID,
                    object = UIBox{ definition = definition, config = { align = "cm" } }
                }
            }}
        }
    })
end

local function language_key()
    local lang = G and G.SETTINGS and (G.SETTINGS.real_language or G.SETTINGS.language) or nil
    return type(lang) == "string" and lang:lower() or ""
end

local function is_chinese_language()
    return language_key():sub(1, 2) == "zh"
end

local function is_traditional_chinese()
    local lang = language_key()
    if lang:sub(1, 2) ~= "zh" then return false end
    return lang:find("tw", 1, true)
        or lang:find("hk", 1, true)
        or lang:find("mo", 1, true)
        or lang:find("hant", 1, true)
        or lang:find("traditional", 1, true)
end

local function language_group()
    if not is_chinese_language() then return "en" end
    return is_traditional_chinese() and "zh_tw" or "zh_cn"
end

local text = {
    en = {
        archive = "Run History",
        archive_short = "History",
        title = "Run History",
        empty = "No runs recorded yet",
        back = "Back",
        detail = "Details",
        overview = "Overview",
        nodes_tab = "By ante",
        node_chips = "Chips",
        node_hands = "Hands played",
        node_left = "Hands / discards left",
        node_empty = "No node records for this run",
        phase_play = "During the blind",
        phase_shop = "After the blind (shop)",
        hand_play = "Played",
        hand_discard = "Discarded",
        hand_list = "See every hand",
        shop = "Shop",
        shop_packs = "Packs",
        shop_purchased = "Bought",
        shop_rerolls = "Rerolls",
        shop_vouchers = "Vouchers",
        event_buy = "Bought",
        event_sell = "Sold",
        event_use = "Used",
        event_redeem = "Redeemed",
        event_skip = "Skipped",
        event_gain = "got",
        final = "Final State",
        hand_levels = "Hand Levels",
        deck_streak = "Streak",
        fortune_teller_name = "Fortune Teller",
        mult_word = "Mult",
        tarot_cards = "Tarots",
        planet_cards = "Planets",
        spectral_cards = "Spectrals",
        booster_packs = "Boosters",
        purchases_tab = "Purchases",
        hand_level = "Lv.",
        hand_played_count = "played",
        history = "History",
        prev = "Prev",
        next = "Next",
        first_page = "First",
        last_page = "Last",
        jump = "Go to",
        page = "Page ",
        win = "Win",
        loss = "Loss",
        endless_loss = "Win / Endless ended",
        in_progress = "In Progress",
        abandoned = "Abandoned",
        unknown = "Unknown",
        count_unplayed_restarts = "Count unplayed restarts",
        stats = "Runs #1# / Wins #2# / Losses #3# / Streak #4# / Unknown #5#",
        run_no = "Run #",
        deck = "Deck",
        stake = "Stake",
        seed = "Seed",
        copy = "Copy",
        copied = "Copied",
        result = "Result",
        started = "Started",
        finished = "Finished",
        ante = "Ante",
        round = "Round",
        blind = "Blind",
        money = "Money",
        best_hand = "Best hand",
        jokers = "Jokers",
        consumables = "Consumables",
        deck_cards = "Deck cards",
        playing_cards = "Playing cards",
        vouchers = "Vouchers",
        tags = "Tags",
        hands = "Played / discarded",
        events = "Shop / use events",
        none = "None",
        more = " +#1# more",
        show = "Show",
        hide = "Hide",
        section_page = "#1#/#2#",
        play = "Play",
        discard = "Discard",
        buy = "Buy",
        sell = "Sell",
        use = "Use",
        redeem = "Voucher",
        cards = "Cards",
        score = "Score",
        seeded = "Seeded",
        challenge = "Challenge",
        yes = "Yes",
        no = "No",
        record_title = "Record #1#",
        runs_tab = "Runs",
        stats_tab = "Stats",
        filter_result = "Result",
        filter_deck = "Deck",
        filter_stake = "Stake",
        sort = "Sort",
        all = "All",
        sort_newest = "Newest",
        sort_oldest = "Oldest",
        sort_best_score = "Best score",
        sort_farthest_ante = "Farthest ante",
        clear_archive = "Clear history",
        confirm_clear = "Confirm clear",
        cancel_clear = "Cancel",
        total_runs = "Runs",
        win_rate = "Win rate",
        current_streak = "Current streak",
        best_streak = "Best streak",
        highest_stake_streak = "Highest-stake streak",
        farthest_endless = "Farthest endless",
        by_deck = "By deck",
        spades = "Spades",
        hearts = "Hearts",
        clubs = "Clubs",
        diamonds = "Diamonds",
        other_suit = "Other"
    },
    zh_cn = {
        archive = "历史战绩",
        archive_short = "战绩",
        title = "历史战绩",
        empty = "还没有记录到对局",
        back = "返回",
        detail = "详情",
        overview = "概览",
        nodes_tab = "按底注",
        node_chips = "本注得分",
        node_hands = "牌型",
        node_left = "剩余手牌 / 弃牌",
        node_empty = "这一局没有节点记录",
        phase_play = "对局内",
        phase_shop = "商店内",
        hand_play = "出牌",
        hand_discard = "弃牌",
        hand_list = "查看每手",
        shop = "商店",
        shop_packs = "卡包",
        shop_purchased = "购买",
        shop_rerolls = "重掷",
        shop_vouchers = "优惠券",
        event_buy = "购买",
        event_sell = "卖出",
        event_use = "使用",
        event_redeem = "兑换",
        event_skip = "跳过",
        event_gain = "获得",
        final = "最终状态",
        hand_levels = "牌型等级",
        deck_streak = "连胜",
        fortune_teller_name = "占卜师",
        mult_word = "倍率",
        tarot_cards = "塔罗",
        planet_cards = "星球",
        spectral_cards = "幻灵",
        booster_packs = "补充包",
        purchases_tab = "购买",
        hand_level = "等级",
        hand_played_count = "打出",
        history = "历史记录",
        prev = "上一页",
        next = "下一页",
        first_page = "首页",
        last_page = "末页",
        jump = "跳转",
        page = "第 ",
        win = "胜利",
        loss = "失败",
        endless_loss = "胜利 / 无尽止步",
        in_progress = "进行中",
        abandoned = "弃局",
        unknown = "未知",
        count_unplayed_restarts = "未操作盲注的重开计入弃局",
        stats = "总对局 #1# / 胜 #2# / 负 #3# / 连胜 #4# / 未知 #5#",
        run_no = "第 ",
        deck = "卡组",
        stake = "难度",
        seed = "Seed",
        copy = "复制",
        copied = "已复制",
        result = "结果",
        started = "开始",
        finished = "结束",
        ante = "底注",
        round = "回合",
        blind = "盲注",
        money = "金钱",
        best_hand = "最高单手",
        jokers = "小丑牌",
        consumables = "消耗牌",
        deck_cards = "牌组",
        playing_cards = "扑克牌",
        vouchers = "优惠券",
        tags = "标签",
        hands = "出牌 / 弃牌",
        events = "商店 / 用牌事件",
        none = "无",
        more = " 另有 #1# 个",
        show = "展开",
        hide = "收起",
        section_page = "#1#/#2#",
        play = "出牌",
        discard = "弃牌",
        buy = "购买",
        sell = "出售",
        use = "使用",
        redeem = "兑换券",
        cards = "牌",
        score = "得分",
        seeded = "指定 Seed",
        challenge = "挑战",
        yes = "是",
        no = "否",
        record_title = "记录 #1#",
        runs_tab = "对局",
        stats_tab = "统计",
        filter_result = "结果",
        filter_deck = "卡组",
        filter_stake = "难度",
        sort = "排序",
        all = "全部",
        sort_newest = "最新",
        sort_oldest = "最早",
        sort_best_score = "最高分",
        sort_farthest_ante = "最远底注",
        clear_archive = "清空记录",
        confirm_clear = "确认清空",
        cancel_clear = "取消",
        total_runs = "对局数",
        win_rate = "胜率",
        current_streak = "当前连胜",
        best_streak = "最高连胜",
        highest_stake_streak = "最高难度连胜",
        farthest_endless = "最远无尽",
        by_deck = "按卡组",
        spades = "黑桃",
        hearts = "红桃",
        clubs = "梅花",
        diamonds = "方片",
        other_suit = "其他"
    },
    zh_tw = {
        archive = "歷史戰績",
        archive_short = "戰績",
        title = "歷史戰績",
        empty = "還沒有記錄到對局",
        back = "返回",
        detail = "詳情",
        overview = "概覽",
        nodes_tab = "按底注",
        node_chips = "本注得分",
        node_hands = "牌型",
        node_left = "剩餘手牌 / 棄牌",
        node_empty = "這一局沒有節點記錄",
        phase_play = "對局內",
        phase_shop = "商店內",
        hand_play = "出牌",
        hand_discard = "棄牌",
        hand_list = "查看每手",
        shop = "商店",
        shop_packs = "卡包",
        shop_purchased = "購買",
        shop_rerolls = "重擲",
        shop_vouchers = "優惠券",
        event_buy = "購買",
        event_sell = "賣出",
        event_use = "使用",
        event_redeem = "兌換",
        event_skip = "跳過",
        event_gain = "獲得",
        final = "最終狀態",
        hand_levels = "牌型等級",
        deck_streak = "連勝",
        fortune_teller_name = "占卜師",
        mult_word = "倍率",
        tarot_cards = "塔羅",
        planet_cards = "星球",
        spectral_cards = "幻靈",
        booster_packs = "補充包",
        purchases_tab = "購買",
        hand_level = "等級",
        hand_played_count = "打出",
        history = "歷史記錄",
        prev = "上一頁",
        next = "下一頁",
        first_page = "首頁",
        last_page = "末頁",
        jump = "跳轉",
        page = "第 ",
        win = "勝利",
        loss = "失敗",
        endless_loss = "勝利 / 無盡止步",
        in_progress = "進行中",
        abandoned = "棄局",
        unknown = "未知",
        count_unplayed_restarts = "未操作盲注的重開計入棄局",
        stats = "總對局 #1# / 勝 #2# / 負 #3# / 連勝 #4# / 未知 #5#",
        run_no = "第 ",
        deck = "牌組",
        stake = "難度",
        seed = "Seed",
        copy = "複製",
        copied = "已複製",
        result = "結果",
        started = "開始",
        finished = "結束",
        ante = "底注",
        round = "回合",
        blind = "盲注",
        money = "金錢",
        best_hand = "最高單手",
        jokers = "小丑牌",
        consumables = "消耗牌",
        deck_cards = "牌組",
        playing_cards = "撲克牌",
        vouchers = "優惠券",
        tags = "標籤",
        hands = "出牌 / 棄牌",
        events = "商店 / 用牌事件",
        none = "無",
        more = " 另有 #1# 個",
        show = "展開",
        hide = "收起",
        section_page = "#1#/#2#",
        play = "出牌",
        discard = "棄牌",
        buy = "購買",
        sell = "出售",
        use = "使用",
        redeem = "兌換券",
        cards = "牌",
        score = "得分",
        seeded = "指定 Seed",
        challenge = "挑戰",
        yes = "是",
        no = "否",
        record_title = "記錄 #1#",
        runs_tab = "對局",
        stats_tab = "統計",
        filter_result = "結果",
        filter_deck = "牌組",
        filter_stake = "難度",
        sort = "排序",
        all = "全部",
        sort_newest = "最新",
        sort_oldest = "最早",
        sort_best_score = "最高分",
        sort_farthest_ante = "最遠底注",
        clear_archive = "清空記錄",
        confirm_clear = "確認清空",
        cancel_clear = "取消",
        total_runs = "對局數",
        win_rate = "勝率",
        current_streak = "目前連勝",
        best_streak = "最高連勝",
        highest_stake_streak = "最高難度連勝",
        farthest_endless = "最遠無盡",
        by_deck = "按牌組",
        spades = "黑桃",
        hearts = "紅桃",
        clubs = "梅花",
        diamonds = "方片",
        other_suit = "其他"
    }
}

local function loc(key)
    local lang = text[language_group()] or text.en
    return lang[key] or text.en[key] or key
end

local function fill(template, ...)
    local values = { ... }
    return (template or ""):gsub("#(%d+)#", function(i)
        return tostring(values[tonumber(i)] or "")
    end)
end

local poker_hand_names = {
    en = {
        ["Five of a Kind"] = "Five of a Kind",
        Flush = "Flush",
        ["Flush Five"] = "Flush Five",
        ["Flush House"] = "Flush House",
        ["Four of a Kind"] = "Four of a Kind",
        ["Full House"] = "Full House",
        ["High Card"] = "High Card",
        Pair = "Pair",
        ["Royal Flush"] = "Royal Flush",
        Straight = "Straight",
        ["Straight Flush"] = "Straight Flush",
        ["Three of a Kind"] = "Three of a Kind",
        ["Two Pair"] = "Two Pair"
    },
    zh_cn = {
        ["Five of a Kind"] = "五条",
        Flush = "同花",
        ["Flush Five"] = "同花五条",
        ["Flush House"] = "同花葫芦",
        ["Four of a Kind"] = "四条",
        ["Full House"] = "葫芦",
        ["High Card"] = "高牌",
        Pair = "对子",
        ["Royal Flush"] = "皇家同花顺",
        Straight = "顺子",
        ["Straight Flush"] = "同花顺",
        ["Three of a Kind"] = "三条",
        ["Two Pair"] = "两对"
    },
    zh_tw = {
        ["Five of a Kind"] = "五條",
        Flush = "同花",
        ["Flush Five"] = "同花五條",
        ["Flush House"] = "同花葫蘆",
        ["Four of a Kind"] = "四條",
        ["Full House"] = "葫蘆",
        ["High Card"] = "高牌",
        Pair = "對子",
        ["Royal Flush"] = "皇家同花順",
        Straight = "順子",
        ["Straight Flush"] = "同花順",
        ["Three of a Kind"] = "三條",
        ["Two Pair"] = "兩對"
    }
}

local suit_names = {
    en = {
        Spades = "S",
        Hearts = "H",
        Clubs = "C",
        Diamonds = "D"
    },
    zh_cn = {
        Spades = "黑",
        Hearts = "红",
        Clubs = "梅",
        Diamonds = "方"
    },
    zh_tw = {
        Spades = "黑",
        Hearts = "紅",
        Clubs = "梅",
        Diamonds = "方"
    }
}

local rank_short = {
    Ace = "A",
    King = "K",
    Queen = "Q",
    Jack = "J",
    ["10"] = "10",
    ["9"] = "9",
    ["8"] = "8",
    ["7"] = "7",
    ["6"] = "6",
    ["5"] = "5",
    ["4"] = "4",
    ["3"] = "3",
    ["2"] = "2"
}

local suit_order = { Spades = 1, Hearts = 2, Clubs = 3, Diamonds = 4 }
local rank_order = { Ace = 1, King = 2, Queen = 3, Jack = 4, ["10"] = 5, ["9"] = 6, ["8"] = 7, ["7"] = 8, ["6"] = 9, ["5"] = 10, ["4"] = 11, ["3"] = 12, ["2"] = 13 }

local function localized_suit_name(suit)
    if suit == "Spades" then return loc("spades") end
    if suit == "Hearts" then return loc("hearts") end
    if suit == "Clubs" then return loc("clubs") end
    if suit == "Diamonds" then return loc("diamonds") end
    return loc("other_suit")
end

local edition_names = {
    en = { negative = "Negative", foil = "Foil", holo = "Holographic", polychrome = "Polychrome" },
    zh_cn = { negative = "负片", foil = "闪箔", holo = "镭射", polychrome = "多彩" },
    zh_tw = { negative = "負片", foil = "閃箔", holo = "雷射", polychrome = "多彩" }
}

local seal_names = {
    en = { Gold = "Gold Seal", Red = "Red Seal", Blue = "Blue Seal", Purple = "Purple Seal" },
    zh_cn = { Gold = "金蜡封", Red = "红蜡封", Blue = "蓝蜡封", Purple = "紫蜡封" },
    zh_tw = { Gold = "金蠟封", Red = "紅蠟封", Blue = "藍蠟封", Purple = "紫蠟封" }
}

local function number_text(value)
    if value == nil then return "-" end
    if type(number_format) == "function" then
        local ok, result = pcall(number_format, value)
        if ok and result then return tostring(result) end
    end
    return tostring(math.floor(tonumber(value) or 0))
end

local function plain_copy(value, depth)
    depth = depth or 0
    if depth > 8 then return nil end
    if type(value) ~= "table" then return value end

    local out = {}
    for k, v in pairs(value) do
        if type(k) ~= "table" and type(v) ~= "function" and type(v) ~= "userdata" and type(v) ~= "thread" then
            out[k] = plain_copy(v, depth + 1)
        end
    end
    return out
end

-- Booster names are hard-coded English in G.P_CENTERS and the game ships no localised entry for
-- them, so they need a table of their own. Arcana is officially "塔罗" in the Chinese build; the
-- rest follow the usual wording, with Jumbo / Mega as 巨型 / 超大.
local BOOSTER_ZH = {
    ["Arcana Pack"] = "塔罗包",
    ["Jumbo Arcana Pack"] = "巨型塔罗包",
    ["Mega Arcana Pack"] = "超大塔罗包",
    ["Celestial Pack"] = "天体包",
    ["Jumbo Celestial Pack"] = "巨型天体包",
    ["Mega Celestial Pack"] = "超大天体包",
    ["Spectral Pack"] = "幽灵包",
    ["Jumbo Spectral Pack"] = "巨型幽灵包",
    ["Mega Spectral Pack"] = "超大幽灵包",
    ["Standard Pack"] = "标准包",
    ["Jumbo Standard Pack"] = "巨型标准包",
    ["Mega Standard Pack"] = "超大标准包",
    ["Buffoon Pack"] = "小丑包",
    ["Jumbo Buffoon Pack"] = "巨型小丑包",
    ["Mega Buffoon Pack"] = "超大小丑包"
}

local function localized_name(key, set, fallback)
    if type(localize) == "function" then
        -- Booster packs first: the table above is the only place their Chinese names exist.
        if set == "Booster" and fallback and is_chinese_language() and BOOSTER_ZH[fallback] then
            return BOOSTER_ZH[fallback]
        end
        if key and set then
            local ok, result = pcall(localize, { type = "name_text", key = key, set = set })
            if ok and result and result ~= "ERROR" then
                return tostring(result)
            end
        end
    end
    return fallback or key or "?"
end

local function localized_poker_hand(hand_key)
    if not hand_key or hand_key == "" then return "-" end
    if type(localize) == "function" then
        local ok, result = pcall(localize, hand_key, "poker_hands")
        if ok and result and result ~= "ERROR" then
            return tostring(result)
        end
    end
    local names = poker_hand_names[language_group()] or poker_hand_names.en
    return names[hand_key] or tostring(hand_key)
end

local function edition_key(card)
    if not card or type(card.edition) ~= "table" then return nil end
    if card.edition.negative then return "negative" end
    if card.edition.polychrome then return "polychrome" end
    if card.edition.holo then return "holo" end
    if card.edition.foil then return "foil" end
    return nil
end

local function center_data(card)
    local center = card and card.config and card.config.center or nil
    if not center then return nil, nil, nil end
    return center.key or card.config.center_key, center.set or (card.ability and card.ability.set), center.name or card.ability and card.ability.name
end

local function localized_blind(item)
    if not item then return "-" end
    -- Runs recorded before the skip fix have no blind_key; small/big blind are the only two that
    -- can be skipped, so the slot is enough to name them (and old rows pick up the fixed names).
    local key = item.blind_key
    if not key and item.skipped then
        if tonumber(item.slot) == 2 then key = "bl_big"
        elseif tonumber(item.slot) == 1 then key = "bl_small" end
    end
    return localized_name(key, "Blind", item.blind_name or item.blind_fallback)
end

local function localized_deck(run)
    if not run then return "-" end
    return localized_name(run.deck_key, run.deck_set or "Back", run.deck_name or run.deck_key or "-")
end

local function stake_center(value)
    local stakes = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Stake
    return stakes and stakes[tonumber(value) or value]
end

local function localized_stake(run)
    if not run or not run.stake then return "-" end
    local center = stake_center(run.stake)
    if center then
        return localized_name(center.key, center.set or "Stake", center.name)
    end
    return loc("stake") .. " " .. tostring(run.stake)
end

local unplayed_cache = {}

-- 旧记录没有 unplayed 字段，按有没有盲注节点推断：一个节点都没有说明只是看了盲注选择页。
local function run_is_unplayed(run)
    if not run then return false end
    if run.result ~= "abandoned" then return false end
    if run.unplayed ~= nil then return run.unplayed == true end
    local key = tostring(run.id)
    if unplayed_cache[key] ~= nil then return unplayed_cache[key] end
    local report = api.report(run.id)
    local inferred = type(report) == "table" and type(report.nodes) == "table" and #report.nodes == 0 or false
    unplayed_cache[key] = inferred
    return inferred
end

local function run_is_hidden(run)
    return run_is_unplayed(run) and not RunArchive.count_unplayed_restarts
end

local function result_label(run)
    if not run then return "-" end
    local result = run.result or run.status or "in_progress"
    if result == "abandoned" then return loc("abandoned") end
    if result == "unknown" then return loc("unknown") end
    return loc(result)
end

local function format_card(item)
    if not item then return "?" end
    local lang = language_group()
    local base = nil
    if item.rank and item.suit then
        local suits = suit_names[lang] or suit_names.en
        base = (rank_short[tostring(item.rank)] or tostring(item.rank)) .. (suits[item.suit] or tostring(item.suit))
    else
        base = localized_name(item.key, item.set, item.fallback)
    end

    local extras = {}
    if item.enhancement_key and item.enhancement_set == "Enhanced" then
        extras[#extras + 1] = localized_name(item.enhancement_key, item.enhancement_set, item.enhancement_name)
    end
    if item.edition then
        local editions = edition_names[lang] or edition_names.en
        extras[#extras + 1] = editions[item.edition] or item.edition
    end
    if item.seal then
        local seals = seal_names[lang] or seal_names.en
        extras[#extras + 1] = seals[item.seal] or tostring(item.seal)
    end

    if #extras > 0 then
        return base .. " [" .. table.concat(extras, ", ") .. "]"
    end
    return base
end

local function format_card_list(cards, limit)
    if type(cards) ~= "table" or #cards == 0 then return loc("none") end
    limit = limit or #cards
    local parts = {}
    for i = 1, math.min(#cards, limit) do
        parts[#parts + 1] = format_card(cards[i])
    end
    if #cards > limit then
        parts[#parts + 1] = fill(loc("more"), #cards - limit)
    end
    return table.concat(parts, ", ")
end

local function format_key_list(items, set, limit)
    if type(items) ~= "table" or #items == 0 then return loc("none") end
    limit = limit or #items
    local parts = {}
    for i = 1, math.min(#items, limit) do
        local item = items[i]
        parts[#parts + 1] = localized_name(item.key, item.set or set, item.fallback)
    end
    if #items > limit then
        parts[#parts + 1] = fill(loc("more"), #items - limit)
    end
    return table.concat(parts, ", ")
end

local function hand_line(entry)
    if not entry then return "" end
    local kind = loc(entry.kind or "play")
    local hand = entry.hand_key and (" / " .. localized_poker_hand(entry.hand_key)) or ""
    local cards = format_card_list(entry.cards, 8)
    return kind .. hand .. ": " .. cards
end

local function event_line(entry)
    if not entry then return "" end
    local kind = loc(entry.kind or "use")
    local card = entry.card and format_card(entry.card) or ""
    return kind .. ": " .. card
end

local text_node
local label_colour
local secondary_colour
local simple_button

local function front_from_archive_card(item)
    if not item or not G or not G.P_CARDS then return nil end
    if item.card_key and G.P_CARDS[item.card_key] then
        return G.P_CARDS[item.card_key]
    end
    if item.card_state and item.card_state.save_fields and item.card_state.save_fields.card then
        local key = item.card_state.save_fields.card
        if G.P_CARDS[key] then return G.P_CARDS[key] end
    end
    local base = item.base
    if not base and item.rank and item.suit then
        base = { value = item.rank, suit = item.suit }
    end
    if base then
        for _, value in pairs(G.P_CARDS) do
            if value and value.suit == base.suit and value.value == base.value then
                return value
            end
        end
    end
    return G.P_CARDS.empty
end

local function center_from_archive_card(item, fallback_set)
    if not item or not G or not G.P_CENTERS then return nil end
    local key = item.center_key or item.enhancement_key or item.key
    if (not key or not G.P_CENTERS[key]) and item.card_state and item.card_state.save_fields then
        key = item.card_state.save_fields.center
    end
    if key and G.P_CENTERS[key] then return G.P_CENTERS[key] end
    if fallback_set == "Voucher" and G.P_CENTERS.v_blank then return G.P_CENTERS.v_blank end
    return G.P_CENTERS.c_base
end

local function edition_table_from_key(key)
    if not key then return nil end
    return { [key] = true, type = key }
end

local function archive_card_state_value(item, key)
    if item and item.card_state and item.card_state[key] ~= nil then
        return item.card_state[key]
    end
    return nil
end

local function create_archive_card(item, scale, fallback_set)
    if type(item) ~= "table" or not Card or not G or not G.P_CENTERS then return nil end
    scale = scale or FINAL_CARD_SCALE

    local center = center_from_archive_card(item, fallback_set)
    if not center then return nil end

    local front = nil
    if center.set ~= "Joker" and center.set ~= "Voucher" and center.set ~= "Tarot" and center.set ~= "Planet" and center.set ~= "Spectral" then
        front = front_from_archive_card(item)
    end

    local params = archive_card_state_value(item, "params")
    params = type(params) == "table" and plain_copy(params) or {}
    params.bypass_discovery_center = true
    params.bypass_discovery_ui = true
    params.bypass_lock = true
    params.bypass_back = params.bypass_back or G.P_CENTERS.b_red.pos
    if center.set ~= "Joker" and center.set ~= "Voucher" and params.playing_card == nil then
        params.playing_card = archive_card_state_value(item, "playing_card") or item.playing_card or true
    end

    local card = Card(0, 0, G.CARD_W * scale, G.CARD_H * scale, front, center, params)
    if not card then return nil end

    local ability = archive_card_state_value(item, "ability")
    local base = archive_card_state_value(item, "base") or item.base
    local edition = archive_card_state_value(item, "edition") or edition_table_from_key(item.edition)

    if ability then card.ability = plain_copy(ability) end
    if base then card.base = plain_copy(base) end
    if edition then card.edition = plain_copy(edition) end
    card.seal = archive_card_state_value(item, "seal") or item.seal
    card.debuff = archive_card_state_value(item, "debuff") or item.debuff
    card.pinned = archive_card_state_value(item, "pinned") or item.pinned
    -- History cards always face up. The save can carry facing / sprite_facing = "back" (a shop
    -- shelf or an unopened pack at the moment it was captured). sprite_facing controls the art;
    -- facing gates Card:hover, which is what builds the tooltip -- leaving facing = "back" shows
    -- the front art but silently drops the tooltip.
    card.facing = "front"
    card.sprite_facing = "front"

    card.states.hover.can = true
    card.states.drag.can = false
    card.states.click.can = false
    card.states.collide.can = true
    return card
end

local function final_section_page_count(items)
    return math.max(1, math.ceil(#(items or {}) / FINAL_CARD_PAGE_SIZE))
end

local function clamp_final_section_page(key, items)
    RunArchive.final_pages[key] = RunArchive.final_pages[key] or 1
    local pages = final_section_page_count(items)
    RunArchive.final_pages[key] = math.max(1, math.min(RunArchive.final_pages[key], pages))
    return pages, RunArchive.final_pages[key]
end

local function reopen_detail_overlay()
    if G and G.FUNCS and G.FUNCS.overlay_menu then
        show_archive(create_UIBox_run_archive_detail())
    end
end

local function archive_card_base(item)
    if not item then return nil end
    local base = archive_card_state_value(item, "base") or item.base
    if type(base) == "table" then return base end
    if item.rank or item.suit then return { value = item.rank, suit = item.suit } end
    return nil
end

local function archive_card_suit(item)
    local base = archive_card_base(item)
    return (base and base.suit) or (item and item.suit) or "Other"
end

local function archive_card_rank(item)
    local base = archive_card_base(item)
    return (base and (base.value or base.id)) or (item and item.rank) or ""
end

local function sorted_deck_items(items)
    local sorted = {}
    if type(items) ~= "table" then return sorted end
    for _, item in ipairs(items) do sorted[#sorted + 1] = item end
    table.sort(sorted, function(a, b)
        local suit_a = archive_card_suit(a)
        local suit_b = archive_card_suit(b)
        local suit_rank_a = suit_order[suit_a] or 99
        local suit_rank_b = suit_order[suit_b] or 99
        if suit_rank_a ~= suit_rank_b then return suit_rank_a < suit_rank_b end

        local rank_a = archive_card_rank(a)
        local rank_b = archive_card_rank(b)
        local rank_sort_a = rank_order[tostring(rank_a)] or 99
        local rank_sort_b = rank_order[tostring(rank_b)] or 99
        if rank_sort_a ~= rank_sort_b then return rank_sort_a < rank_sort_b end

        return format_card(a) < format_card(b)
    end)
    return sorted
end

local function create_archive_card_rows(items, section_key, fallback_set)
    if type(items) ~= "table" or #items == 0 or not CardArea or not Card then return nil end

    local display_items = section_key == "deck" and sorted_deck_items(items) or items
    local pages, page = clamp_final_section_page(section_key, display_items)
    local start_i = ((page - 1) * FINAL_CARD_PAGE_SIZE) + 1
    local end_i = math.min(#display_items, start_i + FINAL_CARD_PAGE_SIZE - 1)
    local outer_rows = {}
    local row_cards = {}
    local current_suit = nil

    local function add_suit_header(suit)
        outer_rows[#outer_rows + 1] = { n = G.UIT.R, config = { align = "cl", padding = 0.015 }, nodes = {
            { n = G.UIT.C, config = { align = "cl", minw = 10.2, padding = 0.02 }, nodes = {
                text_node(localized_suit_name(suit), is_chinese_language() and 0.24 or 0.21, label_colour(), true)
            }}
        }}
    end

    local function flush_row()
        if #row_cards == 0 then return true end
        local created_cards = {}
        for _, item in ipairs(row_cards) do
            local card = create_archive_card(item, FINAL_CARD_SCALE, fallback_set)
            if not card then
                for _, created in ipairs(created_cards) do
                    created:remove()
                end
                return false
            end
            created_cards[#created_cards + 1] = card
        end

        local area_width = math.max(1.2, math.min(10.2, 0.45 + #created_cards * G.CARD_W * FINAL_CARD_SCALE * 1.55))
        local area_height = G.CARD_H * FINAL_CARD_SCALE * 1.18
        local area = CardArea(
            0, 0,
            area_width,
            area_height,
            { card_limit = #created_cards, type = "title_2", view_deck = true, highlight_limit = 0, card_w = G.CARD_W * FINAL_CARD_SCALE, draw_layers = { "card" } }
        )

        for _, card in ipairs(created_cards) do
            card.T.x = area.T.x + area.T.w / 2
            card.T.y = area.T.y
            area:emplace(card, nil, card.facing == "back")
        end

        outer_rows[#outer_rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.015 }, nodes = {
            { n = G.UIT.O, config = { object = area, can_collide = true } }
        }}
        row_cards = {}
        return true
    end

    for i = start_i, end_i do
        local item = display_items[i]
        if section_key == "deck" then
            local suit = archive_card_suit(item)
            if suit ~= current_suit then
                if not flush_row() then return nil end
                add_suit_header(suit)
                current_suit = suit
            end
        end

        row_cards[#row_cards + 1] = item
        if #row_cards == FINAL_CARD_ROW_SIZE or i == end_i then
            if not flush_row() then return nil end
        end
    end

    if pages > 1 then
        local prev_func = "runarchive_" .. section_key .. "_prev"
        local next_func = "runarchive_" .. section_key .. "_next"
        G.FUNCS[prev_func] = function()
            RunArchive.final_pages[section_key] = (RunArchive.final_pages[section_key] or 1) - 1
            clamp_final_section_page(section_key, display_items)
            reopen_detail_overlay()
        end
        G.FUNCS[next_func] = function()
            RunArchive.final_pages[section_key] = (RunArchive.final_pages[section_key] or 1) + 1
            clamp_final_section_page(section_key, display_items)
            reopen_detail_overlay()
        end
        outer_rows[#outer_rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
            simple_button(loc("prev"), prev_func, page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
            { n = G.UIT.C, config = { align = "cm", minw = 1.2, padding = 0.03 }, nodes = {
                text_node(fill(loc("section_page"), page, pages), 0.22, secondary_colour(), true)
            }},
            simple_button(loc("next"), next_func, page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2)
        }}
    end

    if #outer_rows == 0 then return nil end
    return { n = G.UIT.R, config = {
        align = "cm",
        padding = 0.04,
        r = 0.08,
        colour = G.C.UI.TRANSPARENT_DARK,
        minw = 10.6,
        minh = math.max(0.9, (G.CARD_H * FINAL_CARD_SCALE * 1.16) * math.min(4, #outer_rows))
    }, nodes = {
        { n = G.UIT.C, config = { align = "cm", padding = 0.02 }, nodes = outer_rows }
    }}
end

local function is_win_result(result)
    return result == "win" or result == "endless_loss"
end

local function compute_stats(runs)
    local stats = {
        total = 0,
        finished = 0,
        wins = 0,
        losses = 0,
        unknown = 0,
        win_rate = 0,
        win_rate_all = 0,
        current_streak = 0,
        best_streak = 0,
        best_hand = 0,
        furthest_ante = 0,
        farthest_endless_ante = 0,
        highest_stake = nil,
        highest_stake_streak = 0,
        deck_rows = {}
    }
    if type(runs) ~= "table" then return stats end

    -- An in-progress run is its own state: it stays in the list, but it does not enter the stats.
    -- Counting it as "unknown" made the header read one run more than the archive had actually
    -- finished, and blurred "still playing" with "gave up" (user decision, 2026-12-06).
    local counted = {}
    for _, run in ipairs(runs) do
        if run.status ~= "in_progress" and run.result ~= "in_progress" then
            counted[#counted + 1] = run
        end
    end
    stats.total = #counted
    local deck_stats = {}
    local highest_stake_value = nil
    for _, run in ipairs(counted) do
        local stake_value = tonumber(run.stake)
        if stake_value and (not highest_stake_value or stake_value > highest_stake_value) then
            highest_stake_value = stake_value
            stats.highest_stake = run.stake
        end
    end

    local high_streak = 0
    for i = #counted, 1, -1 do
        local run = counted[i]
        local result = run.result
        local won = is_win_result(result)
        local lost = result == "loss" or result == "abandoned"
        local deck_key = run.deck_key or run.deck_name or "-"
        -- A bucket is created for every run, including unknown ones, so the second rate below can
        -- count them in the denominator. Rows with no finished run are dropped after the loop, which
        -- keeps the list meaning what it did before: decks you have actually completed a run on.
        deck_stats[deck_key] = deck_stats[deck_key] or { key = run.deck_key, name = localized_deck(run), wins = 0, total = 0, unknown = 0 }

        if won or lost then
            stats.finished = stats.finished + 1
            deck_stats[deck_key].total = deck_stats[deck_key].total + 1
            if won then deck_stats[deck_key].wins = deck_stats[deck_key].wins + 1 end
        else
            deck_stats[deck_key].unknown = deck_stats[deck_key].unknown + 1
        end

        if won then
            stats.wins = stats.wins + 1
            stats.current_streak = stats.current_streak + 1
            stats.best_streak = math.max(stats.best_streak, stats.current_streak)
        elseif lost then
            stats.losses = stats.losses + 1
            stats.current_streak = 0
        else
            -- Neither a win nor a loss: abandoned, still in progress, or a result written by an older
            -- build. Counting all of them here keeps total = wins + losses + unknown, which is what
            -- the header line promises.
            stats.unknown = stats.unknown + 1
            -- Unknown result: not a loss, but the streak still breaks (user decision, 2026-12-01).
            stats.current_streak = 0
        end

        if stats.highest_stake ~= nil and tostring(run.stake) == tostring(stats.highest_stake) then
            if won then
                high_streak = high_streak + 1
                stats.highest_stake_streak = math.max(stats.highest_stake_streak, high_streak)
            elseif lost or result == "abandoned" then
                high_streak = 0
            end
        end

        local final_ante = tonumber(run.final_ante) or 0
        local win_ante = tonumber(run.win_ante) or 8
        stats.best_hand = math.max(stats.best_hand, tonumber(run.best_hand_score) or 0)
        stats.furthest_ante = math.max(stats.furthest_ante, final_ante)
        if final_ante > win_ante or run.endless_reached then
            stats.farthest_endless_ante = math.max(stats.farthest_endless_ante, final_ante)
        end
    end

    -- Two rates, same numerator. The first only counts runs that reached an end (win or loss); the
    -- second treats every unknown result as a loss, so abandoned runs pull the number down.
    local function rate_of(wins, games)
        return games > 0 and math.floor((wins * 1000 / games) + 0.5) / 10 or 0
    end
    -- Per-deck streak: consecutive wins inside that deck's own sequence (a run of another deck in
    -- between does not break it). Best value per deck, chronological order.
    for _, run in ipairs(counted) do
        local row = deck_stats[run.deck_key or run.deck_name or "-"]
        if row then
            if is_win_result(run.result) then
                row.streak_run = (row.streak_run or 0) + 1
                if row.streak_run > (row.streak or 0) then row.streak = row.streak_run end
            else
                row.streak_run = 0
            end
        end
    end
    stats.win_rate = rate_of(stats.wins, stats.finished)
    stats.win_rate_all = rate_of(stats.wins, stats.finished + stats.unknown)
    for _, row in pairs(deck_stats) do
        if row.total > 0 then
            row.rate = rate_of(row.wins, row.total)
            row.rate_all = rate_of(row.wins, row.total + row.unknown)
            stats.deck_rows[#stats.deck_rows + 1] = row
        end
    end
    table.sort(stats.deck_rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        if a.rate ~= b.rate then return a.rate > b.rate end
        return tostring(a.name) < tostring(b.name)
    end)

    return stats
end

function text_node(value, scale, colour, shadow)
    return { n = G.UIT.T, config = { text = tostring(value or ""), scale = scale or 0.32, colour = colour or G.C.UI.TEXT_LIGHT, shadow = shadow ~= false } }
end

function label_colour()
    return G.C.MONEY or G.C.GOLD or G.C.UI.TEXT_LIGHT
end

function secondary_colour()
    return G.C.UI.TEXT_LIGHT or G.C.WHITE
end

-- A passive sprite keeps previews independent of live Card state and input handling.
local function preview_icon(center, height)
    if not center or type(center.pos) ~= "table" or not center.pos.x or not center.pos.y then return end
    local chip = center.set == "Stake"
    local atlas_name = center.atlas or (chip and "chips") or (center.set == "Back" and "centers") or center.set
    local atlas = G.ASSET_ATLAS[atlas_name]
    if not atlas then return end
    local sprite = Sprite(0, 0, chip and height or height * 0.74, height, atlas, center.pos)
    sprite.states.collide.can = false
    sprite.states.drag.can = false
    return {n = G.UIT.O, config = {object = sprite}}
end

local function short_name(name, limit)
    local width, last = 0, 0
    for char in name:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        width = width + (#char > 1 and 2 or 1)
        if width > limit then return name:sub(1, last) .. "…" end
        last = last + #char
    end
    return name
end

local function row_text(left, right, scale)
    return { n = G.UIT.R, config = { align = "cm", padding = 0.025 }, nodes = {
        { n = G.UIT.C, config = { align = "cr", minw = 2.35, maxw = 2.35, padding = 0.02 }, nodes = {
            text_node(left, scale or 0.28, label_colour(), true)
        }},
        { n = G.UIT.C, config = { align = "cl", minw = 8.4, maxw = 8.4, padding = 0.02 }, nodes = {
            text_node(right, scale or 0.28, G.C.UI.TEXT_LIGHT, true)
        }}
    }}
end

-- Same two columns as row_text, with a small button in a third one. The value column shrinks so the
-- row keeps the width row_text had; the seed is eight characters and never needs 8.4.
local function row_text_action(left, right, action_label, func, scale)
    return { n = G.UIT.R, config = { align = "cm", padding = 0.025 }, nodes = {
        { n = G.UIT.C, config = { align = "cr", minw = 2.35, maxw = 2.35, padding = 0.02 }, nodes = {
            text_node(left, scale or 0.28, label_colour(), true)
        }},
        { n = G.UIT.C, config = { align = "cl", minw = 6.55, maxw = 6.55, padding = 0.02 }, nodes = {
            text_node(right, scale or 0.28, G.C.UI.TEXT_LIGHT, true)
        }},
        { n = G.UIT.C, config = { align = "cl", minw = 1.65, maxw = 1.65, padding = 0.02 }, nodes = {
            simple_button(action_label, func, G.C.BLUE, 1.05, 0.22)
        }}
    }}
end

function simple_button(label, button, colour, minw, scale, id, ref_value)
    return { n = G.UIT.C, config = {
        align = "cm",
        padding = 0.05,
        r = 0.08,
        hover = true,
        shadow = true,
        colour = colour or G.C.BLUE,
        button = button,
        id = id,
        ref_value = ref_value,
        minw = minw or 1.25,
        minh = 0.45
    }, nodes = {
        text_node(label, scale or (is_chinese_language() and 0.27 or 0.24), G.C.UI.TEXT_LIGHT, true)
    }}
end

local function two_line_cell(primary, secondary, minw, scale, primary_colour, secondary_col)
    return { n = G.UIT.C, config = { align = "cl", minw = minw, maxw = minw, padding = 0.04 }, nodes = {
        { n = G.UIT.R, config = { align = "cl", padding = 0 }, nodes = {
            text_node(primary, scale, primary_colour or G.C.UI.TEXT_LIGHT, true)
        }},
        { n = G.UIT.R, config = { align = "cl", padding = 0.005 }, nodes = {
            text_node(secondary, scale * 0.82, secondary_col or secondary_colour(), true)
        }}
    }}
end

local result_filter_order = { "all", "win", "loss", "endless_loss", "in_progress", "abandoned" }
local sort_order = { "newest", "oldest", "best_score", "farthest_ante" }

local function filter_result_label(value)
    if value == "all" then return loc("all") end
    return loc(value or "all")
end

local function sort_label(value)
    return loc("sort_" .. tostring(value or "newest"))
end

local function deck_filter_value(run)
    return tostring(run and (run.deck_key or run.deck_name or "-") or "-")
end

local function stake_filter_value(run)
    return tostring(run and (run.stake or "-") or "-")
end

local function sorted_filter_options(options)
    table.sort(options, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if a.label ~= b.label then return a.label < b.label end
        return a.value < b.value
    end)
    table.insert(options, 1, {value = "all", label = loc("all")})
    return options
end

local function deck_filter_options(runs)
    local options = {}
    local seen = { all = true }
    local pool = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Back or {}
    for _, center in ipairs(pool) do
        local value = center.key
        if value and not center.omit and not seen[value] then
            seen[value] = true
            options[#options + 1] = {
                value = value,
                label = localized_name(value, "Back", center.name or value),
                center = center,
                order = tonumber(center.order) or math.huge
            }
        end
    end
    if type(runs) == "table" then
        for _, run in ipairs(runs) do
            local value = deck_filter_value(run)
            if not seen[value] then
                seen[value] = true
                local center = G.P_CENTERS[run.deck_key]
                options[#options + 1] = { value = value, label = localized_deck(run), center = center,
                    order = tonumber(center and center.order) or math.huge }
            end
        end
    end
    return sorted_filter_options(options)
end

local function stake_filter_options(runs)
    local options = {}
    local seen = { all = true }
    local pool = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Stake or {}
    for index, center in ipairs(pool) do
        local value = tostring(index)
        if not center.omit and not seen[value] then
            seen[value] = true
            options[#options + 1] = {
                value = value,
                label = localized_name(center.key, "Stake", center.name or center.key),
                center = center,
                order = tonumber(center.order) or index
            }
        end
    end
    if type(runs) == "table" then
        for _, run in ipairs(runs) do
            local value = stake_filter_value(run)
            if not seen[value] then
                seen[value] = true
                options[#options + 1] = { value = value, label = localized_stake(run), center = stake_center(run.stake),
                    order = tonumber(value) or math.huge }
            end
        end
    end
    return sorted_filter_options(options)
end

local function option_label(options, value)
    for _, option in ipairs(options or {}) do
        if tostring(option.value) == tostring(value) then return option.label end
    end
    return loc("all")
end

local function option_exists(options, value)
    for _, option in ipairs(options or {}) do
        if tostring(option.value) == tostring(value) then return true end
    end
    return false
end

local function list_contains(list, value)
    for _, item in ipairs(list or {}) do
        if tostring(item) == tostring(value) then return true end
    end
    return false
end

local function normalize_archive_filters(runs)
    if not list_contains(result_filter_order, RunArchive.filter_result) then RunArchive.filter_result = "all" end
    if not list_contains(sort_order, RunArchive.sort_mode) then RunArchive.sort_mode = "newest" end
    if not option_exists(deck_filter_options(runs), RunArchive.filter_deck) then RunArchive.filter_deck = "all" end
    if not option_exists(stake_filter_options(runs), RunArchive.filter_stake) then RunArchive.filter_stake = "all" end
end

local function cycle_option(current, options)
    if type(options) ~= "table" or #options == 0 then return "all" end
    local index = 1
    for i, option in ipairs(options) do
        if tostring(option.value) == tostring(current) then
            index = i
            break
        end
    end
    return options[(index % #options) + 1].value
end

local function filtered_sorted_runs(runs)
    local out = {}
    if type(runs) ~= "table" then return out end

    for _, run in ipairs(runs) do
        local include = true
        if RunArchive.filter_result ~= "all" then
            include = tostring(run.result or run.status or "in_progress") == tostring(RunArchive.filter_result)
        end
        if include and RunArchive.filter_deck ~= "all" then
            include = deck_filter_value(run) == tostring(RunArchive.filter_deck)
        end
        if include and RunArchive.filter_stake ~= "all" then
            include = stake_filter_value(run) == tostring(RunArchive.filter_stake)
        end
        if include then out[#out + 1] = run end
    end

    table.sort(out, function(a, b)
        local mode = RunArchive.sort_mode or "newest"
        if mode == "oldest" then return (tonumber(a.id) or 0) < (tonumber(b.id) or 0) end
        if mode == "best_score" then
            local av = tonumber(a.best_hand_score) or 0
            local bv = tonumber(b.best_hand_score) or 0
            if av ~= bv then return av > bv end
        elseif mode == "farthest_ante" then
            local av = tonumber(a.final_ante) or 0
            local bv = tonumber(b.final_ante) or 0
            if av ~= bv then return av > bv end
        end
        return (tonumber(a.id) or 0) > (tonumber(b.id) or 0)
    end)

    return out
end

local function visible_runs()
    local a = archive()
    local runs = a and a.runs or {}
    local shown = {}
    for _, run in ipairs(runs) do
        if not run_is_hidden(run) then shown[#shown + 1] = run end
    end
    normalize_archive_filters(shown)
    return filtered_sorted_runs(shown)
end

local function page_count()
    local total = #visible_runs()
    return math.max(1, math.ceil(total / LIST_PAGE_SIZE))
end

local function clamp_page()
    local pages = page_count()
    RunArchive.list_page = math.max(1, math.min(RunArchive.list_page or 1, pages))
    return pages
end

local function reopen_archive()
    if G and G.FUNCS and G.FUNCS.overlay_menu then
        show_archive(create_UIBox_run_archive())
    end
end

G.FUNCS.runarchive_toggle_unplayed = function()
    RunArchive.count_unplayed_restarts = not RunArchive.count_unplayed_restarts
    save_settings()
    RunArchive.list_page = 1
    reopen_archive()
end

G.FUNCS.runarchive_prev_page = function()
    RunArchive.list_page = (RunArchive.list_page or 1) - 1
    clamp_page()
    reopen_archive()
end

G.FUNCS.runarchive_next_page = function()
    RunArchive.list_page = (RunArchive.list_page or 1) + 1
    clamp_page()
    reopen_archive()
end

G.FUNCS.runarchive_first_page = function()
    RunArchive.list_page = 1
    clamp_page()
    reopen_archive()
end

G.FUNCS.runarchive_last_page = function()
    RunArchive.list_page = page_count()
    clamp_page()
    reopen_archive()
end

-- Jump-to-page panel: shows one button per page, 10 per row, current page in green.
local function page_jump_rows(rows, pages, page)
    local nodes = {}
    for n = 1, pages do
        nodes[#nodes + 1] = simple_button(tostring(n), "runarchive_jump_page",
            n == page and G.C.GREEN or G.C.BLUE, 1.0, nil, tostring(n))
        if #nodes == 10 then
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = nodes }
            nodes = {}
        end
    end
    if #nodes > 0 then
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = nodes }
    end
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
        simple_button(loc("back"), "runarchive_toggle_page_jump", G.C.UI.BACKGROUND_INACTIVE, 1.4)
    }}
end

G.FUNCS.runarchive_toggle_page_jump = function()
    RunArchive.page_jump = not RunArchive.page_jump
    RunArchive.filter_open = nil
    reopen_archive()
end

G.FUNCS.runarchive_jump_page = function(e)
    local n = tonumber(e and e.config and e.config.id)
    if n then RunArchive.list_page = n end
    RunArchive.page_jump = false
    clamp_page()
    reopen_archive()
end

G.FUNCS.runarchive_tab_runs = function()
    RunArchive.archive_tab = "runs"
    RunArchive.confirm_clear = false
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    reopen_archive()
end

G.FUNCS.runarchive_tab_stats = function()
    RunArchive.archive_tab = "stats"
    RunArchive.confirm_clear = false
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    reopen_archive()
end

G.FUNCS.runarchive_tab_purchases = function()
    RunArchive.archive_tab = "purchases"
    RunArchive.confirm_clear = false
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    RunArchive.purchase_page = 1
    reopen_archive()
end

G.FUNCS.runarchive_cycle_result = function()
    local options = {}
    for _, value in ipairs(result_filter_order) do options[#options + 1] = { value = value, label = filter_result_label(value) } end
    RunArchive.filter_result = cycle_option(RunArchive.filter_result or "all", options)
    RunArchive.list_page = 1
    RunArchive.confirm_clear = false
    reopen_archive()
end

G.FUNCS.runarchive_cycle_deck = function()
    local a = archive()
    RunArchive.filter_deck = cycle_option(RunArchive.filter_deck or "all", deck_filter_options(a and a.runs or {}))
    RunArchive.list_page = 1
    RunArchive.confirm_clear = false
    reopen_archive()
end

G.FUNCS.runarchive_cycle_stake = function()
    local a = archive()
    RunArchive.filter_stake = cycle_option(RunArchive.filter_stake or "all", stake_filter_options(a and a.runs or {}))
    RunArchive.list_page = 1
    RunArchive.confirm_clear = false
    reopen_archive()
end

G.FUNCS.runarchive_cycle_sort = function()
    local options = {}
    for _, value in ipairs(sort_order) do options[#options + 1] = { value = value, label = sort_label(value) } end
    RunArchive.sort_mode = cycle_option(RunArchive.sort_mode or "newest", options)
    RunArchive.list_page = 1
    RunArchive.confirm_clear = false
    reopen_archive()
end

G.FUNCS.runarchive_clear_request = function()
    local a = archive()
    if not a or #(a.runs or {}) == 0 then return end
    RunArchive.confirm_clear = true
    reopen_archive()
end

G.FUNCS.runarchive_clear_cancel = function()
    RunArchive.confirm_clear = false
    reopen_archive()
end

G.FUNCS.runarchive_clear_confirm = function()
    api.clear()
    RunArchive.detail_id = nil
    RunArchive.list_page = 1
    RunArchive.confirm_clear = false
    reopen_archive()
end

local function create_run_row(run)
    local detail_func = "runarchive_detail_" .. tostring(run.id)
    G.FUNCS[detail_func] = function()
        RunArchive.detail_id = run.id
        RunArchive.detail_tab = "overview"
        RunArchive.seed_copied_id = nil -- a different run starts with an un-copied button
        RunArchive.node_id = nil -- a different run never keeps the previous node selection
        RunArchive.node_page = 1 -- ...nor its page
        show_archive(create_UIBox_run_archive_detail())
    end

    local scale = is_chinese_language() and 0.26 or 0.23
    local result_colour = (run.result == "win" or run.result == "endless_loss") and G.C.GREEN
        or (run.result == "loss" and G.C.RED or G.C.ORANGE)
    local deck = localized_deck(run)
    local stake = localized_stake(run)
    local summary = two_line_cell(short_name(deck, 18) .. " / " .. short_name(stake, 16),
        run.started_at or "-", 4.8, scale)
    local deck_icon = preview_icon(G.P_CENTERS[run.deck_key], 0.64)
    if deck_icon then
        summary = {n = G.UIT.C, config = {align = "cl", padding = 0.04}, nodes = {deck_icon, summary}}
    end
    local progress = loc("ante") .. " " .. tostring(run.final_ante or "-") .. " / " .. result_label(run)

    return { n = G.UIT.R, config = { align = "cm", padding = 0.01, r = 0.10, colour = G.C.BLACK }, nodes = {
        { n = G.UIT.C, config = { align = "cl", minw = 1.05, maxw = 1.05, padding = 0.04 }, nodes = {
            text_node("#" .. tostring(run.id), scale, G.C.UI.TEXT_LIGHT, true)
        }},
        summary,
        two_line_cell(progress, loc("seed") .. ": " .. tostring(run.seed or "-"), 3.5, scale, result_colour, G.C.UI.TEXT_LIGHT),
        simple_button(loc("detail"), detail_func, G.C.BLUE, 1.1)
    }}
end

local function archive_tab_button(label, tab)
    local func = "runarchive_tab_" .. tab
    return simple_button(label, func, RunArchive.archive_tab == tab and G.C.GREEN or G.C.BLUE, 1.5)
end

local function filter_button(label, value, func, minw, id)
    return simple_button(label .. ": " .. tostring(value or loc("all")), func, RunArchive.filter_open == id and SELECTED or G.C.BLUE, minw or 2.45,
        is_chinese_language() and 0.27 or 0.24, id)
end

-- Dropdown state: which filter's option list is open, if any. Clicking the same filter button
-- again closes it, and picking an option closes it and applies the value.
local function filter_options(kind)
    local out = {}
    if kind == "result" then
        for _, value in ipairs(result_filter_order) do out[#out + 1] = { value = value, label = filter_result_label(value) } end
    else
        for _, value in ipairs(sort_order) do out[#out + 1] = { value = value, label = sort_label(value) } end
    end
    return out
end

local function current_filter_value(kind)
    if kind == "result" then return RunArchive.filter_result or "all" end
    if kind == "deck" then return RunArchive.filter_deck or "all" end
    if kind == "stake" then return RunArchive.filter_stake or "all" end
    return RunArchive.sort_mode or "newest"
end

G.FUNCS.runarchive_open_filter = function(e)
    local kind = e and e.config and e.config.id
    if not kind then return end
    -- 再次点击同一个筛选按钮时保持当前面板，不把已经打开的列表关掉。
    if RunArchive.filter_open == kind then return end
    RunArchive.filter_open = kind
    RunArchive.filter_page = nil
    RunArchive.page_jump = false
    reopen_archive()
end

G.FUNCS.runarchive_pick_filter = function(e)
    local kind = e and e.config and e.config.id
    local value = e and e.config and e.config.ref_value
    if not kind or not value then return end
    if kind == "result" then RunArchive.filter_result = value
    elseif kind == "deck" then RunArchive.filter_deck = value
    elseif kind == "stake" then RunArchive.filter_stake = value
    else RunArchive.sort_mode = value end
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    RunArchive.list_page = 1
    reopen_archive()
end

local function visual_filter_rows(rows, options, kind, picked)
    -- 赌注只有 8 个，按 4 列排成两整行；牌组仍然是 3 列 × 5 行。
    local columns = kind == "stake" and 4 or 3
    local page_size = kind == "stake" and 12 or FILTER_PAGE_SIZE
    local cell_width = kind == "stake" and 2.9 or 3.7
    local pages = math.max(1, math.ceil((#options - 1) / page_size))
    if not RunArchive.filter_page then
        RunArchive.filter_page = 1
        for i = 2, #options do
            if options[i].value == picked then
                RunArchive.filter_page = math.ceil((i - 1) / page_size)
                break
            end
        end
    end
    local page = math.min(RunArchive.filter_page, pages)
    local first = (page - 1) * page_size + 2
    local last = math.min(#options, first + page_size - 1)
    rows[#rows + 1] = {n = G.UIT.R, config = {align = "cm", padding = 0.05}, nodes = {
        simple_button(loc("all"), "runarchive_pick_filter", picked == "all" and SELECTED or PANEL, 3.7, 0.27, kind, "all")
    }}
    for i = first, last, columns do
        local line = {}
        for j = i, math.min(i + columns - 1, last) do
            local opt = options[j]
            local label = short_name(opt.label, 20)
            local cell = simple_button(label, "runarchive_pick_filter", opt.value == picked and SELECTED or PANEL,
                cell_width, 0.27, kind, opt.value)
            cell.config.minh = 0.76
            if label ~= opt.label then cell.config.on_demand_tooltip = {text = {opt.label}} end
            local icon = preview_icon(opt.center, 0.62)
            if icon then table.insert(cell.nodes, 1, icon) end
            line[#line + 1] = cell
        end
        rows[#rows + 1] = {n = G.UIT.R, config = {align = "cm", padding = 0.06}, nodes = line}
    end
    if pages > 1 then
        G.FUNCS.runarchive_filter_prev = function()
            RunArchive.filter_page = math.max(1, page - 1)
            reopen_archive()
        end
        G.FUNCS.runarchive_filter_next = function()
            RunArchive.filter_page = math.min(pages, page + 1)
            reopen_archive()
        end
        rows[#rows + 1] = {n = G.UIT.R, config = {align = "cm", padding = 0.05}, nodes = {
            simple_button(loc("prev"), "runarchive_filter_prev", page > 1 and PANEL or G.C.UI.BACKGROUND_INACTIVE),
            text_node(fill(loc("section_page"), page, pages), 0.26),
            simple_button(loc("next"), "runarchive_filter_next", page < pages and PANEL or G.C.UI.BACKGROUND_INACTIVE)
        }}
    end
end

local function stats_line(label, value)
    return row_text(label, value, is_chinese_language() and 0.28 or 0.25)
end

-- "97.7% (42/43)  /  91.3% (42/46)" -- the first counts finished runs only, the second treats
-- every unknown result as a loss. Both are shown; neither replaces the other.
local function rate_text(rate, wins, games)
    return tostring(rate or 0) .. "%  (" .. tostring(wins or 0) .. "/" .. tostring(games or 0) .. ")"
end

local function rate_pair(rate, rate_all, wins, finished, all)
    return rate_text(rate, wins, finished) .. "  /  " .. rate_text(rate_all, wins, all)
end

-- ===== Purchases =====
-- The recorder provides category-specific counts and the ordered keys.
local PURCHASE_SET_ORDER = { "Joker", "Tarot", "Planet", "Spectral", "Voucher", "Booster" }
local PURCHASE_PAGE_SIZE = 12

local function purchase_set_label(set)
    if set == "Joker" then return loc("jokers") end
    if set == "Tarot" then return loc("tarot_cards") end
    if set == "Planet" then return loc("planet_cards") end
    if set == "Spectral" then return loc("spectral_cards") end
    if set == "Voucher" then return loc("vouchers") end
    if set == "Booster" then return loc("booster_packs") end
    if set == "Default" then return loc("playing_cards") end
    return tostring(set)
end

local function create_purchase_rows()
    local rows = {}
    local data = api.purchases()

    local sets = {}
    for _, set in ipairs(PURCHASE_SET_ORDER) do sets[#sets + 1] = set end
    for set in pairs(data) do
        local known = false
        for _, s2 in ipairs(PURCHASE_SET_ORDER) do if s2 == set then known = true break end end
        if not known then sets[#sets + 1] = set end
    end

    local chosen = RunArchive.purchase_set or sets[1]
    RunArchive.purchase_set = chosen

    local buttons = {}
    for i, set in ipairs(sets) do
        local func = "runarchive_purchase_set_" .. tostring(i)
        G.FUNCS[func] = function()
            RunArchive.purchase_set = set
            RunArchive.purchase_page = 1
            reopen_archive()
        end
        buttons[#buttons + 1] = simple_button(purchase_set_label(set), func,
            chosen == set and G.C.GREEN or G.C.BLUE, 1.35, is_chinese_language() and 0.24 or 0.21)
    end
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = buttons }

    local bucket = data[chosen]
    if not bucket or bucket.total == 0 then
        rows[#rows + 1] = row_text("", loc("none"))
        return rows
    end

    local pages = math.max(1, math.ceil(#bucket.order / PURCHASE_PAGE_SIZE))
    RunArchive.purchase_page = math.max(1, math.min(RunArchive.purchase_page or 1, pages))
    local page = RunArchive.purchase_page
    local first = ((page - 1) * PURCHASE_PAGE_SIZE) + 1
    local last = math.min(#bucket.order, first + PURCHASE_PAGE_SIZE - 1)
    for i = first, last, 3 do
        local line = {}
        for j = i, math.min(i + 2, last) do
            local item = bucket.items[bucket.order[j]]
            local name = localized_name(item.key, chosen, item.name or item.key or "?")
            local label = short_name(name, 18)
            local cell = {n = G.UIT.C, config = {
                align = "cm", padding = 0.08, minw = 3.75, minh = 1.02, r = 0.08, colour = PANEL
            }, nodes = {}}
            if label ~= name then cell.config.on_demand_tooltip = {text = {name}} end
            local icon = preview_icon(G.P_CENTERS[item.key], 0.9)
            if icon then cell.nodes[1] = icon end
            cell.nodes[#cell.nodes + 1] = two_line_cell(label, "×" .. item.count, 2.65, 0.27, G.C.WHITE, G.C.MONEY)
            line[#line + 1] = cell
        end
        rows[#rows + 1] = {n = G.UIT.R, config = {align = "cm", padding = 0.06}, nodes = line}
    end

    if pages > 1 then
        G.FUNCS.runarchive_purchase_prev = function()
            RunArchive.purchase_page = math.max(1, (RunArchive.purchase_page or 1) - 1)
            reopen_archive()
        end
        G.FUNCS.runarchive_purchase_next = function()
            RunArchive.purchase_page = math.min(pages, (RunArchive.purchase_page or 1) + 1)
            reopen_archive()
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
            simple_button(loc("prev"), "runarchive_purchase_prev",
                page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
            { n = G.UIT.C, config = { align = "cm", minw = 1.2, padding = 0.03 }, nodes = {
                text_node(fill(loc("section_page"), page, pages), 0.22, secondary_colour(), true)
            }},
            simple_button(loc("next"), "runarchive_purchase_next",
                page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2)
        }}
    end
    return rows
end

local function create_stats_rows(stats)
    local rows = {}
    rows[#rows + 1] = stats_line(loc("total_runs"), tostring(stats.total or 0))
    -- Two rates on purpose (user decision, 2026-12-05): finished-only, and unknown-counted-as-loss.
    -- The line is longer than the other stat rows, so it drops a size to stay inside the column.
    rows[#rows + 1] = row_text(loc("win_rate"),
        rate_pair(stats.win_rate, stats.win_rate_all, stats.wins, stats.finished, stats.finished + stats.unknown),
        is_chinese_language() and 0.24 or 0.21)
    rows[#rows + 1] = stats_line(loc("current_streak"), tostring(stats.current_streak or 0))
    rows[#rows + 1] = stats_line(loc("best_streak"), tostring(stats.best_streak or 0))
    rows[#rows + 1] = stats_line(loc("highest_stake_streak"), tostring(stats.highest_stake_streak or 0))
    rows[#rows + 1] = stats_line(loc("best_hand"), number_text(stats.best_hand or 0))
    rows[#rows + 1] = stats_line(loc("ante"), tostring(stats.furthest_ante or 0))
    rows[#rows + 1] = stats_line(loc("farthest_endless"), (stats.farthest_endless_ante and stats.farthest_endless_ante > 0) and (loc("ante") .. " " .. tostring(stats.farthest_endless_ante)) or loc("none"))

    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.08 }, nodes = {
        text_node(loc("by_deck"), 0.32, label_colour(), true)
    }}
    if #stats.deck_rows == 0 then
        rows[#rows + 1] = row_text("", loc("none"))
    else
        -- Paged since the font went up: six rows fit the column at this size, and a 15-deck
        -- archive used to hide half the list behind a hard cap of 8 (user request, 12-10).
        local pages = math.max(1, math.ceil(#stats.deck_rows / DECK_PAGE_SIZE))
        RunArchive.deck_page = math.max(1, math.min(RunArchive.deck_page or 1, pages))
        local page = RunArchive.deck_page
        local first = ((page - 1) * DECK_PAGE_SIZE) + 1
        for i = first, math.min(#stats.deck_rows, first + DECK_PAGE_SIZE - 1) do
            local deck = stats.deck_rows[i]
            local row = row_text(short_name(deck.name, 14),
                rate_pair(deck.rate, deck.rate_all, deck.wins, deck.total, deck.total + deck.unknown)
                    .. "  ·  " .. loc("deck_streak") .. " " .. tostring(deck.streak or 0),
                is_chinese_language() and 0.26 or 0.23)
            row.config.padding = 0.005
            local icon = preview_icon(G.P_CENTERS[deck.key], 0.34)
            if icon then table.insert(row.nodes[1].nodes, 1, icon) end
            rows[#rows + 1] = row
        end
        if pages > 1 then
            G.FUNCS.runarchive_deck_prev = function()
                RunArchive.deck_page = math.max(1, (RunArchive.deck_page or 1) - 1)
                reopen_archive()
            end
            G.FUNCS.runarchive_deck_next = function()
                RunArchive.deck_page = math.min(pages, (RunArchive.deck_page or 1) + 1)
                reopen_archive()
            end
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
                simple_button(loc("prev"), "runarchive_deck_prev",
                    page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
                { n = G.UIT.C, config = { align = "cm", minw = 1.2, padding = 0.03 }, nodes = {
                    text_node(fill(loc("section_page"), page, pages), 0.22, secondary_colour(), true)
                }},
                simple_button(loc("next"), "runarchive_deck_next",
                    page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2)
            }}
        end
    end
    return rows
end

function create_UIBox_run_archive()
    local a = archive()
    local all_runs = a and a.runs or {}
    local counted_runs = {}
    for _, run in ipairs(all_runs) do
        if not run_is_hidden(run) then counted_runs[#counted_runs + 1] = run end
    end
    local runs = visible_runs()
    local stats = compute_stats(counted_runs)
    local pages = clamp_page()
    local page = RunArchive.list_page or 1
    local start_i = ((page - 1) * LIST_PAGE_SIZE) + 1
    local end_i = math.min(#runs, start_i + LIST_PAGE_SIZE - 1)
    local deck_options = deck_filter_options(counted_runs)
    local stake_options = stake_filter_options(counted_runs)

    local rows = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
            text_node(loc("title"), 0.52, G.C.UI.TEXT_LIGHT, true)
        }},
        { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
            text_node(fill(loc("stats"), stats.total, stats.wins, stats.losses, stats.current_streak, stats.unknown), is_chinese_language() and 0.26 or 0.23, G.C.MONEY, true)
        }},
        { n = G.UIT.R, config = { align = "cm", padding = 0.035 }, nodes = {
            archive_tab_button(loc("runs_tab"), "runs"),
            archive_tab_button(loc("stats_tab"), "stats"),
            archive_tab_button(loc("purchases_tab"), "purchases")
        }}
    }

    if RunArchive.archive_tab == "stats" then
        for _, row in ipairs(create_stats_rows(stats)) do rows[#rows + 1] = row end
    elseif RunArchive.archive_tab == "purchases" then
        for _, row in ipairs(create_purchase_rows()) do rows[#rows + 1] = row end
    else
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            filter_button(loc("filter_result"), filter_result_label(RunArchive.filter_result), "runarchive_open_filter", 2.35, "result"),
            filter_button(loc("filter_deck"), short_name(option_label(deck_options, RunArchive.filter_deck), 18), "runarchive_open_filter", 2.85, "deck"),
            filter_button(loc("filter_stake"), option_label(stake_options, RunArchive.filter_stake), "runarchive_open_filter", 2.35, "stake"),
            filter_button(loc("sort"), sort_label(RunArchive.sort_mode), "runarchive_open_filter", 2.45, "sort")
        }}

        if RunArchive.filter_open then
            local kind = RunArchive.filter_open
            local picked = current_filter_value(kind)
            if kind == "deck" or kind == "stake" then
                visual_filter_rows(rows, kind == "deck" and deck_options or stake_options, kind, picked)
            else
                local options = filter_options(kind)
                for i = 1, #options, 2 do
                    local nodes = {}
                    for j = i, math.min(#options, i + 1) do
                        local opt = options[j]
                        nodes[#nodes + 1] = simple_button(opt.label, "runarchive_pick_filter",
                            opt.value == picked and G.C.GREEN or G.C.BLUE, 3.5,
                            is_chinese_language() and 0.26 or 0.23, kind, opt.value)
                    end
                    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = nodes }
                end
            end
        elseif RunArchive.page_jump then
            page_jump_rows(rows, pages, page)
        elseif #runs == 0 then
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.18 }, nodes = {
                text_node(loc("empty"), 0.35, G.C.UI.TEXT_LIGHT, true)
            }}
        else
            for i = start_i, end_i do
                rows[#rows + 1] = create_run_row(runs[i])
            end
        end

        if not RunArchive.filter_open and pages > 1 then
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.08 }, nodes = {
                simple_button(loc("first_page"), "runarchive_first_page", page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.1),
                simple_button(loc("prev"), "runarchive_prev_page", page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
                { n = G.UIT.C, config = { align = "cm", minw = 1.4, padding = 0.04 }, nodes = {
                    text_node(loc("page") .. tostring(page) .. "/" .. tostring(pages), 0.25, G.C.UI.TEXT_LIGHT, true)
                }},
                simple_button(loc("next"), "runarchive_next_page", page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
                simple_button(loc("last_page"), "runarchive_last_page", page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.1),
                simple_button(loc("jump"), "runarchive_toggle_page_jump", RunArchive.page_jump and G.C.GREEN or G.C.BLUE, 1.2)
            }}
        end

        if not RunArchive.filter_open then
            local footer = {
                simple_button(loc("count_unplayed_restarts"), "runarchive_toggle_unplayed",
                    RunArchive.count_unplayed_restarts and G.C.GREEN or G.C.BLUE, 6.0,
                    is_chinese_language() and 0.24 or 0.20)
            }
            if RunArchive.confirm_clear then
                footer[#footer + 1] = simple_button(loc("confirm_clear"), "runarchive_clear_confirm", G.C.RED, 2.1)
                footer[#footer + 1] = simple_button(loc("cancel_clear"), "runarchive_clear_cancel", G.C.BLUE, 1.5)
            else
                footer[#footer + 1] = simple_button(loc("clear_archive"), "runarchive_clear_request",
                    #all_runs > 0 and G.C.RED or G.C.UI.BACKGROUND_INACTIVE, 2.2)
            end
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.08 }, nodes = footer }
        end
    end

    return create_UIBox_generic_options({
        back_label = loc("back"),
        back_func = RunArchive.filter_open and "runarchive_back_to_list" or "options",
        minw = 13.2,
        contents = rows
    })
end

local function detail_tab_button(label, tab)
    local func = "runarchive_tab_" .. tab
    G.FUNCS[func] = function()
        RunArchive.detail_tab = tab
        RunArchive.node_id = nil -- switching tabs always returns to the node list
        RunArchive.node_page = 1 -- and to its first page
        show_archive(create_UIBox_run_archive_detail())
    end
    return simple_button(label, func, RunArchive.detail_tab == tab and G.C.GREEN or G.C.BLUE, 1.45)
end

-- Fortune Teller's total is global (G.GAME.consumeable_usage_total.tarot), not card state, so the
-- reconstructed joker's tooltip can only show the live run. Read the archived snapshot, falling
-- back to counting the per-blind Tarot "use" rows for records written before the snapshot existed.
local function run_tarot_total(run)
    local stored = tonumber(run.tarot_used_total)
    if stored and stored > 0 then return stored end
    local n = 0
    for _, node in ipairs(run.nodes or {}) do
        for _, item in ipairs(node.items or {}) do
            if item.kind == "use" and item.set == "Tarot" then n = n + 1 end
        end
    end
    return n
end

local function run_fortune_teller(run)
    local owned, extra = false, tonumber(run.fortune_teller_extra)
    for _, item in ipairs(run.final_jokers or {}) do
        if item and item.key == "j_fortune_teller" then
            owned = true
            if not extra then
                local ability = item.card_state and item.card_state.ability
                extra = ability and tonumber(ability.extra) or nil
            end
        end
    end
    if not owned then return nil end
    local total = run_tarot_total(run)
    if total <= 0 then return nil end
    return total * (extra or 1), total
end

local function detail_overview(run)
    local rows = {}
    rows[#rows + 1] = row_text(loc("result"), result_label(run))
    rows[#rows + 1] = row_text(loc("deck"), localized_deck(run))
    rows[#rows + 1] = row_text(loc("stake"), localized_stake(run))
    rows[#rows + 1] = row_text_action(loc("seed"), tostring(run.seed or "-"),
        RunArchive.seed_copied_id == run.id and loc("copied") or loc("copy"), "runarchive_copy_seed")
    rows[#rows + 1] = row_text(loc("seeded"), run.seeded and loc("yes") or loc("no"))
    if run.challenge then rows[#rows + 1] = row_text(loc("challenge"), tostring(run.challenge)) end
    rows[#rows + 1] = row_text(loc("ante"), tostring(run.final_ante or "-"))
    rows[#rows + 1] = row_text(loc("round"), tostring(run.final_round or "-"))
    rows[#rows + 1] = row_text(loc("blind"), localized_blind(run))
    rows[#rows + 1] = row_text(loc("money"), "$" .. tostring(run.final_money or "-"))
    rows[#rows + 1] = row_text(loc("best_hand"), number_text(run.best_hand_score or 0))
    local fortune_mult, fortune_tarots = run_fortune_teller(run)
    if fortune_mult then
        rows[#rows + 1] = row_text(loc("fortune_teller_name"),
            "+" .. tostring(fortune_mult) .. " " .. loc("mult_word")
                .. " · " .. loc("tarot_cards") .. " " .. tostring(fortune_tarots))
    end
    rows[#rows + 1] = row_text(loc("started"), run.started_at or "-")
    rows[#rows + 1] = row_text(loc("finished"), run.finished_at or run.updated_at or "-")
    return rows
end

local function final_section_header(label, items, key)
    local count = type(items) == "table" and #items or 0
    local expanded = RunArchive.final_expanded[key] and true or false
    local func = "runarchive_toggle_" .. key
    G.FUNCS[func] = function()
        local opening = not RunArchive.final_expanded[key]
        -- 最终状态页一屏装不下多段展开的牌组；同一时间只保留一段展开。
        RunArchive.final_expanded = {}
        if opening then RunArchive.final_expanded[key] = true end
        RunArchive.final_pages[key] = 1
        reopen_detail_overlay()
    end

    return { n = G.UIT.R, config = { align = "cm", padding = 0.035, r = 0.08, colour = G.C.UI.TRANSPARENT_DARK }, nodes = {
        { n = G.UIT.C, config = { align = "cl", minw = 9.3, maxw = 9.3, padding = 0.04 }, nodes = {
            text_node(label .. "  " .. tostring(count), 0.28, label_colour(), true)
        }},
        simple_button(expanded and loc("hide") or loc("show"), func, count > 0 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.1)
    }}
end

local function append_final_section(rows, label, items, key, fallback_set)
    rows[#rows + 1] = final_section_header(label, items, key)
    if not RunArchive.final_expanded[key] or type(items) ~= "table" or #items == 0 then return end

    local card_rows = create_archive_card_rows(items, key, fallback_set)
    if card_rows then
        rows[#rows + 1] = card_rows
    else
        rows[#rows + 1] = row_text("", format_card_list(items, 18), is_chinese_language() and 0.21 or 0.18)
    end
end

-- Battle Records 的显示模块使用独立的 locale 表。这里把 Run Archive 已有的本地化
-- 名称接过去，避免再维护一份中英文字符串。
local function view_locale()
    local group = language_group()
    local zh = is_chinese_language()
    local properties = {}
    for _, key in ipairs({
        "m_bonus", "m_mult", "m_wild", "m_glass", "m_steel", "m_stone", "m_gold", "m_lucky"
    }) do
        properties[key] = localized_name(key, "Enhanced", key)
    end
    local editions = edition_names[group] or edition_names.en
    for key, label in pairs(editions) do properties[key] = label end
    local seals = seal_names[group] or seal_names.en
    for key, label in pairs(seals) do properties[key:lower()] = label end

    return {
        language = zh and "zh" or "en",
        no_items = zh and "暂无记录" or "No entries",
        unknown = zh and "未知" or "Unknown",
        level = loc("hand_level") .. " %s",
        suits = {
            Spades = loc("spades"), Hearts = loc("hearts"),
            Clubs = loc("clubs"), Diamonds = loc("diamonds")
        },
        properties = properties
    }
end

local function view_joker(item)
    local state = item.card_state or {}
    local ability = state.ability or {}
    local sticker_keys = {}
    local seen = {}
    for _, key in ipairs({"eternal", "perishable", "rental"}) do
        if ability[key] then
            sticker_keys[#sticker_keys + 1] = key
            seen[key] = true
        end
    end
    if SMODS and SMODS.Stickers then
        for key in pairs(SMODS.Stickers) do
            if not seen[key] and ability[key] then
                sticker_keys[#sticker_keys + 1] = key
                seen[key] = true
            end
        end
    end
    table.sort(sticker_keys)
    return {
        key = item.key,
        name = item.fallback,
        edition = item.edition,
        edition_key = item.edition,
        sticker_keys = sticker_keys,
        ability = ability
    }
end

local function view_playing_card(item)
    local state = item.card_state or {}
    local fields = state.save_fields or {}
    return {
        rank = item.rank,
        suit = item.suit,
        base_key = item.card_key or fields.card,
        enhancement_key = item.enhancement_key or (item.set == "Enhanced" and item.key or nil),
        edition = item.edition,
        edition_key = item.edition,
        seal = item.seal or state.seal,
        ability = state.ability
    }
end

-- 旧记录和开局时被中断的记录可能没有 final_deck；至少给出一副基础牌组，
-- 而不是让界面显示 0 张。Abandoned / Checkered 这两副牌的基础构成单独处理。
local function fallback_deck(run)
    local cards = {}
    if not G or not G.P_CARDS then return cards end
    local center = G.P_CENTERS and G.P_CENTERS[run.deck_key]
    local config = center and center.config or {}
    local remove_faces = config.remove_faces or run.deck_key == "b_abandoned"
    local checkered = run.deck_key == "b_checkered"
    for base_key, face in pairs(G.P_CARDS) do
        local suit, value = face and face.suit, face and face.value
        if suit_order[suit] and rank_order[value] then
            local include = true
            if remove_faces and (value == "Jack" or value == "Queen" or value == "King") then include = false end
            if checkered and not (suit == "Spades" or suit == "Hearts") then include = false end
            if include then
                cards[#cards + 1] = { rank = value, suit = suit, base_key = base_key, ability = {} }
                if checkered then
                    cards[#cards + 1] = { rank = value, suit = suit, base_key = base_key, ability = {} }
                end
            end
        end
    end
    table.sort(cards, function(a, b)
        local sa, sb = suit_order[a.suit] or 99, suit_order[b.suit] or 99
        if sa ~= sb then return sa < sb end
        local ra, rb = rank_order[a.rank] or 99, rank_order[b.rank] or 99
        if ra ~= rb then return ra < rb end
        return tostring(a.base_key) < tostring(b.base_key)
    end)
    return cards
end

local fallback_hand_keys = {
    "Straight Flush", "Four of a Kind", "Full House", "Flush", "Straight",
    "Three of a Kind", "Two Pair", "Pair", "High Card",
}

local function fallback_hands()
    local hands = {}
    for _, key in ipairs(fallback_hand_keys) do
        hands[#hands + 1] = { key = key, name = localized_poker_hand(key),
            level = 1, played = 0, visible = true }
    end
    return hands
end

local function display_vouchers(run)
    if type(run.vouchers) == "table" and #run.vouchers > 0 then return run.vouchers end
    local center = G and G.P_CENTERS and G.P_CENTERS[run.deck_key]
    local voucher = center and center.config and center.config.voucher
    if voucher then return { { key = voucher, set = "Voucher" } } end
    return {}
end

local function view_record(run)
    local record = {
        deck_key = run.deck_key,
        deck_name = localized_deck(run),
        jokers = {},
        cards = {},
        hands = {}
    }
    for _, item in ipairs(run.final_jokers or {}) do
        if type(item) == "table" then record.jokers[#record.jokers + 1] = view_joker(item) end
    end
    for _, item in ipairs(run.final_deck or {}) do
        if type(item) == "table" then record.cards[#record.cards + 1] = view_playing_card(item) end
    end
    for _, hand in ipairs(run.hand_levels or {}) do
        if type(hand) == "table" then
            record.hands[#record.hands + 1] = {
                key = hand.key,
                name = localized_poker_hand(hand.key),
                level = hand.level,
                chips = hand.chips,
                mult = hand.mult,
                played = hand.played,
                visible = hand.visible
            }
        end
    end
    if #record.cards == 0 then record.cards = fallback_deck(run) end
    if #record.hands == 0 then record.hands = fallback_hands() end
    return record
end

local function visual_render(name, builder)
    local ok, result = pcall(builder)
    if ok and type(result) == "table" then return result end
    print("[BalatroRunArchive] " .. name .. " visual failed: " .. tostring(result))
    return nil
end

local function as_option_row(node)
    if node and node.n == G.UIT.R then return node end
    return { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = { node } }
end

local function append_visual_section(rows, label, items, key, builder)
    rows[#rows + 1] = final_section_header(label, items, key)
    if not RunArchive.final_expanded[key] or type(items) ~= "table" or #items == 0 then return end
    local node = builder()
    rows[#rows + 1] = node and as_option_row(node) or row_text("", loc("none"))
end

-- 牌型页：等级、筹码、倍率、出牌次数同屏，并保留已解锁的隐藏牌型。
local function detail_hand_levels(run)
    local record = view_record(run)
    local node = visual_render("hands", function()
        return hand_view.render(record, 1, view_locale())
    end)
    if node then
        return {{
            n = G.UIT.R, config = { align = "cm", padding = 0.04, r = 0.10, colour = G.C.BLACK },
            nodes = {{
                n = G.UIT.C, config = { align = "cm", padding = 0.06 },
                nodes = { node }
            }}
        }}
    end

    local rows = {}
    local list = run and run.hand_levels
    if type(list) ~= "table" or #list == 0 then
        rows[#rows + 1] = row_text("", loc("none"))
        return rows
    end
    local scale = is_chinese_language() and 0.26 or 0.24
    for _, hand in ipairs(list) do
        rows[#rows + 1] = row_text(
            localized_poker_hand(hand.key),
            loc("hand_level") .. " " .. tostring(hand.level or 1)
                .. " · " .. loc("hand_played_count") .. " " .. tostring(hand.played or 0),
            scale)
    end
    return rows
end

local function detail_final(run)
    local rows = {}
    local record = view_record(run)
    local locale = view_locale()
    append_visual_section(rows, loc("jokers"), record.jokers, "jokers", function()
        return visual_render("jokers", function()
            return joker_view.render(record, 1, locale, preview)
        end)
    end)
    append_visual_section(rows, loc("deck_cards"), record.cards, "deck", function()
        return visual_render("deck", function()
            return deck_view.render(record, 1, locale, preview)
        end)
    end)
    append_final_section(rows, loc("vouchers"), display_vouchers(run), "vouchers", "Voucher")
    return rows
end

-- Shared pager for the two sections of a blind's own page. Prefix keeps the four G.FUNCS names
-- apart; each section has its own page state so paging the shop does not move the hand list.
local function node_pager_rows(state_key, page, pages, prefix)
    local prev_func = "runarchive_" .. prefix .. "_prev"
    local next_func = "runarchive_" .. prefix .. "_next"
    G.FUNCS[prev_func] = function()
        RunArchive[state_key] = math.max(1, (RunArchive[state_key] or 1) - 1)
        reopen_detail_overlay()
    end
    G.FUNCS[next_func] = function()
        RunArchive[state_key] = math.min(pages, (RunArchive[state_key] or 1) + 1)
        reopen_detail_overlay()
    end
    return { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
        simple_button(loc("prev"), prev_func, page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
        { n = G.UIT.C, config = { align = "cm", minw = 1.2, padding = 0.03 }, nodes = {
            text_node(fill(loc("section_page"), page, pages), 0.22, secondary_colour(), true)
        }},
        simple_button(loc("next"), next_func, page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2)
    }}
end

local function node_section_title(label)
    return { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
        text_node(label, 0.29, label_colour(), true)
    }}
end

-- One node's own page. Two sections: what happened during the blind, and what happened in the
-- shop after it. Both are paged independently -- a long endless run can have 20 hands and a
-- stack of shop actions in a single blind, and one screen will not hold all of them.
-- Next level: the full per-hand list for one blind. Kept on its own page so the blind page itself
-- stays narrow and reads like the old one -- a wide button per hand stretched the whole overlay
-- and pushed the shop column off screen. Cards are stored compactly (rank / suit / enhancement /
-- edition / seal), which is exactly what archive_card_rank / archive_card_suit already read.
local function hand_list_page(plays, label)
    local rows = {}
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
        text_node(tostring(label or "?") .. "  " .. loc("phase_play"), 0.4, G.C.UI.TEXT_LIGHT, true)
    }}
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
        simple_button(loc("back"), "runarchive_hand_list_back", G.C.BLUE, 1.6)
    }}
    if type(plays) ~= "table" or #plays == 0 then
        rows[#rows + 1] = row_text("", "-")
        return rows
    end

    local pages = math.max(1, math.ceil(#plays / NODE_LIST_PAGE_SIZE))
    RunArchive.hand_page = math.max(1, math.min(RunArchive.hand_page or 1, pages))
    local page = RunArchive.hand_page
    local first = ((page - 1) * NODE_LIST_PAGE_SIZE) + 1
    local last = math.min(#plays, first + NODE_LIST_PAGE_SIZE - 1)
    for i = first, last do
        local h = plays[i]
        local verb = h.kind == "discard" and loc("hand_discard") or loc("hand_play")
        local text = localized_poker_hand(h.hand_key)
        if type(h.chips) == "number" then text = text .. "  →  " .. number_text(h.chips) end
        rows[#rows + 1] = row_text("  " .. tostring(i) .. ". " .. verb, text)
        local cards = h.cards
        if type(cards) == "table" and #cards > 0 then
            local names = {}
            for _, card in ipairs(cards) do
                names[#names + 1] = localized_suit_name(archive_card_suit(card)) .. " " .. archive_card_rank(card)
            end
            rows[#rows + 1] = row_text("      ", table.concat(names, "  "))
        end
    end
    if pages > 1 then rows[#rows + 1] = node_pager_rows("hand_page", page, pages, "hand") end
    return rows
end

G.FUNCS.runarchive_hand_list_back = function()
    RunArchive.hand_list = false
    show_archive(create_UIBox_run_archive_detail())
end

G.FUNCS.runarchive_open_hand_list = function()
    RunArchive.hand_list = true
    RunArchive.hand_page = 1
    show_archive(create_UIBox_run_archive_detail())
end

-- Every shop/hand action of one section, one row each. Paging happens once for the whole blind
-- page (NODE_DETAIL_PAGE_ROWS) instead of per section: two independent pagers on the same screen
-- paged two different halves and still overflowed, because the fixed rows around them were never
-- counted. Old items have no `phase` and are treated as shop actions, as before.
local function append_item_lines(rows, items)
    for i = 1, #items do
        local item = items[i]
        local verb, text
        if item.kind == "skip" then
            verb, text = loc("event_skip"), ""
        else
            text = localized_name(item.key, item.set, item.name)
            if item.kind == "buy" then
                verb = loc("event_buy")
            elseif item.kind == "sell" then
                verb = loc("event_sell")
            elseif item.kind == "redeem" then
                verb = loc("event_redeem")
            elseif item.kind == "gain" then
                verb = loc("event_gain")
            else
                verb = loc("event_use")
            end
        end
        if type(item.gained) == "table" and #item.gained > 0 then
            local names = {}
            for _, got in ipairs(item.gained) do
                names[#names + 1] = localized_name(got.key, got.set, got.name)
            end
            text = text .. "  → " .. loc("event_gain") .. " " .. table.concat(names, ", ")
        end
        if item.skipped then
            text = text .. "  → " .. loc("event_skip")
        end
        rows[#rows + 1] = row_text("    " .. verb, text)
    end
end


local function append_offer_rows(rows, shop)
    local zh = is_chinese_language()
    local function offer_row(label, offer)
        local name = localized_name(offer.key, offer.set, offer.front or offer.key or "?")
        if offer.front and offer.front ~= "empty" then name = offer.front .. " · " .. name end
        if offer.edition then name = name .. " · " .. localized_name(offer.edition, "Edition", offer.edition) end
        if offer.price then name = name .. " · $" .. tostring(offer.price) end
        rows[#rows + 1] = row_text(label, name)
    end
    for i, roll in ipairs(shop.offers or {}) do
        rows[#rows + 1] = node_section_title(i == 1 and (zh and "进店报价" or "Opening offers")
            or ((zh and "重掷 " or "Reroll ") .. (i - 1)))
        for _, offer in ipairs(roll.cards or {}) do offer_row(zh and "商品" or "Card", offer) end
        for _, offer in ipairs(roll.vouchers or {}) do offer_row(zh and "优惠券" or "Voucher", offer) end
        for _, offer in ipairs(roll.boosters or {}) do offer_row(zh and "卡包" or "Pack", offer) end
    end
    for _, pack in ipairs(shop.pack_offers or {}) do
        local pack_name = pack.key and localized_name(pack.key, "Booster", pack.key) or (zh and "卡包" or "Pack")
        rows[#rows + 1] = node_section_title(pack_name)
        for _, offer in ipairs(pack.cards or {}) do offer_row(zh and "候选" or "Candidate", offer) end
    end
end

local function node_detail_page(node)
    local rows = {}
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
        text_node(tostring(node.label or "?") .. "  " .. localized_blind(node), 0.42, G.C.UI.TEXT_LIGHT, true)
    }}
    rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
        simple_button(loc("back"), "runarchive_node_back", G.C.BLUE, 1.6)
    }}

    local plays = node.hand_plays
    if type(plays) ~= "table" then plays = {} end
    if RunArchive.hand_list then
        return hand_list_page(plays, node.label)
    end

    if node.skipped then
        -- A skipped blind has no score line, no hands and no shop; it only has the tag it paid out.
        local items = (type(node.shop) == "table" and node.shop.items) or {}
        local tag = node.tag
        local tag_name = tag and localized_name(tag.key, "Tag", tag.fallback) or nil
        rows[#rows + 1] = row_text(loc("event_skip"),
            tag_name and (loc("event_gain") .. " " .. tostring(tag_name)) or "")
        append_item_lines(rows, items)
    else
        rows[#rows + 1] = row_text(loc("node_chips"), number_text(node.chips or 0))
        rows[#rows + 1] = row_text(loc("money"), "$" .. tostring(node.dollars or 0))
        rows[#rows + 1] = row_text(loc("node_left"), tostring(node.hands_left or 0) .. " / " .. tostring(node.discards_left or 0))
        if type(node.hands) == "table" and #node.hands > 0 then
            local parts = {}
            for _, hand in ipairs(node.hands) do
                parts[#parts + 1] = localized_poker_hand(hand.key) .. " x" .. tostring(hand.count)
            end
            rows[#rows + 1] = row_text(loc("node_hands"), table.concat(parts, "  "))
        end

        -- === during the blind === a short preview plus a link to the full per-hand page ===
        local play_items, shop_items = {}, {}
        do
            local items = (type(node.shop) == "table" and node.shop.items) or {}
            if type(items) == "table" then
                for _, item in ipairs(items) do
                    if item.phase == "play" then
                        play_items[#play_items + 1] = item
                    else
                        shop_items[#shop_items + 1] = item
                    end
                end
            end
        end

        rows[#rows + 1] = node_section_title(loc("phase_play"))
        -- Preview only: a few plain text rows, exactly like the old layout. A button per hand with a
        -- wide minw blew the overlay apart and shoved the shop column off screen. The full list lives
        -- one level down, reached by the small link below.
        for i = 1, math.min(3, #plays) do
            local h = plays[i]
            local verb = h.kind == "discard" and loc("hand_discard") or loc("hand_play")
            local text = localized_poker_hand(h.hand_key)
            if type(h.chips) == "number" then text = text .. "  →  " .. number_text(h.chips) end
            rows[#rows + 1] = row_text("  " .. tostring(i) .. ". " .. verb, text)
        end
        -- The three rows above only carry hand type and score. The cards themselves live one level
        -- down, so the link is offered whenever there is at least one hand -- a two-hand blind used
        -- to have no way to see which cards were actually played. Old rule was "#plays > 3", which
        -- was about row count, not about whether the cards were reachable.
        if #plays > 0 then
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
                simple_button(loc("hand_list"), "runarchive_open_hand_list", G.C.BLUE, 1.8)
            }}
        end
        append_item_lines(rows, play_items)

        -- === after the blind, in the shop === totals first, then one line per action ===
        local shop = node.shop
        if type(shop) ~= "table" then shop = {} end
        rows[#rows + 1] = node_section_title(loc("phase_shop"))
        local parts = {}
        if (tonumber(shop.packs) or 0) > 0 then parts[#parts + 1] = loc("shop_packs") .. " " .. tostring(shop.packs) end
        if (tonumber(shop.purchased) or 0) > 0 then parts[#parts + 1] = loc("shop_purchased") .. " " .. tostring(shop.purchased) end
        if (tonumber(shop.rerolls) or 0) > 0 then parts[#parts + 1] = loc("shop_rerolls") .. " " .. tostring(shop.rerolls) end
        if type(shop.vouchers) == "table" and #shop.vouchers > 0 then
            local names = {}
            for _, key in ipairs(shop.vouchers) do names[#names + 1] = localized_name(key, "Voucher", key) end
            parts[#parts + 1] = loc("shop_vouchers") .. " " .. table.concat(names, ", ")
        end
        if #parts > 0 then rows[#rows + 1] = row_text(loc("shop"), table.concat(parts, "  ")) end
        append_item_lines(rows, shop_items)
    end
    append_offer_rows(rows, node.shop or {})

    rows[#rows + 1] = row_text(loc("finished"), node.at or "-")

    -- Whole-page paging. One blind can produce more rows than the overlay has height for, and
    -- there is no scroll, so cut the finished row list into fixed pages here. Paging the two
    -- sections separately (the old way) still overflowed: the title / stats / section rows around
    -- them were never counted.
    local pages = math.max(1, math.ceil(#rows / NODE_DETAIL_PAGE_ROWS))
    RunArchive.node_detail_page = math.max(1, math.min(RunArchive.node_detail_page or 1, pages))
    local page = RunArchive.node_detail_page
    local first = ((page - 1) * NODE_DETAIL_PAGE_ROWS) + 1
    local last = math.min(#rows, first + NODE_DETAIL_PAGE_ROWS - 1)
    local out = {}
    for i = first, last do out[#out + 1] = rows[i] end
    if pages > 1 then
        out[#out + 1] = node_pager_rows("node_detail_page", page, pages, "nodedetail")
    end
    return out
end

-- Copy this run's seed. Vanilla's own G.FUNCS.copy_seed only ever copies
-- G.GAME.pseudorandom.seed -- the run in progress -- so an archived run needs its own path. Same
-- clipboard fallback vanilla uses (G.F_LOCAL_CLIPBOARD is set when the OS clipboard is unavailable).
G.FUNCS.runarchive_copy_seed = function()
    local run = find_run(RunArchive.detail_id)
    local seed = run and run.seed
    if not seed or tostring(seed) == "" then return end
    local text = tostring(seed)
    if G.F_LOCAL_CLIPBOARD then
        G.CLIPBOARD = text
    else
        love.system.setClipboardText(text)
    end
    RunArchive.seed_copied_id = run.id
    show_archive(create_UIBox_run_archive_detail())
end

G.FUNCS.runarchive_node_back = function()
    RunArchive.node_id = nil
    RunArchive.play_page = 1
    RunArchive.item_page = 1
    RunArchive.play_item_page = 1
    RunArchive.node_detail_page = 1
    RunArchive.hand_list = false
    RunArchive.hand_page = 1
    show_archive(create_UIBox_run_archive_detail())
end

-- Detail page, "by ante" view. Level one is one line per blind (1-1, 1-2, 1-3 ...); clicking a row
-- opens that blind's own page, so the list stays scannable instead of four lines per node.
local function detail_nodes(run)
    local nodes = type(run.nodes) == "table" and run.nodes or {}
    if #nodes == 0 then return { row_text("", loc("node_empty")) } end
    if RunArchive.node_id and nodes[RunArchive.node_id] then
        return node_detail_page(api.blind(run.id, RunArchive.node_id) or nodes[RunArchive.node_id])
    end

    -- Grid by (ante, slot), not by array index. A blind that never got recorded -- skipped, or
    -- lost at the very start of a run -- still keeps its cell, so 2-1 never slides into 1-1's
    -- place and 1-3 stays in the third column. Each page is 8 antes = 24 cells.
    local by_pos, repeated = {}, {}
    local max_ante = 1
    for idx, node in ipairs(nodes) do
        local ante = tonumber(node.ante) or 0
        local slot = tonumber(node.slot) or 0
        if ante > 0 and slot > 0 then
            local position = ante * 3 + slot
            if by_pos[position] then
                repeated[#repeated + 1] = {node = node, idx = idx}
            else
                by_pos[position] = {node = node, idx = idx}
            end
            if ante > max_ante then max_ante = ante end
        end
    end

    local grid_pages = math.max(1, math.ceil(max_ante / 8))
    local pages = grid_pages + math.ceil(#repeated / 8)
    RunArchive.node_page = math.max(1, math.min(RunArchive.node_page or 1, pages))
    local page = RunArchive.node_page
    local start_ante = ((page - 1) * 8) + 1
    local end_ante = math.min(max_ante, start_ante + 7)

    local rows = {}
    local function open_button(node, idx, width, with_ordinal)
        local func = "runarchive_open_node_" .. tostring(idx)
        G.FUNCS[func] = function()
            RunArchive.node_id = idx
            RunArchive.play_page = 1
            RunArchive.item_page = 1
            RunArchive.hand_page = 1
            RunArchive.node_detail_page = 1
            RunArchive.hand_list = false
            show_archive(create_UIBox_run_archive_detail())
        end
        local cell_label = tostring(node.label or (tostring(node.ante) .. "-" .. tostring(node.slot)))
            .. " " .. localized_blind(node)
        if node.skipped then cell_label = cell_label .. " · " .. loc("event_skip") end
        if with_ordinal then cell_label = cell_label .. " · #" .. idx end
        return simple_button(cell_label, func, G.C.BLUE, width,
            is_chinese_language() and NODE_LABEL_SCALE_ZH or NODE_LABEL_SCALE_OTHER)
    end
    for ante = start_ante, end_ante do
        local cells = {}
        for slot = 1, 3 do
            local found = by_pos[ante * 3 + slot]
            if found then
                local node, idx = found.node, found.idx
                cells[#cells + 1] = open_button(node, idx, 3.7)
            else
                -- Invisible spacer: no text, no button, just the cell so the three columns line up.
                cells[#cells + 1] = { n = G.UIT.C, config = {
                    align = "cm", minw = 3.7, minh = 0.45, padding = 0.05
                }, nodes = {} }
            end
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = cells }
    end
    if page > grid_pages then
        local first = (page - grid_pages - 1) * 8 + 1
        for i = first, math.min(first + 7, #repeated) do
            local entry = repeated[i]
            rows[#rows + 1] = {n = G.UIT.R, config = {align = "cm", padding = 0.03},
                nodes = {open_button(entry.node, entry.idx, 5, true)}}
        end
    end

    if pages > 1 then
        G.FUNCS.runarchive_node_prev = function()
            RunArchive.node_page = math.max(1, (RunArchive.node_page or 1) - 1)
            reopen_detail_overlay()
        end
        G.FUNCS.runarchive_node_next = function()
            RunArchive.node_page = math.min(pages, (RunArchive.node_page or 1) + 1)
            reopen_detail_overlay()
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = {
            simple_button(loc("prev"), "runarchive_node_prev",
                page > 1 and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2),
            { n = G.UIT.C, config = { align = "cm", minw = 1.2, padding = 0.03 }, nodes = {
                text_node(fill(loc("section_page"), page, pages), 0.22, secondary_colour(), true)
            }},
            simple_button(loc("next"), "runarchive_node_next",
                page < pages and G.C.BLUE or G.C.UI.BACKGROUND_INACTIVE, 1.2)
        }}
    end
    return rows
end

function create_UIBox_run_archive_detail()
    local run = find_run(RunArchive.detail_id)
    if RunArchive.detail_tab ~= "final" and RunArchive.detail_tab ~= "nodes" and RunArchive.detail_tab ~= "hands" then RunArchive.detail_tab = "overview" end
    local rows = {
        { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
            text_node((run and fill(loc("record_title"), run.id) or loc("title")), 0.48, G.C.UI.TEXT_LIGHT, true)
        }},
        { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            detail_tab_button(loc("overview"), "overview"),
            detail_tab_button(loc("nodes_tab"), "nodes"),
            detail_tab_button(loc("final"), "final"),
            detail_tab_button(loc("hand_levels"), "hands")
        }}
    }

    if not run then
        rows[#rows + 1] = row_text("", loc("empty"))
    elseif RunArchive.detail_tab == "final" then
        for _, row in ipairs(detail_final(run)) do rows[#rows + 1] = row end
    elseif RunArchive.detail_tab == "hands" then
        for _, row in ipairs(detail_hand_levels(run)) do rows[#rows + 1] = row end
    elseif RunArchive.detail_tab == "nodes" then
        for _, row in ipairs(detail_nodes(run)) do rows[#rows + 1] = row end
    else
        rows[#rows + 1] = { n = G.UIT.R, config = {
            align = "cm", padding = 0.04, r = 0.10, colour = G.C.BLACK
        }, nodes = {
            { n = G.UIT.C, config = { align = "cm", padding = 0.06 },
                nodes = detail_overview(run) }
        }}
    end

    return create_UIBox_generic_options({
        back_label = loc("back"),
        back_func = "runarchive_back_to_list",
        minw = 13.2,
        contents = rows
    })
end

G.FUNCS.runarchive_open = function()
    RunArchive.list_page = 1
    RunArchive.deck_page = 1
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    show_archive(create_UIBox_run_archive())
end

-- Coming back from a run's detail keeps the list page the player was on. Only the top-level entry
-- (the Options button, runarchive_open) resets to page 1.
G.FUNCS.runarchive_back_to_list = function()
    RunArchive.detail_id = nil
    RunArchive.seed_copied_id = nil
    RunArchive.node_id = nil
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    show_archive(create_UIBox_run_archive())
end

local function create_options_archive_button()
    return UIBox_button({
        id = "runarchive_options_button",
        button = "runarchive_open",
        colour = G.C.PURPLE or G.C.BLUE,
        minw = 5,
        label = { loc("archive") },
        scale = is_chinese_language() and 0.45 or 0.42
    })
end

local function options_contents_nodes(t)
    return t
        and t.nodes and t.nodes[1]
        and t.nodes[1].nodes and t.nodes[1].nodes[1]
        and t.nodes[1].nodes[1].nodes and t.nodes[1].nodes[1].nodes[1]
        and t.nodes[1].nodes[1].nodes[1].nodes
        or nil
end

local function is_button_node(node, button)
    return type(node) == "table" and node.config and node.config.button == button
end

local function insert_options_menu_button(t)
    local contents = options_contents_nodes(t)
    if type(contents) ~= "table" then return false end

    for _, node in ipairs(contents) do
        if is_button_node(node, "runarchive_open") then return true end
    end

    for i, node in ipairs(contents) do
        if is_button_node(node, "high_scores") then
            table.insert(contents, i + 1, create_options_archive_button())
            return true
        end
    end

    contents[#contents + 1] = create_options_archive_button()
    return true
end

local original_create_UIBox_options = create_UIBox_options
function create_UIBox_options()
    local t = original_create_UIBox_options()
    insert_options_menu_button(t)
    return t
end
