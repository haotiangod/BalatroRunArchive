local RunArchive = rawget(_G, "BalatroRunArchive") or {}
_G.BalatroRunArchive = RunArchive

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

local ARCHIVE_KEY = "balatro_run_archive"
-- Remember WHICH run has been marked, not just a boolean. A boolean survives a "Continue"
-- start: Game:start_run with savetext reuses the loaded record instead of calling
-- create_new_run_record, so the flag stayed true from the previous run's win and the next win was
-- silently skipped (run #60: 8-3 cleared, vanilla streak intact, archive still "unknown").
local win_saved_id = nil
local CURRENT_KEY = "balatro_run_archive_current"
local ARCHIVE_VERSION = 1
-- 2000 而不是原版的 500：一局一个文件，500 这个数字只影响 index 的大小，不影响单局文件。
-- 2000 局时 index 约 4 万个常量，离 LuaJIT 的 65,536 还有余量；再往上 index 自己就会撞墙。
local MAX_RUNS = 2000
-- A blind normally gives 4 hands + 3 discards; 40 leaves room for mods that hand out more.
local MAX_HAND_PLAYS_PER_BLIND = 40
-- Warn once per blind if a shop produces far more actions than expected. A normal blind is under
-- 30; 200 costs about 17 KB and 400 constants, still harmless -- the point is to catch a mod that
-- runs away, not to throttle anything.
local SHOP_ITEM_WARN = 200
local warned_nodes = {}
local MAX_FINAL_CARDS = 140
local LIST_PAGE_SIZE = 5
local DECK_PAGE_SIZE = 6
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
        abandoned = "Unknown",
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
        abandoned = "未知",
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
        abandoned = "未知",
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

local function now_text()
    if os and os.date then
        local ok, result = pcall(os.date, "%Y-%m-%d %H:%M")
        if ok and result then return result end
    end
    return "Unknown time"
end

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

local function profile()
    if not G or not G.PROFILES or not G.SETTINGS or not G.SETTINGS.profile then return nil end
    return G.PROFILES[G.SETTINGS.profile]
end

-- === standalone storage: one file per run, outside profile.jkr ===
-- Comfort Pack kept every run inside the profile. At 58 runs that was a 14.5 MB Lua chunk, past
-- LuaJIT's 65,536-constant ceiling, so load_profile returned nil and the game crashed on start.
-- One run is about 13k constants, so one file per run keeps every chunk small.
-- One archive per profile slot. The game has three save slots (G.SETTINGS.profile), and players
-- use them for different things -- a replay slot, an endless slot, a normal-seed slot. Keeping
-- them in one list mixed all three together, so the archive now lives under p1 / p2 / p3 and
-- follows whichever slot is active.
local ARCHIVE_ROOT = "comfort-run-history"

local function profile_slot()
    local slot = G and G.SETTINGS and G.SETTINGS.profile
    return tostring(slot or 1)
end

local function data_dir()
    return ARCHIVE_ROOT .. "/p" .. profile_slot()
end

local function index_file()
    return data_dir() .. "/index.lua"
end

local function runs_dir()
    return data_dir() .. "/runs"
end
local compile = loadstring or load

-- The fields the list, the filters and compute_stats read; everything else stays in the run file.
local SUMMARY_FIELDS = {
    "id", "status", "result", "started_at", "finished_at", "updated_at",
    "deck_key", "deck_set", "deck_name", "stake", "seed", "seeded", "challenge",
    "start_ante", "final_ante", "final_round", "win_ante",
    "best_hand_score", "endless_reached", "blind_key", "blind_name", "blind_fallback"
}

local function encode_value(value, out, depth)
    depth = depth or 0
    if depth > 12 then return end
    local t = type(value)
    if t == "string" then
        out[#out + 1] = string.format("%q", value)
    elseif t == "number" then
        out[#out + 1] = value ~= value and "0" or string.format("%.14g", value)
    elseif t == "boolean" then
        out[#out + 1] = value and "true" or "false"
    elseif t == "table" then
        out[#out + 1] = "{"
        for k, v in pairs(value) do
            local kt = type(k)
            if kt == "string" then
                out[#out + 1] = "[" .. string.format("%q", k) .. "]="
            elseif kt == "number" then
                out[#out + 1] = "[" .. tostring(k) .. "]="
            end
            encode_value(v, out, depth + 1)
            out[#out + 1] = ","
        end
        out[#out + 1] = "}"
    end
end

-- Soft fuse: warn once per file when a run gets unusually large, but keep writing everything.
-- The thresholds are deliberately far above anything the vanilla game can reach (a fully packed
-- Ante-39 run is ~440 KB, ~1.47 MB with hands enabled). If one does fire, that tells us a mod is
-- producing far more data than expected and it is time to measure before changing the layout.
local FILE_SIZE_WARN = 2 * 1024 * 1024
local warned_paths = {}

local function write_lua(path, value)
    local dir = path:match("^(.*)/[^/]+$")
    if dir then love.filesystem.createDirectory(dir) end
    local out = {}
    encode_value(value, out, 0)
    local body = "return " .. table.concat(out) .. "\n"
    if #body > FILE_SIZE_WARN and not warned_paths[path] then
        warned_paths[path] = true
        print(string.format("[RunArchive] large file: %s = %d bytes", tostring(path), #body))
    end
    return love.filesystem.write(path, body)
end

local function read_lua(path)
    local raw = love.filesystem.read(path)
    if not raw then return nil end
    local chunk = compile(raw, path)
    if not chunk then return nil end
    local ok, value = pcall(chunk)
    if not ok then return nil end
    return value
end

local archive_cache = nil
local archive_cache_slot = nil

local function archive()
    local slot = profile_slot()
    if archive_cache and archive_cache_slot == slot then return archive_cache end
    -- The slot changed (P1 -> P2), so anything that pointed into the old archive has to go.
    if archive_cache_slot ~= nil and archive_cache_slot ~= slot then
        RunArchive.current = nil
        RunArchive.detail_id = nil
        RunArchive.list_page = 1
        RunArchive.node_id = nil
    end
    archive_cache_slot = slot
    local data = read_lua(index_file())
    if type(data) ~= "table" or type(data.runs) ~= "table" then
        data = { version = ARCHIVE_VERSION, next_id = 1, runs = {} }
    end
    data.version = ARCHIVE_VERSION
    data.next_id = tonumber(data.next_id) or 1
    for _, run in ipairs(data.runs) do run._summary = true end
    archive_cache = data
    return archive_cache
end

local function run_path(id)
    return string.format("%s/%s.lua", runs_dir(), tostring(id))
end

-- A run read from the index carries only the summary fields; the detail screen needs the record.
local function load_run_detail(run)
    if type(run) ~= "table" or not run.id or not run._summary then return run end
    local full = read_lua(run_path(run.id))
    if type(full) ~= "table" then return run end
    full.id = full.id or run.id
    return full
end

local function save_archive()
    local a = archive_cache
    if not a then return end
    love.filesystem.createDirectory(runs_dir())
    local summaries = {}
    for _, run in ipairs(a.runs) do
        if not run._summary then
            write_lua(run_path(run.id), run)
            run._summary = true
        end
        local s = {}
        for _, key in ipairs(SUMMARY_FIELDS) do s[key] = run[key] end
        summaries[#summaries + 1] = s
    end
    write_lua(index_file(), { version = a.version, next_id = a.next_id, runs = summaries })
end

local function clear_archive()
    local a = archive()
    if not a then return end
    for _, run in ipairs(a.runs) do
        if run.id then love.filesystem.remove(run_path(run.id)) end
    end
    a.runs = {}
    a.next_id = 1
    save_archive()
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

local function card_save_data(card)
    if not card or type(card.save) ~= "function" then return nil end
    local ok, saved = pcall(function() return card:save() end)
    if ok and type(saved) == "table" then
        return plain_copy(saved)
    end
    return nil
end

local function card_key_data(card)
    if not card then return nil end
    local card_key = card.config and card.config.card_key or nil
    local front = card.config and card.config.card or nil
    if (not card_key or not (G.P_CARDS and G.P_CARDS[card_key])) and G.P_CARDS and front then
        for key, value in pairs(G.P_CARDS) do
            if value == front then
                card_key = key
                break
            end
        end
    end
    if (not card_key or not (G.P_CARDS and G.P_CARDS[card_key])) and G.P_CARDS and card.base then
        for key, value in pairs(G.P_CARDS) do
            if value and value.suit == card.base.suit and value.value == card.base.value then
                card_key = key
                break
            end
        end
    end
    if (not card_key or not (G.P_CARDS and G.P_CARDS[card_key])) and SMODS and SMODS.Suits and SMODS.Ranks and card.base then
        local suit = SMODS.Suits[card.base.suit]
        local rank = SMODS.Ranks[card.base.value]
        if suit and rank and suit.card_key and rank.card_key then
            card_key = suit.card_key .. "_" .. rank.card_key
        end
    end
    return card_key
end

local function card_data(card)
    if not card then return { fallback = "?" } end

    local key, set, fallback = center_data(card)
    local data = {
        key = key,
        center_key = key,
        set = set,
        fallback = fallback,
        card_key = card_key_data(card),
        card_state = card_save_data(card),
        seal = card.seal,
        edition = edition_key(card)
    }

    if card.base then
        data.base = plain_copy(card.base)
        data.rank = card.base.value or card.base.id
        data.suit = card.base.suit
    end

    if set == "Enhanced" or (key and key ~= "c_base" and key ~= "m_base" and key ~= "Base") then
        data.enhancement_key = key
        data.enhancement_set = set
        data.enhancement_name = fallback
    end

    return data
end

local function area_cards(area, limit)
    local cards = {}
    if not area or type(area.cards) ~= "table" then return cards, 0 end
    local total = #area.cards
    for i = 1, math.min(total, limit or total) do
        cards[#cards + 1] = card_data(area.cards[i])
    end
    return cards, total
end

local function playing_cards(limit)
    local cards = {}
    local source = G and G.playing_cards or nil
    if type(source) ~= "table" then return cards, 0 end
    for i = 1, math.min(#source, limit or #source) do
        cards[#cards + 1] = card_data(source[i])
    end
    return cards, #source
end

local function current_ante()
    return G and G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante or nil
end

local function current_round()
    return G and G.GAME and G.GAME.round or nil
end

local function blind_data()
    local blind = G and G.GAME and G.GAME.blind or nil
    if not blind then return nil, nil, nil end
    local config = blind.config and blind.config.blind or nil
    return config and config.key or nil, config and config.name or blind.name, blind.name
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

local function selected_back_data()
    if not G or not G.GAME then return nil, nil, nil end
    local center = G.GAME.selected_back_key or (G.GAME.selected_back and G.GAME.selected_back.effect and G.GAME.selected_back.effect.center)
    if center then
        return center.key, center.set or "Back", center.name or G.GAME.selected_back and G.GAME.selected_back.name
    end
    if G.GAME.selected_back then
        return nil, "Back", G.GAME.selected_back.name
    end
    return nil, "Back", nil
end

local function localized_deck(run)
    if not run then return "-" end
    return localized_name(run.deck_key, run.deck_set or "Back", run.deck_name or run.deck_key or "-")
end

local function localized_stake(run)
    if not run or not run.stake then return "-" end
    local stake_center = G and G.P_CENTER_POOLS and G.P_CENTER_POOLS.Stake and G.P_CENTER_POOLS.Stake[run.stake] or nil
    if stake_center then
        return localized_name(stake_center.key, stake_center.set or "Stake", stake_center.name)
    end
    return loc("stake") .. " " .. tostring(run.stake)
end

local function current_run_record()
    if not G or not G.GAME then return nil end
    local current = G.GAME[CURRENT_KEY]
    if type(current) ~= "table" then return nil end
    return current
end

local function upsert_run(run, should_save)
    if type(run) ~= "table" or not run.id then return end
    local a = archive()
    if not a then return end

    local copy = plain_copy(run)
    copy._summary = nil -- a real record must reach its own file, never stay a summary
    for i, existing in ipairs(a.runs) do
        if existing.id == copy.id then
            a.runs[i] = copy
            if should_save then save_archive() end
            return
        end
    end

    table.insert(a.runs, 1, copy)
    while #a.runs > MAX_RUNS do
        local dropped = table.remove(a.runs)
        if dropped and dropped.id then love.filesystem.remove(run_path(dropped.id)) end
    end
    if should_save then save_archive() end
end

-- The node the run got furthest on: highest ante, then highest slot. Console jumps can leave the
-- nodes out of order (a 8-3 recorded, then back to 2-3), so "last in the list" is not reliable.
local function furthest_node(run)
    local best
    for _, node in ipairs(run.nodes or {}) do
        local ante = tonumber(node.ante) or 0
        local slot = tonumber(node.slot) or 0
        local best_ante = best and (tonumber(best.ante) or 0) or -1
        local best_slot = best and (tonumber(best.slot) or 0) or -1
        if ante > best_ante or (ante == best_ante and slot > best_slot) then best = node end
    end
    return best
end

-- An abandoned run never reached snapshot_final_state, so its final_* fields still hold the values
-- written at run start (ante 1, round 0, no money) and the overview reads like a one-blind run.
-- Fill them from the furthest node instead. Only used for runs that were still in progress, so a
-- real finish is never overwritten.
local function backfill_final_from_nodes(full)
    local node = furthest_node(full)
    if not node then return end
    local ante = tonumber(node.ante)
    local slot = tonumber(node.slot)
    if ante and (tonumber(full.final_ante) or 0) < ante then full.final_ante = ante end
    if ante and slot then
        local round = ((ante - 1) * 3) + slot
        if (tonumber(full.final_round) or 0) < round then full.final_round = round end
    end
    if (not full.blind_key or full.blind_key == "") and node.blind_key then full.blind_key = node.blind_key end
    if (not full.blind_name or full.blind_name == "") and node.blind_name then full.blind_name = node.blind_name end
    if (not full.blind_fallback or full.blind_fallback == "") and node.blind_fallback then full.blind_fallback = node.blind_fallback end
    if full.final_money == nil and node.dollars ~= nil then full.final_money = node.dollars end
    if full.hands_left == nil and node.hands_left ~= nil then full.hands_left = node.hands_left end
    if full.discards_left == nil and node.discards_left ~= nil then full.discards_left = node.discards_left end
end

-- Balatro keeps a single save slot, so a run that was still open when a new one starts can never be
-- resumed. Its result is not a loss: mark it unknown, stamp the end time and flush it, so the streak
-- counter sees a break instead of silently skipping it.
local function abandon_open_runs(a)
    if not a then return false end
    local changed = false
    for _, run in ipairs(a.runs) do
        if run.status == "in_progress" then
            local full = run
            if run._summary then
                local loaded = read_lua(run_path(run.id))
                if type(loaded) == "table" then full = loaded end
            end
            local stamp = now_text()
            backfill_final_from_nodes(full)
            full.status = "abandoned"
            full.result = "abandoned"
            full.finished_at = full.finished_at or stamp
            full.updated_at = stamp
            write_lua(run_path(full.id), full)
            run.status = "abandoned"
            run.result = "abandoned"
            run.finished_at = full.finished_at
            run.updated_at = stamp
            -- keep the index summary in step with the file, or the list keeps showing ante 1
            run.final_ante = full.final_ante
            run.final_round = full.final_round
            run.blind_key = full.blind_key
            run.blind_name = full.blind_name
            run.blind_fallback = full.blind_fallback
            run._summary = true
            changed = true
        end
    end
    return changed
end

local function create_new_run_record()
    win_saved_id = nil
    local a = archive()
    if not a or not G or not G.GAME then return nil end
    abandon_open_runs(a)

    local deck_key, deck_set, deck_name = selected_back_data()
    local blind_key, blind_name, blind_fallback = blind_data()
    local id = a.next_id or 1
    a.next_id = id + 1

    local current = {
        version = ARCHIVE_VERSION,
        id = id,
        status = "in_progress",
        result = "in_progress",
        started_at = now_text(),
        updated_at = now_text(),
        -- Baselines for the shop counters. They must start at zero: capture_shop subtracts the
        -- previous value, and seeding them from the first reading would swallow the first shop.
        last_rerolls = 0,
        last_purchased = 0,
        last_vouchers = {},
        deck_key = deck_key,
        deck_set = deck_set or "Back",
        deck_name = deck_name,
        stake = G.GAME.stake,
        seed = G.GAME.pseudorandom and G.GAME.pseudorandom.seed or nil,
        seeded = G.GAME.seeded and true or false,
        challenge = G.GAME.challenge,
        start_ante = current_ante(),
        final_ante = current_ante(),
        final_round = current_round(),
        blind_key = blind_key,
        blind_name = blind_name,
        blind_fallback = blind_fallback,
        best_hand_score = 0,
        hands = {}
    }

    G.GAME[CURRENT_KEY] = current
    RunArchive.current = current
    upsert_run(current, true)
    return current
end

local function ensure_current_run()
    local current = current_run_record()
    if current then
        RunArchive.current = current
        return current
    end
    return create_new_run_record()
end

local function sync_saved_current_to_profile()
    if G and G.SAVED_GAME and G.SAVED_GAME.GAME and type(G.SAVED_GAME.GAME[CURRENT_KEY]) == "table" then
        upsert_run(G.SAVED_GAME.GAME[CURRENT_KEY], false)
    end
end

-- Picking a card out of an opened booster runs through use_card too, but the card is not a
-- consumable, so it needs its own flag to be told apart from buying or using something.
-- Steamodded opens every registered pack with its own state (globals.lua: SMODS_BOOSTER_OPENED =
-- 999, set in card.lua when the pack is opened), so the five vanilla states alone never match and
-- a picked Joker would fall through every branch of the use_card hook unrecorded.
local function in_pack_state()
    local state = G and G.STATE
    local states = G and G.STATES
    if not state or not states then return false end
    return state == states.TAROT_PACK or state == states.PLANET_PACK or state == states.SPECTRAL_PACK
        or state == states.STANDARD_PACK or state == states.BUFFOON_PACK
        or state == states.SMODS_BOOSTER_OPENED
end

-- Every action is written straight onto the blind it belongs to. The rule is positional: a blind
-- owns itself plus the shop that follows it, which is exactly nodes[#nodes] until the next
-- begin_blind() opens a new one. So the target is known the moment the action happens and nothing
-- has to be buffered, sliced by a cursor, or re-mapped when an old event is trimmed.
--
-- One consequence worth knowing:
--   * The node is opened at the start of the blind, so a consumable used during the fight and a
--     card bought in the shop that follows both land on the same node -- which is the whole point.
local function append_event(kind, card, extra)
    local current = ensure_current_run()
    if not current then return end
    local nodes = current.nodes
    if type(nodes) ~= "table" or #nodes == 0 then return end

    local node = nodes[#nodes]
    node.shop = node.shop or { packs = 0, purchased = 0, rerolls = 0, vouchers = {} }
    node.shop.items = node.shop.items or {}

    local data = card and card_data(card) or nil
    local entry = {
        kind = kind,
        name = (data and data.fallback) or (data and data.key) or "?",
        key = data and data.key,
        set = data and data.set
    }
    -- A consumable can be used mid-fight or in the shop. The old code filed both under the shop;
    -- record which phase it happened in so the detail page can split them. A pack's "gain" is
    -- delayed and may land after the state changed, so it inherits the phase of its "use".
    local phase = (G and G.STATES and G.STATE == G.STATES.SHOP) and "shop" or "play"
    local last = node.shop.items[#node.shop.items]
    -- A consumable spent straight out of a pack lands right after that pack's "use" row (see the
    -- use_card hook), so it belongs to the pack's phase instead of whatever state the pack screen
    -- reports (a pack state, or BLIND_SELECT for a tag-given pack).
    if kind == "use" and last and last.kind == "use" and last.set == "Booster" then
        phase = last.phase or phase
    end
    if kind == "gain" and extra ~= "tag" then
        -- Two sources, two targets. "pack" is a card taken out of an opened pack: it belongs to
        -- the nearest Booster row, skipping any "use" row the same pack produced (a consumable
        -- spent inside the pack is listed between them). "spawn" is what a card creates when it is
        -- used (Emperor -> tarots, Judgement -> Joker, Soul -> legendary): it belongs to the
        -- nearest use row. Without this split the second card of a Mega pack was filed under the
        -- first card's "use" row.
        local target = nil
        if extra == "pack" then
            for i = #node.shop.items, 1, -1 do
                local item = node.shop.items[i]
                if item.kind == "use" and item.set == "Booster" then
                    target = item
                    break
                end
            end
        elseif last and last.kind == "use" then
            target = last
        end
        if target then
            entry.phase = target.phase or phase
            target.gained = target.gained or {}
            target.gained[#target.gained + 1] = entry
        else
            entry.phase = phase
            node.shop.items[#node.shop.items + 1] = entry
        end
    elseif kind == "skip" and last and last.kind == "use" and last.set == "Booster" then
        -- Skipping closes the pack that is already on the list, so hang the result on that row:
        -- it renders as "Jumbo Buffoon Pack -> Skipped" and inherits the pack's shop phase. As a
        -- row of its own it would carry phase = play (G.STATE is a pack state, not SHOP) and end
        -- up under "during the blind" instead of next to its pack.
        last.skipped = true
    else
        entry.phase = phase
        node.shop.items[#node.shop.items + 1] = entry
    end
    local count = #node.shop.items
    if count > SHOP_ITEM_WARN and not warned_nodes[node] then
        warned_nodes[node] = true
        print(string.format("[RunArchive] shop actions high: run %s blind %s = %d items",
            tostring(current.id), tostring(node.label), count))
    end
    current.updated_at = now_text()
end

-- === tarot spawn: Judgement / The Soul / Emperor / High Priestess / The Fool ===
-- Read straight out of vanilla card.lua: every one of these spawns through create_card(), inside a
-- delayed E_MANAGER event (delay 0.4), and each call carries its own key_append:
--   Judgement 'jud' | The Soul 'sou' | Emperor 'emp' | High Priestess 'pri' | The Fool 'fool'
-- That is a far better hook than watching the area and diffing it: the argument names the source,
-- so nothing else can be caught by accident, and the card handed back is the real object (already
-- add_to_deck()'d and emplaced by the time the event returns).
-- Every key_append vanilla uses when a Joker creates a Tarot or Spectral card (card.lua):
--   fool 1698 The Fool      emp/pri 1727 Emperor / High Priestess
--   jud/sou 1739 Judgement / The Soul
--   8ba 2632+3515 8 Ball          hal 2710  Hallucination (on opening a pack)
--   car 2942  Cartomancer        sixth 3013 Sixth Sense
--   vag 4168  Vagabond           sup 4192   Superposition
--   sea 4212  Seance
-- The Empress is NOT here on purpose: it does not spawn anything, it adds Mult to two cards.
-- Blue Seal's 'blusl' (1364, a Planet from a seal rather than a Joker) is also left out.
local SPAWN_KEY_APPEND = {
    jud = true, sou = true, emp = true, pri = true, fool = true,
    ["8ba"] = true, hal = true, car = true, sixth = true, vag = true, sup = true, sea = true
}
-- Tag rewards that hand over a Joker use the same function with their own key_append
-- (tag.lua: Top-up 'top', Rare 'rta', Uncommon 'uta'). Recording them keeps a skipped blind's
-- node showing what the tag actually gave; the three keys appear nowhere else in the game dump.
local TAG_JOKER_KEY_APPEND = { top = true, rta = true, uta = true }

-- Forwarded through "..." on purpose: vanilla's signature is
-- create_card(_type, area, legendary, _rarity, skip_materialize, soulable, forced_key, key_append)
-- and key_append is the 8th positional argument. Taking it with select() means an extra argument
-- added upstream later cannot shift it.
local original_create_card = create_card
if type(original_create_card) == "function" then
    create_card = function(...)
        local card = original_create_card(...)
        local key_append = select(8, ...)
        if card and key_append then
            if SPAWN_KEY_APPEND[key_append] then
                append_event("gain", card, "spawn")
            elseif TAG_JOKER_KEY_APPEND[key_append] then
                -- Independent row: it comes from a tag, not from the pack / card that happens to
                -- sit right above it on the list.
                append_event("gain", card, "tag")
            end
        end
        return card
    end
end

-- Compact card identity for a hand. card_data() would dump the whole 22-field card_state here --
-- about 1.9 KB per card -- and with 4-7 hands per blind over 39 antes that alone reaches 8.5 MB.
-- The hand view only needs to identify the cards, so keep rank / suit / enhancement / edition /
-- seal and drop the rest.
local function highlighted_cards()
    local cards = {}
    if not G or not G.hand or type(G.hand.highlighted) ~= "table" then return cards end
    for _, card in ipairs(G.hand.highlighted) do
        local base = card.base or {}
        local ability = card.ability or {}
        cards[#cards + 1] = {
            rank = base.value,
            suit = base.suit,
            enhancement = ability.enhancement_key,
            edition = card.edition and card.edition.key,
            seal = card.seal
        }
    end
    return cards
end

-- === per-hand recording ===
-- One entry per hand played or discarded, stored on the blind it happened in (node.hand_plays).
-- The hand type comes from get_poker_hand_info while the cards are still highlighted; the score
-- is backfilled later by the check_and_set_high_score hook. This is a second, finer view than the
-- per-blind hand-type summary in node.hands, which is what the archive used to show on its own.
local function append_hand(kind)
    local current = ensure_current_run()
    if not current then return end

    local hand_key = nil
    if kind == "play" and G and G.FUNCS and type(G.FUNCS.get_poker_hand_info) == "function" then
        local ok, text_key = pcall(function()
            return G.FUNCS.get_poker_hand_info(G.hand.highlighted)
        end)
        if ok and text_key and text_key ~= "NULL" then
            hand_key = text_key
        end
    end

    local nodes = current.nodes
    if type(nodes) ~= "table" or #nodes == 0 then return end
    local node = nodes[#nodes]
    node.hand_plays = node.hand_plays or {}
    local plays = node.hand_plays
    plays[#plays + 1] = {
        kind = kind,
        hand_key = hand_key,
        cards = highlighted_cards(),
        at = now_text()
        -- `chips` is filled in by the check_and_set_high_score hook once this hand finishes.
    }
    -- A blind is normally a handful of hands, but keep a hard ceiling in case a mod hands out
    -- extra hands indefinitely. Dropping the oldest is preferable to a runaway file.
    if #plays > MAX_HAND_PLAYS_PER_BLIND then table.remove(plays, 1) end
    current.updated_at = now_text()
end

local function snapshot_final_state(current)
    if not current or not G or not G.GAME then return end
    local blind_key, blind_name, blind_fallback = blind_data()

    current.updated_at = now_text()
    current.final_ante = current_ante()
    current.final_round = current_round()
    current.blind_key = blind_key or current.blind_key
    current.blind_name = blind_name or current.blind_name
    current.blind_fallback = blind_fallback or current.blind_fallback
    current.final_money = G.GAME.dollars
    current.hands_left = G.GAME.current_round and G.GAME.current_round.hands_left or nil
    current.discards_left = G.GAME.current_round and G.GAME.current_round.discards_left or nil
    current.win_ante = G.GAME.win_ante
    -- Ante, not G.GAME.won: vanilla sets won the moment you reach the act-8 boss, before it knows
    -- whether you cleared it, so a lost boss would otherwise be filed as an endless run.
    current.endless_reached = (G.GAME.round_resets and G.GAME.win_ante and G.GAME.round_resets.ante > G.GAME.win_ante) or false

    current.final_jokers, current.final_joker_count = area_cards(G.jokers, 40)
    current.final_consumables, current.final_consumable_count = area_cards(G.consumeables, 20)
    current.final_deck, current.final_deck_count = playing_cards(MAX_FINAL_CARDS)

    current.vouchers = {}
    for key, used in pairs(G.GAME.used_vouchers or {}) do
        if used then current.vouchers[#current.vouchers + 1] = { key = key, set = "Voucher" } end
    end

    current.tags = {}
    for _, tag in ipairs(G.GAME.tags or {}) do
        if tag then current.tags[#current.tags + 1] = { key = tag.key, fallback = tag.name } end
    end

    local scores = G.GAME.round_scores or {}
    -- Jokers whose tooltip reads global run state instead of their own ability: Supernova reads
    -- G.GAME.hands[*].played, Fortune Teller reads G.GAME.consumeable_usage_total.tarot. A card
    -- rebuilt from the archive therefore hovers with the CURRENT run's numbers (or zeros). Store
    -- the two globals so the detail page can print them as text instead of trusting the tooltip.
    current.tarot_used_total = (G.GAME.consumeable_usage_total and G.GAME.consumeable_usage_total.tarot) or 0
    for _, card in ipairs(G.jokers and G.jokers.cards or {}) do
        if card and card.ability and card.ability.name == "Fortune Teller" then
            current.fortune_teller_extra = tonumber(card.ability.extra) or 1
        end
    end
    -- Final poker-hand levels (user request, 2026-12-06). Kept out of final_jokers / final_deck so
    -- the final-state tab stays short: a leveled run can have a dozen rows here.
    current.hand_levels = {}
    for key, hand in pairs(G.GAME.hands or {}) do
        if type(hand) == "table" then
            current.hand_levels[#current.hand_levels + 1] = {
                key = hand.key or key,
                level = tonumber(hand.level) or 1,
                played = tonumber(hand.played) or 0,
                order = tonumber(hand.order) or 99
            }
        end
    end
    table.sort(current.hand_levels, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        if a.order ~= b.order then return a.order < b.order end
        return tostring(a.key) < tostring(b.key)
    end)
    current.cards_played = scores.cards_played and scores.cards_played.amt or current.cards_played
    current.cards_discarded = scores.cards_discarded and scores.cards_discarded.amt or current.cards_discarded
    current.cards_purchased = scores.cards_purchased and scores.cards_purchased.amt or current.cards_purchased
    current.times_rerolled = scores.times_rerolled and scores.times_rerolled.amt or current.times_rerolled
end

local function finalize_run(result)
    local current = ensure_current_run()
    if not current then return end

    snapshot_final_state(current)

    if result == "win" then
        current.won = true
        if current.result ~= "endless_loss" then
            current.result = "win"
            current.status = "finished"
            current.finished_at = current.finished_at or now_text()
        end
    elseif result == "endless_loss" then
        current.won = true
        current.result = "endless_loss"
        current.status = "finished"
        current.finished_at = now_text()
    elseif result == "loss" then
        current.result = current.won and "endless_loss" or "loss"
        current.status = "finished"
        current.finished_at = now_text()
    end

    G.GAME[CURRENT_KEY] = current
    upsert_run(current, true)
end

-- One record per blind node: which poker hands were played in that blind, the chips it took, the
-- money left when it ended. Ante and slot combine into the 1-1 / 1-2 / 1-3 label the detail page
-- groups by. played_this_round is reset at the start of each round, so reading it in end_round
-- gives exactly that blind's hands.
local function blind_slot()
    local blind = G and G.GAME and G.GAME.blind or nil
    local kind = (blind and type(blind.get_type) == "function") and blind:get_type() or nil
    if kind == "Big" then return 2 end
    if kind == "Boss" then return 3 end
    return 1
end

-- The joker row as it stands when a blind opens. Storing presence per blind means a joker's
-- lifetime is read by looking, not by pairing buy and sell events: a joker that is destroyed,
-- transformed, eaten or self-destructs simply stops showing up in the next snapshot, and nothing
-- has to be inferred. Keys only, in row order, so two copies of the same joker stay two entries
-- and a 25-blind run grows by roughly 1 KB. The one thing this cannot see is a joker bought and
-- sold inside the same shop -- it never opens a blind. The buy/sell rows still record that.
local function joker_keys()
    local area = G and G.jokers
    if type(area) ~= "table" or type(area.cards) ~= "table" then return nil end
    local keys = {}
    for _, card in ipairs(area.cards) do
        local center = card and card.config and card.config.center
        local key = center and center.key
        if key then keys[#keys + 1] = key end
    end
    if #keys == 0 then return nil end
    return keys
end

-- A blind owns itself plus the shop that follows it. The node is opened at the START of the blind,
-- right after new_round() has installed G.GAME.blind, so actions taken during the fight -- tarot
-- uses, hands played -- already have a node to land on. Before this change the node was created
-- at end_round, and anything used in combat was filed under the previous blind.
local function begin_blind()
    local current = current_run_record()
    if not current or not G or not G.GAME then return end
    local ante = tonumber(current_ante())
    if not ante then return end
    local slot = blind_slot()
    -- The chosen blind is on round_resets before new_round installs G.GAME.blind; reading the
    -- latter at blind start can still see the previous blind's config, which loses the boss name
    -- (1-3 showed as a bare "1-3" while 1-1 / 1-2 were fine). Prefer the chosen object.
    local chosen = G.GAME.round_resets and G.GAME.round_resets.blind
    local chosen_config = chosen and chosen.config and chosen.config.blind
    local key = chosen_config and chosen_config.key
    local name = chosen_config and chosen_config.name
    local fallback = chosen and chosen.name
    if not key then key, name, fallback = blind_data() end
    current.nodes = current.nodes or {}
    current.nodes[#current.nodes + 1] = {
        ante = ante,
        slot = slot,
        label = tostring(ante) .. "-" .. tostring(slot),
        blind_key = key,
        blind_name = name,
        blind_fallback = fallback,
        chips = 0,
        dollars = 0,
        hands_left = 0,
        discards_left = 0,
        hands = {},
        hand_plays = {},
        shop = { packs = 0, purchased = 0, rerolls = 0, vouchers = {}, items = {} },
        jokers = joker_keys(),
        at = now_text()
    }
    -- Fallback win (user decision, 2026-12-05): reaching act 9 means the act-8 boss was cleared.
    -- win_game() stays the primary signal; this covers the paths where it never runs (a console
    -- jump, a mod that skips the win screen, an odd blind_on_deck at the time end_round fires).
    -- win_saved_id makes it fire once per record, and finalize_run ignores a second call anyway.
    local win_ante = tonumber(G.GAME.win_ante) or 8
    if win_saved_id ~= current.id and ante > win_ante then
        local ok, err = pcall(finalize_run, "win")
        if ok then
            win_saved_id = current.id
            print("[BalatroRunArchive] win captured (act 9) id=" .. tostring(current.id))
        else
            -- Leave the guard clear: the next blind / win_game() can still try again.
            print("[BalatroRunArchive] act-9 win capture failed: " .. tostring(err))
        end
    end
    upsert_run(current, true)
end

-- A skipped blind still owns a node. It carries no score, but it is where the tag and anything the
-- tag hands over (a free pack, a Joker) are filed, so the "by ante" grid keeps a clickable cell
-- instead of a blank one. Must run BEFORE the vanilla skip_blind: that function flips
-- blind_on_deck to the next blind and fires the tag on the same frame.
local SKIP_BLIND_SLOT = { Small = 1, Big = 2, Boss = 3 }

local function begin_skipped_blind(tag)
    local current = current_run_record()
    if not current or not G or not G.GAME then return end
    local resets = G.GAME.round_resets or {}
    local ante = tonumber(resets.ante) or tonumber(current_ante())
    if not ante then return end
    local on_deck = G.GAME.blind_on_deck
    local slot = SKIP_BLIND_SLOT[on_deck]
    if not slot then return end

    local label = tostring(ante) .. "-" .. tostring(slot)
    current.nodes = current.nodes or {}
    local nodes = current.nodes
    -- Skip-SL can rewind past this point and fire the hook again; never open the same cell twice.
    for _, node in ipairs(nodes) do
        if node.label == label and node.skipped then return end
    end

    local chosen = resets.blind_choices and resets.blind_choices[on_deck]
    local chosen_config = chosen and chosen.config and chosen.config.blind
    -- Only the small and big blind can be skipped. Their keys are fixed, so name them directly
    -- instead of leaving "?" when blind_choices does not carry the config on this path.
    local blind_key = (slot == 1 and "bl_small") or (slot == 2 and "bl_big") or nil
    local blind_name = (slot == 1 and "Small Blind") or (slot == 2 and "Big Blind") or nil
    nodes[#nodes + 1] = {
        ante = ante,
        slot = slot,
        label = label,
        blind_key = (chosen_config and chosen_config.key) or blind_key,
        blind_name = (chosen_config and chosen_config.name) or blind_name,
        blind_fallback = (chosen and chosen.name) or blind_name,
        skipped = true,
        tag = tag and { key = tag.key, fallback = tag.name } or nil,
        chips = 0,
        dollars = 0,
        hands_left = 0,
        discards_left = 0,
        hands = {},
        hand_plays = {},
        shop = { packs = 0, purchased = 0, rerolls = 0, vouchers = {}, items = {} },
        jokers = joker_keys(),
        at = now_text()
    }
    current.updated_at = now_text()
    upsert_run(current, true)
end

-- Fills in the numbers that only exist once the round is over. end_round defers its own work into
-- a delayed event, and played_this_round is zeroed at the start of the next round, so this runs at
-- the call site. The node itself was already opened by begin_blind().
local function capture_node()
    local current = current_run_record()
    if not current or not G or not G.GAME then return end
    local nodes = current.nodes
    if type(nodes) ~= "table" or #nodes == 0 then
        -- A restored run may arrive here without a fresh node (older save).
        begin_blind()
        nodes = current.nodes
        if type(nodes) ~= "table" or #nodes == 0 then return end
    end
    local node = nodes[#nodes]

    local hands = {}
    for hand_key, state in pairs(G.GAME.hands or {}) do
        local played = tonumber(state.played_this_round) or 0
        if played > 0 then hands[#hands + 1] = { key = hand_key, count = played } end
    end
    table.sort(hands, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return tostring(a.key) < tostring(b.key)
    end)

    local round_state = G.GAME.current_round or {}
    -- If the blind was still unnamed at blind start, fill it in now that the round is complete.
    if not node.blind_name or node.blind_name == "" then
        local key, name, fallback = blind_data()
        if key then node.blind_key = key end
        if name then node.blind_name = name end
        if fallback then node.blind_fallback = fallback end
    end
    node.chips = tonumber(G.GAME.chips) or 0
    node.dollars = tonumber(G.GAME.dollars) or 0
    node.hands_left = tonumber(round_state.hands_left) or 0
    node.discards_left = tonumber(round_state.discards_left) or 0
    node.hands = hands
    upsert_run(current, true)
end

-- The shop totals between two blinds: packs opened, cards bought, rerolls spent, vouchers claimed.
-- The items themselves are already on the node (append_event puts them there as they happen), so
-- this only fills in the four counters. new_round() clears current_round.used_packs, so it has to
-- run before that, and the counters are diffs because round_scores accumulate across the run.
local function capture_shop()
    local current = current_run_record()
    if not current or not G or not G.GAME then return end
    local nodes = current.nodes
    if type(nodes) ~= "table" or #nodes == 0 then return end
    local node = nodes[#nodes]
    local shop = node.shop
    if type(shop) ~= "table" then
        shop = {}
        node.shop = shop
    end
    shop.items = shop.items or {}
    if shop.finalized then return end

    local packs = 0
    local round_state = G.GAME.current_round or {}
    for _, state in pairs(round_state.used_packs or {}) do
        if state == "USED" then packs = packs + 1 end
    end

    local scores = G.GAME.round_scores or {}
    local rerolls = tonumber(scores.times_rerolled and scores.times_rerolled.amt) or 0
    local purchased = tonumber(scores.cards_purchased and scores.cards_purchased.amt) or 0
    local prev_rerolls = tonumber(current.last_rerolls) or rerolls
    local prev_purchased = tonumber(current.last_purchased) or purchased

    local vouchers = {}
    for key in pairs(G.GAME.used_vouchers or {}) do vouchers[#vouchers + 1] = key end
    table.sort(vouchers)
    local known = current.last_vouchers or {}
    local fresh = {}
    for _, key in ipairs(vouchers) do
        if not known[key] then fresh[#fresh + 1] = key end
    end

    -- What the player actually bought or used between this blind and the next is already sitting
    -- in shop.items -- append_event wrote it there. Only the counters are computed here.
    shop.packs = packs
    shop.purchased = math.max(0, purchased - prev_purchased)
    shop.rerolls = math.max(0, rerolls - prev_rerolls)
    shop.vouchers = fresh
    shop.finalized = true
    current.last_rerolls = rerolls
    current.last_purchased = purchased
    current.last_vouchers = {}
    for _, key in ipairs(vouchers) do current.last_vouchers[key] = true end
    upsert_run(current, true)
end

local function result_label(run)
    if not run then return "-" end
    return loc(run.result or run.status or "in_progress")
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
        G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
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
        local lost = result == "loss"
        local deck_key = run.deck_key or run.deck_name or "-"
        -- A bucket is created for every run, including unknown ones, so the second rate below can
        -- count them in the denominator. Rows with no finished run are dropped after the loop, which
        -- keeps the list meaning what it did before: decks you have actually completed a run on.
        deck_stats[deck_key] = deck_stats[deck_key] or { name = localized_deck(run), wins = 0, total = 0, unknown = 0 }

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
            if result == "abandoned" then stats.current_streak = 0 end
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

local function find_run(id)
    local a = archive()
    if not a then return nil end
    for _, run in ipairs(a.runs or {}) do
        if tostring(run.id) == tostring(id) then
            if not run._summary then return run end
            local full = read_lua(run_path(run.id))
            if type(full) == "table" then
                full.id = full.id or run.id
                return full
            end
            return run
        end
    end
    return nil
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

local function deck_filter_options(runs)
    local options = { { value = "all", label = loc("all") } }
    local seen = { all = true }
    if type(runs) == "table" then
        for _, run in ipairs(runs) do
            local value = deck_filter_value(run)
            if not seen[value] then
                seen[value] = true
                options[#options + 1] = { value = value, label = localized_deck(run) }
            end
        end
    end
    table.sort(options, function(a, b)
        if a.value == "all" then return true end
        if b.value == "all" then return false end
        return tostring(a.label) < tostring(b.label)
    end)
    return options
end

local function stake_filter_options(runs)
    local options = { { value = "all", label = loc("all") } }
    local seen = { all = true }
    if type(runs) == "table" then
        for _, run in ipairs(runs) do
            local value = stake_filter_value(run)
            if not seen[value] then
                seen[value] = true
                options[#options + 1] = { value = value, label = localized_stake(run) }
            end
        end
    end
    table.sort(options, function(a, b)
        if a.value == "all" then return true end
        if b.value == "all" then return false end
        local na = tonumber(a.value)
        local nb = tonumber(b.value)
        if na and nb and na ~= nb then return na < nb end
        return tostring(a.label) < tostring(b.label)
    end)
    return options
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
    normalize_archive_filters(runs)
    return filtered_sorted_runs(runs)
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
        G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive() })
    end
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
    clear_archive()
    if G and G.GAME then G.GAME[CURRENT_KEY] = nil end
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
        G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
    end

    local scale = is_chinese_language() and 0.26 or 0.23
    local result_colour = (run.result == "win" or run.result == "endless_loss") and G.C.GREEN
        or (run.result == "loss" and G.C.RED or G.C.ORANGE)
    local summary = localized_deck(run) .. " / " .. localized_stake(run)
    local progress = loc("ante") .. " " .. tostring(run.final_ante or "-") .. " / " .. result_label(run)

    return { n = G.UIT.R, config = { align = "cm", padding = 0.05, r = 0.08, colour = G.C.UI.TRANSPARENT_DARK }, nodes = {
        { n = G.UIT.C, config = { align = "cl", minw = 1.05, maxw = 1.05, padding = 0.04 }, nodes = {
            text_node("#" .. tostring(run.id), scale, G.C.UI.TEXT_LIGHT, true)
        }},
        two_line_cell(summary, run.started_at or "-", 4.6, scale, G.C.UI.TEXT_LIGHT, G.C.UI.TEXT_LIGHT),
        two_line_cell(progress, loc("seed") .. ": " .. tostring(run.seed or "-"), 3.5, scale, result_colour, G.C.UI.TEXT_LIGHT),
        simple_button(loc("detail"), detail_func, G.C.BLUE, 1.1)
    }}
end

local function archive_tab_button(label, tab)
    local func = "runarchive_tab_" .. tab
    return simple_button(label, func, RunArchive.archive_tab == tab and G.C.GREEN or G.C.BLUE, 1.5)
end

local function filter_button(label, value, func, minw, id)
    return simple_button(label .. ": " .. tostring(value or loc("all")), func, G.C.BLUE, minw or 2.45,
        is_chinese_language() and 0.27 or 0.24, id)
end

-- Dropdown state: which filter's option list is open, if any. Clicking the same filter button
-- again closes it, and picking an option closes it and applies the value.
local function filter_options(kind, runs)
    local out = {}
    if kind == "result" then
        for _, value in ipairs(result_filter_order) do out[#out + 1] = { value = value, label = filter_result_label(value) } end
    elseif kind == "deck" then
        out = deck_filter_options(runs)
    elseif kind == "stake" then
        out = stake_filter_options(runs)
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
    RunArchive.filter_open = (RunArchive.filter_open == kind) and nil or kind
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
-- Only shop purchases: node.shop.items entries with kind == "buy". Cards obtained from packs,
-- tags or jokers are deliberately NOT counted (user decision, 12-10) -- mixing them into a
-- "bought" number makes it meaningless.
local PURCHASE_SET_ORDER = { "Joker", "Tarot", "Planet", "Spectral", "Voucher", "Booster" }
local PURCHASE_PAGE_SIZE = 7

local function purchase_set_label(set)
    if set == "Joker" then return loc("jokers") end
    if set == "Tarot" then return loc("tarot_cards") end
    if set == "Planet" then return loc("planet_cards") end
    if set == "Spectral" then return loc("spectral_cards") end
    if set == "Voucher" then return loc("vouchers") end
    if set == "Booster" then return loc("booster_packs") end
    return tostring(set)
end

local function build_purchase_stats(all_runs)
    local data = {}
    for _, run in ipairs(all_runs) do
        local full = load_run_detail(run)
        for _, node in ipairs(full and full.nodes or {}) do
            local shop = node.shop or {}
            local function add(set, key, name)
                local bucket = data[set]
                if not bucket then
                    bucket = { total = 0, items = {}, order = {} }
                    data[set] = bucket
                end
                local item_key = key or name or "?"
                local entry = bucket.items[item_key]
                if not entry then
                    entry = { key = key, name = name, count = 0 }
                    bucket.items[item_key] = entry
                    bucket.order[#bucket.order + 1] = item_key
                end
                entry.count = entry.count + 1
                bucket.total = bucket.total + 1
            end
            for _, item in ipairs(shop.items or {}) do
                -- Booster packs are recorded as "use" (buying one opens it immediately), so a shop
                -- buy never carries set=Booster. Vouchers are recorded as "redeem" when the player
                -- actually takes one; shop.vouchers is a snapshot of the ACTIVE voucher list and
                -- includes deck-granted ones (Zodiac starts with three), so it must not be counted.
                -- Counting rule (user decision, 2026-12-10): Jokers/Spectrals read purchases,
                -- Tarot/Planet read USES (a card bought and never used should not count), Booster
                -- packs are recorded as a "use" at the moment they are opened, Vouchers only when
                -- actually redeemed.
                local set = item.set
                if set == "Voucher" then
                    if item.kind == "redeem" then add(set, item.key, item.name) end
                elseif set == "Tarot" or set == "Planet" or set == "Booster" then
                    if item.kind == "use" then add(set, item.key, item.name) end
                elseif item.kind == "buy" then
                    add(set or "Other", item.key, item.name)
                end
            end
        end
    end
    for _, bucket in pairs(data) do
        table.sort(bucket.order, function(a, b)
            local ca, cb = bucket.items[a].count, bucket.items[b].count
            if ca ~= cb then return ca > cb end
            return tostring(a) < tostring(b)
        end)
    end
    return data
end

local function purchase_cache(all_runs)
    local newest = all_runs[1] and all_runs[1].id or 0
    local key = tostring(G.SETTINGS and G.SETTINGS.profile or "?") .. ":" .. tostring(#all_runs) .. ":" .. tostring(newest)
    local cache = RunArchive.purchase_cache
    if not cache or cache.key ~= key then
        cache = { key = key, data = build_purchase_stats(all_runs) }
        RunArchive.purchase_cache = cache
    end
    return cache.data
end

local function create_purchase_rows(all_runs)
    local rows = {}
    local data = purchase_cache(all_runs)

    local sets = {}
    for _, set in ipairs(PURCHASE_SET_ORDER) do sets[#sets + 1] = set end
    for set in pairs(data) do
        local known = false
        for _, s2 in ipairs(PURCHASE_SET_ORDER) do if s2 == set then known = true break end end
        if not known then sets[#sets + 1] = set end
    end

    local chosen = RunArchive.purchase_set
    if not chosen or not data[chosen] then chosen = sets[1] end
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
    for i = first, math.min(#bucket.order, first + PURCHASE_PAGE_SIZE - 1) do
        local item = bucket.items[bucket.order[i]]
        local name = item.key and localized_name(item.key, chosen, item.name) or tostring(item.name or "?")
        rows[#rows + 1] = row_text(name, "×" .. tostring(item.count), is_chinese_language() and 0.26 or 0.23)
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
            rows[#rows + 1] = row_text(deck.name,
                rate_pair(deck.rate, deck.rate_all, deck.wins, deck.total, deck.total + deck.unknown)
                    .. "  ·  " .. loc("deck_streak") .. " " .. tostring(deck.streak or 0),
                is_chinese_language() and 0.26 or 0.23)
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
    sync_saved_current_to_profile()
    local a = archive()
    local all_runs = a and a.runs or {}
    local runs = visible_runs()
    local stats = compute_stats(all_runs)
    local pages = clamp_page()
    local page = RunArchive.list_page or 1
    local start_i = ((page - 1) * LIST_PAGE_SIZE) + 1
    local end_i = math.min(#runs, start_i + LIST_PAGE_SIZE - 1)
    local deck_options = deck_filter_options(all_runs)
    local stake_options = stake_filter_options(all_runs)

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
        for _, row in ipairs(create_purchase_rows(all_runs)) do rows[#rows + 1] = row end
    else
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = {
            filter_button(loc("filter_result"), filter_result_label(RunArchive.filter_result), "runarchive_open_filter", 2.35, "result"),
            filter_button(loc("filter_deck"), option_label(deck_options, RunArchive.filter_deck), "runarchive_open_filter", 2.85, "deck"),
            filter_button(loc("filter_stake"), option_label(stake_options, RunArchive.filter_stake), "runarchive_open_filter", 2.35, "stake"),
            filter_button(loc("sort"), sort_label(RunArchive.sort_mode), "runarchive_open_filter", 2.45, "sort")
        }}

        if RunArchive.filter_open then
            -- Dropdown: two columns of options, the current one in green. The run list and its
            -- pager are hidden while this is open, so a 15-deck list never pushes them off screen.
            local kind = RunArchive.filter_open
            local options = filter_options(kind, all_runs)
            local picked = current_filter_value(kind)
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
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
                simple_button(loc("back"), "runarchive_open_filter", G.C.UI.BACKGROUND_INACTIVE, 1.4, nil, kind)
            }}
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

        if RunArchive.confirm_clear then
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.08 }, nodes = {
                simple_button(loc("confirm_clear"), "runarchive_clear_confirm", G.C.RED, 2.1),
                simple_button(loc("cancel_clear"), "runarchive_clear_cancel", G.C.BLUE, 1.5)
            }}
        else
            rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.08 }, nodes = {
                simple_button(loc("clear_archive"), "runarchive_clear_request", #all_runs > 0 and G.C.RED or G.C.UI.BACKGROUND_INACTIVE, 2.2)
            }}
        end
    end

    return create_UIBox_generic_options({
        back_label = loc("back"),
        back_func = "options",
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
        G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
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
        for _, item in ipairs(node.shop and node.shop.items or {}) do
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
        RunArchive.final_expanded[key] = not RunArchive.final_expanded[key]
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

-- Final-hand-level tab. Deliberately its own page: a leveled run carries 10+ rows, and putting
-- them inside "final state" pushed the joker/deck/voucher sections off screen.
local function detail_hand_levels(run)
    local rows = {}
    local list = run and run.hand_levels
    if type(list) ~= "table" or #list == 0 then
        rows[#rows + 1] = row_text("", loc("none"))
        return rows
    end
    local scale = is_chinese_language() and 0.26 or 0.24
    for _, hand in ipairs(list) do
        -- The played count is what Supernova reads for its tooltip, and it belongs next to the
        -- level far better than as a stray line under the joker cards (user feedback, 12-07).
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
    append_final_section(rows, loc("jokers"), run.final_jokers or {}, "jokers", "Joker")
    append_final_section(rows, loc("deck_cards"), run.final_deck or {}, "deck", "Enhanced")
    append_final_section(rows, loc("vouchers"), run.vouchers or {}, "vouchers", "Voucher")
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
    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
end

G.FUNCS.runarchive_open_hand_list = function()
    RunArchive.hand_list = true
    RunArchive.hand_page = 1
    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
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
    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
end

G.FUNCS.runarchive_node_back = function()
    RunArchive.node_id = nil
    RunArchive.play_page = 1
    RunArchive.item_page = 1
    RunArchive.play_item_page = 1
    RunArchive.node_detail_page = 1
    RunArchive.hand_list = false
    RunArchive.hand_page = 1
    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
end

-- Detail page, "by ante" view. Level one is one line per blind (1-1, 1-2, 1-3 ...); clicking a row
-- opens that blind's own page, so the list stays scannable instead of four lines per node.
local function detail_nodes(run)
    local nodes = type(run.nodes) == "table" and run.nodes or {}
    if #nodes == 0 then return { row_text("", loc("node_empty")) } end
    if RunArchive.node_id and nodes[RunArchive.node_id] then
        return node_detail_page(nodes[RunArchive.node_id])
    end

    -- Grid by (ante, slot), not by array index. A blind that never got recorded -- skipped, or
    -- lost at the very start of a run -- still keeps its cell, so 2-1 never slides into 1-1's
    -- place and 1-3 stays in the third column. Each page is 8 antes = 24 cells.
    local by_pos = {}
    local max_ante = 1
    for idx, node in ipairs(nodes) do
        local ante = tonumber(node.ante) or 0
        local slot = tonumber(node.slot) or 0
        if ante > 0 and slot > 0 then
            by_pos[ante * 3 + slot] = { node = node, idx = idx }
            if ante > max_ante then max_ante = ante end
        end
    end

    local pages = math.max(1, math.ceil(max_ante / 8))
    RunArchive.node_page = math.max(1, math.min(RunArchive.node_page or 1, pages))
    local page = RunArchive.node_page
    local start_ante = ((page - 1) * 8) + 1
    local end_ante = math.min(max_ante, start_ante + 7)

    local rows = {}
    for ante = start_ante, end_ante do
        local cells = {}
        for slot = 1, 3 do
            local found = by_pos[ante * 3 + slot]
            if found then
                local node, idx = found.node, found.idx
                local func = "runarchive_open_node_" .. tostring(idx)
                G.FUNCS[func] = function()
                    RunArchive.node_id = idx
                    RunArchive.play_page = 1
                    RunArchive.item_page = 1
                    RunArchive.hand_page = 1
                    RunArchive.node_detail_page = 1
                    RunArchive.hand_list = false
                    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive_detail() })
                end
                local cell_label = tostring(node.label or (tostring(ante) .. "-" .. tostring(slot)))
                    .. " " .. localized_blind(node)
                if node.skipped then cell_label = cell_label .. " · " .. loc("event_skip") end
                cells[#cells + 1] = simple_button(
                    cell_label, func, G.C.BLUE, 3.7,
                    is_chinese_language() and NODE_LABEL_SCALE_ZH or NODE_LABEL_SCALE_OTHER)
            else
                -- Invisible spacer: no text, no button, just the cell so the three columns line up.
                cells[#cells + 1] = { n = G.UIT.C, config = {
                    align = "cm", minw = 3.7, minh = 0.45, padding = 0.05
                }, nodes = {} }
            end
        end
        rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = cells }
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
        for _, row in ipairs(detail_overview(run)) do rows[#rows + 1] = row end
    end

    return create_UIBox_generic_options({
        back_label = loc("back"),
        back_func = "runarchive_back_to_list",
        minw = 13.2,
        contents = rows
    })
end

G.FUNCS.runarchive_open = function()
    sync_saved_current_to_profile()
    RunArchive.list_page = 1
    RunArchive.deck_page = 1
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive() })
end

-- Coming back from a run's detail keeps the list page the player was on. Only the top-level entry
-- (the Options button, runarchive_open) resets to page 1.
G.FUNCS.runarchive_back_to_list = function()
    sync_saved_current_to_profile()
    RunArchive.detail_id = nil
    RunArchive.seed_copied_id = nil
    RunArchive.node_id = nil
    RunArchive.filter_open = nil
    RunArchive.page_jump = false
    G.FUNCS.overlay_menu({ definition = create_UIBox_run_archive() })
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

local original_game_start_run = Game and Game.start_run
if original_game_start_run then
    function Game:start_run(args)
        local result = original_game_start_run(self, args)
        if G and G.GAME then
            -- Any run start clears the win guard. "Continue" (savetext) reuses the loaded record
            -- and does not go through create_new_run_record, which used to leave the guard set.
            win_saved_id = nil
            if args and args.savetext and type(G.GAME[CURRENT_KEY]) == "table" then
                RunArchive.current = G.GAME[CURRENT_KEY]
                upsert_run(RunArchive.current, true)
            elseif not args or not args.savetext then
                create_new_run_record()
            elseif not G.GAME[CURRENT_KEY] then
                create_new_run_record()
            end
        end
        return result
    end
end

local original_buy_from_shop = G.FUNCS.buy_from_shop
G.FUNCS.buy_from_shop = function(e)
    local card = e and e.config and e.config.ref_table or nil
    local id = e and e.config and e.config.id or nil
    local result = original_buy_from_shop(e)
    if result ~= false and card then
        append_event(id == "buy_and_use" and "buy" or "buy", card, id)
    end
    return result
end

local original_sell_card = G.FUNCS.sell_card
G.FUNCS.sell_card = function(e)
    local card = e and e.config and e.config.ref_table or nil
    if card then append_event("sell", card) end
    return original_sell_card(e)
end

local original_use_card = G.FUNCS.use_card
G.FUNCS.use_card = function(e, mute, nosave)
    local card = e and e.config and e.config.ref_table or nil
    if card and card.ability then
        if card.ability.set == "Voucher" then
            append_event("redeem", card)
        elseif in_pack_state() then
            -- Two buttons inside a pack both route through use_card: "select" takes the card,
            -- "use" spends it right there (only the second carries func = can_use_consumeable).
            -- The direct use is recorded as two rows so it still shows where the card came from:
            -- "Pack -> got Emperor", then "Use Emperor -> got ...". The use row inherits the
            -- pack's phase from append_event.
            if e and e.config and e.config.func == "can_use_consumeable" then
                append_event("gain", card, "pack")
                append_event("use", card)
            else
                append_event("gain", card, "pack") -- taken out of an opened pack
            end
        elseif card.ability.consumeable or card.ability.set == "Booster" then
            append_event("use", card)
        end
    end
    return original_use_card(e, mute, nosave)
end

local original_skip_booster = G.FUNCS.skip_booster
if type(original_skip_booster) == "function" then
    G.FUNCS.skip_booster = function(e)
        append_event("skip", nil, "booster")
        return original_skip_booster(e)
    end
end

-- Skipping a blind: the node has to exist before the original runs, because vanilla reads
-- blind_on_deck and then fires the tag on the same frame. The tag lives on the button's
-- tag_container child (vanilla reads it the same way), not on e.config.
local original_skip_blind = G.FUNCS.skip_blind
if type(original_skip_blind) == "function" then
    G.FUNCS.skip_blind = function(e)
        local tag = e and e.config and e.config.ref_table or nil
        local ok, container = pcall(function()
            return e and e.UIBox and e.UIBox:get_UIE_by_ID("tag_container")
        end)
        if ok and container and container.config and container.config.ref_table then
            tag = container.config.ref_table
        end
        local ok2, err2 = pcall(begin_skipped_blind, tag)
        if not ok2 then print("[BalatroRunArchive] skip blind failed: " .. tostring(err2)) end
        return original_skip_blind(e)
    end
end

local original_check_and_set_high_score = check_and_set_high_score
function check_and_set_high_score(score, amt)
    if score == "hand" then
        local current = current_run_record()
        if current then
            local n = tonumber(amt)
            if n then
                current.best_hand_score = math.max(tonumber(current.best_hand_score) or 0, n)
            end
            current.updated_at = now_text()
            -- Same call also carries the score of THIS hand (state_events.lua:1033 passes
            -- hand_chips*mult). Scoring is blocking, so the last play without a score on the
            -- current blind is the one that just finished. Discards never get one.
            if n then
                local nodes = current.nodes
                if type(nodes) == "table" and #nodes > 0 then
                    local plays = nodes[#nodes].hand_plays
                    if type(plays) == "table" then
                        for i = #plays, 1, -1 do
                            if plays[i].kind == "play" and plays[i].chips == nil then
                                plays[i].chips = math.floor(n)
                                break
                            end
                        end
                    end
                end
            end
        end
    end
    return original_check_and_set_high_score(score, amt)
end

-- The win is recorded when vanilla's own win_game() runs, not when G.GAME.won turns true.
-- end_round() sets won as soon as `ante >= win_ante and blind_on_deck == 'Boss'` -- before it
-- checks whether the boss was actually cleared -- so losing the act-8 boss leaves the flag true
-- and an earlier version of this file filed that as a win. win_game() is only reached from the
-- branch where the boss died (game_over == false), so it is the event worth trusting.
local function mark_win()
    local current = current_run_record()
    if not current or not current.id then return end
    if win_saved_id == current.id then return end
    -- Only claim the id after finalize succeeds. Setting it first used to turn a failed write into
    -- a permanent miss: the second net (create_UIBox_win) and the act-9 fallback would then see the
    -- id as already handled and skip their retry.
    local ok, err = pcall(finalize_run, "win")
    if ok then
        win_saved_id = current.id
        print("[BalatroRunArchive] win captured id=" .. tostring(current.id))
    else
        print("[BalatroRunArchive] win capture failed: " .. tostring(err))
    end
end

local original_win_game = win_game
if type(original_win_game) == "function" then
    win_game = function(...)
        mark_win()
        return original_win_game(...)
    end
end

-- Kept as a second net: the win screen is built right after win_game(), and some mods rebuild it
-- on its own. mark_win() is idempotent, so calling it twice costs nothing.
local original_create_UIBox_win = create_UIBox_win
function create_UIBox_win(...)
    mark_win()
    return original_create_UIBox_win(...)
end

local original_update_game_over = Game and Game.update_game_over
if original_update_game_over then
    function Game:update_game_over(dt)
        if G and G.GAME and not G.STATE_COMPLETE then
            local result = (G.GAME.round_resets and G.GAME.win_ante and G.GAME.round_resets.ante > G.GAME.win_ante) and "endless_loss" or "loss"
            finalize_run(result)
        end
        return original_update_game_over(self, dt)
    end
end

-- Capture the node before the round actually ends: end_round defers its own work into a delayed
-- event of its own, and played_this_round is zeroed when the next round starts.
local original_end_round = rawget(_G, "end_round")
if type(original_end_round) == "function" then
    _G.end_round = function(...)
        local ok, err = pcall(capture_node)
        if not ok then print("[BalatroRunArchive] node capture failed: " .. tostring(err)) end
        return original_end_round(...)
    end
end

-- The shop sits between two blinds and new_round clears current_round at the end of it, so the
-- shop numbers have to be read before that reset happens. The new node is opened AFTER the
-- original new_round, because that is when G.GAME.blind becomes the upcoming blind -- doing it
-- before would stamp the previous blind's name onto the new node.
local original_new_round = rawget(_G, "new_round")
if type(original_new_round) == "function" then
    _G.new_round = function(...)
        local ok, err = pcall(capture_shop)
        if not ok then print("[BalatroRunArchive] shop capture failed: " .. tostring(err)) end
        local result = original_new_round(...)
        local ok2, err2 = pcall(begin_blind)
        if not ok2 then print("[BalatroRunArchive] blind start failed: " .. tostring(err2)) end
        return result
    end
end

-- === per-hand recording ===
-- Two hooks collect the finer view: the hand type and cards are sampled BEFORE the original
-- handlers consume G.hand.highlighted, and the score is backfilled by check_and_set_high_score
-- when the game finishes scoring. Vanilla calls that function once per hand with the final
-- hand_chips*mult (state_events.lua:1033), so no delayed diffing is needed.
local original_play_cards = G.FUNCS.play_cards_from_highlighted
if type(original_play_cards) == "function" then
    G.FUNCS.play_cards_from_highlighted = function(e)
        local ok, err = pcall(append_hand, "play")
        if not ok then print("[BalatroRunArchive] hand capture failed: " .. tostring(err)) end
        return original_play_cards(e)
    end
end

local original_discard_cards = G.FUNCS.discard_cards_from_highlighted
if type(original_discard_cards) == "function" then
    -- Vanilla signature is (e, hook). The second flag is set by The Hook's forced discard
    -- (blind.lua press_play -> discard_cards_from_highlighted(nil, true)); with it, vanilla skips
    -- "ease_discard(-1)" and "G.STATE = DRAW_TO_HAND". Dropping it makes the forced discard spend
    -- a player discard and jump the state machine mid-play, which is what left the boss stuck.
    G.FUNCS.discard_cards_from_highlighted = function(e, hook)
        local ok, err = pcall(append_hand, "discard")
        if not ok then print("[BalatroRunArchive] discard capture failed: " .. tostring(err)) end
        return original_discard_cards(e, hook)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Read-only API for companion mods. The browser mod (user decision, 12-10) renders card grids and
-- per-blind drilldowns; everything it needs is already parsed here, so it asks instead of parsing
-- comfort-run-history a second time. Nothing in this table writes.
RunArchive.api = {
    version = 1,

    profile = function()
        return G and G.SETTINGS and G.SETTINGS.profile or 1
    end,

    runs = function()
        local a = archive()
        return a and a.runs or {}
    end,

    load = function(id)
        return find_run(id)
    end,

    -- { ["Joker"] = { total = n, items = { [key] = { key, name, count } }, order = { key, ... } }, ... }
    purchases = function()
        local a = archive()
        return purchase_cache(a and a.runs or {})
    end,

    -- Where a single purchase key showed up: one entry per run that bought it, with the blind.
    -- set = "Voucher" reads node.shop.vouchers; everything else reads node.shop.items.
    purchase_nodes = function(key, set)
        local out = {}
        if not key then return out end
        local a = archive()
        for _, summary in ipairs(a and a.runs or {}) do
            local full = load_run_detail(summary)
            local hits = {}
            for _, node in ipairs(full and full.nodes or {}) do
                local count = 0
                for _, item in ipairs(node.shop and node.shop.items or {}) do
                    if item.key == key then
                        local matched
                        if set == "Voucher" then
                            matched = item.kind == "redeem"
                        elseif set == "Tarot" or set == "Planet" or set == "Booster" then
                            matched = item.kind == "use" and item.set == set
                        else
                            matched = item.kind == "buy"
                        end
                        if matched then count = count + 1 end
                    end
                end
                if count > 0 then
                    hits[#hits + 1] = { label = node.label, ante = node.ante, slot = node.slot, count = count }
                end
            end
            if #hits > 0 then
                out[#out + 1] = { id = full.id, seed = full.seed, deck_key = full.deck_key, hits = hits }
            end
        end
        return out
    end,
}
