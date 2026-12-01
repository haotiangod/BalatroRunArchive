# BalatroRunArchive — 结构说明（给改代码的 AI 或人）

本文件面向要接手改这个 mod 的对象。读完应该能定位到任何一个采集点，并且知道哪些地方踩过坑。

## 来源与许可

从 `BalatroComfortPack/modules/run_history.lua` 复制改造。原 mod 仓库
<https://github.com/kekeasure/balatro-custom-mods>，原作者 **ZhiSunian**，许可证 **GPL-3.0**。

**本项目同为 GPL-3.0**。分发修改版时的硬性要求：

- 保留来源与作者声明（本节）
- 附 `LICENSE` 全文（GPL-3.0）
- 标明改了哪些地方
- 提供完整源码 —— `run_archive.lua` 本身就是，不要剥离、压缩或混淆

原始 1962 行，现约 2540 行。**只改了存储层、采集层、展示层**，UI 框架、卡牌渲染、筛选排序全部沿用原实现。

## 文件

| 文件 | 说明 |
|---|---|
| `manifest.json` | `id` 必须**恰好**是 `BalatroRunArchive`。ComfortPack 的 `standalone_mod_available()` 用 `SMODS.Mods[feature.standalone_id]` 判断，id 不符就不会让位，两边会同时写数据 |
| `main.lua` | `SMODS.load_file("run_archive.lua", "BalatroRunArchive")` + `pcall`，失败打印到日志 |
| `run_archive.lua` | 全部逻辑，单文件 |

## 为什么必须改存储

原版把所有对局放在 `G.PROFILES[profile].balatro_run_archive.runs`，`G:save_settings()` 会把整个 profile 序列化成 Lua 源码写进 `profile.jkr`。

58 局时那段源码 **14,562,173 字符 / 264,871 个 key 常量**。`Game:load_profile` 里：

```lua
local info = get_compressed(profile..'/profile.jkr')
for k, v in pairs(STR_UNPACK(info)) do
```

`STR_UNPACK` 内部 `load()`，撞 LuaJIT 的 **65,536 常量上限**返回 nil，`pairs(nil)` 崩溃。

`profile.jkr` 的格式是**原始 deflate**（`zlib.decompress(data, -15)`），不是带 zlib 头的流。

## 存储层

```
%APPDATA%\Balatro\comfort-run-history\
    index.lua      return {["version"]=1,["next_id"]=N,["runs"]={摘要...}}
    runs\<id>.lua  return {完整单局}
```

| 函数 | 职责 |
|---|---|
| `archive()` | 读 `index.lua` 进 `archive_cache`，每条打 `_summary = true` |
| `save_archive()` | 遍历 `a.runs`：`_summary` 为假的写单局文件并置真；然后重写 index（只取 `SUMMARY_FIELDS`） |
| `find_run(id)` | 命中摘要时读 `runs/<id>.lua` 返回完整记录，**不写回 `a.runs`** |
| `upsert_run(run, save)` | `plain_copy` 后 `copy._summary = nil`，替换或插入，超 `MAX_RUNS` 时删文件 |
| `clear_archive()` | 删所有局文件 + 重置 |
| `abandon_open_runs(a)` | 新局开始时把还挂 `in_progress` 的旧局改 `abandoned`（读文件、改字段、写回） |

**序列化是手写的** `encode_value`：字符串用 `%q`，数字用 `%.14g`。没用 JSON——Steamodded 的 `json` 是 `local`，不可全局访问。

`SUMMARY_FIELDS` 决定 index 放哪些字段，必须覆盖 `compute_stats()` 和列表渲染读到的所有字段。改一边就要改另一边。

## 采集层

| 钩子 | 原函数类型 | 记录 |
|---|---|---|
| `end_round` | 全局函数 | `capture_node()` |
| `new_round` | 全局函数 | `capture_shop()` |
| `G.FUNCS.use_card` | 按钮回调 | `redeem` / `gain` / `use` |
| `G.FUNCS.skip_booster` | 按钮回调 | `skip` |
| `G.FUNCS.buy_from_shop` | 按钮回调 | `buy` |
| `G.FUNCS.sell_card` | 按钮回调 | `sell` |
| `create_card` | 全局函数 | 塔罗生成物 → `gain` |
| `Game:update` | 方法 | `check_win_checkpoint()` |
| `create_UIBox_win` | 全局函数 | 兜底 `finalize_run("win")` |
| `Game:update_game_over` | 方法 | `finalize_run("loss" / "endless_loss")` |

### 塔罗生成物：hook `create_card`，按 `key_append` 认人

审判 / 灵魂 / 皇帝 / 女祭司 / 愚者都在 `use_card` **返回之后**才把卡放进区域（`card.lua` 里是
`G.E_MANAGER` 的延迟事件，`delay = 0.4`）。看起来没法在 `use_card` 里拿到，但它们全部走同一个
函数 `create_card()`，而且原版给每次调用都带了不同的 `key_append`（第 8 个位置参数）：

| 塔罗 | 中文 | `key_append` | 生成到 |
|---|---|---|---|
| `c_judgement` | 审判 | `jud` | `G.jokers` |
| `c_soul` | 灵魂 | `sou` | `G.jokers`（传奇） |
| `c_emperor` | 皇帝 | `emp` | `G.consumeables`（塔罗 ×2） |
| `c_high_priestess` | 女祭司 | `pri` | `G.consumeables`（星球 ×2） |
| `c_fool` | 愚者 | `fool` | `G.consumeables`（复制上一张） |

这五个串在整个 `Balatro.exe` 的 Lua 源码里**各只出现一次**（已全量核对），所以按
`select(8, ...)` 判断即可，不会误伤别的卡：

```lua
local original_create_card = create_card
create_card = function(...)
    local card = original_create_card(...)
    local key_append = select(8, ...)
    if card and key_append and SPAWN_KEY_APPEND[key_append] then append_event("gain", card) end
    return card
end
```

三个容易搞错的地方：

1. **女皇 `The Empress` 不在这张表里**——它不生成卡，只给两张牌加 Mult。生成星球的是**女祭司**
   `The High Priestess`，不是女皇。
2. **愚者也是 `create_card`，不是 `copy_card`**（`forced_key = G.GAME.last_tarot_planet`），所以不需要
   第二个 hook。
3. **只包 `create_card`、不碰 `SMODS.add_card`**，就不存在重复记录——`add_card` 内部调 `create_card`
   时只被记一次。`SMODS.currently_used_consumable` 在这里没用，它在 `Card:use_consumeable` 的同步栈
   内才有效，异步生成时早被清成 nil。

### 三个必须注意的时序

1. **`capture_node` 必须在 `end_round` 本体之前跑**。`end_round` 把自己的逻辑丢进 `G.E_MANAGER:add_event`（`delay = 0.2`），而 `G.GAME.hands[].played_this_round` 会在**下一轮开始时**被清零。在 `end_round` 调用点采集，拿到的正好是这一轮。
2. **`capture_shop` 必须在 `new_round` 本体之前跑**。`new_round` 会执行 `G.GAME.current_round.used_packs = {}`。
3. **胜利检查点**：`end_round` 内部判断 `round_resets.ante == win_ante and blind:get_type() == 'Boss'` 时置 `G.GAME.won = true`，但那是延迟事件。`create_UIBox_win` 在玩家直接点「继续无尽」时可能根本不触发。所以用 `Game:update` 每帧看一个布尔值，命中就 `finalize_run("win")` 并置 `win_saved = true`（在 `create_new_run_record` 重置）。

## 数据形状

```lua
-- index.lua 的 runs 元素
{id, status, result, started_at, finished_at, updated_at,
 deck_key, deck_set, deck_name, stake, seed, seeded, challenge,
 start_ante, final_ante, final_round, win_ante,
 best_hand_score, endless_reached, blind_key, blind_name, blind_fallback}

-- runs/<id>.lua 额外有
nodes = {{
    ante, slot, label = "1-1",
    blind_key, blind_name, blind_fallback,
    chips, dollars, hands_left, discards_left,
    hands = {{key = "Flush", count = 2}},        -- 来自 played_this_round
    shop  = {packs, purchased, rerolls, vouchers = {key...},
             items = {{kind, name, key, set, gained = {{...}}}}},
    at = "2026-12-01 14:21"
}}
final_jokers / final_deck / vouchers
```

**归属规则**：一个盲注 = 这个盲注本身 + 它后面的商店，直到下一个盲注出现。操作发生时
`nodes[#nodes]` 就是目标，`append_event()` 直接把精简的 item 写进它的 `shop.items`，
不再有全局的 `events` 缓冲。删掉中间层后真实 24 注局从 298 KB 降到 149 KB（-50%），
`_event_cursor` / `_event_dropped` / `MAX_EVENTS` 那套游标映射也一起消失。

`capture_shop()` 因此只负责那四个汇总数字（packs / purchased / rerolls / vouchers），
用 `shop.finalized` 防重入。最后一注之后没有下一次 `new_round`，所以那家店的 **items 能记下**，
但汇总数字会是 0。

`result` 取值：`win` / `loss` / `endless_loss` / `abandoned` / `in_progress`。
`abandoned` 是「结果未知」：不计胜负，但 `compute_stats()` 里会让 `current_streak` 归零。

## 展示层

`create_UIBox_run_archive_detail()` 三个 tab：`overview` / `nodes` / `final`。

`RunArchive.detail_tab` 控制 tab；`RunArchive.node_id` 控制「按底注」是否钻进单节点页（非 nil 时 `detail_nodes` 返回 `node_detail_page()`，否则返回 3 列按钮网格）。切 tab 和换局都要把 `node_id` 置 nil。

`detail_tab_button` 的宽度是 1.45（三个并排），容器 `minw = 13.2`。

「按底注」的网格是**分页**的：一行三个按钮，所以行数等于底注数，ante 39 就是 39 行——一屏放不下，也没有滚动条。`NODE_PAGE_SIZE = 24`（24 个节点 = 8 注 = 8 行）一页，页码行只在多于一页时出现，ante 8 的局正好 24 节点，仍是原来的一屏，观感不变。`RunArchive.node_page` 是当前页：切 tab、换局要归 1，从单节点页返回时**不归 1**（回到原页）。节点按钮字号走 `NODE_LABEL_SCALE_ZH / _OTHER`（0.30 / 0.27），比 `simple_button` 的默认值大一档；行高仍是 `minh 0.45`，所以调字号不会把网格往下推。

## 本地化

| 类型 | 做法 |
|---|---|
| 小丑 / 塔罗 / 优惠券 / 牌型 | `localize({type="name_text", key, set})` |
| **卡包** | 游戏里是 `G.P_CENTERS` 的硬编码英文，**没有本地化条目**，用 `BOOSTER_ZH` 表（15 条：5 种 × 普通/巨型/超大） |
| 界面文案 | `loc(key)` 读文件顶部三语表 |

`BOOSTER_ZH` 只在 `is_chinese_language()` 时生效。要加社区通用语，在 `localized_name` 的 fallback 之前插一层即可。

## 踩过的坑

1. `plain_copy(value, depth)` 只复制 8 层、跳过 `function` / `userdata` / `thread`。写文件前必须过一遍，否则 `load()` 失败。
2. `upsert_run` 里那句 `copy._summary = nil` 不能删。如果传进来的是摘要，`save_archive` 会以为它已经落盘而跳过，那一局的数据直接消失。
3. `find_run` 不要写回 `a.runs`。原来这么做过，500 局全看一遍会吃掉 130 MB 内存。
4. `round_scores.times_rerolled` / `cards_purchased` 是**整局累计**，商店数字要前后差分。差分基准在 `create_new_run_record` 里初始化为 0——不能初始化成「第一次读到的值」，那样第一个商店会被吞掉。
5. `G.P_CENTERS` 里小丑的 key 是 `j_gluttenous_joker`（**三个 t**），游戏原样如此，不要"纠正"。
6. `sprite_facing` 从存档恢复时可能是 `"back"`（商货架、未开的包），照搬会让卡牌渲染成空白。渲染历史卡牌时强制 `"front"`。

## 容量边界（保守声明）

这一节的数字是**实测**出来的，不是估计。要动存储层或采集层，先看完这里。
数据来源是 `tools/measure_consts.py`：它解析真实存档，按 LuaJIT 的常量规则（**按值去重**）计数，
可以随时对本机 `comfort-run-history\runs` 重跑复核。

### 单局不会撞常量上限

LuaJIT 每个 chunk 的常量表上限是 65,536，超了 `load()` 返回 nil、`pairs(nil)` 当场崩。
当初 58 局挤在 `profile.jkr` 里、264,871 个 key 常量，就是这么死的。

改成"一局一个文件"之后：

| 场景 | 唯一常量 | 占上限 | 文件字节 |
|---|---|---|---|
| 真实 24 注局（ante 8） | 736 | 1.1% | 149 KB |
| 满配构造：117 注 + 140 张牌 + 40 小丑 + 20 消耗品，每个取值都不同 | 1,283 | 2.0% | 441 KB |
| 同上再加 hands 100 条 × 5 张高亮牌（hands 未启用，见下） | 3,445 | 5.3% | 1.47 MB |

常量表按**值**去重：`card_state` 里的字段名（`save_fields`、`nominal`、`sprite_facing` …）
整份文件只占一个槽，第 N 张牌只贡献它独有的值。所以"牌变多"不等于"常量变多"。
余量 19 倍，无尽打到 ante 39 也碰不到顶。

### 会增长的是字节，而且被上限锁死

`MAX_FINAL_CARDS = 140`、小丑 40、消耗品 20。注数只增加 `nodes`（每注约 300 B）和它自己的
`shop.items`（每条约 80 B），117 注合计多几十 KB。
`shop.items` 没有条数上限：实测每 1,000 条约 87 KB / 2,006 常量，撞 65,536 要约 32,700 条，
而 Ante 39 封顶只有 117 注，每注就算买 30 件也到不了 3,510 条——**原版里不可能触顶**。

### 写放大

`capture_node` 和 `capture_shop` 各做一次全量重写。117 注约 234 次 × 440 KB ≈ 103 MB/局，
单次"编码 + 落盘"估计 5–10 ms。**这个耗时是估的，没有实测**——按 LuaJIT 拼接约一万个值
加一次 500 KB 写入推算，真要确认得在 `save_archive` 前后打时间戳。

如果将来真的量到掉帧，按这个顺序处理，**先别拆文件**：

1. **写节流**：`capture_node` 只标脏，改成每 N 注或离开商店时落一次盘，崩溃时最多丢最后几注；
2. **降级**：写盘前量序列化长度，超阈值就不写次要字段（`hands`、`final_deck` 尾部）；
3. 最后才考虑按注拆目录。它只降低单次写入量，代价是文件数 ×24、删局要删目录、
   `tools/lua2json.py` 要跟着重写——而它本来想解决的常量问题在这里根本不存在。

### hands 是预留的，当前没有调用点

`append_hand()` / `highlighted_cards()` 有定义、**没有任何调用**（全文各只有一处出现，就是它们自己的定义），
`MAX_HANDS = 100` 是预留，实测存档里 `hands` 全是 0 条。统计口径是「每注打了哪些牌型」——
来自 `capture_node()` 读 `G.GAME.hands[key].played_this_round`——不是每一手的具体牌。

**正确的挂点在文件末尾的块注释里**：`G.FUNCS.play_cards_from_highlighted` 和
`G.FUNCS.discard_cards_from_highlighted`，去掉那对 `--[[` / `]]` 就能启用。三个前提：
① 必须在原函数**之前**采样，两个 handler 都会重排并消耗 `G.hand.highlighted`；
② 记录里**没有每手得分**，`G.GAME.chips` 要等结算动画结束才定，得在延迟事件里再取一次差分；
③ 启用后单局涨到 3,528 常量 / 1.6 MB，写放大 360 MB/局、单次 15–30 ms，
接钩子之前先做上面第 1 或第 2 条（节流 / 降级）。

### 读失败时的行为（不要破坏）

`read_lua()` 返回 nil 时，`load_run_detail()` 回退到 index 里的摘要：详情页显示空，游戏不崩。
任何格式改动都要保住这条——单个坏文件不能连带把账本搞崩。

### 已知未修：inf / nan

无尽 ante 30 往后，`chips` 和 `best_hand_score` 会溢出 double 变成 `inf`。
`encode_value` 里 nan 被写成 `"0"`（有意，避免污染 `math.max` 的统计），但 inf 会落到
`string.format("%.14g", inf)` 写成字符串 `inf`——它在 Lua 里只是一个未定义的全局变量，
读回来是 **nil**：那一注得分显示 `-`，最高分统计掉到 0。不崩，静默丢值，常规对局到不了这个量级。
真要修：inf 写 `(1/0)`、-inf 写 `(-1/0)`，读回来还是 inf。

